# CoreMeter

<img width="1024" height="1024" alt="icon" src="https://github.com/user-attachments/assets/3f8bb755-9934-48c7-b972-8bb936ee1465" />


Native Apple Silicon hardware telemetry utility built as a pure C99 engine (`CTelemetry`) paired with a thin SwiftUI/AppKit interface (`CoreMeterApp`). Runs unprivileged (no `sudo`, no `powermetrics`/`top`/`iostat` subprocesses) with zero third-party dependencies.

Targets macOS 14.0+ (`arm64`), Swift 6 / Command Line Tools only.

## Key Features

- **Real hardware telemetry:** `CPU`, `GPU`, `ANE`, and package power (Watts), `SoC` and `Battery` temperatures (`°C`), E-core / P-core / total CPU utilization, segmented memory (`Active` / `Wired` / `Compressed` / `Swap`), and internal/external disk read/write rates.
- **Top Consumers breakdown:** live unprivileged process scanner (`libproc` `RUSAGE_INFO_V4`) supporting sort by `CPU`, `Memory`, or `Disk`, grouping by outer `.app` bundle (`Apps` | `Raw`), and CPU scale toggle (`1c` per-core | `Sys` total-system share).
- **4 distinct instrument themes:** `Scopes` (darkroom RGB parade monitor), `Crimson` (obsidian-ruby cockpit with concentric corner arc brackets), `Emerald` (carbon-green instrument deck with concentric corner arc brackets), and `Frost` (midnight ice glass). Supports `Dark` / `Light` / `System` appearances and `Full` / `Reduced` motion.
- **Winter mode:** toggleable GPU-rendered 3-depth `CAEmitterLayer` snowfall and top-edge frost rims across the Dashboard and Floating HUD.
- **Menu Bar item (`NSStatusItem`):** switchable between `Icon`, compact 2-metric `Ticker`, and `Off`, with `autosaveName = "com.local.CoreMeter.statusItem"` for persistent placement.
- **Floating HUD (`NSPanel`):** non-activating draggable panel toggled with `⌃⌥M`, `UserDefaults` screen-clamped position persistence, double-click to focus Dashboard, and right-click / Control-click shared context menu.
- **Zero-overhead idle:** polling stops (`0 Hz`) when Dashboard, Floating HUD, and Menu Bar Ticker are hidden or off, and resets baselines cleanly across system sleep/wake.

<img width="1069" height="1087" alt="Screenshot 2026-12-25 at 13 35 36" src="https://github.com/user-attachments/assets/a569fb51-f3b4-42e5-b66c-36e14d2cd6ce" />
<img width="1069" height="1087" alt="Screenshot 2026-12-25 at 13 35 25" src="https://github.com/user-attachments/assets/d43c4538-cf97-4a12-93a7-28ea7ab3281b" />
<img width="314" height="167" alt="Screenshot 2026-12-25 at 13 35 06" src="https://github.com/user-attachments/assets/74b58d64-c2e0-488a-bc9e-877c7a994489" />


## Architecture

```text
+-----------------------------------------------------------------------+
|                         CoreMeterApp (Swift)                          |
|  AppDelegate  ·  HotkeyManager (Carbon)  ·  HUDPanelController        |
|  TelemetryStore (serial queue, 8x cm_ring_t)  ·  ProcessStore (2s)    |
|  SwiftUI Views + GPU CALayer/CABasicAnimation/CAEmitterLayer overlays |
|  (Dashboard NSHostingController torn down on close)                   |
+----------------------------------+------------------------------------+
                                   |
                                   v
+----------------------------------+------------------------------------+
|                      CTelemetry (Pure C99, -Wall -Wextra)             |
|  power_ioreport.c     dlopen libIOReport ("Energy Model", unit scale) |
|  thermal_iohid.c      IOHIDEventSystemClient (cached sensor handles)  |
|  memory_mach.c        host_statistics64, sysctl, host_processor_info  |
|  disk_iokit.c         IOBlockStorageDriver (internal/external deltas) |
|  processes_libproc.c  RUSAGE_INFO_V4, 125/3 Mach timebase, .app group |
|  telemetry.c          cm_ring_t, cm_create/sample/reset/destroy       |
+----------------------------------+------------------------------------+
                                   |
                                   v
                         coremeter-cli (3-sample verifier)
```

## Performance & Optimization Notes

Measured on Apple M4 Max (`10P + 4E`, 36 GiB RAM) before and after replacing SwiftUI `TimelineView` loops / `.contentTransition(.numericText())` software blur with pure GPU `CALayer` animations, cached `IOHID` sensor handles, isolated `ProcessStore`, and Dashboard teardown on close:

| State | Before CPU / RSS / Footprint | After CPU / RSS / Footprint |
| :--- | :--- | :--- |
| Idle (`0 Hz`, Dashboard & HUD closed) | `0.0%` / `33.1 MB` / `12 MB` | **`0.0%`** / `32.9 MB` / `12 MB` |
| HUD-only (`Frost`, `Winter: ON`, `Full`) | `9.9%` / `43.3 MB` / `19 MB` | **`0.0%`** / `43.6 MB` / `19 MB` |
| Dashboard + HUD (`Frost`, `Winter: ON`, `Full`) | `52.2–65.1%` / `402 MB` / `297 MB` | **`1.1–2.5%`** / `66.9–81.2 MB` / `273–280 MB` |
| Dashboard + HUD (`Frost`, `Winter: OFF`, `Full`) | — | `15.4%` (7s burst) / `80.1 MB` / `269 MB` |
| Dashboard + HUD (`Scopes`, `Winter: OFF`, `Full`) | — | `12.2%` (7s burst) / `81.5 MB` / `276 MB` |
| Dashboard + HUD (`Crimson`, `Winter: OFF`, `Full`) | — | `13.0%` (7s burst) / `81.5 MB` / `291 MB` |
| Dashboard + HUD (`Frost`, `Winter: OFF`, `Reduced`) | — | `4.1%` / `79.0 MB` / `278 MB` |
| Dashboard-only (`Scopes`, `Winter: OFF`, `Reduced`) | — | **`0.0%`** / `58.1 MB` / `50 MB` |

