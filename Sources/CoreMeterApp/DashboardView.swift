import AppKit
import CTelemetry
import SwiftUI

struct DashboardView: View {
    @ObservedObject var store: TelemetryStore
    var onAppearanceChanged: ((ColorScheme) -> Void)?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSensorDetails = false

    private let gridColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        let palette = InstrumentPalette.palette(for: store.stylePreset, colorScheme: colorScheme)
        let shouldAnimate = store.isDashboardVisible
            && !store.isSystemSleeping
            && store.motionMode == .full
            && !reduceMotion
        let s = store.latest

        ZStack {
            AmbientBackdrop(
                palette: palette,
                loadIntensity: store.loadIntensity,
                animate: shouldAnimate
            )
            .ignoresSafeArea()

            if store.winterMode {
                SnowfallCanvas(
                    palette: palette,
                    animate: shouldAnimate,
                    layerKind: .background
                )
                .ignoresSafeArea()
            }

            VStack(spacing: 0) {
                headerBar(palette: palette)

                Rectangle()
                    .fill(palette.hairline)
                    .frame(height: 0.5)

                ScrollView {
                    VStack(spacing: 12) {
                        LazyVGrid(columns: gridColumns, spacing: 12) {
                            powerCard(sample: s, palette: palette, animate: shouldAnimate)
                            thermalCard(sample: s, palette: palette, animate: shouldAnimate)
                            cpuCard(sample: s, palette: palette, animate: shouldAnimate)
                            memoryCard(sample: s, palette: palette, animate: shouldAnimate)
                        }

                        storageCard(sample: s, palette: palette, animate: shouldAnimate)
                        TopConsumersCard(
                            processStore: store.processStore,
                            palette: palette,
                            winterMode: store.winterMode,
                            animate: shouldAnimate
                        )
                        sensorDetailsCard(sample: s, palette: palette, animate: shouldAnimate)
                    }
                    .padding(16)
                }
            }

            if store.winterMode {
                SnowfallCanvas(
                    palette: palette,
                    animate: shouldAnimate,
                    layerKind: .foreground
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(store.theme.preferredColorScheme)
        .onAppear {
            onAppearanceChanged?(colorScheme)
        }
        .onChange(of: colorScheme) { _, newScheme in
            onAppearanceChanged?(newScheme)
        }
        .onChange(of: store.stylePreset) { _, _ in
            onAppearanceChanged?(colorScheme)
        }
    }

    private func headerBar(palette: InstrumentPalette) -> some View {
        HStack(spacing: 8) {
            Text("COREMETER")
                .font(.system(size: 12, weight: .semibold))
                .tracking(1.4)
                .foregroundStyle(palette.primaryText)

            Text(store.effectiveCadenceLabel)
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.accentPrimary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule(style: .continuous)
                        .fill(palette.badgeFill)
                )

            Spacer(minLength: 6)

            HStack(spacing: 3) {
                ForEach(StylePreset.allCases, id: \.self) { preset in
                    let active = (store.stylePreset == preset)
                    Button {
                        store.stylePreset = preset
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(preset.swatchColor)
                                .frame(width: 6, height: 6)
                            Text(preset.title)
                                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? palette.primaryText : palette.secondaryText)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(active ? preset.swatchColor.opacity(palette.isDark ? 0.22 : 0.16) : Color.clear)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(active ? preset.swatchColor.opacity(0.60) : Color.clear, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(
                Capsule(style: .continuous)
                    .fill(palette.isDark ? Color.white.opacity(0.04) : Color.black.opacity(0.04))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: 0.5)
            )

            Button {
                store.winterMode.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "snowflake")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Winter")
                        .font(.system(size: 10.5, weight: store.winterMode ? .semibold : .medium))
                }
                .foregroundStyle(
                    store.winterMode
                        ? (palette.isDark ? palette.frostRim : palette.accentPrimary)
                        : palette.tertiaryText
                )
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            store.winterMode
                                ? palette.frostRim.opacity(palette.isDark ? 0.18 : 0.55)
                                : Color.clear
                        )
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            store.winterMode
                                ? palette.frostRim.opacity(palette.isDark ? 0.58 : 0.75)
                                : palette.hairline,
                            lineWidth: store.winterMode ? 0.85 : 0.5
                        )
                )
            }
            .buttonStyle(.plain)

