import SwiftUI
import TietiezhiHarnessCore

public extension VendorID {
    var brandColor: Color {
        switch self {
        case .openai: return Color(red: 0.06, green: 0.64, blue: 0.50)
        case .anthropic: return Color(red: 0.85, green: 0.47, blue: 0.28)
        case .googleGemini: return Color(red: 0.26, green: 0.52, blue: 0.96)
        case .deepseek: return Color(red: 0.30, green: 0.42, blue: 0.98)
        case .qwen: return Color(red: 0.43, green: 0.32, blue: 0.95)
        case .zhipu: return Color(red: 0.22, green: 0.47, blue: 0.94)
        case .moonshot: return Color(red: 0.16, green: 0.18, blue: 0.24)
        case .xai: return Color(red: 0.18, green: 0.20, blue: 0.24)
        case .groq: return Color(red: 0.96, green: 0.34, blue: 0.21)
        case .openrouter: return Color(red: 0.39, green: 0.40, blue: 0.95)
        case .mistral: return Color(red: 0.98, green: 0.45, blue: 0.09)
        case .ollama: return Color(red: 0.34, green: 0.37, blue: 0.42)
        case .customOpenAICompatible: return Color(red: 0.38, green: 0.50, blue: 0.64)
        }
    }
}

public struct VendorLogoView: View {
    public let vendor: VendorID
    public var size: CGFloat = 18
    public var showBadgeBackground: Bool = true

    public init(vendor: VendorID, size: CGFloat = 18, showBadgeBackground: Bool = true) {
        self.vendor = vendor
        self.size = size
        self.showBadgeBackground = showBadgeBackground
    }

