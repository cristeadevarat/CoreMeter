import AppKit
import CTelemetry
import QuartzCore
import SwiftUI

// MARK: - GPU Ambient Backdrop (CALayer, zero SwiftUI DisplayLink wakeups)

private final class AmbientBackdropHostView: NSView {
    private let bgLayer = CAGradientLayer()
    private let blob1 = CALayer()
    private let blob2 = CALayer()
    private let gridLayer = CAShapeLayer()
    private let sheenLayer = CAGradientLayer()

    private let compact: Bool
    private var lastPreset: StylePreset?
    private var lastIsDark: Bool?
    private var lastSize: CGSize = .zero
    private var lastLoad: Double = -1
    private var lastAnimate: Bool = false
    private var pendingPalette: InstrumentPalette?

    override var isFlipped: Bool { true }

    init(compact: Bool) {
        self.compact = compact
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = true

        bgLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        bgLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        layer?.addSublayer(bgLayer)

        blob1.contentsGravity = .resize
        blob2.contentsGravity = .resize
        layer?.addSublayer(blob1)
        layer?.addSublayer(blob2)

        gridLayer.fillColor = nil
        gridLayer.lineWidth = 0.5
        layer?.addSublayer(gridLayer)

        sheenLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        sheenLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        sheenLayer.setAffineTransform(CGAffineTransform(rotationAngle: 14.0 * .pi / 180.0))
        layer?.addSublayer(sheenLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        guard bounds.width > 2, bounds.height > 2 else { return }
        guard bounds.size != lastSize else { return }
        lastSize = bounds.size

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bgLayer.frame = bounds
        let scale: CGFloat = compact ? 0.72 : 1.0
        let d1 = max(bounds.width, bounds.height) * 1.15 * scale
        let d2 = max(bounds.width, bounds.height) * 1.02 * scale
        blob1.bounds = CGRect(x: 0, y: 0, width: d1, height: d1)
        blob2.bounds = CGRect(x: 0, y: 0, width: d2, height: d2)
        blob1.position = CGPoint(x: bounds.width * 0.22, y: bounds.height * 0.18)
        blob2.position = CGPoint(x: bounds.width * 0.80, y: bounds.height * 0.74)

        sheenLayer.bounds = CGRect(x: 0, y: 0, width: 120, height: bounds.height * 1.9)
        sheenLayer.position = CGPoint(x: bounds.width * 0.35, y: bounds.height * 0.5)

        if let palette = pendingPalette, palette.preset == .scopes && !compact {
            rebuildGridPath()
        }
        CATransaction.commit()

        installDriftAnimations()
    }

    func configure(palette: InstrumentPalette, loadIntensity: Double, animate: Bool) {
        pendingPalette = palette
        let load = min(max(loadIntensity, 0), 1)
        let themeChanged = (lastPreset != palette.preset || lastIsDark != palette.isDark)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if themeChanged {
            lastPreset = palette.preset
            lastIsDark = palette.isDark

            bgLayer.colors = palette.backgroundStops.map { NSColor($0).cgColor }
            blob1.contents = Self.makeRadialBlob(color: NSColor(palette.ambientPrimary))
            blob2.contents = Self.makeRadialBlob(color: NSColor(palette.ambientSecondary))

            let showGrid = palette.preset == .scopes && !compact
            gridLayer.isHidden = !showGrid
            if showGrid {
                gridLayer.strokeColor = NSColor(palette.gridLine).cgColor
                if lastSize.width > 2 {
                    rebuildGridPath()
                }
            }

            let showSheen = palette.preset == .crimson || palette.preset == .emerald
            sheenLayer.isHidden = !showSheen
            if showSheen {
                let c = NSColor(palette.accentPrimary)
                sheenLayer.colors = [
                    c.withAlphaComponent(0.0).cgColor,
                    c.withAlphaComponent(1.0).cgColor,
                    c.withAlphaComponent(0.0).cgColor,
                ]
            }
        }

        CATransaction.commit()

        if themeChanged || abs(load - lastLoad) >= 0.03 {
            lastLoad = load
            let a1 = Float(min(0.68, palette.ambientPrimaryAlpha + (palette.isDark ? 0.16 * load : 0.08 * load)))
            let a2 = Float(min(0.62, palette.ambientSecondaryAlpha + (palette.isDark ? 0.14 * load : 0.06 * load)))
            let s1 = 1.0 + 0.18 * load
            let s2 = 1.0 + 0.14 * load
            let sheenAlpha: Float = (palette.preset == .crimson || palette.preset == .emerald) && load > 0.10
                ? Float(min(0.10, 0.02 + 0.06 * load))
                : 0.0

            CATransaction.begin()
            CATransaction.setDisableActions(!animate)
            CATransaction.setAnimationDuration(0.6)
            blob1.opacity = a1
            blob2.opacity = a2
            blob1.transform = CATransform3DMakeScale(s1, s1, 1.0)
            blob2.transform = CATransform3DMakeScale(s2, s2, 1.0)
            sheenLayer.opacity = sheenAlpha
            CATransaction.commit()
        }

        if animate != lastAnimate {
            lastAnimate = animate
            layer?.speed = animate ? 1.0 : 0.0
            if animate {
                installDriftAnimations()
            }
        }
    }

    private func rebuildGridPath() {
        let pitch: CGFloat = 28
        let path = CGMutablePath()
        var x: CGFloat = 0
        while x <= bounds.width {
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: bounds.height))
            x += pitch
        }
        var y: CGFloat = 0
        while y <= bounds.height {
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: bounds.width, y: y))
            y += pitch
        }
        gridLayer.frame = bounds
        gridLayer.path = path
    }

    private func installDriftAnimations() {
        guard lastSize.width > 2, lastSize.height > 2 else { return }

        let a1 = CABasicAnimation(keyPath: "position")
        a1.fromValue = CGPoint(x: lastSize.width * 0.14, y: lastSize.height * 0.12)
        a1.toValue = CGPoint(x: lastSize.width * 0.34, y: lastSize.height * 0.26)
        a1.duration = 9.0
        a1.autoreverses = true
        a1.repeatCount = .infinity
        a1.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        blob1.add(a1, forKey: "drift1")

        let a2 = CABasicAnimation(keyPath: "position")
        a2.fromValue = CGPoint(x: lastSize.width * 0.88, y: lastSize.height * 0.84)
        a2.toValue = CGPoint(x: lastSize.width * 0.68, y: lastSize.height * 0.62)
        a2.duration = 11.0
        a2.autoreverses = true
        a2.repeatCount = .infinity
        a2.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        blob2.add(a2, forKey: "drift2")

        let sh = CABasicAnimation(keyPath: "position.x")
        sh.fromValue = -lastSize.width * 0.18
        sh.toValue = lastSize.width * 1.18
        sh.duration = 8.5
        sh.repeatCount = .infinity
        sh.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sheenLayer.add(sh, forKey: "sheen")
    }

    // Small 128x128 pre-baked radial texture (~64 KB) scaled on the GPU.
    private static func makeRadialBlob(color: NSColor) -> CGImage? {
        let size = 128
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: size,
                  height: size,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: cs,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        let srgb = color.usingColorSpace(.sRGB) ?? color
        let colors = [
            srgb.withAlphaComponent(1.0).cgColor,
            srgb.withAlphaComponent(0.45).cgColor,
            srgb.withAlphaComponent(0.0).cgColor,
        ] as CFArray
        let locations: [CGFloat] = [0.0, 0.45, 1.0]
        if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: locations) {
            let center = CGPoint(x: CGFloat(size) * 0.5, y: CGFloat(size) * 0.5)
            ctx.drawRadialGradient(
                grad,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: CGFloat(size) * 0.5,
                options: []
            )
        }
        return ctx.makeImage()
    }
}

