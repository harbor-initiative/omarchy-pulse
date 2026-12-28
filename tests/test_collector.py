import importlib.util
import os
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("pulse_collector", ROOT / "collector.py")
collector = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(collector)


class TempTree:
    def __init__(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.classList = self.root / "class/hwmon"
        self.classList.mkdir(parents=True)
        self.index = 0

    def add(self, chip, sensors):
        folder = self.classList / f"hwmon{self.index}"
        self.index += 1
        folder.mkdir()
        (folder / "name").write_text(chip + "\n")
        for number, (label, value, crit) in enumerate(sensors, 1):
            if label is not None:
                (folder / f"temp{number}_label").write_text(label + "\n")
            if value is not None:
                (folder / f"temp{number}_input").write_text(str(value) + "\n")
            if crit is not None:
                (folder / f"temp{number}_crit").write_text(str(crit) + "\n")
        return folder

    def close(self):
        self.tmp.cleanup()


class ThermalTests(unittest.TestCase):
    def setUp(self):
        self.old_sys = collector.SYS
        self.tree = TempTree()
        collector.SYS = self.tree.root

    def tearDown(self):
        collector.SYS = self.old_sys
        self.tree.close()

    def test_cpu_package_and_cores_are_named_and_ordered(self):
        self.tree.add("coretemp", [
            ("Core 1", 66000, 100000),
            ("Package id 0", 71000, 100000),
            ("Core 0", 69000, 100000),
        ])
        sensors = collector.thermal_sensors()
        self.assertEqual([s["label"] for s in sensors], ["CPU package", "CPU core 0", "CPU core 1"])
        self.assertEqual([s["kind"] for s in sensors], ["cpu", "cpu", "cpu"])
        primary = collector.primary_thermal(sensors)
        self.assertEqual(primary["label"], "CPU package")
        self.assertEqual(collector.temperature(primary["input"], primary["limit"]), (71.0, 100.0))

    def test_supported_non_cpu_sensors_are_labeled(self):
        self.tree.add("amdgpu", [("edge", 50000, 110000)])
        self.tree.add("nvme", [("Composite", 43000, 80000)])
        self.tree.add("spd5118", [("DIMM 0", 39000, 85000)])
        labels = [s["label"] for s in collector.thermal_sensors()]
        self.assertEqual(labels, ["GPU edge", "Memory DIMM 0", "NVMe Composite"])

    def test_unknown_drivers_and_invalid_values_are_ignored(self):
        self.tree.add("acpitz", [("temp1", 40000, 100000)])
        self.tree.add("coretemp", [
            ("Package id 0", None, 100000),
            ("Core 0", 70000, 100000),
        ])
        sensors = collector.thermal_sensors()
        self.assertEqual([s["label"] for s in sensors], ["CPU core 0"])
        self.assertEqual(collector.primary_thermal(sensors)["label"], "CPU core 0")
        self.tree.add("coretemp", [("Package id 0", 0, 999999)])
        self.assertEqual(collector.temperature(Path("/does/not/exist"), None), (None, None))

    def test_no_sensors_is_a_supported_state(self):
        self.assertEqual(collector.thermal_sensors(), [])
        self.assertIsNone(collector.primary_thermal([]))
        self.assertEqual(collector.temperature(None, None), (None, None))


class RateTests(unittest.TestCase):
    def test_rates_require_two_samples_within_the_window(self):
        self.assertEqual(collector.rates((10, 20), (16, 28), 2), [3, 4])
        self.assertIsNone(collector.rates(None, (1, 2), 2))
        self.assertIsNone(collector.rates((10, 20), None, 2))
        self.assertIsNone(collector.rates((10, 20), (9, 28), 2), "counter reset")
        self.assertIsNone(collector.rates((10, 20), (16, 28), 0), "zero elapsed")
        self.assertIsNone(collector.rates((10, 20), (16, 28), 20), "resume gap")


class ProcessTests(unittest.TestCase):
    def stat_line(self, pid=123, name="worker", work=9, rss=10, threads=3, start=150):
        fields = ["0"] * 22
        fields[11] = str(work)
        fields[12] = "0"
        fields[17] = str(threads)
        fields[19] = str(start)
        fields[21] = str(rss)
        return f"{pid} ({name}) " + " ".join(fields)

    def test_process_stat_keeps_reuse_key_and_sanitizes_names(self):
        parsed = collector.process_stat(self.stat_line(name="<img src=x>\nname\u202e"))
        key, row = parsed
        self.assertEqual(key, (123, 150))
        self.assertEqual(row[0], "<img src=x> name")
        self.assertEqual(row[1], 9)
        self.assertEqual(row[2], 10 * os.sysconf("SC_PAGE_SIZE"))
        self.assertEqual(row[3], 3)
        self.assertIsNone(collector.process_stat("not a stat line"))

    def test_rankings_ignore_new_and_reused_processes(self):
        old = {(123, 150): ("old", 3, 11, 2), (456, 3): ("busy", 1, 22, 4)}
        new = {(123, 150): ("old", 13, 11, 2), (456, 3): ("busy", 9, 22, 4), (789, 9): ("new", 4, 10, 1)}
        ranked = collector.rankings(old, new, 10, 4)
        self.assertEqual(ranked["cpu"], [(123, "old", 400.0, 11, 2), (456, "busy", 320.0, 22, 4)])
        self.assertEqual(ranked["ram"][0][0], 456)
        self.assertNotIn(789, [row[0] for row in ranked["cpu"]])


class NetworkTests(unittest.TestCase):
    def setUp(self):
        self.old_proc = collector.PROC
        self.tmp = tempfile.TemporaryDirectory()
        proc = Path(self.tmp.name) / "proc"
        net = proc / "net"
        net.mkdir(parents=True)
        (net / "route").write_text(
            "Iface Destination Gateway Flags RefCnt Use Metric Mask MTU Window IRTT\n"
            "wlp1s0 00000000 0101A8C0 0003 0 0 600 00000000 0 0 0\n"
            "eth0 00000000 0101A8C0 0003 0 0 100 00000000 0 0 0\n"
        )
        (net / "ipv6_route").write_text("")
        (net / "dev").write_text(
            "Inter-|   Receive                                                |  Transmit\n"
            " face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed\n"
            "wlp1s0: 1000 1 0 0 0 0 0 0 2000 2 0 0 0 0 0 0\n"
            "eth0: 3000 3 0 0 0 0 0 0 4000 4 0 0 0 0 0 0\n"
        )
        collector.PROC = proc

    def tearDown(self):
        collector.PROC = self.old_proc
        self.tmp.cleanup()

    def test_default_route_uses_lowest_metric(self):
        self.assertEqual(collector.network(), ("eth0", 3000, 4000))

    def test_explicit_interface_overrides_route(self):
        self.assertEqual(collector.network("wlp1s0"), ("wlp1s0", 1000, 2000))

    def test_missing_interface_or_route_is_none(self):
        self.assertIsNone(collector.network("missing0"))
        (Path(self.tmp.name) / "proc/net/route").write_text("Iface Destination Gateway Flags\n")
        self.assertIsNone(collector.network())


if __name__ == "__main__":
    unittest.main()