            Button {
                store.isHUDVisible.toggle()
            } label: {
                Text(store.isHUDVisible ? "Hide HUD" : "HUD")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(store.isHUDVisible ? palette.accentPrimary : palette.secondaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(store.isHUDVisible ? palette.badgeFill : Color.clear)
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(store.isHUDVisible ? palette.cardBorderHover : palette.hairline, lineWidth: 0.6)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 76)
        .padding(.trailing, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private func numericValue(_ text: String, size: CGFloat, color: Color) -> some View {
        Text(text)
            .font(.system(size: size, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(color)
    }

    private func powerCard(sample s: TelemetrySample?, palette: InstrumentPalette, animate: Bool) -> some View {
        let elevated = (s?.packageWatts ?? 0) >= 30.0
        let accent = elevated ? palette.accentAlert : palette.primaryText
        let isScopes = palette.preset == .scopes
        let glowIntensity = max(elevated ? 1.0 : 0.0, store.loadIntensity * (palette.preset == .crimson || palette.preset == .emerald ? 0.90 : 0.55))

        return InstrumentCard(
            palette: palette,
            winterMode: store.winterMode,
            animate: animate,
            glowColor: palette.accentPrimary,
            glowIntensity: glowIntensity
        ) {
            cardHeader("POWER", palette: palette) {
                numericValue(
                    s.flatMap { $0.has(CM_VALID_PKG_POWER) ? TelemetryFormat.watts($0.packageWatts) : nil } ?? "--",
                    size: 24,
                    color: accent
                )
            }

            HStack(spacing: 14) {
                miniReadout(
                    "CPU",
                    s.flatMap { $0.has(CM_VALID_CPU_POWER) ? TelemetryFormat.watts($0.cpuWatts) : nil } ?? "--",
                    dot: isScopes ? palette.scopeRed : nil,
                    palette: palette
                )
                miniReadout(
                    "GPU",
                    s.flatMap { $0.has(CM_VALID_GPU_POWER) ? TelemetryFormat.watts($0.gpuWatts) : nil } ?? "--",
                    dot: isScopes ? palette.scopeGreen : nil,
                    palette: palette
                )
                miniReadout(
                    "ANE",
                    s.flatMap { $0.has(CM_VALID_ANE_POWER) ? TelemetryFormat.watts($0.aneWatts) : nil } ?? "--",
                    dot: isScopes ? palette.scopeBlue : nil,
                    palette: palette
                )
            }

            if isScopes {
                SparklineView(
                    ring: store.cpuWattsRing,
                    ring2: store.gpuWattsRing,
                    ring3: store.aneWattsRing,
                    envelopeRing: store.pkgWattsRing,
                    color: palette.scopeRed,
                    color2: palette.scopeGreen,
                    color3: palette.scopeBlue,
                    envelopeColor: palette.scopeWhite,
                    minUpperBound: 10.0,
                    unitSuffix: "W",
                    palette: palette,
                    animate: animate,
                    height: 62
                )
            } else {
                SparklineView(
                    ring: store.pkgWattsRing,
                    color: palette.powerStrokeStart,
                    colorEnd: palette.powerStrokeEnd,
                    minUpperBound: 10.0,
                    unitSuffix: "W",
                    palette: palette,
                    animate: animate,
                    height: 62
                )
            }
        }
    }

    private func thermalCard(sample s: TelemetrySample?, palette: InstrumentPalette, animate: Bool) -> some View {
        let elevated = (s?.socTempC ?? 0) >= 70.0
        let accent = elevated ? palette.accentAlert : palette.primaryText

        return InstrumentCard(palette: palette, winterMode: store.winterMode, animate: animate) {
            cardHeader("THERMAL", palette: palette) {
                numericValue(
                    s.flatMap { $0.has(CM_VALID_SOC_TEMP) ? TelemetryFormat.temp($0.socTempC) : nil } ?? "--",
                    size: 24,
                    color: accent
                )
            }

            HStack(spacing: 14) {
                if let s, s.has(CM_VALID_SOC_TEMP) {
                    miniReadout("SoC Die", TelemetryFormat.temp(s.socTempC), palette: palette)
                }
                if let s, s.has(CM_VALID_BATTERY_TEMP) {
                    miniReadout("Battery", TelemetryFormat.temp(s.batteryTempC), palette: palette)
                }
                if let s, s.has(CM_VALID_CPU_TEMP) {
                    miniReadout("CPU", TelemetryFormat.temp(s.cpuTempC), palette: palette)
                }
                if let s, s.has(CM_VALID_GPU_TEMP) {
                    miniReadout("GPU", TelemetryFormat.temp(s.gpuTempC), palette: palette)
                }
            }

            SparklineView(
                ring: store.socTempRing,
                color: elevated ? palette.accentAlert : palette.thermalStroke,
                minUpperBound: 60.0,
                unitSuffix: "°",
                palette: palette,
                animate: animate,
                height: 62
            )
        }
    }

    private func cpuCard(sample s: TelemetrySample?, palette: InstrumentPalette, animate: Bool) -> some View {
        let hasPE = s?.has(CM_VALID_PE_USAGE) ?? false
        let ePct = s?.eCorePct ?? 0
        let pPct = s?.pCorePct ?? 0

        return InstrumentCard(palette: palette, winterMode: store.winterMode, animate: animate) {
            cardHeader("CPU CORES", palette: palette) {
                numericValue(
                    s.flatMap { $0.has(CM_VALID_CPU_USAGE) ? TelemetryFormat.percent($0.cpuTotalPct) : nil } ?? "--",
                    size: 24,
                    color: palette.primaryText
                )
            }

            VStack(spacing: 6) {
                clusterRow("E-cores", pct: ePct, valid: hasPE, color: palette.eCoreBar, palette: palette, animate: animate)
                clusterRow("P-cores", pct: pPct, valid: hasPE, color: palette.pCoreBar, palette: palette, animate: animate)
            }

            SparklineView(
                ring: store.cpuTotalRing,
                color: palette.cpuTotalStroke,
                minUpperBound: 100.0,
                unitSuffix: "%",
                palette: palette,
                animate: animate,
                height: 62
            )
        }
    }

    private func memoryCard(sample s: TelemetrySample?, palette: InstrumentPalette, animate: Bool) -> some View {
        let valid = s?.has(CM_VALID_MEMORY) ?? false
        let used = s?.memUsedBytes ?? 0
        let total = s?.memTotalBytes ?? 0
        let active = s?.memActiveBytes ?? 0
        let wired = s?.memWiredBytes ?? 0
        let comp = s?.memCompressedBytes ?? 0
        let swapValid = s?.has(CM_VALID_SWAP) ?? false
        let swap = s?.memSwapBytes ?? 0

        return InstrumentCard(palette: palette, winterMode: store.winterMode, animate: animate) {
            cardHeader("MEMORY", palette: palette) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    numericValue(valid ? TelemetryFormat.gib(used) : "--", size: 24, color: palette.primaryText)
                    if valid {
                        Text("/ \(TelemetryFormat.gib(total))")
                            .font(.system(size: 12, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryText)
                    }
                }
            }

            SegmentedMemoryBar(
                activeBytes: active,
                wiredBytes: wired,
                compressedBytes: comp,
                totalBytes: total,
                palette: palette,
                animate: animate
            )
            .padding(.top, 2)

            HStack(spacing: 12) {
                legendDot(palette.memActive, "Active", valid ? TelemetryFormat.gib(active) : "--", palette: palette)
                legendDot(palette.memWired, "Wired", valid ? TelemetryFormat.gib(wired) : "--", palette: palette)
                legendDot(palette.memCompressed, "Comp", valid ? TelemetryFormat.gib(comp) : "--", palette: palette)
            }

            Spacer(minLength: 4)

            HStack {
                Text("Swap")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(palette.tertiaryText)
                Spacer()
                Text(swapValid ? TelemetryFormat.gib(swap) : "--")
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryText)
            }
        }
    }

    private func storageCard(sample s: TelemetrySample?, palette: InstrumentPalette, animate: Bool) -> some View {
        let disks = s?.disks ?? []

        return InstrumentCard(palette: palette, winterMode: store.winterMode, animate: animate) {
            HStack(alignment: .center) {
                Text("STORAGE")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(palette.tertiaryText)

                Spacer()

                HStack(spacing: 14) {
                    HStack(spacing: 5) {
                        Circle().fill(palette.diskRead).frame(width: 6, height: 6)
                        if disks.count > 1, let s, s.has(CM_VALID_DISK) {
                            Text("Read \(TelemetryFormat.rate(s.totalDiskReadBytesPerSec))")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.secondaryText)
                        } else {
                            Text("Read")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                        }
                    }
                    HStack(spacing: 5) {
                        Circle().fill(palette.diskWrite).frame(width: 6, height: 6)
                        if disks.count > 1, let s, s.has(CM_VALID_DISK) {
                            Text("Write \(TelemetryFormat.rate(s.totalDiskWriteBytesPerSec))")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.secondaryText)
                        } else {
                            Text("Write")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                        }
                    }
                }
            }

            if disks.isEmpty {
                Text("Waiting for storage delta sample...")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.tertiaryText)
            } else {
                VStack(spacing: 6) {
                    ForEach(disks) { disk in
                        HStack(spacing: 8) {
                            Text(disk.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)

                            Text(disk.isExternal ? "External" : "Internal")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(palette.accentPrimary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(palette.badgeFill)
                                )

                            Spacer()

                            HStack(spacing: 5) {
                                Circle().fill(palette.diskRead).frame(width: 5, height: 5)
                                Text(TelemetryFormat.rate(disk.readBytesPerSec))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.primaryText)
                            }
                            .frame(width: 94, alignment: .trailing)

                            HStack(spacing: 5) {
                                Circle().fill(palette.diskWrite).frame(width: 5, height: 5)
                                Text(TelemetryFormat.rate(disk.writeBytesPerSec))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.primaryText)
                            }
                            .frame(width: 94, alignment: .trailing)
                        }
                    }
                }
            }

            SparklineView(
                ring: store.diskReadRing,
                ring2: store.diskWriteRing,
                color: palette.diskRead,
                color2: palette.diskWrite,
                minUpperBound: 1.0,
                unitSuffix: "M",
                palette: palette,
                animate: animate,
                height: 64
            )
        }
    }

    private func sensorDetailsCard(sample s: TelemetrySample?, palette: InstrumentPalette, animate: Bool) -> some View {
        let active = TelemetrySample.allFlagDescriptors.filter { s?.has($0.1) ?? false }.map(\.0)
        let unavailable = TelemetrySample.allFlagDescriptors.filter { !(s?.has($0.1) ?? false) }.map(\.0)

        return InstrumentCard(palette: palette, winterMode: store.winterMode, animate: animate) {
            HStack(spacing: 10) {
                Button {
                    showSensorDetails.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: showSensorDetails ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(palette.tertiaryText)
                            .frame(width: 10)
                        Text("SENSOR DETAILS")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(palette.tertiaryText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: 8) {
                    Text("Menu Bar")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                    Picker("", selection: $store.menuBarMode) {
                        ForEach(MenuBarMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .frame(width: 168)
                }
            }

            Rectangle()
                .fill(palette.hairline)
                .frame(height: 0.5)

            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Text("Appearance")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                    Picker("", selection: $store.theme) {
                        ForEach(AppTheme.allCases, id: \.self) { theme in
                            Text(theme.title).tag(theme)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .frame(width: 168)
                }

                Spacer()

                HStack(spacing: 8) {
                    Text("Motion")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                    Picker("", selection: $store.motionMode) {
                        ForEach(MotionMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .frame(width: 126)
                }
            }

            if showSensorDetails {
                Rectangle()
                    .fill(palette.hairline)
                    .frame(height: 0.5)

                VStack(alignment: .leading, spacing: 6) {
                    detailRow("Cadence", store.effectiveCadenceLabel, palette: palette)
                    if let s {
                        let ageMs = max(0, Int(Date().timeIntervalSince(s.receivedAt) * 1000))
                        detailRow("Sample Age", "\(ageMs) ms", palette: palette)
                    } else {
                        detailRow("Sample Age", "--", palette: palette)
                    }
                    detailRow(
                        "Active",
                        active.isEmpty ? "none" : active.joined(separator: ", "),
                        palette: palette
                    )
                    detailRow(
                        "Unavailable",
                        unavailable.isEmpty ? "none" : unavailable.joined(separator: ", "),
                        palette: palette
                    )
                }
            }
        }
    }

    private func cardHeader<Headline: View>(
        _ title: String,
        palette: InstrumentPalette,
        @ViewBuilder headline: () -> Headline
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(palette.tertiaryText)
            headline()
        }
    }

    private func miniReadout(
        _ label: String,
        _ value: String,
        dot: Color? = nil,
        palette: InstrumentPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if let dot {
                    Circle().fill(dot).frame(width: 5, height: 5)
                }
                Text(label)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.tertiaryText)
            }
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.secondaryText)
        }
    }

    private func clusterRow(
        _ label: String,
        pct: Float,
        valid: Bool,
        color: Color,
        palette: InstrumentPalette,
        animate: Bool
    ) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.secondaryText)
                .frame(width: 48, alignment: .leading)
            MetricBar(
                fraction: valid ? Double(pct) / 100.0 : 0,
                color: color,
                palette: palette,
                animate: animate
            )
            Text(valid ? TelemetryFormat.percent(pct) : "--")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.primaryText)
                .frame(width: 46, alignment: .trailing)
        }
    }

    private func legendDot(
        _ color: Color,
        _ label: String,
        _ value: String,
        palette: InstrumentPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(label)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.tertiaryText)
            }
            Text(value)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.secondaryText)
        }
    }

    private func detailRow(_ label: String, _ value: String, palette: InstrumentPalette) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.tertiaryText)
                .frame(width: 82, alignment: .leading)
            Text(value)
                .font(.system(size: 11, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(palette.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// Isolated view observing only ProcessStore so 1 Hz sensor ticks never rebuild rows.
struct TopConsumersCard: View {
    @ObservedObject var processStore: ProcessStore
    let palette: InstrumentPalette
    let winterMode: Bool
    let animate: Bool

    var body: some View {
        let snap = processStore.snapshot
        let rows = Array((snap?.entries ?? []).prefix(8))
        let sort = processStore.sort
        let barColor: Color = {
            switch sort {
            case .cpu: return palette.accentPrimary
            case .memory: return palette.memActive
            case .disk: return palette.diskRead
            }
        }()
        let maxMetric: Double = {
            switch sort {
            case .cpu:
                let topCPU = rows.first.map { Double(processStore.displayCPU($0.cpuPct)) } ?? 0
                let floor = processStore.cpuScale == .system ? 10.0 : 25.0
                return max(topCPU, floor)
            case .memory:
                return max(Double(rows.first?.memBytes ?? 0), 268_435_456.0)
            case .disk:
                return max(rows.first?.diskTotalBytesPerSec ?? 0, 102_400.0)
            }
        }()

        InstrumentCard(palette: palette, winterMode: winterMode, animate: animate) {
            HStack(spacing: 6) {
                Text("TOP CONSUMERS")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(palette.tertiaryText)

                Text("2s")
                    .font(.system(size: 9.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.accentPrimary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(palette.badgeFill)
                    )

                Spacer(minLength: 4)

                pillGroup(palette: palette) {
                    ForEach(ProcessSortMetric.allCases, id: \.self) { metric in
                        pillButton(metric.title, active: sort == metric, tint: barColor, palette: palette) {
                            processStore.sort = metric
                        }
                    }
                }

                pillGroup(palette: palette) {
                    ForEach(ProcessCPUScale.allCases, id: \.self) { scale in
                        pillButton(scale.title, active: processStore.cpuScale == scale, tint: palette.accentPrimary, palette: palette) {
                            processStore.cpuScale = scale
                        }
                    }
                }

                pillGroup(palette: palette) {
                    ForEach(ProcessGroupMode.allCases, id: \.self) { mode in
                        pillButton(mode.title, active: processStore.groupMode == mode, tint: palette.accentPrimary, palette: palette) {
                            processStore.groupMode = mode
                        }
                    }
                }
            }

            if rows.isEmpty {
                Text("Sampling process usage...")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.tertiaryText)
                    .padding(.vertical, 6)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(rows) { entry in
                            processRow(entry, sort: sort, maxMetric: maxMetric, barColor: barColor)
                        }
                    }
                }
                .frame(maxHeight: 228)
            }

            HStack {
                let scaleDesc = processStore.cpuScale == .system
                    ? "Normalized CPU % (0–100% across \(processStore.logicalCoreCount) cores)"
                    : "Per-core CPU % (100% = 1 core)"
                Text("\(scaleDesc) · User-accessible processes")
                    .font(.system(size: 9.5, weight: .regular))
                    .foregroundStyle(palette.tertiaryText)
                Spacer()
                if let snap {
                    Text("\(snap.accessiblePIDs) / \(snap.totalPIDsSeen) PIDs")
                        .font(.system(size: 9.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(palette.tertiaryText)
                }
            }
        }
    }

    private func pillGroup<Content: View>(palette: InstrumentPalette, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 2) {
            content()
        }
        .padding(2)
        .background(
            Capsule(style: .continuous)
                .fill(palette.isDark ? Color.white.opacity(0.04) : Color.black.opacity(0.04))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: 0.5)
        )
    }

    private func pillButton(_ title: String, active: Bool, tint: Color, palette: InstrumentPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? palette.primaryText : palette.secondaryText)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(active ? tint.opacity(palette.isDark ? 0.24 : 0.16) : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private func processRow(
        _ entry: ProcessReading,
        sort: ProcessSortMetric,
        maxMetric: Double,
        barColor: Color
    ) -> some View {
        let scaledCPU = processStore.displayCPU(entry.cpuPct)
        let fraction: Double = {
            switch sort {
            case .cpu: return Double(scaledCPU) / maxMetric
            case .memory: return Double(entry.memBytes) / maxMetric
            case .disk: return entry.diskTotalBytesPerSec / maxMetric
            }
        }()

        let primaryText: String = {
            switch sort {
            case .cpu: return TelemetryFormat.percent(scaledCPU)
            case .memory: return TelemetryFormat.memoryCompact(entry.memBytes)
            case .disk:
                if entry.diskTotalBytesPerSec < 1024 {
                    return "0 KiB/s"
                }
                return "\(TelemetryFormat.rateShort(entry.diskReadBytesPerSec)) / \(TelemetryFormat.rateShort(entry.diskWriteBytesPerSec))"
            }
        }()

        let secondaryText: String = {
            switch sort {
            case .cpu: return TelemetryFormat.memoryCompact(entry.memBytes)
            case .memory, .disk: return TelemetryFormat.percent(scaledCPU)
            }
        }()

        return HStack(spacing: 8) {
            Image(nsImage: processStore.icon(for: entry))
                .resizable()
                .interpolation(.high)
                .frame(width: 16, height: 16)

            HStack(spacing: 5) {
                Text(processStore.displayName(for: entry))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if processStore.groupMode == .apps && entry.procCount > 1 {
                    Text("×\(entry.procCount)")
                        .font(.system(size: 9.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(palette.secondaryText)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 0.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(palette.badgeFill)
                        )
                }
            }
            .frame(minWidth: 130, maxWidth: 190, alignment: .leading)

            MetricBar(
                fraction: fraction,
                color: barColor,
                palette: palette,
                animate: animate,
                height: 5
            )

            Text(primaryText)
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.primaryText)
                .frame(width: sort == .disk ? 96 : 66, alignment: .trailing)

            Text(secondaryText)
                .font(.system(size: 10.5, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(palette.tertiaryText)
                .frame(width: 62, alignment: .trailing)
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .contextMenu {
            if let revealPath = entry.appBundlePath ?? (entry.path.isEmpty ? nil : entry.path) {
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: revealPath)])
                }
            }
            Button("Copy PID (\(entry.pid))") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("\(entry.pid)", forType: .string)
            }
            if !entry.path.isEmpty {
                Button("Copy Path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry.path, forType: .string)
                }
            }
        }
    }
}

