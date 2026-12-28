# Pulse for Omarchy

A lightweight, local-only system activity widget for the [Omarchy](https://omarchy.org/) shell, by Amyn Porbanderwala for HARBOR Initiative.

Pulse answers one question without leaving your desktop: **is something changing right now, and what changed just before it?** It stays in the bar, keeps a three-minute in-memory history, and opens into a compact overview or a read-only process ranking.

![Pulse Trace bar and popup preview](preview.gif)

A static fallback is available at [preview.png](preview.png).

## Features

- **Trace** (default): CPU and RAM readings with color-coded sparklines, plus a mirrored download/upload graph with no network text in the bar.
- **Meters**: segmented CPU, RAM, and CPU-temperature gauges plus the network graph.
- **Numbers**: CPU, RAM, CPU temperature, download, and upload values without graphs.
- **Minimal**: a small activity icon and two micro-bars.
- Three-minute history of CPU, RAM, network, disk, and temperature samples, held only in memory.
- Named temperature sensors with individual severity colors.
- On-demand top-process ranking with CPU/RAM sorting, name/PID filtering, and row details.
- Optional network interface pinning.
- Theme-aware colors with explicit low / elevated / critical severity colors.
- No network requests, no accounts, no telemetry, and no history written to disk.

## Requirements

- Omarchy with the Quickshell-based shell (`omarchy-shell`).
- `python3` (included with Omarchy) for the local collector.
- Linux `/proc` and `/sys` (the normal Omarchy environment).

Pulse does not install services, request elevated permissions, or use third-party Python packages.

## Install

### From the public repository

```bash
omarchy plugin add https://github.com/harbor-initiative/omarchy-pulse.git --enable
```

Then place it to the left of the existing system indicators if you want it beside the clock:

```bash
omarchy bar move harbor-initiative.pulse --before omarchy.indicators
```

If there is no `omarchy.indicators` widget in your bar, place it in the center section instead:

```bash
omarchy bar put harbor-initiative.pulse --section centerBegin
```

### Local checkout

```bash
git clone https://github.com/harbor-initiative/omarchy-pulse.git \
  ~/.config/omarchy/plugins/harbor-initiative.pulse
omarchy plugin enable harbor-initiative.pulse
```

The repository root is the plugin folder: `manifest.json` must stay at the root.

### Remove

```bash
omarchy plugin remove harbor-initiative.pulse --yes
```

## Use

Click the Pulse strip to open the popup. The **Overview** page shows the present sample and the recent history. Use **10 s back**, the timeline slider, or **Live** to inspect a moment before a spike. The **Processes** page starts its process scanner only while it is open.

Process CPU is expressed as a percentage of one logical core, so one saturated thread can read `100%` even on a multi-core machine. RAM is resident memory (RSS). The bar's CPU and RAM readings are machine-wide totals.

The bar display can be changed in the popup or with:

```bash
omarchy bar set harbor-initiative.pulse display Trace
omarchy bar set harbor-initiative.pulse display Meters
omarchy bar set harbor-initiative.pulse display Numbers
omarchy bar set harbor-initiative.pulse display Minimal
```

## Settings

Settings are read from the widget's Omarchy settings and can be changed with the Omarchy settings UI or `omarchy bar set harbor-initiative.pulse <key> <value>`.

| Key | Default | Description |
|---|---:|---|
| `display` | `Trace` | `Trace`, `Meters`, `Numbers`, or `Minimal` |
| `cpuWarn` | `70` | CPU warning threshold, percent |
| `cpuCritical` | `90` | CPU critical threshold, percent |
| `ramWarn` | `70` | RAM warning threshold, percent |
| `ramCritical` | `90` | RAM critical threshold, percent |
| `tempWarnOffset` | `20` | Amber when a sensor is within this many °C of its limit |
| `tempCriticalOffset` | `10` | Red when a sensor is within this many °C of its limit |
| `processCount` | `6` | Number of process rows shown, 3–12 |
| `networkInterface` | empty | Pin traffic to an interface such as `wlp1s0`; empty follows the default route |

Thresholds are clamped to sensible ranges. CPU and RAM colors are green below the warning threshold, amber at warning, and red at critical. Temperature colors are calculated relative to each sensor's own limit. A thermal limit is a threshold, not a reading, and is never averaged into a temperature.

## Metrics and limitations

Pulse reads local kernel interfaces directly:

- **CPU**: aggregate `/proc/stat` utilization across all logical CPUs.
- **Memory**: used memory from `/proc/meminfo` (`MemTotal - MemAvailable`) and swap; this is usage, not memory pressure.
- **Temperatures**: named hwmon sensors from `coretemp`, `k10temp`, `zenpower`, `amdgpu`, `nvme`, `drivetemp`, `spd5118`, and `jc42`. The bar headline prefers the CPU package sensor; the popup lists additional sensors.
- **Network**: default-route interface from `/proc/net/route` and `/proc/net/ipv6_route`, or the configured interface, with byte counters from `/proc/net/dev`.
- **Disk**: root filesystem capacity and block-device read/write counters.
- **GPU load**: only a readable DRM `gpu_busy_percent` counter. Unsupported hardware or a restricted counter shows `—`; Pulse never substitutes clock speed for utilization.
- **Processes**: `/proc/<pid>/stat`, read only while the Processes page is open.

Unavailable readings are shown as `—`. They are not reported as zero. A missing sensor or GPU counter is normal on many machines.

History is sampled every two seconds and capped at 90 samples (about three minutes). It is not persisted across shell restarts. When a sampler exits unexpectedly, Pulse shows a retrying message and backs off instead of silently presenting stale data.

## Privacy and safety

- Pulse makes **no network requests**.
- It writes **no history or telemetry to disk**.
- It does not require root or change system permissions.
- Process names are treated as untrusted text: control characters are removed and displayed as plain text.
- Process scanning is on demand; leaving the Processes page stops it.
- The collector is local Python started by the shell and is stopped when the widget is removed.

## Troubleshooting

**GPU shows `—`**  
Most systems do not expose a readable `gpu_busy_percent` counter to a user session. This is expected. Pulse does not elevate privileges to read it.

**A temperature is missing**  
The kernel did not expose a supported hwmon sensor. Pulse lists every supported sensor it can read; it does not guess a value.

**Telemetry unavailable — retrying…**  
The local collector could not start or exited. Check that `python3` is available and inspect the shell log:

```bash
journalctl --user -t omarchy-shell --since '5 minutes ago' --no-pager
```

The sampler retries with exponential backoff. No network access is attempted.

**No network readings**  
Check that a default route exists or set `networkInterface`, for example:

```bash
omarchy bar set harbor-initiative.pulse networkInterface wlp1s0
```

Leave it empty to follow the default route again.

## Development

From the repository root:

```bash
python3 -m unittest discover -s tests -v
omarchy plugin validate .
omarchy agent look plugin .
```

The tests use only the Python standard library and deterministic fixtures. `omarchy agent look plugin` renders the widget without touching the running bar; it may take a few seconds.

When editing QML while installed, saving files under the plugin folder reloads the shell. If needed, run:

```bash
omarchy-shell shell reloadPlugins
```

## Roadmap

Pulse 0.1 deliberately stays small. Possible future additions that fit the same local-first model:

- Sustained-threshold notifications with quiet hours, never one-sample alerts.
- Richer GPU support across DRM, AMD, and NVIDIA where readable counters exist.
- More hardware sensors such as fans and power.
- Additional language catalogs and expanded accessibility coverage.
- Optional, explicitly enabled historical process attribution (off by default because it records process names in memory).

Not planned: cloud sync, process-kill controls in the default widget, telemetry, or a full task-manager replacement.

## License

MIT. See [LICENSE](LICENSE).