struct AmbientBackdrop: NSViewRepresentable {
    let palette: InstrumentPalette
    let loadIntensity: Double
    let animate: Bool
    var compact: Bool = false

    func makeNSView(context: Context) -> NSView {
        let view = AmbientBackdropHostView(compact: compact)
        view.configure(palette: palette, loadIntensity: loadIntensity, animate: animate)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? AmbientBackdropHostView)?.configure(palette: palette, loadIntensity: loadIntensity, animate: animate)
    }
}

// MARK: - GPU Snowfall (CAEmitterLayer, 16x16 sprite)

enum SnowLayer: Sendable {
    case background
    case foreground
    case hud
}

private final class SnowfallHostView: NSView {
    private let emitter = CAEmitterLayer()
    private let layerKind: SnowLayer
    private var hasSeeded = false
    private var lastPreset: StylePreset?
    private var lastIsDark: Bool?
    private var pendingPalette: InstrumentPalette?
    private var pendingAnimate = false

    override var isFlipped: Bool { true }

    private static let flakeImage: CGImage? = {
        let size = 16
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: size,
                  height: size,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: cs,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        let colors = [
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1.0),
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.85),
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.25),
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.0),
        ] as CFArray
        let locations: [CGFloat] = [0.0, 0.30, 0.65, 1.0]
        if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: locations) {
            let center = CGPoint(x: CGFloat(size) * 0.5, y: CGFloat(size) * 0.5)
            ctx.drawRadialGradient(
                grad,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: CGFloat(size) * 0.5,
                options: []
            )
        }
        return ctx.makeImage()
    }()

    init(layerKind: SnowLayer) {
        self.layerKind = layerKind
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        emitter.emitterShape = .line
        emitter.renderMode = .unordered
        layer?.addSublayer(emitter)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        guard bounds.width > 10, bounds.height > 10 else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emitter.frame = bounds
        emitter.emitterPosition = CGPoint(x: bounds.midX, y: -6)
        emitter.emitterSize = CGSize(width: bounds.width + 40, height: 2)
        if !hasSeeded {
            emitter.beginTime = CACurrentMediaTime() - 16.0
            hasSeeded = true
            if let palette = pendingPalette {
                rebuildCells(for: palette)
            }
            emitter.speed = pendingAnimate ? 1.0 : 0.0
            emitter.birthRate = pendingAnimate ? 1.0 : 0.0
        }
        CATransaction.commit()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func configure(palette: InstrumentPalette, animate: Bool) {
        pendingPalette = palette
        pendingAnimate = animate

        if hasSeeded && (lastPreset != palette.preset || lastIsDark != palette.isDark) {
            rebuildCells(for: palette)
        }

        if hasSeeded {
            let target: Float = animate ? 1.0 : 0.0
            if emitter.speed != target || emitter.birthRate != target {
                emitter.speed = target
                emitter.birthRate = target
            }
        }
    }

    private func rebuildCells(for palette: InstrumentPalette) {
        lastPreset = palette.preset
        lastIsDark = palette.isDark

        let baseCG = NSColor(palette.snowColor).cgColor
        let boost = palette.snowBoost
        let modeAlpha: Float = palette.isDark ? 1.0 : 0.65

        let cells: [CAEmitterCell]
        switch layerKind {
        case .background:
            cells = [
                makeCell(birthRate: 8.0 * boost, velocity: 22, velocityRange: 6, scale: 0.18, scaleRange: 0.04, alpha: 0.35 * modeAlpha, lifetime: 36, color: baseCG),
                makeCell(birthRate: 6.0 * boost, velocity: 38, velocityRange: 10, scale: 0.32, scaleRange: 0.08, alpha: 0.55 * modeAlpha, lifetime: 24, color: baseCG),
                makeCell(birthRate: 2.4 * boost, velocity: 58, velocityRange: 14, scale: 0.50, scaleRange: 0.10, alpha: 0.36 * modeAlpha, lifetime: 16, color: baseCG),
            ]
        case .foreground:
            cells = [
                makeCell(birthRate: 1.8 * boost, velocity: 42, velocityRange: 10, scale: 0.30, scaleRange: 0.06, alpha: 0.28 * modeAlpha, lifetime: 22, color: baseCG),
                makeCell(birthRate: 0.8 * boost, velocity: 60, velocityRange: 12, scale: 0.48, scaleRange: 0.08, alpha: 0.24 * modeAlpha, lifetime: 16, color: baseCG),
            ]
        case .hud:
            cells = [
                makeCell(birthRate: 3.5 * boost, velocity: 16, velocityRange: 4, scale: 0.16, scaleRange: 0.04, alpha: 0.42 * modeAlpha, lifetime: 12, color: baseCG),
                makeCell(birthRate: 2.4 * boost, velocity: 26, velocityRange: 6, scale: 0.26, scaleRange: 0.06, alpha: 0.58 * modeAlpha, lifetime: 9, color: baseCG),
                makeCell(birthRate: 1.0 * boost, velocity: 38, velocityRange: 8, scale: 0.36, scaleRange: 0.06, alpha: 0.38 * modeAlpha, lifetime: 7, color: baseCG),
            ]
        }
        emitter.emitterCells = cells
    }

    private func makeCell(
        birthRate: Float,
        velocity: CGFloat,
        velocityRange: CGFloat,
        scale: CGFloat,
        scaleRange: CGFloat,
        alpha: Float,
        lifetime: Float,
        color: CGColor
    ) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = Self.flakeImage
        cell.color = color.copy(alpha: CGFloat(alpha)) ?? color
        cell.birthRate = birthRate
        cell.lifetime = lifetime
        cell.lifetimeRange = lifetime * 0.25
        cell.velocity = velocity
        cell.velocityRange = velocityRange
        cell.emissionLongitude = .pi / 2.0
        cell.emissionRange = 0.26
        cell.xAcceleration = 2.4
        cell.scale = scale
        cell.scaleRange = scaleRange
        cell.alphaRange = 0.22
        cell.alphaSpeed = -0.18 / lifetime
        return cell
    }
}

