import AppKit
import CoreGraphics
import Foundation

// Renders 16px..1024px iconset PNGs and compiles AppIcon.icns via iconutil.

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: swift generate_icon.swift <output-icns-path>\n", stderr)
    exit(1)
}
let outURL = URL(fileURLWithPath: CommandLine.arguments[1])
let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("CoreMeter-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmpDir) }

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    let s = size / 1024.0
    ctx.scaleBy(x: s, y: s)

    // macOS icon safe inset & continuous squircle path
    let pad: CGFloat = 100
    let bodyRect = CGRect(x: pad, y: pad, width: 1024 - pad * 2, height: 1024 - pad * 2)
    let squircle = CGPath(roundedRect: bodyRect, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Subtle outer drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    ctx.setFillColor(NSColor(srgbRed: 0.039, green: 0.067, blue: 0.094, alpha: 1).cgColor)
    ctx.addPath(squircle)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip inside squircle for obsidian-slate backdrop
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        CGColor(srgbRed: 0.071, green: 0.125, blue: 0.169, alpha: 1.0), // #12202B
        CGColor(srgbRed: 0.039, green: 0.067, blue: 0.094, alpha: 1.0), // #0A1118
    ] as CFArray
    if let grad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    }

    // Subtle cyan-teal ambient pool behind scope area
    let glowColors = [
        CGColor(srgbRed: 0.110, green: 0.431, blue: 0.549, alpha: 0.42), // #1C6E8C
        CGColor(srgbRed: 0.110, green: 0.431, blue: 0.549, alpha: 0.0),
    ] as CFArray
    if let radial = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            radial,
            startCenter: CGPoint(x: 520, y: 500),
            startRadius: 20,
            endCenter: CGPoint(x: 520, y: 500),
            endRadius: 360,
            options: []
        )
    }

    // Recessed scope screen with frosted bezel
    let screenRect = CGRect(x: 174, y: 214, width: 676, height: 596)
    let screenPath = CGPath(roundedRect: screenRect, cornerWidth: 108, cornerHeight: 108, transform: nil)
    ctx.saveGState()
    ctx.setFillColor(CGColor(srgbRed: 0.025, green: 0.048, blue: 0.070, alpha: 0.62))
    ctx.addPath(screenPath)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip graticule and waveform traces inside scope screen
    ctx.saveGState()
    ctx.addPath(screenPath)
    ctx.clip()

    // Faint dotted graticule lines at 30%, 50%, 70%
    ctx.setStrokeColor(CGColor(srgbRed: 0.68, green: 0.86, blue: 0.94, alpha: 0.18))
    ctx.setLineWidth(4)
    ctx.setLineDash(phase: 0, lengths: [10, 14])
    for frac in [0.30, 0.50, 0.70] as [CGFloat] {
        let y = screenRect.minY + screenRect.height * frac
        ctx.move(to: CGPoint(x: screenRect.minX + 44, y: y))
        ctx.addLine(to: CGPoint(x: screenRect.maxX - 44, y: y))
        ctx.strokePath()
    }
    ctx.setLineDash(phase: 0, lengths: [])

    func drawTrace(_ points: [CGPoint], color: CGColor, coreWidth: CGFloat) {
        guard points.count >= 2 else { return }
        let path = CGMutablePath()
        path.move(to: points[0])
        for i in 0..<(points.count - 1) {
            let p0 = i > 0 ? points[i - 1] : points[i]
            let p1 = points[i]
            let p2 = points[i + 1]
            let p3 = i + 2 < points.count ? points[i + 2] : p2
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6.0, y: p1.y + (p2.y - p0.y) / 6.0)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6.0, y: p2.y - (p3.y - p1.y) / 6.0)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }

        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        // Outer phosphor glow stroke
        ctx.setStrokeColor(color.copy(alpha: 0.18) ?? color)
        ctx.setLineWidth(coreWidth * 3.1)
        ctx.addPath(path)
        ctx.strokePath()
        // Mid glow stroke
        ctx.setStrokeColor(color.copy(alpha: 0.36) ?? color)
        ctx.setLineWidth(coreWidth * 1.75)
        ctx.addPath(path)
        ctx.strokePath()
        // Crisp core trace
        ctx.setStrokeColor(color)
        ctx.setLineWidth(coreWidth)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Back green trace (#28E88A)
    let greenTrace: [CGPoint] = [
        CGPoint(x: 204, y: 360),
        CGPoint(x: 310, y: 405),
        CGPoint(x: 418, y: 345),
        CGPoint(x: 540, y: 465),
        CGPoint(x: 650, y: 420),
        CGPoint(x: 790, y: 505),
    ]
    drawTrace(greenTrace, color: CGColor(srgbRed: 0.157, green: 0.910, blue: 0.541, alpha: 0.92), coreWidth: 16)

    // Mid red trace (#FF4D57)
    let redTrace: [CGPoint] = [
        CGPoint(x: 204, y: 470),
        CGPoint(x: 300, y: 440),
        CGPoint(x: 405, y: 545),
        CGPoint(x: 512, y: 495),
        CGPoint(x: 625, y: 595),
        CGPoint(x: 790, y: 550),
    ]
    drawTrace(redTrace, color: CGColor(srgbRed: 1.000, green: 0.302, blue: 0.341, alpha: 0.92), coreWidth: 16)

    // Primary frost-cyan trace (#64D2FF) with live head node
    let cyanHead = CGPoint(x: 774, y: 636)
    let cyanTrace: [CGPoint] = [
        CGPoint(x: 204, y: 330),
        CGPoint(x: 315, y: 368),
        CGPoint(x: 430, y: 486),
        CGPoint(x: 536, y: 442),
        CGPoint(x: 642, y: 668),
        cyanHead,
    ]
    drawTrace(cyanTrace, color: CGColor(srgbRed: 0.392, green: 0.824, blue: 1.000, alpha: 1.0), coreWidth: 20)

    // Soft outer halo and crisp white-cyan live head dot
    ctx.setFillColor(CGColor(srgbRed: 0.392, green: 0.824, blue: 1.000, alpha: 0.28))
    ctx.fillEllipse(in: CGRect(x: cyanHead.x - 38, y: cyanHead.y - 38, width: 76, height: 76))
    ctx.setFillColor(CGColor(srgbRed: 0.94, green: 0.985, blue: 1.0, alpha: 1.0))
    ctx.fillEllipse(in: CGRect(x: cyanHead.x - 18, y: cyanHead.y - 18, width: 36, height: 36))

    // Subtle top frosted sheen inside screen
    let sheenColors = [
        CGColor(srgbRed: 0.85, green: 0.95, blue: 1.0, alpha: 0.12),
        CGColor(srgbRed: 0.85, green: 0.95, blue: 1.0, alpha: 0.0),
    ] as CFArray
    if let sheen = CGGradient(colorsSpace: cs, colors: sheenColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            sheen,
            start: CGPoint(x: 512, y: screenRect.maxY),
            end: CGPoint(x: 512, y: screenRect.maxY - 190),
            options: []
        )
    }

    ctx.restoreGState()

    // Frosted inner bezel stroke
    ctx.setStrokeColor(CGColor(srgbRed: 0.72, green: 0.90, blue: 0.98, alpha: 0.24))
    ctx.setLineWidth(6)
    ctx.addPath(screenPath)
    ctx.strokePath()

    // Crisp outer specular rim
    ctx.setStrokeColor(CGColor(srgbRed: 0.85, green: 0.94, blue: 1.0, alpha: 0.22))
    ctx.setLineWidth(9)
    ctx.addPath(squircle)
    ctx.strokePath()

    ctx.restoreGState()
    image.unlockFocus()
    return image
}

func savePNG(_ image: NSImage, pixels: Int, to url: URL) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return }
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    if let data = rep.representation(using: .png, properties: [:]) {
        try data.write(to: url)
    }
}

let master = drawIcon(size: 1024)
let specs: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
for (name, px) in specs {
    try savePNG(master, pixels: px, to: tmpDir.appendingPathComponent(name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmpDir.path, "-o", outURL.path]
try proc.run()
proc.waitUntilExit()
guard proc.terminationStatus == 0 else {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}
print("Generated \(outURL.path)")
