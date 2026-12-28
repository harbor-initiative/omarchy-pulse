import heapq
import json
import os
import re
import sys
import time
from pathlib import Path

PROC = Path('/proc')
SYS = Path('/sys')
STEP = 2
MAX_INTERVAL = STEP * 3
PAGE_SIZE = os.sysconf('SC_PAGE_SIZE')


def read(path):
    try:
        return path.read_text(errors='replace')
    except OSError:
        return ''


def number(path):
    try:
        return int(read(path))
    except ValueError:
        return None


def cpu():
    with (PROC / 'stat').open() as source:
        values = [int(x) for x in source.readline().split()[1:9]]
    return sum(values), values[3] + values[4]


def memory():
    keys = {'MemTotal', 'MemAvailable', 'SwapTotal', 'SwapFree'}
    values = {}
    for line in read(PROC / 'meminfo').splitlines():
        key, _, value = line.partition(':')
        if key in keys:
            values[key] = int(value.split()[0]) * 1024
    return (values['MemTotal'] - values['MemAvailable'], values['MemTotal'],
            values['SwapTotal'] - values['SwapFree'], values['SwapTotal'])


def sensor_label(chip, raw):
    if chip in ('coretemp', 'k10temp', 'zenpower'):
        if raw.startswith('Package id '):
            return 'CPU package'
        if raw.startswith('Core '):
            return 'CPU core ' + raw.split()[-1]
        if raw:
            return 'CPU ' + raw
    elif chip == 'amdgpu' and raw:
        return 'GPU ' + raw
    elif chip == 'nvme':
        return 'NVMe' + (' ' + raw if raw else '')
    elif chip == 'drivetemp' and raw:
        return 'Drive ' + raw
    elif chip in ('spd5118', 'jc42'):
        return 'Memory' + (' ' + raw if raw else '')
    return None


def thermal_sensors():
    sensors = []
    for driver in sorted((SYS / 'class/hwmon').glob('hwmon*/name')):
        chip = read(driver).strip()
        if chip not in ('coretemp', 'k10temp', 'zenpower', 'amdgpu', 'nvme', 'drivetemp', 'spd5118', 'jc42'):
            continue
        for label_path in sorted(driver.parent.glob('temp*_label')):
            label = sensor_label(chip, read(label_path).strip())
            if label is None:
                continue
            stem = str(label_path).removesuffix('_label')
            input_path = Path(stem + '_input')
            if number(input_path) is None:
                continue
            kind = 'cpu' if chip in ('coretemp', 'k10temp', 'zenpower') else (
                'gpu' if chip == 'amdgpu' else 'memory' if chip in ('spd5118', 'jc42') else 'storage')
            sensors.append({'label': label, 'input': input_path, 'limit': Path(stem + '_crit'), 'kind': kind})
    priority = {'cpu': 0, 'gpu': 1, 'memory': 2, 'storage': 3}
    def order(sensor):
        label = sensor['label']
        rank = 0 if label in ('CPU package', 'CPU Tdie', 'CPU Tctl') else 1 if label.startswith('CPU core ') else 2
        return (priority[sensor['kind']], rank, label, str(sensor['input']))
    sensors.sort(key=order)
    return sensors[:16]


def primary_thermal(sensors):
    cpu = [sensor for sensor in sensors if sensor['kind'] == 'cpu']
    for sensor in cpu:
        if sensor['label'] in ('CPU package', 'CPU Tdie', 'CPU Tctl'):
            return sensor
    return cpu[0] if cpu else None


def temperature(input_path, limit_path):
    current = number(input_path) if input_path is not None else None
    critical = number(limit_path) if limit_path is not None else None
    return (current / 1000 if current is not None and 0 < current < 150000 else None,
            critical / 1000 if critical is not None and 50000 <= critical <= 150000 else None)


def gpu_path():
    for card in sorted((SYS / 'class/drm').glob('card*')):
        if not card.name[4:].isdigit():
            continue
        busy = card / 'device/gpu_busy_percent'
        if number(busy) is not None:
            return busy
    return None


def graphics(path):
    busy = number(path) if path is not None else None
    return busy if busy is not None and 0 <= busy <= 100 else None


def network(preferred=None):
    routes = []
    for line in read(PROC / 'net/route').splitlines()[1:]:
        fields = line.split()
        if len(fields) >= 8 and fields[1] == fields[7] == '00000000' and int(fields[3], 16) & 1:
            routes.append((int(fields[6]), fields[0]))
    for line in read(PROC / 'net/ipv6_route').splitlines():
        fields = line.split()
        if (len(fields) == 10 and fields[0] == '0' * 32 and fields[1] == '00'
                and fields[9] != 'lo' and int(fields[8], 16) & 1):
            routes.append((int(fields[5], 16), fields[9]))
    if not routes and not preferred:
        return None
    interface = preferred or min(routes)[1]
    for line in read(PROC / 'net/dev').splitlines()[2:]:
        name, _, values = line.rpartition(':')
        if name.strip() == interface:
            fields = values.split()
            return interface, int(fields[0]), int(fields[8])
    return None