struct SnowfallCanvas: NSViewRepresentable {
    let palette: InstrumentPalette
    let animate: Bool
    var layerKind: SnowLayer = .background

    func makeNSView(context: Context) -> NSView {
        let view = SnowfallHostView(layerKind: layerKind)
        view.configure(palette: palette, animate: animate)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? SnowfallHostView)?.configure(palette: palette, animate: animate)
    }
}

// MARK: - GPU Pulse Dot & Scan Sweep Overlays

private final class PulseDotHostView: NSView {
    private let haloLayer = CALayer()
    private let ringLayer = CAShapeLayer()
    private let coreLayer = CALayer()
    private let dotSize: CGFloat
    private var lastColor: CGColor?
    private var lastAnimate: Bool = false

    init(size: CGFloat) {
        self.dotSize = size
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never

        haloLayer.cornerRadius = size * 0.5
        layer?.addSublayer(haloLayer)

        ringLayer.fillColor = nil
        ringLayer.lineWidth = 1.0
        ringLayer.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: size, height: size), transform: nil)
        layer?.addSublayer(ringLayer)

        coreLayer.cornerRadius = size * 0.5
        layer?.addSublayer(coreLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let box = CGRect(x: 0, y: 0, width: dotSize, height: dotSize)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        haloLayer.bounds = box
        haloLayer.position = center
        ringLayer.bounds = box
        ringLayer.position = center
        coreLayer.bounds = box
        coreLayer.position = center
        CATransaction.commit()
    }

    func configure(color: Color, animate: Bool) {
        let cg = NSColor(color).cgColor
        if lastColor != cg {
            lastColor = cg
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            coreLayer.backgroundColor = cg
            haloLayer.backgroundColor = cg
            ringLayer.strokeColor = cg
            CATransaction.commit()
        }

        haloLayer.isHidden = !animate
        ringLayer.isHidden = !animate

        if animate != lastAnimate {
            lastAnimate = animate
            layer?.speed = animate ? 1.0 : 0.0
            if animate {
                let scale = CABasicAnimation(keyPath: "transform.scale")
                scale.fromValue = 1.0
                scale.toValue = 2.6
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0.65
                fade.toValue = 0.0

                let group = CAAnimationGroup()
                group.animations = [scale, fade]
                group.duration = 1.25
                group.repeatCount = .infinity
                group.timingFunction = CAMediaTimingFunction(name: .easeOut)
                ringLayer.add(group, forKey: "pulse")

                let haloScale = CABasicAnimation(keyPath: "transform.scale")
                haloScale.fromValue = 1.1
                haloScale.toValue = 2.1
                let haloFade = CABasicAnimation(keyPath: "opacity")
                haloFade.fromValue = 0.42
                haloFade.toValue = 0.04

                let haloGroup = CAAnimationGroup()
                haloGroup.animations = [haloScale, haloFade]
                haloGroup.duration = 1.25
                haloGroup.repeatCount = .infinity
                haloGroup.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                haloLayer.add(haloGroup, forKey: "halo")
            } else {
                ringLayer.removeAllAnimations()
                haloLayer.removeAllAnimations()
            }
        }
    }
}

