import AppKit
import CTelemetry
import SwiftUI

struct HUDView: View {
    @ObservedObject var store: TelemetryStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = InstrumentPalette.palette(for: store.stylePreset, colorScheme: colorScheme)
        let shouldAnimate = store.isHUDVisible
            && !store.isSystemSleeping
            && store.motionMode == .full
            && !reduceMotion
        let s = store.latest
        let pkgElevated = (s?.packageWatts ?? 0) >= 30.0
        let socElevated = (s?.socTempC ?? 0) >= 70.0
        let dotColor = pkgElevated || socElevated
            ? palette.accentAlert
            : palette.accentPrimary

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .center, spacing: 5) {
                    LivePulseDot(color: dotColor, animate: shouldAnimate, size: 4.8)
                    Text("PKG")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(palette.secondaryText)
                    let pkgText = s.flatMap { $0.has(CM_VALID_PKG_POWER) ? TelemetryFormat.watts($0.packageWatts) : nil } ?? "--"
                    Text(pkgText)
                        .font(.system(size: 18, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(pkgElevated ? palette.accentAlert : palette.primaryText)
                }

                Spacer()

                if let s, s.has(CM_VALID_SOC_TEMP) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("SOC")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.6)
                            .foregroundStyle(palette.secondaryText)
                        let socText = TelemetryFormat.temp(s.socTempC)
                        Text(socText)
                            .font(.system(size: 15, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(socElevated ? palette.accentAlert : palette.accentPrimary)
                    }
                }
            }

            if let s {
                let rails = [
                    s.has(CM_VALID_CPU_POWER) ? "CPU \(TelemetryFormat.wattsCompact(s.cpuWatts))" : nil,
                    s.has(CM_VALID_GPU_POWER) ? "GPU \(TelemetryFormat.wattsCompact(s.gpuWatts))" : nil,
                    s.has(CM_VALID_ANE_POWER) ? "ANE \(TelemetryFormat.wattsCompact(s.aneWatts))" : nil,
                ].compactMap { $0 }

                if !rails.isEmpty {
                    let line = rails.joined(separator: "  ·  ")
                    Text(line)
                        .font(.system(size: 10.5, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(palette.secondaryText)
                }
            }

            Rectangle()
                .fill(palette.hairline)
                .frame(height: 0.7)

            HStack(spacing: 12) {
                hudMetric(
                    label: "CPU",
                    value: s.flatMap { $0.has(CM_VALID_CPU_USAGE) ? TelemetryFormat.percentCompact($0.cpuTotalPct) : nil } ?? "--",
                    palette: palette,
                    animate: shouldAnimate
                )
                hudMetric(
                    label: "MEM",
                    value: s.flatMap { $0.has(CM_VALID_MEMORY) ? TelemetryFormat.gib($0.memUsedBytes) : nil } ?? "--",
                    palette: palette,
                    animate: shouldAnimate
                )
                Spacer(minLength: 0)
                hudMetric(
                    label: "DISK R/W",
                    value: s.flatMap {
                        $0.has(CM_VALID_DISK)
                            ? "\(TelemetryFormat.rateShort($0.totalDiskReadBytesPerSec)) / \(TelemetryFormat.rateShort($0.totalDiskWriteBytesPerSec))"
                            : nil
                    } ?? "--",
                    palette: palette,
                    alignment: .trailing,
                    animate: shouldAnimate
                )
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(width: 268)
        .background(
            ZStack {
                GlassSurface(theme: store.theme)
                AmbientBackdrop(
                    palette: palette,
                    loadIntensity: store.loadIntensity,
                    animate: shouldAnimate,
                    compact: true
                )
                .opacity(0.80)
                palette.hudTint
                if store.winterMode {
                    SnowfallCanvas(
                        palette: palette,
                        animate: shouldAnimate,
                        layerKind: .hud
                    )
                }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.hudBorder, lineWidth: 1.0)
        )
        .overlay(alignment: .top) {
            if store.winterMode {
                LinearGradient(
                    colors: [
                        .clear,
                        palette.frostRim.opacity(palette.isDark ? 0.72 : 0.95),
                        palette.frostRim.opacity(palette.isDark ? 0.36 : 0.55),
                        .clear,
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 1.0)
                .padding(.horizontal, 10)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            if palette.showCornerBrackets {
                CornerBracketsOverlay(
                    color: palette.cornerBracketColor,
                    cornerRadius: 12,
                    tangentLength: max(3, palette.cornerBracketLength - 4),
                    lineWidth: palette.cornerBracketWidth
                )
            }
        }
        .preferredColorScheme(store.theme.preferredColorScheme)
    }

    private func hudMetric(
        label: String,
        value: String,
        palette: InstrumentPalette,
        alignment: HorizontalAlignment = .leading,
        animate: Bool
    ) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(palette.tertiaryText)
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.primaryText)
        }
    }
}

@MainActor
private final class HUDPanel: NSPanel {
    var onDoubleClick: (() -> Void)?
    var onContextMenu: ((NSEvent, NSView) -> Void)?
    var onDragEnded: ((NSPoint) -> Void)?

    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint = .zero
    private var isDragging = false
    private static let dragThreshold: CGFloat = 3.0

