# Changelog

All notable changes to CoreMeter are documented in this file.

## [1.0.0] - 2026-12-25

### Added
- **Pure C99 telemetry engine (`CTelemetry`)** using unprivileged macOS APIs with zero subprocess spawning and zero third-party dependencies:
  - `IOReport` dynamic energy sampling (`power_ioreport.c`) for `CPU`, `GPU`, `ANE`, and package Watts with unit scaling (`nJ`/`uJ`/`mJ`/`J`), wraparound guards, and negative spike clamping.
  - Cached `IOHIDEventSystemClient` thermal sampling (`thermal_iohid.c`) filtering `kHIDPage_AppleVendor` temperature sensors and rejecting sentinel values (`<= 0` or `> 130°C`).
  - Mach memory and CPU delta sampling (`memory_mach.c`) via `host_statistics64`, `sysctlbyname`, and `host_processor_info` separating E-cores and P-cores.
  - `IOBlockStorageDriver` disk throughput deltas (`disk_iokit.c`) distinguishing internal and external volumes.
  - Separate `libproc` process scanner (`processes_libproc.c`) using `RUSAGE_INFO_V4`, pre-allocated PID/hash tables, verified Mach timebase scaling, PID-reuse protection via `ri_proc_start_abstime`, and `.app` bundle grouping.
  - Fixed-capacity `cm_ring_t` ring buffers and `cm_create`/`cm_sample`/`cm_reset_deltas`/`cm_destroy` lifecycle (`telemetry.c`).
- **CLI verifier (`coremeter-cli`)** printing 3 consecutive live samples with subsystem validity flags.
- **Native SwiftUI/AppKit app (`CoreMeterApp`)** for macOS 14.0+ (`LSUIElement = true`):
  - **4 themes:** `Scopes`, `Crimson`, `Emerald`, and `Frost`, paired with `Dark` / `Light` / `System` appearance support and `Full` / `Reduced` motion modes.
  - **Winter mode** with GPU-driven 3-plane `CAEmitterLayer` snowfall and crystalline top frost rims.
  - **Menu Bar item (`NSStatusItem`)** with `Icon` / `Ticker` / `Off` modes and persistent `autosaveName` placement.
  - **Floating HUD (`NSPanel`)** toggled via `⌃⌥M`, featuring single-click dragging with `UserDefaults` clamping, double-click to open Dashboard, and right-click / Control-click shared context menu.
  - **Dashboard** with Power RGB scope, Thermal, CPU Cores, Memory segmented bar, Storage dual-channel sparkline, collapsible Sensor Details, and isolated `Top Consumers` card (`CPU`/`Memory`/`Disk`, `Apps`/`Raw`, `1c`/`Sys`).
- **Adaptive `0 Hz` idle polling** and sleep/wake baseline resets (`willSleepNotification` / `didWakeNotification`).
- **Reproducible app icon generator** (`scripts/generate_icon.swift` -> `AppIcon.icns`) and release bundler (`scripts/build_app.sh`) with optional `"CoreMeter Local Signing"` certificate auto-detection and ad-hoc fallback.
- **Swift Testing suite** covering ring buffers, delta power math, telemetry engine smoke tests, and process scanner grouping/deltas.

### Changed
- Replaced CPU-bound SwiftUI `TimelineView` loops and `.contentTransition(.numericText())` rasterization with pure GPU `CALayer` / `CABasicAnimation` / `CAEmitterLayer` overlays, reducing active Dashboard + HUD CPU usage from `52.2–65.1%` to `1.1–2.5%` on M4 Max.
- Cached `IOHID` temperature sensor handles once at init, cutting `IOHID` IPC sample overhead by ~`4x` (`105` -> `25` samples).
- Decoupled `ProcessStore` (`2s` Dashboard-only polling) from `TelemetryStore` and tore down Dashboard `NSHostingController` on close to release Metal `IOAccelerator` backing pools immediately.

### Fixed
- Replaced protruding 90-degree corner L-brackets on `Crimson` and `Emerald` themes with concentric continuous rounded corner arc brackets and matching `12 pt` continuous layer clipping on `HUDPanel`.
- Eliminated duplicate `STORAGE` rate readout and synchronized the shared `NSMenu` across the Menu Bar and Floating HUD.