struct LivePulseDot: NSViewRepresentable {
    let color: Color
    let animate: Bool
    var size: CGFloat = 5.2

    func makeNSView(context: Context) -> NSView {
        let view = PulseDotHostView(size: size)
        view.configure(color: color, animate: animate)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? PulseDotHostView)?.configure(color: color, animate: animate)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        CGSize(width: size + 10, height: size + 10)
    }
}

private final class ScanSweepHostView: NSView {
    private let beam = CAGradientLayer()
    private var lastWidth: CGFloat = 0
    private var lastColor: CGColor?
    private var lastAnimate: Bool = false

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = true
        beam.startPoint = CGPoint(x: 0.0, y: 0.5)
        beam.endPoint = CGPoint(x: 1.0, y: 0.5)
        layer?.addSublayer(beam)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        guard bounds.width > 4, bounds.height > 4 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        beam.bounds = CGRect(x: 0, y: 0, width: 44, height: bounds.height)
        beam.position = CGPoint(x: -22, y: bounds.midY)
        CATransaction.commit()
        if abs(bounds.width - lastWidth) > 1 {
            lastWidth = bounds.width
            if lastAnimate {
                installSweep()
            }
        }
    }

    func configure(color: Color, alpha: Double, animate: Bool) {
        let cg = NSColor(color.opacity(alpha)).cgColor
        if lastColor != cg {
            lastColor = cg
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let clear = NSColor.clear.cgColor
            beam.colors = [clear, cg, clear]
            CATransaction.commit()
        }
        beam.isHidden = !animate
        if animate != lastAnimate {
            lastAnimate = animate
            layer?.speed = animate ? 1.0 : 0.0
            if animate {
                installSweep()
            } else {
                beam.removeAllAnimations()
            }
        }
    }

    private func installSweep() {
        guard bounds.width > 4 else { return }
        let anim = CABasicAnimation(keyPath: "position.x")
        anim.fromValue = -22.0
        anim.toValue = bounds.width + 22.0
        anim.duration = 3.4
        anim.repeatCount = .infinity
        beam.add(anim, forKey: "sweep")
    }
}