`sample CoreMeter 3` delta on Dashboard + HUD (`Frost`, `Winter: ON`, `Full`):
- `CGDrawingLayer.draw(in:)`: `1,020` -> `0` samples
- `SwiftUI.DisplayLink`: `759` -> `0` samples
- `CVDisplayLink` threads: `3` -> `0`
- `apply_blur` / `vTentConvolve`: eliminated (`0` samples)
- `cm_thermal_sample` IPC: `105` -> `25` samples (`~4x` reduction)
- `leaks --atExit -- .build/debug/coremeter-cli`: `0 leaks for 0 total leaked bytes`

Metal/RenderBox holds a reclaimable `~217–218 MB` `IOAccelerator (graphics)` pool while the Dashboard window is open; closing the Dashboard tears down `contentViewController` and drops `IOAccelerator` back to `16 KB`.

## Telemetry Accuracy Audit

Verified side-by-side on Apple M4 Max (`10P + 4E`) against native macOS utilities:

| Metric | CoreMeter | Reference Tool |
| :--- | :--- | :--- |
| System CPU | `15.12%` (`P: 10.63%`, `E: 26.43%`, weighted `15.15%`) | `top -l 2`: `14.55%` (`9.33%` user + `5.22%` sys) |
| Memory Used | `22.37 GiB` (`App 15.69`, `Wired 3.73`, `Comp 2.94`) / `36.00 GiB` | `vm_stat`: `22.30 GiB` |
| Swap Used | `1.06 GiB` | `sysctl vm.swapusage`: `1082.25M` |
| Power (`IOReport`) | `CPU 1.39W`, `GPU 0.56W`, `ANE 0.00W`, `PKG 1.96W` | `sum = 1.96W` (`powermetrics` requires `sudo`) |
| Storage Throughput | `R 0.04 MiB/s`, `W 32.94 MiB/s` (64 MiB burst) | `iostat -d -w 2 -c 2`: `33.06 MB/s` |
| Thermal | `SoC 47.98°C`, `Bat 32.17°C` | Physical Apple Silicon range |
| Per-Process (`CoreMeter`) | `64.8%`, `295.1 MiB` (`ri_phys_footprint`) | `ps`: `65.1%`, `footprint`: `297 MB` |

## Build, Run & Test

```bash
# Run unit tests (Swift Testing)
swift test

# Build debug targets
swift build

# Run 3-sample CLI verifier
.build/debug/coremeter-cli

# Check for memory leaks in the C99 engine
leaks --atExit -- .build/debug/coremeter-cli

# Generate AppIcon.icns, build arm64 release bundle, and sign CoreMeter.app
./scripts/build_app.sh

# Launch the app
open CoreMeter.app
```

### Optional Local Code Signing

`scripts/build_app.sh` automatically uses a Keychain code-signing certificate named `"CoreMeter Local Signing"` if present, and falls back to ad-hoc signing (`-`) otherwise. Using a stable local certificate allows macOS to preserve the menu bar `autosaveName` position across rebuilds.

To create one once in **Keychain Access**:
1. Open **Keychain Access** -> menu bar **Keychain Access** -> **Certificate Assistant** -> **Create a Certificate...**
2. Set **Name** to `CoreMeter Local Signing`, **Identity Type** to `Self Signed Root`, **Certificate Type** to `Code Signing`.
3. Create and trust it for Code Signing, then re-run `./scripts/build_app.sh`.

You can also override the identity per build with `COREMETER_SIGN_IDENTITY="Your Identity" ./scripts/build_app.sh`.

### Menu Bar Placement Tip

On notched MacBook Pro displays or Macs running menu bar managers (such as Hidden Bar), `CoreMeter`'s status item may initially land behind the divider or notch. Hold `⌘` and drag the icon to the desired side of the divider; with a stable local signing identity, macOS retains that position via `autosaveName`.

## Known Limitations

- **Unprivileged process visibility:** `proc_pid_rusage` returns `EPERM` for root-owned system daemons (such as `WindowServer`), which are skipped silently.
- **XPC helper grouping:** Safari WebKit content processes appear without a `.app/` path segment in `proc_pidpath` and group under their XPC bundle name (e.g., `com.apple.WebKit.WebContent`).
- **Missing die sensors:** individual `CPU` and `GPU` die temperature channels are omitted when unavailable without root/MTR on M4 Max; only valid sensors (`SoC`, `Battery`) are displayed in main panels, with unavailable flags listed in collapsible `Sensor Details`.
- **Dashboard graphics pool:** Metal/RenderBox keeps a reclaimable `IOAccelerator` allocation while the Dashboard is open; closing the Dashboard frees it back to baseline.
