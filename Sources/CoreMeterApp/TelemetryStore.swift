import AppKit
import CTelemetry
import Foundation

struct DiskReading: Sendable, Identifiable {
    let id: String
    let name: String
    let isExternal: Bool
    let readBytesPerSec: Double
    let writeBytesPerSec: Double
}

struct TelemetrySample: Sendable {
    let timestampNS: UInt64
    let receivedAt: Date

    let cpuWatts: Float
    let gpuWatts: Float
    let aneWatts: Float
    let packageWatts: Float

    let cpuTempC: Float
    let gpuTempC: Float
    let socTempC: Float
    let batteryTempC: Float

    let cpuTotalPct: Float
    let pCorePct: Float
    let eCorePct: Float

    let memUsedBytes: UInt64
    let memWiredBytes: UInt64
    let memCompressedBytes: UInt64
    let memSwapBytes: UInt64
    let memTotalBytes: UInt64

    let disks: [DiskReading]
    let validFlags: UInt32

    init(snapshot: cm_snapshot_t, receivedAt: Date = Date()) {
        timestampNS = snapshot.timestamp_ns
        self.receivedAt = receivedAt

        cpuWatts = snapshot.cpu_watts
        gpuWatts = snapshot.gpu_watts
        aneWatts = snapshot.ane_watts
        packageWatts = snapshot.package_watts

        cpuTempC = snapshot.cpu_temp_c
        gpuTempC = snapshot.gpu_temp_c
        socTempC = snapshot.soc_temp_c
        batteryTempC = snapshot.battery_temp_c

        cpuTotalPct = snapshot.cpu_total_pct
        pCorePct = snapshot.p_core_pct
        eCorePct = snapshot.e_core_pct

        memUsedBytes = snapshot.mem_used_bytes
        memWiredBytes = snapshot.mem_wired_bytes
        memCompressedBytes = snapshot.mem_compressed_bytes
        memSwapBytes = snapshot.mem_swap_bytes
        memTotalBytes = snapshot.mem_total_bytes

        validFlags = snapshot.valid_flags

        var parsed: [DiskReading] = []
        let count = Int(min(snapshot.disk_count, UInt32(CM_MAX_DISKS)))
        if count > 0 {
            parsed.reserveCapacity(count)
            var disksTuple = snapshot.disks
            withUnsafePointer(to: &disksTuple) { ptr in
                ptr.withMemoryRebound(to: cm_disk_t.self, capacity: Int(CM_MAX_DISKS)) { buf in
                    for i in 0..<count {
                        let d = buf[i]
                        let name = TelemetryFormat.diskName(d)
                        parsed.append(DiskReading(
                            id: "\(i)-\(name)",
                            name: name,
                            isExternal: d.is_external,
                            readBytesPerSec: d.read_bytes_per_sec,
                            writeBytesPerSec: d.write_bytes_per_sec
                        ))
                    }
                }
            }
        }
        disks = parsed
    }

    func has(_ flag: cm_valid_flag_t) -> Bool {
        (validFlags & flag.rawValue) != 0
    }

    var memActiveBytes: UInt64 {
        let overhead = memWiredBytes &+ memCompressedBytes
        return memUsedBytes > overhead ? memUsedBytes - overhead : 0
    }

    var totalDiskReadBytesPerSec: Double {
        disks.reduce(0.0) { $0 + $1.readBytesPerSec }
    }

    var totalDiskWriteBytesPerSec: Double {
        disks.reduce(0.0) { $0 + $1.writeBytesPerSec }
    }

    static let allFlagDescriptors: [(String, cm_valid_flag_t)] = [
        ("CPU_POWER", CM_VALID_CPU_POWER),
        ("GPU_POWER", CM_VALID_GPU_POWER),
        ("ANE_POWER", CM_VALID_ANE_POWER),
        ("PKG_POWER", CM_VALID_PKG_POWER),
        ("CPU_TEMP", CM_VALID_CPU_TEMP),
        ("GPU_TEMP", CM_VALID_GPU_TEMP),
        ("SOC_TEMP", CM_VALID_SOC_TEMP),
        ("BATTERY_TEMP", CM_VALID_BATTERY_TEMP),
        ("CPU_USAGE", CM_VALID_CPU_USAGE),
        ("PE_USAGE", CM_VALID_PE_USAGE),
        ("MEMORY", CM_VALID_MEMORY),
        ("SWAP", CM_VALID_SWAP),
        ("DISK", CM_VALID_DISK),
    ]
}