    public var body: some View {
        ZStack {
            if showBadgeBackground {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(vendor.brandColor.opacity(0.14))
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                            .strokeBorder(vendor.brandColor.opacity(0.28), lineWidth: 0.8)
                    )
            }

            Canvas { context, canvasSize in
                let w = canvasSize.width
                let h = canvasSize.height
                let pad = showBadgeBackground ? w * 0.20 : w * 0.08
                let rect = CGRect(x: pad, y: pad, width: w - pad * 2, height: h - pad * 2)
                drawMark(in: &context, rect: rect, color: vendor.brandColor)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(vendor.displayName)
    }

    private func drawMark(in context: inout GraphicsContext, rect: CGRect, color: Color) {
        let cx = rect.midX
        let cy = rect.midY
        let r = min(rect.width, rect.height) * 0.5
        let strokeWidth = max(1.2, r * 0.24)

        switch vendor {
        case .openai:
            // 6-petal interlocking rosette
            for i in 0..<6 {
                let angle = Double(i) * (.pi / 3.0)
                let px = cx + cos(angle) * r * 0.42
                let py = cy + sin(angle) * r * 0.42
                let ring = Path(ellipseIn: CGRect(x: px - r * 0.36, y: py - r * 0.36, width: r * 0.72, height: r * 0.72))
                context.stroke(ring, with: .color(color), lineWidth: max(1.0, r * 0.16))
            }

        case .anthropic:
            // Slanted A-bar emblem
            var left = Path()
            left.move(to: CGPoint(x: cx - r * 0.75, y: rect.maxY))
            left.addLine(to: CGPoint(x: cx - r * 0.15, y: rect.minY))
            var right = Path()
            right.move(to: CGPoint(x: cx + r * 0.15, y: rect.minY))
            right.addLine(to: CGPoint(x: cx + r * 0.75, y: rect.maxY))
            var cross = Path()
            cross.move(to: CGPoint(x: cx - r * 0.38, y: cy + r * 0.22))
            cross.addLine(to: CGPoint(x: cx + r * 0.38, y: cy + r * 0.22))
            context.stroke(left, with: .color(color), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))
            context.stroke(right, with: .color(color), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))
            context.stroke(cross, with: .color(color), style: StrokeStyle(lineWidth: strokeWidth * 0.85, lineCap: .round))

        case .googleGemini:
            // 4-point sparkle star
            var star = Path()
            star.move(to: CGPoint(x: cx, y: rect.minY))
            star.addQuadCurve(to: CGPoint(x: rect.maxX, y: cy), control: CGPoint(x: cx + r * 0.18, y: cy - r * 0.18))
            star.addQuadCurve(to: CGPoint(x: cx, y: rect.maxY), control: CGPoint(x: cx + r * 0.18, y: cy + r * 0.18))
            star.addQuadCurve(to: CGPoint(x: rect.minX, y: cy), control: CGPoint(x: cx - r * 0.18, y: cy + r * 0.18))
            star.addQuadCurve(to: CGPoint(x: cx, y: rect.minY), control: CGPoint(x: cx - r * 0.18, y: cy - r * 0.18))
            context.fill(star, with: .color(color))

        case .deepseek:
            // Geometric whale/wave curve + eye dot
            var wave = Path()
            wave.move(to: CGPoint(x: rect.minX, y: cy + r * 0.25))
            wave.addCurve(
                to: CGPoint(x: rect.maxX, y: cy - r * 0.1),
                control1: CGPoint(x: cx - r * 0.2, y: rect.minY),
                control2: CGPoint(x: cx + r * 0.35, y: rect.maxY)
            )
            wave.addLine(to: CGPoint(x: cx + r * 0.55, y: rect.maxY * 0.92))
            wave.addQuadCurve(to: CGPoint(x: rect.minX, y: cy + r * 0.25), control: CGPoint(x: cx, y: rect.maxY))
            context.fill(wave, with: .color(color))
            let eye = Path(ellipseIn: CGRect(x: cx - r * 0.22, y: cy - r * 0.32, width: r * 0.24, height: r * 0.24))
            context.fill(eye, with: .color(color))

        case .qwen:
            // Faceted Q hexagon with tail
            var hex = Path()
            for idx in 0..<6 {
                let a = Double(idx) * (.pi / 3.0) - (.pi / 6.0)
                let pt = CGPoint(x: cx + cos(a) * r * 0.82, y: cy + sin(a) * r * 0.82)
                if idx == 0 { hex.move(to: pt) } else { hex.addLine(to: pt) }
            }
            hex.closeSubpath()
            context.stroke(hex, with: .color(color), style: StrokeStyle(lineWidth: strokeWidth * 0.9, lineJoin: .round))
            var tail = Path()
            tail.move(to: CGPoint(x: cx + r * 0.15, y: cy + r * 0.15))
            tail.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            context.stroke(tail, with: .color(color), style: StrokeStyle(lineWidth: strokeWidth * 0.9, lineCap: .round))

        case .zhipu:
            // Angular Z prism
            var z = Path()
            z.move(to: CGPoint(x: rect.minX + r * 0.1, y: rect.minY + r * 0.15))
            z.addLine(to: CGPoint(x: rect.maxX - r * 0.1, y: rect.minY + r * 0.15))
            z.addLine(to: CGPoint(x: rect.minX + r * 0.1, y: rect.maxY - r * 0.15))
            z.addLine(to: CGPoint(x: rect.maxX - r * 0.1, y: rect.maxY - r * 0.15))
            context.stroke(z, with: .color(color), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))

        case .moonshot:
            // Crescent moon + orbit star
            var moon = Path()
            moon.addArc(center: CGPoint(x: cx - r * 0.08, y: cy), radius: r * 0.82, startAngle: .degrees(55), endAngle: .degrees(305), clockwise: false)
            moon.addArc(center: CGPoint(x: cx + r * 0.34, y: cy), radius: r * 0.65, startAngle: .degrees(290), endAngle: .degrees(70), clockwise: true)
            moon.closeSubpath()
            context.fill(moon, with: .color(color))
            let dot = Path(ellipseIn: CGRect(x: rect.maxX - r * 0.42, y: rect.minY + r * 0.12, width: r * 0.32, height: r * 0.32))
            context.fill(dot, with: .color(color))