def root_device():
    for line in read(PROC / 'self/mountinfo').splitlines():
        fields = line.split()
        if fields[4] != '/':
            continue
        source = fields[fields.index('-') + 2]
        if source.startswith('/dev/'):
            try:
                device = os.stat(source).st_rdev
                return SYS / 'dev/block' / f'{os.major(device)}:{os.minor(device)}' / 'stat'
            except OSError:
                pass
        return SYS / 'dev/block' / fields[2] / 'stat'
    return None


def storage(device):
    disk = os.statvfs('/')
    used = (disk.f_blocks - disk.f_bfree) * disk.f_frsize
    available = disk.f_bavail * disk.f_frsize
    fields = read(device).split() if device else []
    activity = (int(fields[2]) * 512, int(fields[6]) * 512) if len(fields) > 6 else None
    return used, available, activity


def rates(previous, current, interval):
    if previous is None or current is None or not 0 < interval <= MAX_INTERVAL:
        return None
    if any(new < old for old, new in zip(previous, current)):
        return None
    return [round((new - old) / interval) for old, new in zip(previous, current)]


def process_stat(line):
    pid_name, end, tail = line.rpartition(')')
    if not end:
        return None
    pid, _, name = pid_name.partition(' (')
    fields = tail.split()
    if len(fields) < 22:
        return None
    name = re.sub(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]', ' ', name).strip()[:64]
    return (int(pid), int(fields[19])), (name, int(fields[11]) + int(fields[12]),
                                        max(0, int(fields[21])) * PAGE_SIZE, max(1, int(fields[17])))


def processes():
    rows = {}
    with os.scandir(PROC) as entries:
        for entry in entries:
            if entry.name.isascii() and entry.name.isdigit():
                parsed = process_stat(read(Path(entry.path) / 'stat'))
                if parsed:
                    key, row = parsed
                    rows[key] = row
    return rows


def rankings(previous, current, ticks, cores):
    rows = []
    for key, (name, work, rss, threads) in current.items():
        old = previous.get(key)
        usage = round((work - old[1]) / ticks * cores * 100, 1) if old and ticks > 0 and work >= old[1] else None
        rows.append((key[0], name, usage, rss, threads))
    return {
        'cpu': heapq.nlargest(12, (row for row in rows if row[2]), key=lambda row: (row[2], row[3], -row[0])),
        'ram': heapq.nlargest(12, (row for row in rows if row[3]), key=lambda row: (row[3], -row[0])),
    }


def now():
    return time.clock_gettime(time.CLOCK_BOOTTIME)


def overview(preferred_interface=None):
    thermal_sensors_list = thermal_sensors()
    thermal = primary_thermal(thermal_sensors_list)
    gpu, disk = gpu_path(), root_device()
    last_time, last_cpu, last_net, last_io = now(), None, None, None
    while True:
        stamp = now()
        elapsed = stamp - last_time
        current_cpu = cpu()
        current_net = network(preferred_interface)
        used, available, activity = storage(disk)
        temp, limit = temperature(thermal['input'], thermal['limit']) if thermal else (None, None)
        temperatures = []
        for sensor in thermal_sensors_list:
            reading, sensor_limit = temperature(sensor['input'], sensor['limit'])
            if reading is not None:
                effective_limit = sensor_limit if sensor_limit is not None else (limit if sensor['kind'] == 'cpu' else None)
                temperatures.append({'label': sensor['label'], 'temp': reading, 'limit': effective_limit})
        gpu_busy = graphics(gpu)
        cpu_rate = None
        if last_cpu and 0 < elapsed <= MAX_INTERVAL:
            ticks = current_cpu[0] - last_cpu[0]
            idle = current_cpu[1] - last_cpu[1]
            if ticks > 0 and 0 <= idle <= ticks:
                cpu_rate = (ticks - idle) / ticks * 100
        same_interface = last_net and current_net and last_net[0] == current_net[0]
        yield {
            'cpu': cpu_rate, 'memory': memory(), 'temp': temp, 'limit': limit,
            'tempLabel': thermal['label'] if thermal else None, 'temperatures': temperatures,
            'gpu': gpu_busy, 'iface': current_net[0] if current_net else None,
            'net': rates(last_net[1:], current_net[1:], elapsed) if same_interface else None,
            'disk': [used, available], 'io': rates(last_io, activity, elapsed),
            'stamp': stamp, 'gap': elapsed > MAX_INTERVAL,
        }
        last_time, last_cpu, last_net, last_io = stamp, current_cpu, current_net, activity
        time.sleep(max(0, STEP - (now() - stamp)))


def activity():
    previous, last_ticks, last_time = {}, 0, None
    cores = os.cpu_count() or 1
    while True:
        stamp, ticks = now(), cpu()[0]
        current = processes()
        ready = last_time is not None and 0 < stamp - last_time <= MAX_INTERVAL and ticks > last_ticks
        yield {'ready': ready, **rankings(previous, current, ticks - last_ticks if ready else 0, cores)}
        previous, last_ticks, last_time = current, ticks, stamp
        time.sleep(max(0, STEP - (now() - stamp)))


if __name__ == '__main__':
    args = sys.argv[1:]
    if args[:1] == ['activity']:
        sampler = activity()
    else:
        preferred = args[args.index('--interface') + 1] if '--interface' in args and args.index('--interface') + 1 < len(args) else None
        sampler = overview(preferred)
    try:
        for sample in sampler:
            print(json.dumps(sample, ensure_ascii=True, separators=(',', ':')), flush=True)
    except BrokenPipeError:
        pass