enum SamplingInterval: Double, CaseIterable, Sendable {
    case halfSecond = 0.5
    case oneSecond = 1.0
    case twoSeconds = 2.0

    var title: String {
        switch self {
        case .halfSecond: return "0.5s (2 Hz)"
        case .oneSecond: return "1s (1 Hz)"
        case .twoSeconds: return "2s (0.5 Hz)"
        }
    }
}

private final class EngineWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.local.CoreMeter.telemetry", qos: .utility)
    private var ctx: OpaquePointer?
    private var procCtx: OpaquePointer?
    private var timer: DispatchSourceTimer?
    private var procTimer: DispatchSourceTimer?
    private var interval: TimeInterval = 0
    private var procEnabled = false
    private var procSort: ProcessSortMetric = .cpu
    private var procGroupByApp = true
    private var lastProcTickTime: TimeInterval = 0
    private var isSleeping = false
    private let onSample: @Sendable (TelemetrySample) -> Void
    private let onProcesses: @Sendable (ProcessSnapshot) -> Void

    init(
        onSample: @escaping @Sendable (TelemetrySample) -> Void,
        onProcesses: @escaping @Sendable (ProcessSnapshot) -> Void
    ) {
        self.onSample = onSample
        self.onProcesses = onProcesses
        queue.async { [weak self] in
            self?.ctx = cm_create()
        }
    }

    func setInterval(_ seconds: TimeInterval) {
        queue.async { [weak self] in
            guard let self else { return }
            self.interval = seconds
            if seconds <= 0 || self.isSleeping {
                self.cancelTimer()
                return
            }
            if let timer = self.timer {
                timer.schedule(
                    deadline: .now() + seconds,
                    repeating: seconds,
                    leeway: .milliseconds(80)
                )
            } else {
                // Reset delta baselines when resuming from idle to avoid stale spikes.
                if let ctx = self.ctx {
                    cm_reset_deltas(ctx)
                }
                self.startTimer(initialDelay: min(seconds, 0.25), repeating: seconds)
            }
        }
    }

    func setProcessPolling(enabled: Bool, sort: ProcessSortMetric, groupByApp: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            let wasEnabled = self.procEnabled
            let modeChanged = (self.procSort != sort || self.procGroupByApp != groupByApp)
            self.procEnabled = enabled
            self.procSort = sort
            self.procGroupByApp = groupByApp

            if !enabled || self.isSleeping {
                self.cancelProcTimer()
                return
            }

            if self.procCtx == nil {
                self.procCtx = cm_proc_create()
                self.lastProcTickTime = ProcessInfo.processInfo.systemUptime
            } else if !wasEnabled, let procCtx = self.procCtx {
                cm_proc_reset_deltas(procCtx)
                self.lastProcTickTime = ProcessInfo.processInfo.systemUptime
            }

            if self.procTimer == nil {
                self.startProcTimer(initialDelay: 0.45)
            } else if modeChanged {
                let elapsed = ProcessInfo.processInfo.systemUptime - self.lastProcTickTime
                let delay = max(0.0, 0.35 - elapsed)
                self.procTimer?.schedule(
                    deadline: .now() + delay,
                    repeating: 2.0,
                    leeway: .milliseconds(150)
                )
            }
        }
    }

    func pauseForSleep() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isSleeping = true
            self.cancelTimer()
            self.cancelProcTimer()
        }
    }

    func resumeFromWake() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isSleeping = false
            if let ctx = self.ctx {
                cm_reset_deltas(ctx)
            }
            if let procCtx = self.procCtx {
                cm_proc_reset_deltas(procCtx)
                self.lastProcTickTime = ProcessInfo.processInfo.systemUptime
            }
            if self.interval > 0 {
                self.startTimer(initialDelay: self.interval, repeating: self.interval)
            }
            if self.procEnabled {
                self.startProcTimer(initialDelay: 2.0)
            }
        }
    }

    func shutdown() {
        queue.sync {
            cancelTimer()
            cancelProcTimer()
            if let ctx {
                cm_destroy(ctx)
                self.ctx = nil
            }
            if let procCtx {
                cm_proc_destroy(procCtx)
                self.procCtx = nil
            }
        }
    }

    private func startTimer(initialDelay: TimeInterval, repeating seconds: TimeInterval) {
        cancelTimer()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(
            deadline: .now() + initialDelay,
            repeating: seconds,
            leeway: .milliseconds(80)
        )
        source.setEventHandler { [weak self] in
            self?.tick()
        }
        source.resume()
        timer = source
    }

    private func startProcTimer(initialDelay: TimeInterval) {
        cancelProcTimer()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(
            deadline: .now() + initialDelay,
            repeating: 2.0,
            leeway: .milliseconds(150)
        )
        source.setEventHandler { [weak self] in
            self?.tickProcesses()
        }
        source.resume()
        procTimer = source
    }

    private func cancelTimer() {
        timer?.cancel()
        timer = nil
    }

    private func cancelProcTimer() {
        procTimer?.cancel()
        procTimer = nil
    }

    private func tick() {
        guard let ctx, !isSleeping else { return }
        var snap = cm_snapshot_t()
        if cm_sample(ctx, &snap) {
            onSample(TelemetrySample(snapshot: snap))
        }
    }

    private func tickProcesses() {
        guard let procCtx, procEnabled, !isSleeping else { return }
        var snap = cm_proc_snapshot_t()
        let group = procGroupByApp
        if cm_proc_sample(procCtx, procSort.cValue, group, &snap) {
            lastProcTickTime = ProcessInfo.processInfo.systemUptime
            onProcesses(ProcessSnapshot(snapshot: snap, groupByApp: group))
        }
    }
}

