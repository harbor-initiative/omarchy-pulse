import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class RepositoryTests(unittest.TestCase):
    def test_manifest_is_neutral_and_complete(self):
        manifest = json.loads((ROOT / "manifest.json").read_text())
        self.assertEqual(manifest["schemaVersion"], 1)
        self.assertEqual(manifest["id"], "harbor-initiative.pulse")
        self.assertEqual(manifest["author"], "Amyn Porbanderwala")
        self.assertEqual(manifest["license"], "MIT")
        self.assertEqual(manifest["name"], "Pulse")
        self.assertRegex(manifest["version"], r"^\d+\.\d+\.\d+$")
        self.assertTrue(any((ROOT / name).is_file() for name in
                            ("preview.png", "preview.jpg", "preview.jpeg", "preview.webp", "preview.avif", "preview.gif")))
        self.assertEqual(manifest["kinds"], ["bar-widget"])
        self.assertTrue((ROOT / manifest["entryPoints"]["barWidget"]).is_file())
        keys = {item["key"] for item in manifest["barWidget"]["schema"]}
        self.assertTrue({"display", "cpuWarn", "cpuCritical", "ramWarn", "ramCritical",
                         "tempWarnOffset", "tempCriticalOffset", "processCount", "networkInterface"} <= keys)
        defaults = manifest["barWidget"]["defaults"]
        for item in manifest["barWidget"]["schema"]:
            self.assertEqual(defaults[item["key"]], item["defaultValue"])

    def test_no_symlinks_or_local_home_paths(self):
        home_marker = "/" + "home" + "/"
        users_marker = "/" + "Users" + "/"
        for path in ROOT.rglob("*"):
            if ".git" in path.parts or "__pycache__" in path.parts:
                continue
            self.assertFalse(path.is_symlink(), f"symlink: {path}")
            if path.is_file() and path.suffix in {".py", ".qml", ".json", ".md", ".yml", ".yaml"}:
                text = path.read_text(errors="ignore")
                self.assertNotIn(home_marker, text, f"local path in {path}")
                self.assertNotIn(users_marker, text, f"local path in {path}")

    def test_translations_cover_literal_qml_strings(self):
        catalog = json.loads((ROOT / "i18n/en.json").read_text())
        self.assertTrue(all(isinstance(value, str) for value in catalog.values()))
        for path in [ROOT / "BarWidget.qml", ROOT / "Dashboard.qml"]:
            for key in re.findall(r'(?:strings|catalog)\.t\("([^"]+)"\)', path.read_text()):
                self.assertIn(key, catalog, f"missing translation {key} in {path.name}")

    def test_qmldir_targets_exist(self):
        for line in (ROOT / "qmldir").read_text().splitlines():
            words = line.split()
            if len(words) >= 3 and words[0] in {"singleton", "Dashboard", "HistoryChart"}:
                self.assertTrue((ROOT / words[-1]).is_file(), f"missing qmldir target {words[-1]}")


if __name__ == "__main__":
    unittest.main()
