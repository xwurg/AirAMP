import Foundation
import AppKit

guard CommandLine.arguments.count > 1 else {
    fputs("Usage: swift generate_icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outputICNS = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)

let chunks: [(fourCC: String, px: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

func roundedDiamondPath(cx: CGFloat, cy: CGFloat, halfW: CGFloat, halfH: CGFloat, radius: CGFloat) -> CGMutablePath {
    let top = CGPoint(x: cx, y: cy + halfH)
    let right = CGPoint(x: cx + halfW, y: cy)
    let bottom = CGPoint(x: cx, y: cy - halfH)
    let left = CGPoint(x: cx - halfW, y: cy)

    let path = CGMutablePath()
    path.move(to: CGPoint(x: (left.x + top.x) / 2, y: (left.y + top.y) / 2))
    path.addArc(tangent1End: top, tangent2End: right, radius: radius)
    path.addArc(tangent1End: right, tangent2End: bottom, radius: radius)
    path.addArc(tangent1End: bottom, tangent2End: left, radius: radius)
    path.addArc(tangent1End: left, tangent2End: top, radius: radius)
    path.closeSubpath()
    return path
}

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    let rgb = CGColorSpaceCreateDeviceRGB()

    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    let inset = s * 0.085
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerR = rect.width * 0.228
    let squircle = NSBezierPath(roundedRect: rect, xRadius: cornerR, yRadius: cornerR)

    // Soft floating elevation shadow
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -s * 0.022), blur: s * 0.045, color: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.28, alpha: 0.32).cgColor)
    NSColor.black.setFill()
    squircle.fill()
    cg.restoreGState()

    // Iridescent aerial twilight-sky background
    cg.saveGState()
    squircle.addClip()
    let bgColors = [
        NSColor(calibratedRed: 0.14, green: 0.56, blue: 0.98, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.28, green: 0.26, blue: 0.86, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.12, green: 0.12, blue: 0.34, alpha: 1.0).cgColor
    ] as CFArray
    if let grad = CGGradient(colorsSpace: rgb, colors: bgColors, locations: [0.0, 0.52, 1.0]) {
        cg.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // Soft cyan-sky ambient radial bloom behind the floating glass prism
    let glowColors = [
        NSColor(calibratedRed: 0.42, green: 0.86, blue: 1.0, alpha: 0.42).cgColor,
        NSColor(calibratedRed: 0.42, green: 0.86, blue: 1.0, alpha: 0.0).cgColor
    ] as CFArray
    if let radial = CGGradient(colorsSpace: rgb, colors: glowColors, locations: [0.0, 1.0]) {
        cg.drawRadialGradient(
            radial,
            startCenter: CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.10),
            startRadius: 0,
            endCenter: CGPoint(x: rect.midX, y: rect.midY),
            endRadius: rect.width * 0.52,
            options: []
        )
    }

    // Top specular glass highlight
    let topColors = [
        NSColor.white.withAlphaComponent(0.28).cgColor,
        NSColor.white.withAlphaComponent(0.0).cgColor
    ] as CFArray
    if let topGrad = CGGradient(colorsSpace: rgb, colors: topColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            topGrad,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.midY - rect.height * 0.05),
            options: []
        )
    }

    // Three floating translucent isometric glass planes
    let cx = rect.midX
    let cy = rect.midY
    let halfW = rect.width * 0.335
    let halfH = rect.height * 0.155
    let dRadius = rect.width * 0.068
    let step = rect.height * 0.132

    func drawGlassPlane(
        centerY: CGFloat,
        fillColors: [CGColor],
        strokeAlpha: CGFloat,
        shadowAlpha: CGFloat
    ) {
        let p = roundedDiamondPath(cx: cx, cy: centerY, halfW: halfW, halfH: halfH, radius: dRadius)

        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: 0, height: -s * 0.015),
            blur: s * 0.028,
            color: NSColor(calibratedRed: 0.04, green: 0.06, blue: 0.22, alpha: shadowAlpha).cgColor
        )
        cg.addPath(p)
        cg.clip()
        if let g = CGGradient(colorsSpace: rgb, colors: fillColors as CFArray, locations: [0.0, 1.0]) {
            cg.drawLinearGradient(
                g,
                start: CGPoint(x: cx - halfW * 0.4, y: centerY + halfH),
                end: CGPoint(x: cx + halfW * 0.4, y: centerY - halfH),
                options: []
            )
        }
        cg.restoreGState()

        cg.saveGState()
        cg.addPath(p)
        cg.setStrokeColor(NSColor.white.withAlphaComponent(strokeAlpha).cgColor)
        cg.setLineWidth(max(1.0, s * 0.012))
        cg.strokePath()
        cg.restoreGState()
    }

    // Bottom plane (Database — luminous aqua crystal)
    drawGlassPlane(
        centerY: cy - step,
        fillColors: [
            NSColor(calibratedRed: 0.48, green: 0.95, blue: 0.96, alpha: 0.52).cgColor,
            NSColor(calibratedRed: 0.46, green: 0.70, blue: 1.00, alpha: 0.26).cgColor
        ],
        strokeAlpha: 0.55,
        shadowAlpha: 0.28
    )

    // Middle plane (PHP — airy frosted lavender-white glass)
    drawGlassPlane(
        centerY: cy,
        fillColors: [
            NSColor(calibratedRed: 0.94, green: 0.96, blue: 1.00, alpha: 0.76).cgColor,
            NSColor(calibratedRed: 0.72, green: 0.84, blue: 1.00, alpha: 0.44).cgColor
        ],
        strokeAlpha: 0.78,
        shadowAlpha: 0.25
    )

    // Top plane (Web Server — pure brilliant specular liquid glass)
    drawGlassPlane(
        centerY: cy + step,
        fillColors: [
            NSColor.white.withAlphaComponent(0.98).cgColor,
            NSColor(calibratedRed: 0.88, green: 0.95, blue: 1.00, alpha: 0.74).cgColor
        ],
        strokeAlpha: 0.96,
        shadowAlpha: 0.22
    )

    cg.restoreGState()

    // Crisp outer glass bezel rim
    let rimPath = NSBezierPath(roundedRect: rect.insetBy(dx: s * 0.004, dy: s * 0.004), xRadius: cornerR, yRadius: cornerR)
    rimPath.lineWidth = max(1.0, s * 0.011)
    NSColor.white.withAlphaComponent(0.32).setStroke()
    rimPath.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

var cache: [Int: Data] = [:]
var body = Data()

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

for chunk in chunks {
    let pngData: Data
    if let existing = cache[chunk.px] {
        pngData = existing
    } else if let rendered = renderIcon(size: chunk.px) {
        cache[chunk.px] = rendered
        pngData = rendered
    } else {
        continue
    }
    body.append(contentsOf: chunk.fourCC.utf8)
    appendUInt32BE(UInt32(pngData.count + 8), to: &body)
    body.append(pngData)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
appendUInt32BE(UInt32(body.count + 8), to: &icns)
icns.append(body)

try icns.write(to: outputICNS, options: .atomic)