enum ProcessSortMetric: String, CaseIterable, Sendable {
    case cpu
    case memory
    case disk

    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "Memory"
        case .disk: return "Disk"
        }
    }

    var cValue: cm_proc_sort_t {
        switch self {
        case .cpu: return CM_PROC_SORT_CPU
        case .memory: return CM_PROC_SORT_MEM
        case .disk: return CM_PROC_SORT_DISK
        }
    }
}

enum ProcessGroupMode: String, CaseIterable, Sendable {
    case apps
    case raw

    var title: String {
        switch self {
        case .apps: return "Apps"
        case .raw: return "Raw"
        }
    }
}

enum ProcessCPUScale: String, CaseIterable, Sendable {
    case perCore
    case system

    var title: String {
        switch self {
        case .perCore: return "1c"
        case .system: return "Sys"
        }
    }
}

@MainActor
final class ProcessStore: ObservableObject {
    private enum DefaultsKey {
        static let sort = "processSort"
        static let groupMode = "processGroupMode"
        static let cpuScale = "processCPUScale"
    }

    let logicalCoreCount: Int = max(ProcessInfo.processInfo.activeProcessorCount, 1)

    @Published var snapshot: ProcessSnapshot?

    @Published var sort: ProcessSortMetric {
        didSet {
            UserDefaults.standard.set(sort.rawValue, forKey: DefaultsKey.sort)
            onConfigChange?()
        }
    }

    @Published var groupMode: ProcessGroupMode {
        didSet {
            UserDefaults.standard.set(groupMode.rawValue, forKey: DefaultsKey.groupMode)
            onConfigChange?()
        }
    }

    @Published var cpuScale: ProcessCPUScale {
        didSet {
            UserDefaults.standard.set(cpuScale.rawValue, forKey: DefaultsKey.cpuScale)
        }
    }

    var onConfigChange: (() -> Void)?

    private var iconCache: [String: NSImage] = [:]
    private var displayNameCache: [String: String] = [:]
    private static let fallbackIcon: NSImage = {
        let img = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
            ?? NSImage(size: NSSize(width: 16, height: 16))
        img.isTemplate = true
        return img
    }()

    init() {
        let defaults = UserDefaults.standard
        if let rawSort = defaults.string(forKey: DefaultsKey.sort),
           let saved = ProcessSortMetric(rawValue: rawSort) {
            sort = saved
        } else {
            sort = .cpu
        }
        if let rawGroup = defaults.string(forKey: DefaultsKey.groupMode),
           let saved = ProcessGroupMode(rawValue: rawGroup) {
            groupMode = saved
        } else {
            groupMode = .apps
        }
        if let rawScale = defaults.string(forKey: DefaultsKey.cpuScale),
           let saved = ProcessCPUScale(rawValue: rawScale) {
            cpuScale = saved
        } else {
            cpuScale = .perCore
        }
    }

    func displayCPU(_ rawPerCorePct: Float) -> Float {
        cpuScale == .system ? (rawPerCorePct / Float(logicalCoreCount)) : rawPerCorePct
    }

