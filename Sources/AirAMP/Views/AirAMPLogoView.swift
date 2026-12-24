import SwiftUI

/// Bespoke AirAMP mark: three luminous floating isometric glass layers
/// symbolizing the stacked local runtime (Apache · PHP · Database).
struct AirAMPLogoView: View {
    var size: CGFloat = 32
    var isRunning: Bool = false

    var body: some View {
        Canvas { ctx, canvasSize in
            let s = min(canvasSize.width, canvasSize.height)
            let cx = canvasSize.width / 2
            let cy = canvasSize.height / 2

            // Soft backdrop squircle with airy iridescent crystal gradient
            let bgInset = s * 0.04
            let bgRect = CGRect(x: bgInset, y: bgInset, width: s - bgInset * 2, height: s - bgInset * 2)
            let bgRadius = bgRect.width * 0.27
            let bgPath = Path(roundedRect: bgRect, cornerRadius: bgRadius, style: .continuous)

            let bgGradient = Gradient(colors: isRunning
                ? [
                    Color(red: 0.08, green: 0.62, blue: 0.88),
                    Color(red: 0.16, green: 0.36, blue: 0.90),
                    Color(red: 0.10, green: 0.16, blue: 0.44)
                ]
                : [
                    Color(red: 0.16, green: 0.46, blue: 0.96),
                    Color(red: 0.32, green: 0.26, blue: 0.84),
                    Color(red: 0.15, green: 0.14, blue: 0.36)
                ]
            )
            ctx.fill(
                bgPath,
                with: .linearGradient(
                    bgGradient,
                    startPoint: CGPoint(x: bgRect.minX, y: bgRect.minY),
                    endPoint: CGPoint(x: bgRect.maxX, y: bgRect.maxY)
                )
            )

            // Subtle top atmospheric sheen
            let sheenGradient = Gradient(colors: [
                Color.white.opacity(0.32),
                Color.white.opacity(0.0)
            ])
            ctx.fill(
                bgPath,
                with: .linearGradient(
                    sheenGradient,
                    startPoint: CGPoint(x: cx, y: bgRect.minY),
                    endPoint: CGPoint(x: cx, y: cy + s * 0.05)
                )
            )

            // Helper to build a softly rounded isometric diamond layer
            func diamondPath(centerY: CGFloat, halfW: CGFloat, halfH: CGFloat, corner: CGFloat) -> Path {
                let top = CGPoint(x: cx, y: centerY - halfH)
                let right = CGPoint(x: cx + halfW, y: centerY)
                let bottom = CGPoint(x: cx, y: centerY + halfH)
                let left = CGPoint(x: cx - halfW, y: centerY)

                var p = Path()
                p.move(to: CGPoint(x: (left.x + top.x) / 2, y: (left.y + top.y) / 2))
                p.addArc(tangent1End: top, tangent2End: right, radius: corner)
                p.addArc(tangent1End: right, tangent2End: bottom, radius: corner)
                p.addArc(tangent1End: bottom, tangent2End: left, radius: corner)
                p.addArc(tangent1End: left, tangent2End: top, radius: corner)
                p.closeSubpath()
                return p
            }

            let halfW = s * 0.31
            let halfH = s * 0.145
            let corner = s * 0.065
            let step = s * 0.125

            // Bottom layer (Database — cool crystalline indigo/teal)
            let bottomPlane = diamondPath(centerY: cy + step, halfW: halfW, halfH: halfH, corner: corner)
            ctx.fill(
                bottomPlane,
                with: .linearGradient(
                    Gradient(colors: [Color.cyan.opacity(0.55), Color.white.opacity(0.28)]),
                    startPoint: CGPoint(x: cx - halfW, y: cy + step),
                    endPoint: CGPoint(x: cx + halfW, y: cy + step)
                )
            )
            ctx.stroke(bottomPlane, with: .color(.white.opacity(0.5)), lineWidth: max(0.75, s * 0.02))

            // Middle layer (PHP — luminous frosted violet-white glass)
            let midPlane = diamondPath(centerY: cy, halfW: halfW, halfH: halfH, corner: corner)
            ctx.fill(
                midPlane,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.72), Color(red: 0.72, green: 0.85, blue: 1.0).opacity(0.45)]),
                    startPoint: CGPoint(x: cx - halfW, y: cy - halfH),
                    endPoint: CGPoint(x: cx + halfW, y: cy + halfH)
                )
            )
            ctx.stroke(midPlane, with: .color(.white.opacity(0.75)), lineWidth: max(0.75, s * 0.02))

            // Top layer (Apache — pure bright frosted glass prism)
            let topPlane = diamondPath(centerY: cy - step, halfW: halfW, halfH: halfH, corner: corner)
            ctx.fill(
                topPlane,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.96), Color.white.opacity(0.68)]),
                    startPoint: CGPoint(x: cx, y: cy - step - halfH),
                    endPoint: CGPoint(x: cx, y: cy - step + halfH)
                )
            )
            ctx.stroke(topPlane, with: .color(.white.opacity(0.95)), lineWidth: max(0.85, s * 0.022))

            // Delicate live status aura jewel in top plane when running
            if isRunning {
                let dotR = s * 0.052
                let dotRect = CGRect(x: cx - dotR, y: cy - step - dotR, width: dotR * 2, height: dotR * 2)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(Color(red: 0.16, green: 0.86, blue: 0.45)))
            }

            // Crisp specular outer rim
            ctx.stroke(
                bgPath,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0.08)]),
                    startPoint: CGPoint(x: cx, y: bgRect.minY),
                    endPoint: CGPoint(x: cx, y: bgRect.maxY)
                ),
                lineWidth: max(0.75, s * 0.022)
            )
        }
        .frame(width: size, height: size)
        .shadow(color: Color.indigo.opacity(0.22), radius: size * 0.16, y: size * 0.08)
    }
}
