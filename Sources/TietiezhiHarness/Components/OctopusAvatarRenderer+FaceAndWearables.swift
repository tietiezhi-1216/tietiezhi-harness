import AppKit
import CoreGraphics
import Foundation
import TietiezhiHarnessCore

extension OctopusAvatarRenderer {
    // MARK: - Layer 4: Cheeks & Expressions

    nonisolated static func drawCheeks(_ ctx: CGContext, style: OctopusCheekStyle, palette p: OctopusColorPalette, ink: CGColor) {
        switch style {
        case .none:
            return

        case .classic:
            ctx.saveGState()
            ctx.setFillColor(cgColor(p.cheek, alpha: 0.88))
            ctx.fillEllipse(in: CGRect(x: 75, y: 132, width: 22, height: 12))
            ctx.fillEllipse(in: CGRect(x: 159, y: 132, width: 22, height: 12))
            ctx.restoreGState()

        case .animeBlush:
            ctx.saveGState()
            ctx.setFillColor(cgColor(p.cheek, alpha: 0.55))
            ctx.fillEllipse(in: CGRect(x: 76, y: 132, width: 22, height: 12))
            ctx.fillEllipse(in: CGRect(x: 158, y: 132, width: 22, height: 12))
            ctx.restoreGState()
            let slashes = CGMutablePath()
            for dx in [-5.0, 0.0, 5.0] {
                slashes.move(to: CGPoint(x: 88 + dx, y: 134)); slashes.addLine(to: CGPoint(x: 85 + dx, y: 142))
                slashes.move(to: CGPoint(x: 170 + dx, y: 134)); slashes.addLine(to: CGPoint(x: 167 + dx, y: 142))
            }
            strokePath(ctx, path: slashes, color: rgba(0.90, 0.34, 0.36, 0.85), width: 2.2)

        case .bandaid:
            // Classic blush on left + cute diagonal plaster bandage on right cheek
            ctx.saveGState()
            ctx.setFillColor(cgColor(p.cheek, alpha: 0.72))
            ctx.fillEllipse(in: CGRect(x: 77, y: 133, width: 18, height: 10))
            ctx.translateBy(x: 168, y: 138)
            ctx.rotate(by: -0.25)
            let strip = CGPath(roundedRect: CGRect(x: -11, y: -5.5, width: 22, height: 11), cornerWidth: 4.5, cornerHeight: 4.5, transform: nil)
            fillAndStroke(ctx, path: strip, fill: rgba(0.99, 0.88, 0.72), stroke: ink, width: 2.2)
            let pad = CGPath(roundedRect: CGRect(x: -4, y: -4.5, width: 8, height: 9), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)
            ctx.addPath(pad); ctx.setFillColor(rgba(1, 0.96, 0.88)); ctx.fillPath()
            ctx.restoreGState()

        case .hearts:
            drawMiniHeart(ctx, center: CGPoint(x: 86, y: 139), size: 12, fill: rgba(0.96, 0.42, 0.50), stroke: nil)
            drawMiniHeart(ctx, center: CGPoint(x: 170, y: 139), size: 12, fill: rgba(0.96, 0.42, 0.50), stroke: nil)

        case .stars:
            drawMiniStar(ctx, center: CGPoint(x: 86, y: 139), radius: 7.0, fill: rgba(1.00, 0.84, 0.32), stroke: cgColor(p.accentDark))
            drawMiniStar(ctx, center: CGPoint(x: 170, y: 139), radius: 7.0, fill: rgba(1.00, 0.84, 0.32), stroke: cgColor(p.accentDark))

        case .bolts:
            for cx in [CGFloat(85), CGFloat(171)] {
                let b = CGMutablePath()
                b.move(to: CGPoint(x: cx + 2, y: 132))
                b.addLine(to: CGPoint(x: cx - 4, y: 139))
                b.addLine(to: CGPoint(x: cx, y: 139))
                b.addLine(to: CGPoint(x: cx - 2, y: 146))
                b.addLine(to: CGPoint(x: cx + 4, y: 138))
                b.addLine(to: CGPoint(x: cx, y: 138))
                b.closeSubpath()
                fillAndStroke(ctx, path: b, fill: rgba(1.00, 0.84, 0.28), stroke: ink, width: 1.6)
            }
        }
    }