private struct ScanSweepOverlay: NSViewRepresentable {
    let color: Color
    let alpha: Double
    let animate: Bool

    func makeNSView(context: Context) -> NSView {
        let view = ScanSweepHostView()
        view.configure(color: color, alpha: alpha, animate: animate)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? ScanSweepHostView)?.configure(color: color, alpha: alpha, animate: animate)
    }
}

// MARK: - Cards, Sparklines & Bars

struct InstrumentCard<Content: View>: View {
    let palette: InstrumentPalette
    let winterMode: Bool
    let animate: Bool
    var glowColor: Color? = nil
    var glowIntensity: Double = 0
    @ViewBuilder let content: () -> Content

    @State private var hoverPoint: CGPoint?

    var body: some View {
        let isHovered = animate && hoverPoint != nil
        let borderColor = isHovered ? palette.cardBorderHover : palette.cardBorder
        let radius: CGFloat = 12

        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(palette.cardFill)

                LinearGradient(
                    colors: [palette.cardTopSheen, .clear],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.35)
                )

                if let glowColor, glowIntensity > 0.08 {
                    RadialGradient(
                        colors: [glowColor.opacity(0.24 * glowIntensity), .clear],
                        center: UnitPoint(x: 0.16, y: 0.12),
                        startRadius: 0,
                        endRadius: 180
                    )
                }

                if isHovered, let pt = hoverPoint {
                    GeometryReader { geo in
                        let ux = geo.size.width > 0 ? pt.x / geo.size.width : 0.5
                        let uy = geo.size.height > 0 ? pt.y / geo.size.height : 0.5
                        RadialGradient(
                            colors: [
                                palette.accentPrimary.opacity(palette.isDark ? 0.12 : 0.08),
                                .clear,
                            ],
                            center: UnitPoint(x: ux, y: uy),
                            startRadius: 0,
                            endRadius: 160
                        )
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1.0)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    (glowColor ?? palette.accentPrimary).opacity(glowIntensity > 0.25 ? 0.40 * glowIntensity : 0.0),
                    lineWidth: 1.0
                )
        )
        .overlay(alignment: .top) {
            if winterMode {
                LinearGradient(
                    colors: [
                        .clear,
                        palette.frostRim.opacity(palette.isDark ? 0.72 : 0.95),
                        palette.frostRim.opacity(palette.isDark ? 0.38 : 0.60),
                        .clear,
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 1.0)
                .padding(.horizontal, 10)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay {
            if palette.showCornerBrackets {
                CornerBracketsOverlay(
                    color: palette.cornerBracketColor,
                    cornerRadius: radius,
                    tangentLength: max(3, palette.cornerBracketLength - 4),
                    lineWidth: palette.cornerBracketWidth
                )
            }
        }
        .onContinuousHover { phase in
            guard animate else {
                hoverPoint = nil
                return
            }
            switch phase {
            case .active(let loc):
                hoverPoint = loc
            case .ended:
                hoverPoint = nil
            }
        }
    }
}

struct CornerBracketsOverlay: View {
    let color: Color
    var cornerRadius: CGFloat = 12
    var tangentLength: CGFloat = 4
    var lineWidth: CGFloat = 1.2

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(color, lineWidth: lineWidth)
            .mask {
                Canvas { context, size in
                    let w = size.width
                    let h = size.height
                    let side = min(cornerRadius + tangentLength, min(w, h) * 0.45)
                    context.fill(Path(CGRect(x: 0, y: 0, width: side, height: side)), with: .color(.white))
                    context.fill(Path(CGRect(x: w - side, y: 0, width: side, height: side)), with: .color(.white))
                    context.fill(Path(CGRect(x: 0, y: h - side, width: side, height: side)), with: .color(.white))
                    context.fill(Path(CGRect(x: w - side, y: h - side, width: side, height: side)), with: .color(.white))
                }
            }
            .allowsHitTesting(false)
    }
}