    func icon(for reading: ProcessReading) -> NSImage {
        let key = reading.appBundlePath ?? reading.path
        guard !key.isEmpty else { return Self.fallbackIcon }
        if let cached = iconCache[key] {
            return cached
        }
        if iconCache.count >= 128 {
            iconCache.removeAll(keepingCapacity: true)
        }
        let img = NSWorkspace.shared.icon(forFile: key)
        img.size = NSSize(width: 16, height: 16)
        iconCache[key] = img
        return img
    }

    func displayName(for reading: ProcessReading) -> String {
        guard groupMode == .apps, let bundlePath = reading.appBundlePath else {
            return reading.name
        }
        if let cached = displayNameCache[bundlePath] {
            return cached
        }
        if displayNameCache.count >= 128 {
            displayNameCache.removeAll(keepingCapacity: true)
        }
        let name = FileManager.default.displayName(atPath: bundlePath)
        let cleaned = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        let result = cleaned.isEmpty ? reading.name : cleaned
        displayNameCache[bundlePath] = result
        return result
    }

    func clearCaches() {
        iconCache.removeAll()
        displayNameCache.removeAll()
    }
}

struct ProcessReading: Sendable, Identifiable {
    let id: String
    let pid: Int32
    let procCount: UInt32
    let isAppBundle: Bool
    let name: String
    let path: String
    let appBundlePath: String?
    let cpuPct: Float
    let memBytes: UInt64
    let diskReadBytesPerSec: Double
    let diskWriteBytesPerSec: Double

    var diskTotalBytesPerSec: Double {
        diskReadBytesPerSec + diskWriteBytesPerSec
    }

    init(entry: cm_proc_entry_t, groupByApp: Bool) {
        pid = entry.pid
        procCount = entry.proc_count
        isAppBundle = entry.is_app_bundle
        cpuPct = entry.cpu_pct
        memBytes = entry.mem_bytes
        diskReadBytesPerSec = entry.disk_read_bytes_per_sec
        diskWriteBytesPerSec = entry.disk_write_bytes_per_sec

        let parsedName = withUnsafeBytes(of: entry.name) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let parsedPath = withUnsafeBytes(of: entry.path) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        name = parsedName
        path = parsedPath

        if let range = parsedPath.range(of: ".app/") {
            appBundlePath = String(parsedPath[..<range.upperBound].dropLast())
        } else if parsedPath.hasSuffix(".app") {
            appBundlePath = parsedPath
        } else {
            appBundlePath = nil
        }

        if groupByApp {
            id = isAppBundle ? (appBundlePath ?? parsedName) : "proc-\(parsedName)"
        } else {
            id = "pid-\(entry.pid)"
        }
    }
}

struct ProcessSnapshot: Sendable {
    let timestampNS: UInt64
    let totalPIDsSeen: UInt32
    let accessiblePIDs: UInt32
    let entries: [ProcessReading]

    init(snapshot: cm_proc_snapshot_t, groupByApp: Bool) {
        timestampNS = snapshot.timestamp_ns
        totalPIDsSeen = snapshot.total_pids_seen
        accessiblePIDs = snapshot.accessible_pids

        var parsed: [ProcessReading] = []
        let count = Int(min(snapshot.count, UInt32(CM_MAX_TOP_PROCS)))
        if count > 0 {
            parsed.reserveCapacity(count)
            var tuple = snapshot.entries
            withUnsafePointer(to: &tuple) { ptr in
                ptr.withMemoryRebound(to: cm_proc_entry_t.self, capacity: Int(CM_MAX_TOP_PROCS)) { buf in
                    for i in 0..<count {
                        parsed.append(ProcessReading(entry: buf[i], groupByApp: groupByApp))
                    }
                }
            }
        }
        entries = parsed
    }
}

enum MenuBarMode: String, CaseIterable, Sendable {
    case icon
    case ticker
    case off

    var title: String {
        switch self {
        case .icon: return "Icon"
        case .ticker: return "Ticker"
        case .off: return "Off"
        }
    }
}

@MainActor
final class TelemetryStore: ObservableObject {
    private enum DefaultsKey {
        static let theme = "theme"
        static let stylePreset = "stylePreset"
        static let winterMode = "winterMode"
        static let motionMode = "motionMode"
        static let samplingInterval = "samplingInterval"
        static let menuBarMode = "menuBarMode"
        static let legacyShowTickerText = "showTickerText"
        static let isHUDVisible = "isHUDVisible"
    }