    nonisolated static func drawExpression(_ ctx: CGContext, expression: OctopusExpression, palette p: OctopusColorPalette, ink: CGColor) {
        func drawGlossyEye(cx: CGFloat, cy: CGFloat, rx: CGFloat = 9.6, ry: CGFloat = 10.6) {
            ctx.saveGState()
            ctx.setFillColor(ink)
            ctx.fillEllipse(in: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
            ctx.setFillColor(rgba(1, 1, 1, 0.96))
            ctx.fillEllipse(in: CGRect(x: cx - rx * 0.48, y: cy - ry * 0.56, width: 6.2, height: 6.2))
            ctx.fillEllipse(in: CGRect(x: cx + rx * 0.16, y: cy + ry * 0.18, width: 2.8, height: 2.8))
            ctx.restoreGState()
        }

        // Eyebrows
        let leftBrow = CGMutablePath()
        let rightBrow = CGMutablePath()
        switch expression {
        case .happy, .gentle, .starry, .laugh:
            leftBrow.move(to: CGPoint(x: 94, y: 103)); leftBrow.addQuadCurve(to: CGPoint(x: 107, y: 101), control: CGPoint(x: 100, y: 98))
            rightBrow.move(to: CGPoint(x: 149, y: 101)); rightBrow.addQuadCurve(to: CGPoint(x: 162, y: 103), control: CGPoint(x: 156, y: 98))
        case .focused:
            leftBrow.move(to: CGPoint(x: 93, y: 101)); leftBrow.addLine(to: CGPoint(x: 109, y: 105))
            rightBrow.move(to: CGPoint(x: 163, y: 101)); rightBrow.addLine(to: CGPoint(x: 147, y: 105))
        case .wink:
            leftBrow.move(to: CGPoint(x: 94, y: 102)); leftBrow.addQuadCurve(to: CGPoint(x: 107, y: 100), control: CGPoint(x: 100, y: 97))
            rightBrow.move(to: CGPoint(x: 149, y: 104)); rightBrow.addQuadCurve(to: CGPoint(x: 162, y: 106), control: CGPoint(x: 156, y: 101))
        case .curious:
            leftBrow.move(to: CGPoint(x: 93, y: 100)); leftBrow.addQuadCurve(to: CGPoint(x: 107, y: 97), control: CGPoint(x: 100, y: 93))
            rightBrow.move(to: CGPoint(x: 149, y: 99)); rightBrow.addQuadCurve(to: CGPoint(x: 163, y: 101), control: CGPoint(x: 156, y: 95))
        case .shy:
            leftBrow.move(to: CGPoint(x: 93, y: 105)); leftBrow.addQuadCurve(to: CGPoint(x: 108, y: 101), control: CGPoint(x: 102, y: 101))
            rightBrow.move(to: CGPoint(x: 148, y: 101)); rightBrow.addQuadCurve(to: CGPoint(x: 163, y: 105), control: CGPoint(x: 154, y: 101))
        case .sleepy:
            leftBrow.move(to: CGPoint(x: 94, y: 106)); leftBrow.addLine(to: CGPoint(x: 108, y: 105))
            rightBrow.move(to: CGPoint(x: 148, y: 105)); rightBrow.addLine(to: CGPoint(x: 162, y: 106))
        case .smug:
            leftBrow.move(to: CGPoint(x: 94, y: 102)); leftBrow.addLine(to: CGPoint(x: 108, y: 104))
            rightBrow.move(to: CGPoint(x: 148, y: 102)); rightBrow.addQuadCurve(to: CGPoint(x: 163, y: 99), control: CGPoint(x: 156, y: 97))
        }
        strokePath(ctx, path: leftBrow, color: ink, width: 3.8)
        strokePath(ctx, path: rightBrow, color: ink, width: 3.8)

        // Eyes
        switch expression {
        case .wink:
            drawGlossyEye(cx: 102, cy: 121)
            let winkArc = CGMutablePath()
            winkArc.move(to: CGPoint(x: 144, y: 122)); winkArc.addQuadCurve(to: CGPoint(x: 164, y: 122), control: CGPoint(x: 154, y: 110))
            strokePath(ctx, path: winkArc, color: ink, width: 4.6)

        case .curious:
            drawGlossyEye(cx: 102, cy: 121, rx: 10.0, ry: 11.2)
            drawGlossyEye(cx: 154, cy: 121, rx: 10.0, ry: 11.2)

        case .starry:
            drawGlossyEye(cx: 102, cy: 121, rx: 10.2, ry: 11.2)
            drawGlossyEye(cx: 154, cy: 121, rx: 10.2, ry: 11.2)
            drawMiniStar(ctx, center: CGPoint(x: 102, y: 120), radius: 5.8, fill: rgba(1.00, 0.92, 0.45), stroke: nil)
            drawMiniStar(ctx, center: CGPoint(x: 154, y: 120), radius: 5.8, fill: rgba(1.00, 0.92, 0.45), stroke: nil)

        case .sleepy:
            let lClosed = CGMutablePath()
            lClosed.move(to: CGPoint(x: 93, y: 121)); lClosed.addQuadCurve(to: CGPoint(x: 112, y: 121), control: CGPoint(x: 102, y: 128))
            let rClosed = CGMutablePath()
            rClosed.move(to: CGPoint(x: 144, y: 121)); rClosed.addQuadCurve(to: CGPoint(x: 163, y: 121), control: CGPoint(x: 154, y: 128))
            strokePath(ctx, path: lClosed, color: ink, width: 4.5)
            strokePath(ctx, path: rClosed, color: ink, width: 4.5)

        case .laugh:
            let lArc = CGMutablePath()
            lArc.move(to: CGPoint(x: 93, y: 123)); lArc.addQuadCurve(to: CGPoint(x: 112, y: 123), control: CGPoint(x: 102, y: 110))
            let rArc = CGMutablePath()
            rArc.move(to: CGPoint(x: 144, y: 123)); rArc.addQuadCurve(to: CGPoint(x: 163, y: 123), control: CGPoint(x: 154, y: 110))
            strokePath(ctx, path: lArc, color: ink, width: 4.6)
            strokePath(ctx, path: rArc, color: ink, width: 4.6)

        case .smug:
            drawGlossyEye(cx: 102, cy: 123, rx: 9.2, ry: 7.8)
            drawGlossyEye(cx: 154, cy: 123, rx: 9.2, ry: 7.8)
            let lids = CGMutablePath()
            lids.move(to: CGPoint(x: 92, y: 118)); lids.addLine(to: CGPoint(x: 113, y: 118))
            lids.move(to: CGPoint(x: 143, y: 118)); lids.addLine(to: CGPoint(x: 164, y: 118))
            strokePath(ctx, path: lids, color: ink, width: 4.2)

        default:
            drawGlossyEye(cx: 102, cy: 121)
            drawGlossyEye(cx: 154, cy: 121)
        }

        // Mouth
        switch expression {
        case .happy, .wink, .starry, .laugh:
            let mouth = CGMutablePath()
            let halfW: CGFloat = (expression == .laugh) ? 15.5 : 13.5
            let depth: CGFloat = (expression == .laugh) ? 20 : 18
            mouth.move(to: CGPoint(x: 128 - halfW, y: 133))
            mouth.addQuadCurve(to: CGPoint(x: 128 + halfW, y: 133), control: CGPoint(x: 128, y: 136))
            mouth.addCurve(to: CGPoint(x: 128 - halfW, y: 133), control1: CGPoint(x: 128 + halfW - 1, y: 133 + depth), control2: CGPoint(x: 128 - halfW + 1, y: 133 + depth))
            mouth.closeSubpath()
            ctx.saveGState()
            ctx.addPath(mouth); ctx.setFillColor(rgba(0.64, 0.22, 0.24)); ctx.fillPath()
            ctx.addPath(mouth); ctx.clip()
            ctx.setFillColor(rgba(0.96, 0.50, 0.45))
            ctx.fillEllipse(in: CGRect(x: 118, y: 139, width: 20, height: 11))
            ctx.restoreGState()
            strokePath(ctx, path: mouth, color: ink, width: 3.4)

        case .gentle:
            let smile = CGMutablePath()
            smile.move(to: CGPoint(x: 119, y: 136)); smile.addQuadCurve(to: CGPoint(x: 137, y: 136), control: CGPoint(x: 128, y: 145))
            strokePath(ctx, path: smile, color: ink, width: 4.2)

        case .focused:
            let smirk = CGMutablePath()
            smirk.move(to: CGPoint(x: 120, y: 139)); smirk.addQuadCurve(to: CGPoint(x: 136, y: 136), control: CGPoint(x: 129, y: 141))
            strokePath(ctx, path: smirk, color: ink, width: 4.0)

        case .curious, .sleepy:
            let oRect = CGRect(x: 122.5, y: 134, width: 11, height: 12)
            fillAndStroke(ctx, path: CGPath(ellipseIn: oRect, transform: nil), fill: rgba(0.95, 0.48, 0.45), stroke: ink, width: 3.6)

        case .shy:
            // Cute cat-like w-smile
            let wMouth = CGMutablePath()
            wMouth.move(to: CGPoint(x: 118, y: 137))
            wMouth.addQuadCurve(to: CGPoint(x: 128, y: 137), control: CGPoint(x: 123, y: 143))
            wMouth.addQuadCurve(to: CGPoint(x: 138, y: 137), control: CGPoint(x: 133, y: 143))
            strokePath(ctx, path: wMouth, color: ink, width: 3.8)

        case .smug:
            let grin = CGMutablePath()
            grin.move(to: CGPoint(x: 118, y: 139))
            grin.addQuadCurve(to: CGPoint(x: 140, y: 133), control: CGPoint(x: 132, y: 142))
            strokePath(ctx, path: grin, color: ink, width: 4.2)
        }
    }

    // MARK: - Layer 5: Eyewear (8 Styles)

    nonisolated static func drawEyewear(_ ctx: CGContext, eyewear: OctopusEyewear, palette p: OctopusColorPalette, ink: CGColor) {
        let accent = cgColor(p.accent)
        let accentDark = cgColor(p.accentDark)

        switch eyewear {
        case .none:
            return

        case .roundGlasses:
            let leftLens = CGPath(ellipseIn: CGRect(x: 85, y: 104, width: 36, height: 36), transform: nil)
            let rightLens = CGPath(ellipseIn: CGRect(x: 135, y: 104, width: 36, height: 36), transform: nil)
            fillAndStroke(ctx, path: leftLens, fill: rgba(1, 1, 1, 0.22), stroke: ink, width: 4.4)
            fillAndStroke(ctx, path: rightLens, fill: rgba(1, 1, 1, 0.22), stroke: ink, width: 4.4)
            let bridge = CGMutablePath()
            bridge.move(to: CGPoint(x: 121, y: 120)); bridge.addQuadCurve(to: CGPoint(x: 135, y: 120), control: CGPoint(x: 128, y: 116))
            bridge.move(to: CGPoint(x: 85, y: 119)); bridge.addLine(to: CGPoint(x: 69, y: 116))
            bridge.move(to: CGPoint(x: 171, y: 119)); bridge.addLine(to: CGPoint(x: 187, y: 116))
            strokePath(ctx, path: bridge, color: ink, width: 4.2)

        case .sunglasses:
            let leftShade = CGPath(roundedRect: CGRect(x: 84, y: 111, width: 38, height: 24), cornerWidth: 8, cornerHeight: 8, transform: nil)
            let rightShade = CGPath(roundedRect: CGRect(x: 134, y: 111, width: 38, height: 24), cornerWidth: 8, cornerHeight: 8, transform: nil)
            fillAndStroke(ctx, path: leftShade, fill: rgba(0.11, 0.22, 0.26, 0.94), stroke: ink, width: 4.4)
            fillAndStroke(ctx, path: rightShade, fill: rgba(0.11, 0.22, 0.26, 0.94), stroke: ink, width: 4.4)
            let shine = CGMutablePath()
            shine.move(to: CGPoint(x: 92, y: 129)); shine.addLine(to: CGPoint(x: 103, y: 116))
            shine.move(to: CGPoint(x: 142, y: 129)); shine.addLine(to: CGPoint(x: 153, y: 116))
            strokePath(ctx, path: shine, color: rgba(1, 1, 1, 0.45), width: 3.2)
            let bar = CGMutablePath()
            bar.move(to: CGPoint(x: 69, y: 117)); bar.addLine(to: CGPoint(x: 187, y: 117))
            strokePath(ctx, path: bar, color: ink, width: 4.4)

        case .goggles:
            let strap = CGMutablePath()
            strap.move(to: CGPoint(x: 67, y: 92)); strap.addLine(to: CGPoint(x: 189, y: 92))
            strokePath(ctx, path: strap, color: accentDark, width: 8.5)
            strokePath(ctx, path: strap, color: ink, width: 3.5)
            let lFrame = CGPath(ellipseIn: CGRect(x: 86, y: 74, width: 36, height: 32), transform: nil)
            let rFrame = CGPath(ellipseIn: CGRect(x: 134, y: 74, width: 36, height: 32), transform: nil)
            fillAndStroke(ctx, path: lFrame, fill: accent, stroke: ink, width: 4.4)
            fillAndStroke(ctx, path: rFrame, fill: accent, stroke: ink, width: 4.4)
            let lGlass = CGPath(ellipseIn: CGRect(x: 92, y: 80, width: 24, height: 20), transform: nil)
            let rGlass = CGPath(ellipseIn: CGRect(x: 140, y: 80, width: 24, height: 20), transform: nil)
            fillAndStroke(ctx, path: lGlass, fill: rgba(0.78, 0.96, 1.00, 0.92), stroke: ink, width: 2.8)
            fillAndStroke(ctx, path: rGlass, fill: rgba(0.78, 0.96, 1.00, 0.92), stroke: ink, width: 2.8)

        case .monocle:
            let rim = CGPath(ellipseIn: CGRect(x: 135, y: 104, width: 36, height: 36), transform: nil)
            fillAndStroke(ctx, path: rim, fill: rgba(1, 1, 1, 0.22), stroke: accentDark, width: 4.5)
            let chain = CGMutablePath()
            chain.move(to: CGPoint(x: 170, y: 126))
            chain.addCurve(to: CGPoint(x: 179, y: 162), control1: CGPoint(x: 178, y: 138), control2: CGPoint(x: 174, y: 152))
            strokePath(ctx, path: chain, color: accentDark, width: 2.8)

        case .catEye:
            let leftCat = CGMutablePath()
            leftCat.move(to: CGPoint(x: 80, y: 108))
            leftCat.addLine(to: CGPoint(x: 122, y: 114))
            leftCat.addCurve(to: CGPoint(x: 84, y: 126), control1: CGPoint(x: 118, y: 138), control2: CGPoint(x: 92, y: 138))
            leftCat.closeSubpath()
            let rightCat = CGMutablePath()
            rightCat.move(to: CGPoint(x: 176, y: 108))
            rightCat.addLine(to: CGPoint(x: 134, y: 114))
            rightCat.addCurve(to: CGPoint(x: 172, y: 126), control1: CGPoint(x: 138, y: 138), control2: CGPoint(x: 164, y: 138))
            rightCat.closeSubpath()
            fillAndStroke(ctx, path: leftCat, fill: rgba(1, 1, 1, 0.20), stroke: accentDark, width: 4.4)
            fillAndStroke(ctx, path: rightCat, fill: rgba(1, 1, 1, 0.20), stroke: accentDark, width: 4.4)
            let bridge = CGMutablePath()
            bridge.move(to: CGPoint(x: 122, y: 118)); bridge.addLine(to: CGPoint(x: 134, y: 118))
            strokePath(ctx, path: bridge, color: accentDark, width: 4.0)

        case .pixelShades:
            // Crisp retro 8-bit deal-with-it shades
            ctx.saveGState()
            ctx.setFillColor(rgba(0.10, 0.12, 0.16, 0.96))
            ctx.fill(CGRect(x: 72, y: 112, width: 112, height: 8))
            ctx.fill(CGRect(x: 84, y: 120, width: 38, height: 10))
            ctx.fill(CGRect(x: 90, y: 130, width: 26, height: 6))
            ctx.fill(CGRect(x: 134, y: 120, width: 38, height: 10))
            ctx.fill(CGRect(x: 140, y: 130, width: 26, height: 6))
            ctx.setFillColor(rgba(1, 1, 1, 0.85))
            ctx.fill(CGRect(x: 90, y: 118, width: 6, height: 6))
            ctx.fill(CGRect(x: 96, y: 124, width: 6, height: 6))
            ctx.fill(CGRect(x: 140, y: 118, width: 6, height: 6))
            ctx.fill(CGRect(x: 146, y: 124, width: 6, height: 6))
            ctx.restoreGState()

        case .heartGlasses:
            drawMiniHeart(ctx, center: CGPoint(x: 103, y: 123), size: 36, fill: rgba(0.98, 0.56, 0.68, 0.34), stroke: rgba(0.86, 0.28, 0.42))
            drawMiniHeart(ctx, center: CGPoint(x: 153, y: 123), size: 36, fill: rgba(0.98, 0.56, 0.68, 0.34), stroke: rgba(0.86, 0.28, 0.42))
            let bridge = CGMutablePath()
            bridge.move(to: CGPoint(x: 121, y: 120)); bridge.addLine(to: CGPoint(x: 135, y: 120))
            strokePath(ctx, path: bridge, color: rgba(0.86, 0.28, 0.42), width: 3.8)
        }
    }

    // MARK: - Layer 6: Neckwear (8 Styles)

    nonisolated static func drawNeckwear(_ ctx: CGContext, neckwear: OctopusNeckwear, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
        let accent = cgColor(p.accent)
        let accentDark = cgColor(p.accentDark)

        switch neckwear {
        case .none:
            return

        case .bowtie:
            let leftWing = CGMutablePath()
            leftWing.move(to: CGPoint(x: 124, y: 172))
            leftWing.addCurve(to: CGPoint(x: 99, y: 159), control1: CGPoint(x: 114, y: 160), control2: CGPoint(x: 104, y: 157))
            leftWing.addCurve(to: CGPoint(x: 99, y: 185), control1: CGPoint(x: 94, y: 166), control2: CGPoint(x: 94, y: 178))
            leftWing.addCurve(to: CGPoint(x: 124, y: 172), control1: CGPoint(x: 105, y: 187), control2: CGPoint(x: 115, y: 180))
            leftWing.closeSubpath()

            let rightWing = CGMutablePath()
            rightWing.move(to: CGPoint(x: 132, y: 172))
            rightWing.addCurve(to: CGPoint(x: 157, y: 159), control1: CGPoint(x: 142, y: 160), control2: CGPoint(x: 152, y: 157))
            rightWing.addCurve(to: CGPoint(x: 157, y: 185), control1: CGPoint(x: 162, y: 166), control2: CGPoint(x: 162, y: 178))
            rightWing.addCurve(to: CGPoint(x: 132, y: 172), control1: CGPoint(x: 151, y: 187), control2: CGPoint(x: 141, y: 180))
            rightWing.closeSubpath()

            let knot = CGPath(roundedRect: CGRect(x: 120, y: 164, width: 16, height: 16), cornerWidth: 6, cornerHeight: 6, transform: nil)
            fillAndStroke(ctx, path: leftWing, fill: accent, stroke: accentDark, width: 4.2)
            fillAndStroke(ctx, path: rightWing, fill: accent, stroke: accentDark, width: 4.2)
            let creases = CGMutablePath()
            creases.move(to: CGPoint(x: 119, y: 172)); creases.addLine(to: CGPoint(x: 110, y: 172))
            creases.move(to: CGPoint(x: 137, y: 172)); creases.addLine(to: CGPoint(x: 146, y: 172))
            strokePath(ctx, path: creases, color: accentDark, width: 2.6)
            fillAndStroke(ctx, path: knot, fill: accent, stroke: accentDark, width: 4.2)

        case .tie:
            let blade = CGMutablePath()
            blade.move(to: CGPoint(x: 122, y: 175)); blade.addLine(to: CGPoint(x: 134, y: 175))
            blade.addLine(to: CGPoint(x: 138, y: 196)); blade.addLine(to: CGPoint(x: 128, y: 205)); blade.addLine(to: CGPoint(x: 118, y: 196))
            blade.closeSubpath()
            let knot = CGPath(roundedRect: CGRect(x: 121, y: 168, width: 14, height: 11), cornerWidth: 4, cornerHeight: 4, transform: nil)
            fillAndStroke(ctx, path: blade, fill: accent, stroke: ink, width: 4.0)
            fillAndStroke(ctx, path: knot, fill: accentDark, stroke: ink, width: 3.8)

        case .collar:
            let ring = CGPath(roundedRect: CGRect(x: 84, y: 168, width: 88, height: 14), cornerWidth: 7, cornerHeight: 7, transform: nil)
            fillAndStroke(ctx, path: ring, fill: accent, stroke: ink, width: 4.4)
            let ribs = CGMutablePath()
            for x in stride(from: 102.0, through: 154.0, by: 13.0) {
                ribs.move(to: CGPoint(x: x, y: 170)); ribs.addLine(to: CGPoint(x: x, y: 180))
            }
            strokePath(ctx, path: ribs, color: ink, width: 2.8)

        case .scarf:
            let tail = CGMutablePath()
            tail.move(to: CGPoint(x: 142, y: 178)); tail.addLine(to: CGPoint(x: 158, y: 178))
            tail.addLine(to: CGPoint(x: 163, y: 204)); tail.addLine(to: CGPoint(x: 146, y: 202))
            tail.closeSubpath()
            fillAndStroke(ctx, path: tail, fill: accent, stroke: ink, width: 4.2)
            let wrap = CGPath(roundedRect: CGRect(x: 82, y: 167, width: 92, height: 17), cornerWidth: 8, cornerHeight: 8, transform: nil)
            fillAndStroke(ctx, path: wrap, fill: accent, stroke: ink, width: 4.4)
            let stripe = CGMutablePath()
            stripe.move(to: CGPoint(x: 148, y: 194)); stripe.addLine(to: CGPoint(x: 160, y: 194))
            strokePath(ctx, path: stripe, color: rgba(1, 0.95, 0.78), width: 3.4)

        case .necklace:
            let beads: [(CGFloat, CGFloat)] = [
                (92, 173), (103, 178), (115, 181), (128, 182), (141, 181), (153, 178), (164, 173),
            ]
            for (bx, by) in beads {
                let pearl = CGPath(ellipseIn: CGRect(x: bx - 6, y: by - 6, width: 12, height: 12), transform: nil)
                fillAndStroke(ctx, path: pearl, fill: rgba(1.00, 0.98, 0.94), stroke: ink, width: 2.6)
            }

        case .cape:
            let claspStrap = CGMutablePath()
            claspStrap.move(to: CGPoint(x: 86, y: 172))
            claspStrap.addQuadCurve(to: CGPoint(x: 170, y: 172), control: CGPoint(x: 128, y: 182))
            strokePath(ctx, path: claspStrap, color: accentDark, width: 6.0)
            let clasp = CGPath(ellipseIn: CGRect(x: 120, y: 170, width: 16, height: 16), transform: nil)
            fillAndStroke(ctx, path: clasp, fill: rgba(1.00, 0.86, 0.36), stroke: accentDark, width: 3.2)

        case .bellCollar:
            let strap = CGPath(roundedRect: CGRect(x: 88, y: 169, width: 80, height: 11), cornerWidth: 5.5, cornerHeight: 5.5, transform: nil)
            fillAndStroke(ctx, path: strap, fill: rgba(0.92, 0.34, 0.36), stroke: ink, width: 3.8)
            let bell = CGPath(ellipseIn: CGRect(x: 119, y: 174, width: 18, height: 18), transform: nil)
            fillAndStroke(ctx, path: bell, fill: rgba(1.00, 0.85, 0.32), stroke: ink, width: 3.4)
            let slit = CGMutablePath()
            slit.move(to: CGPoint(x: 122, y: 184)); slit.addLine(to: CGPoint(x: 134, y: 184))
            strokePath(ctx, path: slit, color: ink, width: 2.4)
        }
    }

    // MARK: - Layer 7: Headwear (16 Styles)

    nonisolated static func drawHeadwear(_ ctx: CGContext, headwear: OctopusHeadwear, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
        let accent = cgColor(p.accent)
        let accentDark = cgColor(p.accentDark)

        switch headwear {
        case .none:
            return

        case .paperPlane:
            let wing = CGMutablePath()
            wing.move(to: CGPoint(x: 114, y: 50)); wing.addLine(to: CGPoint(x: 174, y: 34))
            wing.addLine(to: CGPoint(x: 158, y: 80)); wing.addLine(to: CGPoint(x: 140, y: 66))
            wing.addLine(to: CGPoint(x: 132, y: 78)); wing.addLine(to: CGPoint(x: 129, y: 60))
            wing.closeSubpath()
            fillLinearGradient(ctx, path: wing, top: rgba(1.00, 0.78, 0.44), bottom: accent, start: CGPoint(x: 114, y: 34), end: CGPoint(x: 174, y: 80))
            strokePath(ctx, path: wing, color: accentDark, width: 4.5)
            let crease = CGMutablePath()
            crease.move(to: CGPoint(x: 174, y: 34)); crease.addLine(to: CGPoint(x: 129, y: 60))
            crease.move(to: CGPoint(x: 174, y: 34)); crease.addLine(to: CGPoint(x: 140, y: 66))
            strokePath(ctx, path: crease, color: accentDark, width: 3.4)
            drawMiniStar(ctx, center: CGPoint(x: 154, y: 58), radius: 5.5, fill: accentDark, stroke: nil)

        case .hardHat:
            ctx.saveGState()
            ctx.translateBy(x: 148, y: 60)
            ctx.rotate(by: 0.15)
            let dome = CGMutablePath()
            dome.move(to: CGPoint(x: -44, y: 12))
            dome.addCurve(to: CGPoint(x: 44, y: 12), control1: CGPoint(x: -42, y: -42), control2: CGPoint(x: 42, y: -42))
            dome.closeSubpath()
            fillLinearGradient(ctx, path: dome, top: rgba(1.00, 0.78, 0.40), bottom: accent, start: CGPoint(x: 0, y: -32), end: CGPoint(x: 0, y: 16))
            strokePath(ctx, path: dome, color: accentDark, width: 4.8)
            let ridge = CGPath(roundedRect: CGRect(x: -10, y: -31, width: 20, height: 38), cornerWidth: 7, cornerHeight: 7, transform: nil)
            fillAndStroke(ctx, path: ridge, fill: rgba(1.00, 0.74, 0.35), stroke: accentDark, width: 3.8)
            let brim = CGPath(roundedRect: CGRect(x: -50, y: 6, width: 100, height: 14), cornerWidth: 7, cornerHeight: 7, transform: nil)
            fillAndStroke(ctx, path: brim, fill: accent, stroke: accentDark, width: 4.6)
            ctx.restoreGState()

        case .safariHat:
            ctx.saveGState()
            ctx.translateBy(x: 148, y: 66)
            ctx.rotate(by: 0.14)
            let brim = CGPath(ellipseIn: CGRect(x: -56, y: -2, width: 112, height: 24), transform: nil)
            fillAndStroke(ctx, path: brim, fill: accent, stroke: accentDark, width: 4.6)
            let crown = CGMutablePath()
            crown.move(to: CGPoint(x: -34, y: 8))
            crown.addCurve(to: CGPoint(x: 34, y: 8), control1: CGPoint(x: -32, y: -38), control2: CGPoint(x: 32, y: -38))
            crown.closeSubpath()
            fillLinearGradient(ctx, path: crown, top: rgba(1.00, 0.76, 0.42), bottom: accent, start: CGPoint(x: 0, y: -30), end: CGPoint(x: 0, y: 10))
            strokePath(ctx, path: crown, color: accentDark, width: 4.6)
            let band = CGPath(roundedRect: CGRect(x: -34, y: -5, width: 68, height: 11), cornerWidth: 4, cornerHeight: 4, transform: nil)
            fillAndStroke(ctx, path: band, fill: rgba(0.22, 0.52, 0.56), stroke: ink, width: 3.4)
            ctx.restoreGState()

        case .mailCap:
            let capTop = CGMutablePath()
            capTop.move(to: CGPoint(x: 92, y: 68))
            capTop.addCurve(to: CGPoint(x: 164, y: 68), control1: CGPoint(x: 84, y: 30), control2: CGPoint(x: 172, y: 30))
            capTop.closeSubpath()
            fillAndStroke(ctx, path: capTop, fill: rgba(0.32, 0.74, 0.75), stroke: ink, width: 4.8)
            let band = CGPath(roundedRect: CGRect(x: 94, y: 60, width: 68, height: 11), cornerWidth: 4, cornerHeight: 4, transform: nil)
            fillAndStroke(ctx, path: band, fill: accent, stroke: ink, width: 3.8)
            let visor = CGPath(ellipseIn: CGRect(x: 92, y: 66, width: 62, height: 16), transform: nil)
            fillAndStroke(ctx, path: visor, fill: rgba(0.20, 0.48, 0.52), stroke: ink, width: 4.2)
            let badge = CGPath(ellipseIn: CGRect(x: 121, y: 46, width: 14, height: 14), transform: nil)
            fillAndStroke(ctx, path: badge, fill: rgba(1.00, 0.80, 0.35), stroke: accentDark, width: 2.8)
            let miniPlane = CGMutablePath()
            miniPlane.move(to: CGPoint(x: 152, y: 58)); miniPlane.addLine(to: CGPoint(x: 186, y: 44))
            miniPlane.addLine(to: CGPoint(x: 174, y: 74)); miniPlane.addLine(to: CGPoint(x: 162, y: 65))
            miniPlane.closeSubpath()
            fillAndStroke(ctx, path: miniPlane, fill: accent, stroke: accentDark, width: 3.2)

        case .gradCap:
            ctx.saveGState()
            ctx.translateBy(x: 146, y: 64)
            ctx.rotate(by: 0.14)
            let base = CGPath(roundedRect: CGRect(x: -30, y: -4, width: 60, height: 20), cornerWidth: 8, cornerHeight: 8, transform: nil)
            fillAndStroke(ctx, path: base, fill: rgba(0.22, 0.48, 0.54), stroke: ink, width: 4.4)
            let board = CGMutablePath()
            board.move(to: CGPoint(x: 0, y: -28)); board.addLine(to: CGPoint(x: 52, y: -8))
            board.addLine(to: CGPoint(x: 0, y: 10)); board.addLine(to: CGPoint(x: -52, y: -8))
            board.closeSubpath()
            fillAndStroke(ctx, path: board, fill: rgba(0.26, 0.56, 0.62), stroke: ink, width: 4.6)
            let tasselCord = CGMutablePath()
            tasselCord.move(to: CGPoint(x: 0, y: -9)); tasselCord.addQuadCurve(to: CGPoint(x: 42, y: 14), control: CGPoint(x: 38, y: -4))
            strokePath(ctx, path: tasselCord, color: accent, width: 3.8)
            let tasselTip = CGPath(roundedRect: CGRect(x: 36, y: 12, width: 11, height: 16), cornerWidth: 4, cornerHeight: 4, transform: nil)
            fillAndStroke(ctx, path: tasselTip, fill: accent, stroke: accentDark, width: 3.0)
            ctx.restoreGState()

        case .wizardHat:
            ctx.saveGState()
            ctx.translateBy(x: 146, y: 68)
            ctx.rotate(by: 0.16)
            let brim = CGPath(ellipseIn: CGRect(x: -52, y: -6, width: 104, height: 22), transform: nil)
            fillAndStroke(ctx, path: brim, fill: accent, stroke: accentDark, width: 4.6)
            let cone = CGMutablePath()
            cone.move(to: CGPoint(x: -34, y: 4))
            cone.addCurve(to: CGPoint(x: 12, y: -54), control1: CGPoint(x: -24, y: -24), control2: CGPoint(x: -6, y: -46))
            cone.addCurve(to: CGPoint(x: 34, y: -38), control1: CGPoint(x: 24, y: -56), control2: CGPoint(x: 32, y: -46))
            cone.addCurve(to: CGPoint(x: 34, y: 4), control1: CGPoint(x: 22, y: -30), control2: CGPoint(x: 26, y: -14))
            cone.closeSubpath()
            fillLinearGradient(ctx, path: cone, top: rgba(1.00, 0.78, 0.40), bottom: accent, start: CGPoint(x: 0, y: -54), end: CGPoint(x: 0, y: 6))
            strokePath(ctx, path: cone, color: accentDark, width: 4.6)
            drawMiniStar(ctx, center: CGPoint(x: 2, y: -14), radius: 9.0, fill: rgba(1.00, 0.88, 0.36), stroke: accentDark)
            ctx.restoreGState()

        case .headphones:
            let leftOuter = CGPath(roundedRect: CGRect(x: 50, y: 102, width: 14, height: 36), cornerWidth: 7, cornerHeight: 7, transform: nil)
            let leftPad = CGPath(roundedRect: CGRect(x: 58, y: 98, width: 14, height: 44), cornerWidth: 7, cornerHeight: 7, transform: nil)
            fillAndStroke(ctx, path: leftOuter, fill: accent, stroke: ink, width: 4.2)
            fillAndStroke(ctx, path: leftPad, fill: rgba(0.24, 0.50, 0.56), stroke: ink, width: 4.4)

            let rightOuter = CGPath(roundedRect: CGRect(x: 192, y: 102, width: 14, height: 36), cornerWidth: 7, cornerHeight: 7, transform: nil)
            let rightPad = CGPath(roundedRect: CGRect(x: 184, y: 98, width: 14, height: 44), cornerWidth: 7, cornerHeight: 7, transform: nil)
            fillAndStroke(ctx, path: rightOuter, fill: accent, stroke: ink, width: 4.2)
            fillAndStroke(ctx, path: rightPad, fill: rgba(0.24, 0.50, 0.56), stroke: ink, width: 4.4)

        case .antenna:
            let stem = CGMutablePath()
            stem.move(to: CGPoint(x: 152, y: 74)); stem.addQuadCurve(to: CGPoint(x: 164, y: 40), control: CGPoint(x: 154, y: 54))
            strokePath(ctx, path: stem, color: ink, width: 5.0)
            let base = CGPath(ellipseIn: CGRect(x: 141, y: 67, width: 22, height: 12), transform: nil)
            fillAndStroke(ctx, path: base, fill: accent, stroke: ink, width: 4.0)
            drawMiniStar(ctx, center: CGPoint(x: 166, y: 36), radius: 14.0, fill: accent, stroke: ink)

        case .crown:
            let crown = CGMutablePath()
            crown.move(to: CGPoint(x: 98, y: 76)); crown.addLine(to: CGPoint(x: 92, y: 44))
            crown.addLine(to: CGPoint(x: 112, y: 58)); crown.addLine(to: CGPoint(x: 128, y: 38))
            crown.addLine(to: CGPoint(x: 144, y: 58)); crown.addLine(to: CGPoint(x: 164, y: 44))
            crown.addLine(to: CGPoint(x: 158, y: 76)); crown.closeSubpath()
            fillLinearGradient(ctx, path: crown, top: rgba(1.00, 0.90, 0.42), bottom: accent, start: CGPoint(x: 128, y: 38), end: CGPoint(x: 128, y: 76))
            strokePath(ctx, path: crown, color: accentDark, width: 4.6)
            let gem = CGPath(ellipseIn: CGRect(x: 123, y: 58, width: 10, height: 10), transform: nil)
            fillAndStroke(ctx, path: gem, fill: rgba(0.45, 0.88, 0.84), stroke: accentDark, width: 2.2)

        case .beret:
            ctx.saveGState()
            ctx.translateBy(x: 144, y: 66)
            ctx.rotate(by: 0.14)
            let nub = CGMutablePath()
            nub.move(to: CGPoint(x: 0, y: -22)); nub.addLine(to: CGPoint(x: 4, y: -32))
            strokePath(ctx, path: nub, color: ink, width: 4.8)
            let puff = CGPath(ellipseIn: CGRect(x: -44, y: -24, width: 88, height: 34), transform: nil)
            fillAndStroke(ctx, path: puff, fill: rgba(0.90, 0.36, 0.42), stroke: ink, width: 4.6)
            let rim = CGPath(roundedRect: CGRect(x: -36, y: 2, width: 72, height: 10), cornerWidth: 5, cornerHeight: 5, transform: nil)
            fillAndStroke(ctx, path: rim, fill: rgba(0.74, 0.24, 0.30), stroke: ink, width: 3.8)
            ctx.restoreGState()

        case .chefHat:
            let base = CGPath(roundedRect: CGRect(x: 92, y: 54, width: 72, height: 22), cornerWidth: 6, cornerHeight: 6, transform: nil)
            let puffL = CGPath(ellipseIn: CGRect(x: 80, y: 30, width: 38, height: 36), transform: nil)
            let puffC = CGPath(ellipseIn: CGRect(x: 105, y: 20, width: 46, height: 42), transform: nil)
            let puffR = CGPath(ellipseIn: CGRect(x: 138, y: 30, width: 38, height: 36), transform: nil)
            for pth in [puffL, puffR, puffC, base] {
                fillAndStroke(ctx, path: pth, fill: rgba(0.99, 0.99, 0.97), stroke: ink, width: 4.4)
            }
            ctx.saveGState()
            ctx.setFillColor(rgba(0.99, 0.99, 0.97))
            ctx.fill(CGRect(x: 95, y: 42, width: 66, height: 20))
            ctx.restoreGState()

        case .hairBow:
            ctx.saveGState()
            ctx.translateBy(x: 158, y: 74)
            ctx.rotate(by: 0.34)
            let lLoop = CGPath(ellipseIn: CGRect(x: -28, y: -14, width: 28, height: 24), transform: nil)
            let rLoop = CGPath(ellipseIn: CGRect(x: 0, y: -14, width: 28, height: 24), transform: nil)
            let center = CGPath(ellipseIn: CGRect(x: -8, y: -8, width: 16, height: 16), transform: nil)
            fillAndStroke(ctx, path: lLoop, fill: rgba(0.98, 0.45, 0.56), stroke: ink, width: 4.0)
            fillAndStroke(ctx, path: rLoop, fill: rgba(0.98, 0.45, 0.56), stroke: ink, width: 4.0)
            fillAndStroke(ctx, path: center, fill: rgba(1.00, 0.64, 0.72), stroke: ink, width: 3.8)
            ctx.restoreGState()

        case .sprout:
            let stem = CGMutablePath()
            stem.move(to: CGPoint(x: 128, y: 74)); stem.addQuadCurve(to: CGPoint(x: 128, y: 46), control: CGPoint(x: 124, y: 60))
            strokePath(ctx, path: stem, color: rgba(0.24, 0.58, 0.28), width: 5.0)
            let leafL = CGMutablePath()
            leafL.move(to: CGPoint(x: 128, y: 52))
            leafL.addCurve(to: CGPoint(x: 98, y: 38), control1: CGPoint(x: 112, y: 36), control2: CGPoint(x: 102, y: 34))
            leafL.addCurve(to: CGPoint(x: 128, y: 52), control1: CGPoint(x: 102, y: 54), control2: CGPoint(x: 116, y: 56))
            leafL.closeSubpath()
            let leafR = CGMutablePath()
            leafR.move(to: CGPoint(x: 128, y: 52))
            leafR.addCurve(to: CGPoint(x: 158, y: 36), control1: CGPoint(x: 144, y: 34), control2: CGPoint(x: 154, y: 32))
            leafR.addCurve(to: CGPoint(x: 128, y: 52), control1: CGPoint(x: 154, y: 52), control2: CGPoint(x: 140, y: 56))
            leafR.closeSubpath()
            fillAndStroke(ctx, path: leafL, fill: rgba(0.48, 0.84, 0.42), stroke: ink, width: 4.0)
            fillAndStroke(ctx, path: leafR, fill: rgba(0.58, 0.89, 0.46), stroke: ink, width: 4.0)

        case .pirateHat:
            let hat = CGMutablePath()
            hat.move(to: CGPoint(x: 78, y: 72))
            hat.addCurve(to: CGPoint(x: 128, y: 32), control1: CGPoint(x: 84, y: 44), control2: CGPoint(x: 108, y: 32))
            hat.addCurve(to: CGPoint(x: 178, y: 72), control1: CGPoint(x: 148, y: 32), control2: CGPoint(x: 172, y: 44))
            hat.addQuadCurve(to: CGPoint(x: 78, y: 72), control: CGPoint(x: 128, y: 64))
            hat.closeSubpath()
            fillAndStroke(ctx, path: hat, fill: rgba(0.16, 0.20, 0.26), stroke: ink, width: 4.6)
            // Gold trim + tiny cross emblem
            let skull = CGPath(ellipseIn: CGRect(x: 121, y: 46, width: 14, height: 14), transform: nil)
            fillAndStroke(ctx, path: skull, fill: rgba(1.00, 0.96, 0.86), stroke: ink, width: 2.2)
            let trim = CGMutablePath()
            trim.move(to: CGPoint(x: 82, y: 68)); trim.addQuadCurve(to: CGPoint(x: 174, y: 68), control: CGPoint(x: 128, y: 61))
            strokePath(ctx, path: trim, color: rgba(0.98, 0.78, 0.30), width: 3.4)

        case .beanie:
            let pom = CGPath(ellipseIn: CGRect(x: 117, y: 24, width: 22, height: 22), transform: nil)
            fillAndStroke(ctx, path: pom, fill: accent, stroke: ink, width: 4.2)
            let knit = CGMutablePath()
            knit.move(to: CGPoint(x: 82, y: 72))
            knit.addCurve(to: CGPoint(x: 174, y: 72), control1: CGPoint(x: 84, y: 30), control2: CGPoint(x: 172, y: 30))
            knit.closeSubpath()
            fillAndStroke(ctx, path: knit, fill: rgba(0.92, 0.44, 0.40), stroke: ink, width: 4.6)
            let cuff = CGPath(roundedRect: CGRect(x: 78, y: 64, width: 100, height: 15), cornerWidth: 7, cornerHeight: 7, transform: nil)
            fillAndStroke(ctx, path: cuff, fill: accent, stroke: ink, width: 4.4)
            let ribs = CGMutablePath()
            for rx in stride(from: 94.0, through: 162.0, by: 17.0) {
                ribs.move(to: CGPoint(x: rx, y: 66)); ribs.addLine(to: CGPoint(x: rx, y: 77))
            }
            strokePath(ctx, path: ribs, color: accentDark, width: 2.6)
        }
    }
}