struct SparklineView: View {
    let ring: cm_ring_t
    var ring2: cm_ring_t? = nil
    var ring3: cm_ring_t? = nil
    var envelopeRing: cm_ring_t? = nil

    let color: Color
    var colorEnd: Color? = nil
    var color2: Color = .clear
    var color3: Color = .clear
    var envelopeColor: Color = .clear

    let minUpperBound: Float
    var unitSuffix: String = ""
    let palette: InstrumentPalette
    let animate: Bool
    var height: CGFloat = 62

    private nonisolated static func ringCount(_ r: cm_ring_t) -> Int {
        var copy = r
        return withUnsafePointer(to: &copy) { cm_ring_count($0) }
    }

    private nonisolated static func ringValue(_ r: cm_ring_t, _ index: Int) -> Float {
        var copy = r
        return withUnsafePointer(to: &copy) { cm_ring_get($0, index) }
    }

    private nonisolated static func formatScale(_ value: Float, unit: String) -> String {
        if value >= 10 {
            return String(format: "%.0f%@", value, unit)
        }
        return String(format: "%.1f%@", value, unit)
    }

    private nonisolated static func computeCeiling(
        r1: cm_ring_t, n1: Int,
        r2: cm_ring_t?, n2: Int,
        r3: cm_ring_t?, n3: Int,
        rEnv: cm_ring_t?, nEnv: Int,
        minUpperBound: Float
    ) -> Float {
        var upper = minUpperBound
        for i in 0..<n1 { upper = max(upper, ringValue(r1, i)) }
        if let r2 {
            for i in 0..<n2 { upper = max(upper, ringValue(r2, i)) }
        }
        if let r3 {
            for i in 0..<n3 { upper = max(upper, ringValue(r3, i)) }
        }
        if let rEnv {
            for i in 0..<nEnv { upper = max(upper, ringValue(rEnv, i)) }
        }
        return max(upper * 1.1, 0.001)
    }

    private nonisolated static func makeSmoothPath(
        ring: cm_ring_t,
        count: Int,
        ceiling: Float,
        plotWidth: CGFloat,
        plotHeight: CGFloat,
        topPad: CGFloat
    ) -> (Path, CGFloat) {
        let usableH = plotHeight - topPad - 3
        let step = plotWidth / CGFloat(max(TelemetryStore.historyCapacity - 1, count - 1))
        let startX = plotWidth - step * CGFloat(count - 1)

        func pointAt(_ idx: Int) -> CGPoint {
            let clampedIdx = min(max(idx, 0), count - 1)
            let v = max(0, ringValue(ring, clampedIdx))
            let x = startX + step * CGFloat(clampedIdx)
            let y = topPad + usableH * (1.0 - CGFloat(min(v / ceiling, 1.0)))
            return CGPoint(x: x, y: y)
        }

        let minY = topPad
        let maxY = topPad + usableH
        var path = Path()
        path.move(to: pointAt(0))

        for i in 0..<(count - 1) {
            let p0 = pointAt(i - 1)
            let p1 = pointAt(i)
            let p2 = pointAt(i + 1)
            let p3 = pointAt(i + 2)

            let c1 = CGPoint(
                x: p1.x + (p2.x - p0.x) / 6.0,
                y: min(max(p1.y + (p2.y - p0.y) / 6.0, minY), maxY)
            )
            let c2 = CGPoint(
                x: p2.x - (p3.x - p1.x) / 6.0,
                y: min(max(p2.y - (p3.y - p1.y) / 6.0, minY), maxY)
            )
            path.addCurve(to: p2, control1: c1, control2: c2)
        }

        return (path, startX)
    }