@MainActor
final class DashboardWindowController: NSObject, NSWindowDelegate {
    private let store: TelemetryStore
    private var window: NSWindow?

    init(store: TelemetryStore) {
        self.store = store
        super.init()
    }

    func show() {
        ensureWindow()
        attachContentIfNeeded()
        applyAppearance()
        store.isDashboardVisible = true
        if let window, window.isMiniaturized {
            window.deminiaturize(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func applyAppearance() {
        guard let window else { return }
        window.appearance = store.theme.nsAppearance
        let isDark: Bool
        switch store.theme {
        case .dark: isDark = true
        case .light: isDark = false
        case .system:
            isDark = (window.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        }
        let scheme: ColorScheme = isDark ? .dark : .light
        window.backgroundColor = InstrumentPalette.palette(for: store.stylePreset, colorScheme: scheme).windowBackgroundNSColor
    }

    func windowWillClose(_ notification: Notification) {
        store.isDashboardVisible = false
        // Tear down hosting controller to release CA/Metal backing stores immediately.
        window?.contentViewController = nil
        store.processStore.clearCaches()
    }

    func windowDidMiniaturize(_ notification: Notification) {
        store.isDashboardVisible = false
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        attachContentIfNeeded()
        store.isDashboardVisible = true
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window else { return }
        let visible = window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
        if store.isDashboardVisible != visible {
            store.isDashboardVisible = visible
        }
    }

    private func ensureWindow() {
        if window != nil { return }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "CoreMeter"
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 660, height: 560)
        win.center()
        win.delegate = self
        window = win
    }

    private func attachContentIfNeeded() {
        guard let window, window.contentViewController == nil else { return }
        let view = DashboardView(store: store) { [weak self] scheme in
            guard let self else { return }
            self.window?.backgroundColor = InstrumentPalette.palette(for: self.store.stylePreset, colorScheme: scheme).windowBackgroundNSColor
        }
        window.contentViewController = NSHostingController(rootView: view)
    }
}