    // Intercept mouse events on the non-activating panel so background dragging
    // cannot swallow double-clicks or shift the HUD frame before the threshold.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .rightMouseDown:
            dragStartMouse = nil
            isDragging = false
            if let view = contentView {
                onContextMenu?(event, view)
            }
            return

        case .leftMouseDown:
            if event.modifierFlags.contains(.control) {
                dragStartMouse = nil
                isDragging = false
                if let view = contentView {
                    onContextMenu?(event, view)
                }
                return
            }
            if event.clickCount == 2 {
                dragStartMouse = nil
                isDragging = false
                onDoubleClick?()
                return
            }
            if event.clickCount == 1 {
                dragStartMouse = NSEvent.mouseLocation
                dragStartOrigin = frame.origin
                isDragging = false
                return
            }

        case .leftMouseDragged:
            guard let startMouse = dragStartMouse else { return }
            let current = NSEvent.mouseLocation
            let dx = current.x - startMouse.x
            let dy = current.y - startMouse.y
            if !isDragging {
                guard hypot(dx, dy) >= Self.dragThreshold else { return }
                isDragging = true
            }
            setFrameOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy))
            return

        case .leftMouseUp:
            if isDragging {
                onDragEnded?(frame.origin)
            }
            dragStartMouse = nil
            isDragging = false
            return

        default:
            break
        }
        super.sendEvent(event)
    }
}

@MainActor
final class HUDPanelController: NSObject {
    private enum DefaultsKey {
        static let originX = "hudOriginX"
        static let originY = "hudOriginY"
    }

    private let store: TelemetryStore
    private let onOpenDashboard: () -> Void
    private let makeContextMenu: () -> NSMenu
    private var panel: HUDPanel?

    init(
        store: TelemetryStore,
        onOpenDashboard: @escaping () -> Void,
        makeContextMenu: @escaping () -> NSMenu
    ) {
        self.store = store
        self.onOpenDashboard = onOpenDashboard
        self.makeContextMenu = makeContextMenu
        super.init()
    }

    func updateVisibility(_ visible: Bool) {
        let shouldAnimate = store.motionMode == .full
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if visible {
            ensurePanel()
            applyAppearance()
            guard let panel else { return }
            if shouldAnimate {
                panel.alphaValue = 0.0
                if let layer = panel.contentView?.layer {
                    let anim = CABasicAnimation(keyPath: "transform.scale")
                    anim.fromValue = 0.96
                    anim.toValue = 1.0
                    anim.duration = 0.18
                    anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    layer.add(anim, forKey: "hudScaleIn")
                }
                panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.18
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 1.0
                }
            } else {
                panel.alphaValue = 1.0
                panel.orderFrontRegardless()
            }
        } else {
            guard let panel, panel.isVisible else { return }
            if shouldAnimate {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.14
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                    panel.animator().alphaValue = 0.0
                }, completionHandler: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, !self.store.isHUDVisible else { return }
                        self.panel?.orderOut(nil)
                        self.panel?.alphaValue = 1.0
                    }
                })
            } else {
                panel.orderOut(nil)
                panel.alphaValue = 1.0
            }
        }
    }

    func applyAppearance() {
        panel?.appearance = store.theme.nsAppearance
    }

    private func ensurePanel() {
        if panel != nil { return }

        let panel = HUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 268, height: 112),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.appearance = store.theme.nsAppearance
        panel.onDoubleClick = { [weak self] in
            self?.onOpenDashboard()
        }
        panel.onContextMenu = { [weak self] event, view in
            guard let self else { return }
            let menu = self.makeContextMenu()
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
        panel.onDragEnded = { origin in
            UserDefaults.standard.set(Double(origin.x), forKey: DefaultsKey.originX)
            UserDefaults.standard.set(Double(origin.y), forKey: DefaultsKey.originY)
        }

        let hosting = NSHostingView(rootView: HUDView(store: store))
        hosting.wantsLayer = true
        hosting.layer?.cornerRadius = 12
        hosting.layer?.cornerCurve = .continuous
        hosting.layer?.masksToBounds = true
        hosting.frame = panel.contentView?.bounds ?? .zero
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        let size = hosting.fittingSize
        panel.setContentSize(NSSize(width: 268, height: max(size.height, 96)))
        panel.setFrameOrigin(initialOrigin(for: panel.frame.size))
        self.panel = panel
    }

    private func initialOrigin(for size: NSSize) -> NSPoint {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: DefaultsKey.originX) != nil,
           defaults.object(forKey: DefaultsKey.originY) != nil {
            let saved = NSPoint(
                x: defaults.double(forKey: DefaultsKey.originX),
                y: defaults.double(forKey: DefaultsKey.originY)
            )
            if let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(NSRect(origin: saved, size: size)) }) {
                return clamped(saved, size: size, within: screen.visibleFrame)
            }
        }
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let vf = screen.visibleFrame
            return NSPoint(x: vf.maxX - size.width - 20, y: vf.maxY - size.height - 20)
        }
        return NSPoint(x: 120, y: 120)
    }

    private func clamped(_ origin: NSPoint, size: NSSize, within frame: NSRect) -> NSPoint {
        NSPoint(
            x: min(max(origin.x, frame.minX + 4), frame.maxX - size.width - 4),
            y: min(max(origin.y, frame.minY + 4), frame.maxY - size.height - 4)
        )
    }
}