    var body: some View {
        let n1 = Self.ringCount(ring)
        let n2 = ring2.map(Self.ringCount) ?? 0
        let n3 = ring3.map(Self.ringCount) ?? 0
        let nEnv = envelopeRing.map(Self.ringCount) ?? 0
        let ceiling = Self.computeCeiling(
            r1: ring, n1: n1,
            r2: ring2, n2: n2,
            r3: ring3, n3: n3,
            rEnv: envelopeRing, nEnv: nEnv,
            minUpperBound: minUpperBound
        )
        let labelPad: CGFloat = 38
        let topPad: CGFloat = 5
        let bottomY = height - 3

        ZStack(alignment: .topLeading) {
            // Static Canvas redraws only when telemetry ring contents change (0.5-2 Hz).
            Canvas { context, size in
                let w = size.width
                let h = size.height
                guard w > 8, h > 8 else { return }

                let plotW = max(w - labelPad, 8)
                let botY = h - 3
                let midY = topPad + (botY - topPad) * 0.5

                if palette.showGraticule {
                    let dash = StrokeStyle(lineWidth: 0.7, dash: [2, 3])
                    var gPath = Path()
                    gPath.move(to: CGPoint(x: 0, y: topPad))
                    gPath.addLine(to: CGPoint(x: plotW, y: topPad))
                    gPath.move(to: CGPoint(x: 0, y: midY))
                    gPath.addLine(to: CGPoint(x: plotW, y: midY))
                    gPath.move(to: CGPoint(x: 0, y: botY))
                    gPath.addLine(to: CGPoint(x: plotW, y: botY))
                    context.stroke(gPath, with: .color(palette.graticuleLine), style: dash)
                } else {
                    var midPath = Path()
                    midPath.move(to: CGPoint(x: 0, y: midY))
                    midPath.addLine(to: CGPoint(x: plotW, y: midY))
                    context.stroke(midPath, with: .color(palette.graticuleLine), style: StrokeStyle(lineWidth: 0.5, dash: [2, 4]))

                    var baseline = Path()
                    baseline.move(to: CGPoint(x: 0, y: botY))
                    baseline.addLine(to: CGPoint(x: plotW, y: botY))
                    context.stroke(baseline, with: .color(palette.hairline), lineWidth: 0.7)
                }

                let labelFont = Font.system(size: 9.5, weight: .medium, design: .monospaced)
                let topText = Text(Self.formatScale(ceiling, unit: unitSuffix)).font(labelFont).foregroundStyle(palette.graticuleLabel)
                let midText = Text(Self.formatScale(ceiling * 0.5, unit: unitSuffix)).font(labelFont).foregroundStyle(palette.graticuleLabel)
                let botText = Text("0\(unitSuffix)").font(labelFont).foregroundStyle(palette.graticuleLabel)
                context.draw(topText, at: CGPoint(x: w, y: topPad + 2), anchor: .trailing)
                context.draw(midText, at: CGPoint(x: w, y: midY), anchor: .trailing)
                context.draw(botText, at: CGPoint(x: w, y: botY - 1), anchor: .trailing)

                func drawGlowTrace(
                    _ source: cm_ring_t,
                    count: Int,
                    startColor: Color,
                    endColor: Color? = nil,
                    fillPeak: Double,
                    isEnvelope: Bool = false
                ) {
                    guard count >= 2 else { return }
                    let (line, startX) = Self.makeSmoothPath(
                        ring: source,
                        count: count,
                        ceiling: ceiling,
                        plotWidth: plotW,
                        plotHeight: h,
                        topPad: topPad
                    )

                    if fillPeak > 0 {
                        var area = line
                        area.addLine(to: CGPoint(x: plotW, y: botY))
                        area.addLine(to: CGPoint(x: startX, y: botY))
                        area.closeSubpath()
                        context.fill(
                            area,
                            with: .linearGradient(
                                Gradient(colors: [
                                    startColor.opacity(fillPeak),
                                    startColor.opacity(fillPeak * 0.28),
                                    startColor.opacity(0.02),
                                ]),
                                startPoint: CGPoint(x: 0, y: topPad),
                                endPoint: CGPoint(x: 0, y: botY)
                            )
                        )
                    }

                    if isEnvelope {
                        context.stroke(
                            line,
                            with: .color(startColor.opacity(0.55)),
                            style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round, dash: [3, 3])
                        )
                        return
                    }

                    // Stacked translucent strokes achieve phosphor glow without software blur.
                    let coreStyle = StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                    let midStyle = StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
                    let outerStyle = StrokeStyle(lineWidth: 7.0, lineCap: .round, lineJoin: .round)

                    let outerAlpha = palette.isDark ? 0.13 : 0.08
                    let midAlpha = palette.isDark ? 0.28 : 0.18

                    context.stroke(line, with: .color(startColor.opacity(outerAlpha)), style: outerStyle)
                    context.stroke(line, with: .color((endColor ?? startColor).opacity(midAlpha)), style: midStyle)

                    if let endColor {
                        context.stroke(
                            line,
                            with: .linearGradient(
                                Gradient(colors: [startColor, endColor]),
                                startPoint: CGPoint(x: 0, y: 0),
                                endPoint: CGPoint(x: plotW, y: 0)
                            ),
                            style: coreStyle
                        )
                    } else {
                        context.stroke(line, with: .color(startColor), style: coreStyle)
                    }
                }

                if let rEnv = envelopeRing, nEnv >= 2 {
                    drawGlowTrace(rEnv, count: nEnv, startColor: envelopeColor, fillPeak: 0.0, isEnvelope: true)
                }
                if let r3 = ring3, n3 >= 2 {
                    drawGlowTrace(r3, count: n3, startColor: color3, fillPeak: 0.10)
                }
                if let r2 = ring2, n2 >= 2 {
                    drawGlowTrace(r2, count: n2, startColor: color2, fillPeak: 0.14)
                }
                drawGlowTrace(
                    ring,
                    count: n1,
                    startColor: color,
                    endColor: colorEnd,
                    fillPeak: palette.isDark ? 0.36 : 0.22
                )
            }

            if n1 >= 2 {
                GeometryReader { geo in
                    let plotW = max(geo.size.width - labelPad, 8)
                    let lastV = max(0, Self.ringValue(ring, n1 - 1))
                    let headY = topPad + (bottomY - topPad) * (1.0 - CGFloat(min(lastV / ceiling, 1.0)))

                    ZStack(alignment: .topLeading) {
                        ScanSweepOverlay(
                            color: colorEnd ?? color,
                            alpha: palette.isDark ? 0.22 : 0.14,
                            animate: animate
                        )
                        .frame(width: plotW, height: max(bottomY - topPad, 1))
                        .offset(x: 0, y: topPad)

                        LivePulseDot(color: colorEnd ?? color, animate: animate, size: 5.2)
                            .position(x: plotW, y: headY)
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(height: height)
    }
}

struct MetricBar: View {
    let fraction: Double
    let color: Color
    let palette: InstrumentPalette
    var animate: Bool = true
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let clamped = min(max(fraction, 0), 1)
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(palette.track)
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.75), color],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: geo.size.width * clamped)
                    .animation(animate ? .easeOut(duration: 0.25) : nil, value: clamped)
            }
        }
        .frame(height: height)
    }
}