    nonisolated static let historyCapacity = 60

    let processStore = ProcessStore()

    @Published private(set) var latest: TelemetrySample?
    @Published private(set) var effectiveInterval: TimeInterval = 0
    @Published private(set) var isSystemSleeping: Bool = false
    @Published private(set) var loadIntensity: Double = 0.0

    @Published var theme: AppTheme {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: DefaultsKey.theme)
        }
    }

    @Published var stylePreset: StylePreset {
        didSet {
            UserDefaults.standard.set(stylePreset.rawValue, forKey: DefaultsKey.stylePreset)
        }
    }

    @Published var winterMode: Bool {
        didSet {
            UserDefaults.standard.set(winterMode, forKey: DefaultsKey.winterMode)
        }
    }

    @Published var motionMode: MotionMode {
        didSet {
            UserDefaults.standard.set(motionMode.rawValue, forKey: DefaultsKey.motionMode)
        }
    }

    @Published var samplingInterval: SamplingInterval {
        didSet {
            UserDefaults.standard.set(samplingInterval.rawValue, forKey: DefaultsKey.samplingInterval)
            recomputePolling()
        }
    }

    @Published var menuBarMode: MenuBarMode {
        didSet {
            UserDefaults.standard.set(menuBarMode.rawValue, forKey: DefaultsKey.menuBarMode)
            recomputePolling()
        }
    }

    @Published var isHUDVisible: Bool {
        didSet {
            UserDefaults.standard.set(isHUDVisible, forKey: DefaultsKey.isHUDVisible)
            recomputePolling()
        }
    }

    @Published var isDashboardVisible: Bool = false {
        didSet {
            recomputePolling()
        }
    }

    private(set) var pkgWattsRing = cm_ring_t()
    private(set) var cpuWattsRing = cm_ring_t()
    private(set) var gpuWattsRing = cm_ring_t()
    private(set) var aneWattsRing = cm_ring_t()
    private(set) var socTempRing = cm_ring_t()
    private(set) var cpuTotalRing = cm_ring_t()
    private(set) var diskReadRing = cm_ring_t()
    private(set) var diskWriteRing = cm_ring_t()

    private var worker: EngineWorker?
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    init() {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: DefaultsKey.theme),
           let saved = AppTheme(rawValue: raw) {
            theme = saved
        } else {
            theme = .dark
        }

        if let rawPreset = defaults.string(forKey: DefaultsKey.stylePreset),
           let saved = StylePreset(rawValue: rawPreset) {
            stylePreset = saved
        } else {
            stylePreset = .scopes
        }

        if defaults.object(forKey: DefaultsKey.winterMode) != nil {
            winterMode = defaults.bool(forKey: DefaultsKey.winterMode)
        } else {
            winterMode = true
        }

        if let rawMotion = defaults.string(forKey: DefaultsKey.motionMode),
           let saved = MotionMode(rawValue: rawMotion) {
            motionMode = saved
        } else {
            motionMode = .full
        }

        let rawInterval = defaults.double(forKey: DefaultsKey.samplingInterval)
        if let saved = SamplingInterval(rawValue: rawInterval) {
            samplingInterval = saved
        } else {
            samplingInterval = .oneSecond
        }

        if let rawMode = defaults.string(forKey: DefaultsKey.menuBarMode),
           let saved = MenuBarMode(rawValue: rawMode) {
            menuBarMode = saved
        } else if defaults.object(forKey: DefaultsKey.legacyShowTickerText) != nil {
            menuBarMode = defaults.bool(forKey: DefaultsKey.legacyShowTickerText) ? .ticker : .icon
        } else {
            menuBarMode = .ticker
        }

        isHUDVisible = defaults.bool(forKey: DefaultsKey.isHUDVisible)

        cm_ring_init(&pkgWattsRing, Self.historyCapacity)
        cm_ring_init(&cpuWattsRing, Self.historyCapacity)
        cm_ring_init(&gpuWattsRing, Self.historyCapacity)
        cm_ring_init(&aneWattsRing, Self.historyCapacity)
        cm_ring_init(&socTempRing, Self.historyCapacity)
        cm_ring_init(&cpuTotalRing, Self.historyCapacity)
        cm_ring_init(&diskReadRing, Self.historyCapacity)
        cm_ring_init(&diskWriteRing, Self.historyCapacity)

        worker = EngineWorker(
            onSample: { [weak self] sample in
                Task { @MainActor [weak self] in
                    self?.ingest(sample)
                }
            },
            onProcesses: { [weak self] procSnap in
                Task { @MainActor [weak self] in
                    self?.processStore.snapshot = procSnap
                }
            }
        )

        processStore.onConfigChange = { [weak self] in
            self?.syncProcessPolling()
        }

        let nc = NSWorkspace.shared.notificationCenter
        sleepObserver = nc.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isSystemSleeping = true
                self?.worker?.pauseForSleep()
            }
        }
        wakeObserver = nc.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isSystemSleeping = false
                self?.worker?.resumeFromWake()
            }
        }

        recomputePolling()
    }

    var tickerString: String {
        guard let sample = latest else { return "--" }
        var parts: [String] = []
        if sample.has(CM_VALID_PKG_POWER) {
            parts.append(TelemetryFormat.wattsCompact(sample.packageWatts))
        }
        if sample.has(CM_VALID_SOC_TEMP) {
            parts.append(TelemetryFormat.tempCompact(sample.socTempC))
        }
        if parts.isEmpty, sample.has(CM_VALID_CPU_USAGE) {
            parts.append(TelemetryFormat.percentCompact(sample.cpuTotalPct))
        }
        return parts.isEmpty ? "--" : parts.joined(separator: " · ")
    }

    var effectiveCadenceLabel: String {
        if effectiveInterval <= 0 {
            return "Paused"
        }
        let hz = 1.0 / effectiveInterval
        if abs(hz - 0.5) < 0.05 {
            return "0.5 Hz"
        }
        return String(format: "%.0f Hz", hz)
    }

    func shutdown() {
        let nc = NSWorkspace.shared.notificationCenter
        if let sleepObserver {
            nc.removeObserver(sleepObserver)
            self.sleepObserver = nil
        }
        if let wakeObserver {
            nc.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        worker?.shutdown()
        worker = nil
    }

    private func syncProcessPolling() {
        worker?.setProcessPolling(
            enabled: isDashboardVisible,
            sort: processStore.sort,
            groupByApp: processStore.groupMode == .apps
        )
    }

    private func recomputePolling() {
        let target: TimeInterval
        if !isDashboardVisible && !isHUDVisible && menuBarMode != .ticker {
            target = 0
        } else if !isDashboardVisible && !isHUDVisible && menuBarMode == .ticker {
            target = max(samplingInterval.rawValue, 1.0)
        } else {
            target = samplingInterval.rawValue
        }
        effectiveInterval = target
        worker?.setInterval(target)
        syncProcessPolling()
    }

    private func ingest(_ sample: TelemetrySample) {
        if sample.has(CM_VALID_PKG_POWER) {
            cm_ring_push(&pkgWattsRing, sample.packageWatts)
        }
        if sample.has(CM_VALID_CPU_POWER) {
            cm_ring_push(&cpuWattsRing, sample.cpuWatts)
        }
        if sample.has(CM_VALID_GPU_POWER) {
            cm_ring_push(&gpuWattsRing, sample.gpuWatts)
        }
        if sample.has(CM_VALID_ANE_POWER) {
            cm_ring_push(&aneWattsRing, sample.aneWatts)
        }
        if sample.has(CM_VALID_SOC_TEMP) {
            cm_ring_push(&socTempRing, sample.socTempC)
        }
        if sample.has(CM_VALID_CPU_USAGE) {
            cm_ring_push(&cpuTotalRing, sample.cpuTotalPct)
        }
        if sample.has(CM_VALID_DISK) {
            cm_ring_push(&diskReadRing, Float(sample.totalDiskReadBytesPerSec / 1_048_576.0))
            cm_ring_push(&diskWriteRing, Float(sample.totalDiskWriteBytesPerSec / 1_048_576.0))
        }

        let pNorm = sample.has(CM_VALID_PKG_POWER) ? min(max(Double(sample.packageWatts) / 45.0, 0), 1) : 0
        let tNorm = sample.has(CM_VALID_SOC_TEMP) ? min(max((Double(sample.socTempC) - 38.0) / 52.0, 0), 1) : 0
        let cNorm = sample.has(CM_VALID_CPU_USAGE) ? min(max(Double(sample.cpuTotalPct) / 100.0, 0), 1) : 0
        let target = min(max(max(pNorm, max(tNorm * 0.85, cNorm * 0.65)), 0), 1)
        loadIntensity = loadIntensity * 0.65 + target * 0.35

        latest = sample
    }
}