        case .xai:
            // Bold dual-stroke X slash
            var p1 = Path()
            p1.move(to: CGPoint(x: rect.minX + r * 0.15, y: rect.maxY - r * 0.1))
            p1.addLine(to: CGPoint(x: rect.maxX - r * 0.15, y: rect.minY + r * 0.1))
            var p2 = Path()
            p2.move(to: CGPoint(x: rect.minX + r * 0.15, y: rect.minY + r * 0.1))
            p2.addLine(to: CGPoint(x: cx - r * 0.06, y: cy - r * 0.06))
            p2.move(to: CGPoint(x: cx + r * 0.06, y: cy + r * 0.06))
            p2.addLine(to: CGPoint(x: rect.maxX - r * 0.15, y: rect.maxY - r * 0.1))
            context.stroke(p1, with: .color(color), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))
            context.stroke(p2, with: .color(color), style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))

        case .groq:
            // Fast geometric lightning chevron
            var bolt = Path()
            bolt.move(to: CGPoint(x: cx + r * 0.25, y: rect.minY))
            bolt.addLine(to: CGPoint(x: rect.minX + r * 0.15, y: cy + r * 0.12))
            bolt.addLine(to: CGPoint(x: cx + r * 0.05, y: cy + r * 0.12))
            bolt.addLine(to: CGPoint(x: cx - r * 0.25, y: rect.maxY))
            bolt.addLine(to: CGPoint(x: rect.maxX - r * 0.15, y: cy - r * 0.12))
            bolt.addLine(to: CGPoint(x: cx - r * 0.05, y: cy - r * 0.12))
            bolt.closeSubpath()
            context.fill(bolt, with: .color(color))

        case .openrouter:
            // Three routed nodes
            let leftNode = CGPoint(x: rect.minX + r * 0.24, y: cy)
            let topRight = CGPoint(x: rect.maxX - r * 0.24, y: rect.minY + r * 0.26)
            let botRight = CGPoint(x: rect.maxX - r * 0.24, y: rect.maxY - r * 0.26)
            var edges = Path()
            edges.move(to: leftNode)
            edges.addLine(to: topRight)
            edges.move(to: leftNode)
            edges.addLine(to: botRight)
            context.stroke(edges, with: .color(color), style: StrokeStyle(lineWidth: strokeWidth * 0.85, lineCap: .round))
            for pt in [leftNode, topRight, botRight] {
                let nr = r * 0.26
                context.fill(Path(ellipseIn: CGRect(x: pt.x - nr, y: pt.y - nr, width: nr * 2, height: nr * 2)), with: .color(color))
            }

        case .mistral:
            // Stepped pixel M bars
            let barH = rect.height * 0.18
            let bars: [CGRect] = [
                CGRect(x: rect.minX, y: rect.minY, width: rect.width * 0.34, height: barH),
                CGRect(x: rect.maxX - rect.width * 0.34, y: rect.minY, width: rect.width * 0.34, height: barH),
                CGRect(x: rect.minX, y: cy - barH * 0.5, width: rect.width, height: barH),
                CGRect(x: rect.minX, y: rect.maxY - barH, width: rect.width * 0.26, height: barH),
                CGRect(x: cx - rect.width * 0.13, y: rect.maxY - barH, width: rect.width * 0.26, height: barH),
                CGRect(x: rect.maxX - rect.width * 0.26, y: rect.maxY - barH, width: rect.width * 0.26, height: barH),
            ]
            for bar in bars {
                context.fill(Path(roundedRect: bar, cornerRadius: 1), with: .color(color))
            }

        case .ollama:
            // Minimalist rounded head + twin ears
            let headRect = CGRect(x: cx - r * 0.58, y: cy - r * 0.22, width: r * 1.16, height: r * 1.05)
            context.stroke(Path(roundedRect: headRect, cornerRadius: r * 0.45), with: .color(color), lineWidth: strokeWidth * 0.85)
            let earL = Path(roundedRect: CGRect(x: cx - r * 0.48, y: rect.minY, width: r * 0.28, height: r * 0.52), cornerRadius: r * 0.14)
            let earR = Path(roundedRect: CGRect(x: cx + r * 0.20, y: rect.minY, width: r * 0.28, height: r * 0.52), cornerRadius: r * 0.14)
            context.fill(earL, with: .color(color))
            context.fill(earR, with: .color(color))

        case .customOpenAICompatible:
            // Terminal / API plug octagon + inner dot
            var box = Path()
            box.addRoundedRect(in: rect.insetBy(dx: r * 0.14, dy: r * 0.14), cornerSize: CGSize(width: r * 0.35, height: r * 0.35))
            context.stroke(box, with: .color(color), lineWidth: strokeWidth * 0.85)
            let core = Path(ellipseIn: CGRect(x: cx - r * 0.28, y: cy - r * 0.28, width: r * 0.56, height: r * 0.56))
            context.fill(core, with: .color(color))
        }
    }
}