struct SegmentedMemoryBar: View {
    let activeBytes: UInt64
    let wiredBytes: UInt64
    let compressedBytes: UInt64
    let totalBytes: UInt64
    let palette: InstrumentPalette
    var animate: Bool = true

    var body: some View {
        GeometryReader { geo in
            let total = max(Double(totalBytes), 1.0)
            let wActive = geo.size.width * min(Double(activeBytes) / total, 1.0)
            let wWired = geo.size.width * min(Double(wiredBytes) / total, 1.0)
            let wComp = geo.size.width * min(Double(compressedBytes) / total, 1.0)
            let anim: Animation? = animate ? .easeOut(duration: 0.28) : nil

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(palette.track)

                HStack(spacing: 1.5) {
                    if wActive > 0 {
                        Rectangle()
                            .fill(palette.memActive)
                            .frame(width: wActive)
                    }
                    if wWired > 0 {
                        Rectangle()
                            .fill(palette.memWired)
                            .frame(width: wWired)
                    }
                    if wComp > 0 {
                        Rectangle()
                            .fill(palette.memCompressed)
                            .frame(width: wComp)
                    }
                }
                .clipShape(Capsule(style: .continuous))
                .animation(anim, value: wActive)
                .animation(anim, value: wWired)
                .animation(anim, value: wComp)
            }
        }
        .frame(height: 8)
    }
}

struct GlassSurface: NSViewRepresentable {
    let theme: AppTheme

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .hudWindow
        view.state = .active
        view.appearance = theme.nsAppearance
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.appearance = theme.nsAppearance
    }
}
