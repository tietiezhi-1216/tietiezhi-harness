import AppKit
import CoreGraphics
import Foundation
import TietiezhiHarnessCore

/// Pure CoreGraphics layered vector compositor for the modular Tietiezhi Octopus Squad.
/// Renders 11-dimension layered kawaii octopus combinations with custom color-wheel support
/// on a canonical 256×256 top-down canvas.
public enum OctopusAvatarRenderer {
    @MainActor
    private static var cache: [String: NSImage] = [:]

    @MainActor
    public static func image(for recipe: OctopusAvatarRecipe, pointSize: CGFloat) -> NSImage {
        let pixelSize = max(32, min(512, Int(ceil(pointSize * 2.0))))
        let key = "\(recipe.encodedID)@\(pixelSize)"
        if let cached = cache[key] {
            return cached
        }
        if cache.count > 600 {
            cache.removeAll(keepingCapacity: true)
        }
        guard let cg = renderCGImage(for: recipe, pixelSize: pixelSize) else {
            return NSImage(size: NSSize(width: pointSize, height: pointSize))
        }
        let img = NSImage(cgImage: cg, size: NSSize(width: pointSize, height: pointSize))
        img.isTemplate = false
        cache[key] = img
        return img
    }

    public nonisolated static func renderCGImage(for recipe: OctopusAvatarRecipe, pixelSize: Int = 256) -> CGImage? {
        let size = max(32, pixelSize)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high

        // Canonical 256x256 top-down coordinate system
        let scale = CGFloat(size) / 256.0
        ctx.translateBy(x: 0, y: CGFloat(size))
        ctx.scaleBy(x: scale, y: -scale)

        let p = recipe.bodyTone.palette
        let ink = cgColor(p.outline)
        let strokeW: CGFloat = 6.2

        // Layer -1: Backdrop
        drawBackdrop(ctx, backdrop: recipe.backdrop, palette: p, ink: ink)

        // Layer 0: Back accessories (headphones arch, flowing cape silhouette)
        drawBackAccessories(ctx, recipe: recipe, palette: p, ink: ink, strokeW: strokeW)

        // Layer 1: Raised side arms + outer bottom legs
        drawTentacles(ctx, palette: p, ink: ink, strokeW: strokeW)

        // Layer 2: Rounded-square sticky-note head + clipped body pattern + curled corner
        drawHead(ctx, pattern: recipe.pattern, palette: p, ink: ink, strokeW: strokeW)

        // Layer 3: Front 2 stubby overlapping bottom tentacles
        drawFrontTentacles(ctx, palette: p, ink: ink, strokeW: strokeW)

        // Layer 4: Cheeks + Face expression
        drawCheeks(ctx, style: recipe.cheekStyle, palette: p, ink: ink)
        drawExpression(ctx, expression: recipe.expression, palette: p, ink: ink)

        // Layer 5: Eyewear
        drawEyewear(ctx, eyewear: recipe.eyewear, palette: p, ink: ink)

        // Layer 6: Neckwear
        drawNeckwear(ctx, neckwear: recipe.neckwear, palette: p, ink: ink, strokeW: strokeW)

        // Layer 7: Headwear
        drawHeadwear(ctx, headwear: recipe.headwear, palette: p, ink: ink, strokeW: strokeW)

        // Layer 8: Left & right tentacle props
        drawLeftProp(ctx, prop: recipe.leftProp, palette: p, ink: ink)
        drawRightProp(ctx, prop: recipe.rightProp, palette: p, ink: ink)

        // Layer 9: Foreground aura / floating mood effect
        drawAura(ctx, aura: recipe.aura, palette: p, ink: ink)

        return ctx.makeImage()
    }

    // MARK: - Color & Geometry Helpers

    nonisolated static func cgColor(_ rgb: OctopusPaletteRGB, alpha: CGFloat = 1.0) -> CGColor {
        CGColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: alpha)
    }

    nonisolated static func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    nonisolated static func fillLinearGradient(
        _ ctx: CGContext,
        path: CGPath,
        top: CGColor,
        bottom: CGColor,
        start: CGPoint,
        end: CGPoint
    ) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        if let grad = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [top, bottom] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        ctx.restoreGState()
    }

    nonisolated static func strokePath(_ ctx: CGContext, path: CGPath, color: CGColor, width: CGFloat) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    nonisolated static func fillAndStroke(
        _ ctx: CGContext,
        path: CGPath,
        fill: CGColor,
        stroke: CGColor,
        width: CGFloat
    ) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(fill)
        ctx.fillPath()
        ctx.restoreGState()
        strokePath(ctx, path: path, color: stroke, width: width)
    }

    nonisolated static func drawMiniStar(_ ctx: CGContext, center: CGPoint, radius: CGFloat, fill: CGColor, stroke: CGColor?) {
        let star = CGMutablePath()
        let innerRadius = radius * 0.48
        for i in 0..<10 {
            let angle = CGFloat(i) * (.pi / 5.0) - (.pi / 2.0)
            let r = (i % 2 == 0) ? radius : innerRadius
            let pt = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
            if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
        }
        star.closeSubpath()
        ctx.saveGState()
        ctx.addPath(star)
        ctx.setFillColor(fill)
        ctx.fillPath()
        ctx.restoreGState()
        if let stroke {
            strokePath(ctx, path: star, color: stroke, width: max(2.0, radius * 0.22))
        }
    }

    nonisolated static func drawMiniHeart(_ ctx: CGContext, center: CGPoint, size: CGFloat, fill: CGColor, stroke: CGColor?) {
        let w = size
        let h = size
        let x = center.x
        let y = center.y
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x, y: y + h * 0.44))
        path.addCurve(
            to: CGPoint(x: x - w * 0.50, y: y - h * 0.12),
            control1: CGPoint(x: x - w * 0.32, y: y + h * 0.26),
            control2: CGPoint(x: x - w * 0.50, y: y + h * 0.08)
        )
        path.addCurve(
            to: CGPoint(x: x, y: y - h * 0.22),
            control1: CGPoint(x: x - w * 0.50, y: y - h * 0.42),
            control2: CGPoint(x: x - w * 0.10, y: y - h * 0.44)
        )
        path.addCurve(
            to: CGPoint(x: x + w * 0.50, y: y - h * 0.12),
            control1: CGPoint(x: x + w * 0.10, y: y - h * 0.44),
            control2: CGPoint(x: x + w * 0.50, y: y - h * 0.42)
        )
        path.addCurve(
            to: CGPoint(x: x, y: y + h * 0.44),
            control1: CGPoint(x: x + w * 0.50, y: y + h * 0.08),
            control2: CGPoint(x: x + w * 0.32, y: y + h * 0.26)
        )
        path.closeSubpath()
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(fill)
        ctx.fillPath()
        ctx.restoreGState()
        if let stroke {
            strokePath(ctx, path: path, color: stroke, width: max(1.8, size * 0.12))
        }
    }

    nonisolated static func drawFourPointSparkle(_ ctx: CGContext, center: CGPoint, radius: CGFloat, fill: CGColor) {
        let p = CGMutablePath()
        let x = center.x, y = center.y, r = radius, k = radius * 0.24
        p.move(to: CGPoint(x: x, y: y - r))
        p.addQuadCurve(to: CGPoint(x: x + r, y: y), control: CGPoint(x: x + k, y: y - k))
        p.addQuadCurve(to: CGPoint(x: x, y: y + r), control: CGPoint(x: x + k, y: y + k))
        p.addQuadCurve(to: CGPoint(x: x - r, y: y), control: CGPoint(x: x - k, y: y + k))
        p.addQuadCurve(to: CGPoint(x: x, y: y - r), control: CGPoint(x: x - k, y: y - k))
        p.closeSubpath()
        ctx.saveGState()
        ctx.addPath(p)
        ctx.setFillColor(fill)
        ctx.fillPath()
        ctx.restoreGState()
    }

    // MARK: - Layer -1: Backdrops

    nonisolated static func drawBackdrop(_ ctx: CGContext, backdrop: OctopusBackdrop, palette p: OctopusColorPalette, ink: CGColor) {
        switch backdrop {
        case .none:
            return

        case .softCircle:
            let circle = CGPath(ellipseIn: CGRect(x: 16, y: 16, width: 224, height: 224), transform: nil)
            fillLinearGradient(
                ctx, path: circle,
                top: cgColor(p.foldHighlight, alpha: 0.45),
                bottom: cgColor(p.bottom, alpha: 0.28),
                start: CGPoint(x: 128, y: 16), end: CGPoint(x: 128, y: 240)
            )
            strokePath(ctx, path: circle, color: cgColor(p.outline, alpha: 0.25), width: 3.0)

        case .squircleBadge:
            let rect = CGPath(roundedRect: CGRect(x: 16, y: 16, width: 224, height: 224), cornerWidth: 52, cornerHeight: 52, transform: nil)
            fillLinearGradient(
                ctx, path: rect,
                top: cgColor(p.foldHighlight, alpha: 0.50),
                bottom: cgColor(p.top, alpha: 0.34),
                start: CGPoint(x: 128, y: 16), end: CGPoint(x: 128, y: 240)
            )
            strokePath(ctx, path: rect, color: cgColor(p.outline, alpha: 0.32), width: 3.6)

        case .haloRing:
            let outer = CGPath(ellipseIn: CGRect(x: 18, y: 18, width: 220, height: 220), transform: nil)
            strokePath(ctx, path: outer, color: cgColor(p.accent, alpha: 0.55), width: 10.0)
            let mid = CGPath(ellipseIn: CGRect(x: 28, y: 28, width: 200, height: 200), transform: nil)
            strokePath(ctx, path: mid, color: cgColor(p.top, alpha: 0.55), width: 6.0)

        case .bubbles:
            let bg = CGPath(ellipseIn: CGRect(x: 18, y: 18, width: 220, height: 220), transform: nil)
            fillLinearGradient(ctx, path: bg, top: rgba(0.64, 0.90, 0.98, 0.38), bottom: rgba(0.28, 0.66, 0.88, 0.34), start: CGPoint(x: 128, y: 18), end: CGPoint(x: 128, y: 238))
            let spots: [(CGFloat, CGFloat, CGFloat)] = [(48, 54, 15), (204, 62, 12), (42, 188, 11), (210, 186, 16), (76, 36, 8), (192, 212, 9)]
            for (bx, by, br) in spots {
                let b = CGPath(ellipseIn: CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2), transform: nil)
                fillAndStroke(ctx, path: b, fill: rgba(1, 1, 1, 0.30), stroke: rgba(1, 1, 1, 0.60), width: 2.0)
            }

        case .starfield:
            let disc = CGPath(ellipseIn: CGRect(x: 16, y: 16, width: 224, height: 224), transform: nil)
            fillLinearGradient(ctx, path: disc, top: rgba(0.14, 0.16, 0.32, 0.92), bottom: rgba(0.24, 0.20, 0.44, 0.92), start: CGPoint(x: 128, y: 16), end: CGPoint(x: 128, y: 240))
            let stars: [(CGFloat, CGFloat, CGFloat)] = [(56, 56, 8), (200, 52, 9), (44, 178, 7), (212, 174, 8), (82, 34, 5), (178, 216, 6)]
            for (sx, sy, sr) in stars {
                drawFourPointSparkle(ctx, center: CGPoint(x: sx, y: sy), radius: sr, fill: rgba(1.00, 0.92, 0.56, 0.90))
            }

        case .gridPaper:
            let card = CGPath(roundedRect: CGRect(x: 18, y: 18, width: 220, height: 220), cornerWidth: 38, cornerHeight: 38, transform: nil)
            ctx.saveGState()
            ctx.addPath(card)
            ctx.setFillColor(rgba(0.99, 0.97, 0.89, 0.94))
            ctx.fillPath()
            ctx.addPath(card)
            ctx.clip()
            let grid = CGMutablePath()
            for v in stride(from: 36.0, through: 220.0, by: 22.0) {
                grid.move(to: CGPoint(x: v, y: 18)); grid.addLine(to: CGPoint(x: v, y: 238))
                grid.move(to: CGPoint(x: 18, y: v)); grid.addLine(to: CGPoint(x: 238, y: v))
            }
            strokePath(ctx, path: grid, color: rgba(0.55, 0.72, 0.82, 0.28), width: 1.5)
            ctx.restoreGState()
            strokePath(ctx, path: card, color: rgba(0.75, 0.68, 0.52, 0.45), width: 3.0)

        case .sunsetDisc:
            let disc = CGPath(ellipseIn: CGRect(x: 16, y: 16, width: 224, height: 224), transform: nil)
            fillLinearGradient(
                ctx, path: disc,
                top: rgba(1.00, 0.84, 0.54, 0.88),
                bottom: rgba(0.96, 0.50, 0.58, 0.85),
                start: CGPoint(x: 128, y: 16), end: CGPoint(x: 128, y: 240)
            )
        }
    }

    // MARK: - Layer 0: Back Accessories

    nonisolated static func drawBackAccessories(_ ctx: CGContext, recipe: OctopusAvatarRecipe, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
        if recipe.neckwear == .cape {
            let cloak = CGMutablePath()
            cloak.move(to: CGPoint(x: 82, y: 166))
            cloak.addLine(to: CGPoint(x: 174, y: 166))
            cloak.addCurve(to: CGPoint(x: 218, y: 228), control1: CGPoint(x: 198, y: 184), control2: CGPoint(x: 212, y: 206))
            cloak.addQuadCurve(to: CGPoint(x: 38, y: 228), control: CGPoint(x: 128, y: 240))
            cloak.addCurve(to: CGPoint(x: 82, y: 166), control1: CGPoint(x: 44, y: 206), control2: CGPoint(x: 58, y: 184))
            cloak.closeSubpath()
            fillLinearGradient(
                ctx, path: cloak,
                top: cgColor(p.accent),
                bottom: cgColor(p.accentDark),
                start: CGPoint(x: 128, y: 166), end: CGPoint(x: 128, y: 236)
            )
            strokePath(ctx, path: cloak, color: ink, width: 4.8)
        }

        if recipe.headwear == .headphones {
            let band = CGMutablePath()
            band.move(to: CGPoint(x: 62, y: 118))
            band.addCurve(to: CGPoint(x: 194, y: 118), control1: CGPoint(x: 56, y: 26), control2: CGPoint(x: 200, y: 26))
            strokePath(ctx, path: band, color: ink, width: 17)
            strokePath(ctx, path: band, color: rgba(0.28, 0.56, 0.62), width: 9)
        }
    }

    // MARK: - Layer 1 & 3: Brand-Logo 6-Tentacle Octopus Silhouette

    nonisolated static func drawTentacles(_ ctx: CGContext, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
        let topC = cgColor(p.top)
        let botC = cgColor(p.bottom)
        let shadeC = cgColor(p.shade)

        // Back-layer outer resting feet (deeper gradient for crisp 3D separation from front curled tentacles)
        let outerLeft = CGMutablePath()
        outerLeft.move(to: CGPoint(x: 96, y: 174))
        outerLeft.addCurve(to: CGPoint(x: 40, y: 200), control1: CGPoint(x: 76, y: 182), control2: CGPoint(x: 52, y: 188))
        outerLeft.addCurve(to: CGPoint(x: 46, y: 224), control1: CGPoint(x: 28, y: 208), control2: CGPoint(x: 34, y: 223))
        outerLeft.addCurve(to: CGPoint(x: 96, y: 204), control1: CGPoint(x: 62, y: 224), control2: CGPoint(x: 80, y: 214))
        outerLeft.closeSubpath()

        let outerRight = CGMutablePath()
        outerRight.move(to: CGPoint(x: 160, y: 174))
        outerRight.addCurve(to: CGPoint(x: 216, y: 200), control1: CGPoint(x: 180, y: 182), control2: CGPoint(x: 204, y: 188))
        outerRight.addCurve(to: CGPoint(x: 210, y: 224), control1: CGPoint(x: 228, y: 208), control2: CGPoint(x: 222, y: 223))
        outerRight.addCurve(to: CGPoint(x: 160, y: 204), control1: CGPoint(x: 194, y: 224), control2: CGPoint(x: 176, y: 214))
        outerRight.closeSubpath()

        for path in [outerLeft, outerRight] {
            fillLinearGradient(ctx, path: path, top: botC, bottom: shadeC, start: CGPoint(x: 128, y: 176), end: CGPoint(x: 128, y: 226))
            strokePath(ctx, path: path, color: ink, width: strokeW)
        }

        // Soft glossy highlight ticks on the outer resting feet
        let outerHighlight = CGMutablePath()
        outerHighlight.move(to: CGPoint(x: 42, y: 209))
        outerHighlight.addQuadCurve(to: CGPoint(x: 64, y: 196), control: CGPoint(x: 50, y: 199))
        outerHighlight.move(to: CGPoint(x: 214, y: 209))
        outerHighlight.addQuadCurve(to: CGPoint(x: 192, y: 196), control: CGPoint(x: 206, y: 199))
        strokePath(ctx, path: outerHighlight, color: rgba(1, 1, 1, 0.24), width: 3.0)

        // Graceful sweeping raised arms dipping beneath cheeks and curling UP to hold left/right props
        let leftArm = CGMutablePath()
        leftArm.move(to: CGPoint(x: 84, y: 150))
        leftArm.addCurve(to: CGPoint(x: 36, y: 134), control1: CGPoint(x: 64, y: 174), control2: CGPoint(x: 48, y: 162))
        leftArm.addCurve(to: CGPoint(x: 24, y: 144), control1: CGPoint(x: 30, y: 128), control2: CGPoint(x: 21, y: 134))
        leftArm.addCurve(to: CGPoint(x: 98, y: 170), control1: CGPoint(x: 34, y: 184), control2: CGPoint(x: 72, y: 196))
        leftArm.closeSubpath()

        let rightArm = CGMutablePath()
        rightArm.move(to: CGPoint(x: 172, y: 150))
        rightArm.addCurve(to: CGPoint(x: 220, y: 134), control1: CGPoint(x: 192, y: 174), control2: CGPoint(x: 208, y: 162))
        rightArm.addCurve(to: CGPoint(x: 232, y: 144), control1: CGPoint(x: 226, y: 128), control2: CGPoint(x: 235, y: 134))
        rightArm.addCurve(to: CGPoint(x: 158, y: 170), control1: CGPoint(x: 222, y: 184), control2: CGPoint(x: 184, y: 196))
        rightArm.closeSubpath()

        for path in [leftArm, rightArm] {
            fillLinearGradient(ctx, path: path, top: topC, bottom: botC, start: CGPoint(x: 128, y: 130), end: CGPoint(x: 128, y: 196))
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            // Subtle bottom underside shade inside arms
            ctx.setFillColor(cgColor(p.shade, alpha: 0.22))
            ctx.fill(CGRect(x: 20, y: 172, width: 216, height: 28))
            ctx.restoreGState()
            strokePath(ctx, path: path, color: ink, width: strokeW)
        }

        // Bright specular ribbon inside the raised arms
        let armHighlight = CGMutablePath()
        armHighlight.move(to: CGPoint(x: 34, y: 146))
        armHighlight.addQuadCurve(to: CGPoint(x: 74, y: 173), control: CGPoint(x: 48, y: 172))
        armHighlight.move(to: CGPoint(x: 222, y: 146))
        armHighlight.addQuadCurve(to: CGPoint(x: 182, y: 173), control: CGPoint(x: 208, y: 172))
        strokePath(ctx, path: armHighlight, color: rgba(1, 1, 1, 0.28), width: 3.0)

        // Seamless body skirt fill behind neck junction (prevents any background gap)
        let skirt = CGPath(roundedRect: CGRect(x: 86, y: 156, width: 84, height: 36), cornerWidth: 16, cornerHeight: 16, transform: nil)
        fillLinearGradient(ctx, path: skirt, top: botC, bottom: shadeC, start: CGPoint(x: 128, y: 156), end: CGPoint(x: 128, y: 194))
    }

    nonisolated static func drawFrontTentacles(_ ctx: CGContext, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
        let topC = cgColor(p.top)
        let botC = cgColor(p.bottom)

        // Unified front pair: 2 lush upturned U-curled tentacles meeting at a crisp inverted-V center arch
        let frontFill = CGMutablePath()
        frontFill.move(to: CGPoint(x: 102, y: 169))
        frontFill.addCurve(to: CGPoint(x: 82, y: 202), control1: CGPoint(x: 98, y: 184), control2: CGPoint(x: 90, y: 198))
        frontFill.addCurve(to: CGPoint(x: 68, y: 192), control1: CGPoint(x: 76, y: 204), control2: CGPoint(x: 72, y: 196))
        frontFill.addCurve(to: CGPoint(x: 60, y: 206), control1: CGPoint(x: 60, y: 188), control2: CGPoint(x: 56, y: 197))
        frontFill.addCurve(to: CGPoint(x: 94, y: 228), control1: CGPoint(x: 66, y: 222), control2: CGPoint(x: 80, y: 229))
        frontFill.addCurve(to: CGPoint(x: 128, y: 194), control1: CGPoint(x: 112, y: 227), control2: CGPoint(x: 123, y: 212))
        frontFill.addCurve(to: CGPoint(x: 162, y: 228), control1: CGPoint(x: 133, y: 212), control2: CGPoint(x: 144, y: 227))
        frontFill.addCurve(to: CGPoint(x: 196, y: 206), control1: CGPoint(x: 176, y: 229), control2: CGPoint(x: 190, y: 222))
        frontFill.addCurve(to: CGPoint(x: 188, y: 192), control1: CGPoint(x: 200, y: 197), control2: CGPoint(x: 196, y: 188))
        frontFill.addCurve(to: CGPoint(x: 174, y: 202), control1: CGPoint(x: 184, y: 196), control2: CGPoint(x: 180, y: 204))
        frontFill.addCurve(to: CGPoint(x: 154, y: 169), control1: CGPoint(x: 166, y: 198), control2: CGPoint(x: 158, y: 184))
        frontFill.closeSubpath()

        fillLinearGradient(ctx, path: frontFill, top: topC, bottom: botC, start: CGPoint(x: 128, y: 169), end: CGPoint(x: 128, y: 229))

        ctx.saveGState()
        ctx.addPath(frontFill)
        ctx.clip()
        // Subtle chin cast shadow & plump lower rim shade
        ctx.setFillColor(cgColor(p.shade, alpha: 0.24))
        ctx.fillEllipse(in: CGRect(x: 92, y: 160, width: 72, height: 18))
        ctx.fill(CGRect(x: 56, y: 216, width: 144, height: 18))
        // Glossy specular highlights curving inside both front U-curls
        let frontSheen = CGMutablePath()
        frontSheen.move(to: CGPoint(x: 72, y: 209))
        frontSheen.addCurve(to: CGPoint(x: 112, y: 204), control1: CGPoint(x: 82, y: 222), control2: CGPoint(x: 102, y: 219))
        frontSheen.move(to: CGPoint(x: 184, y: 209))
        frontSheen.addCurve(to: CGPoint(x: 144, y: 204), control1: CGPoint(x: 174, y: 222), control2: CGPoint(x: 154, y: 219))
        strokePath(ctx, path: frontSheen, color: rgba(1, 1, 1, 0.34), width: 3.4)
        ctx.restoreGState()

        // Open outer contour stroke (leaves top junction seamless right beneath the head chin outline)
        let frontOutline = CGMutablePath()
        frontOutline.move(to: CGPoint(x: 102, y: 171))
        frontOutline.addCurve(to: CGPoint(x: 82, y: 202), control1: CGPoint(x: 98, y: 185), control2: CGPoint(x: 90, y: 198))
        frontOutline.addCurve(to: CGPoint(x: 68, y: 192), control1: CGPoint(x: 76, y: 204), control2: CGPoint(x: 72, y: 196))
        frontOutline.addCurve(to: CGPoint(x: 60, y: 206), control1: CGPoint(x: 60, y: 188), control2: CGPoint(x: 56, y: 197))
        frontOutline.addCurve(to: CGPoint(x: 94, y: 228), control1: CGPoint(x: 66, y: 222), control2: CGPoint(x: 80, y: 229))
        frontOutline.addCurve(to: CGPoint(x: 128, y: 194), control1: CGPoint(x: 112, y: 227), control2: CGPoint(x: 123, y: 212))
        frontOutline.addCurve(to: CGPoint(x: 162, y: 228), control1: CGPoint(x: 133, y: 212), control2: CGPoint(x: 144, y: 227))
        frontOutline.addCurve(to: CGPoint(x: 196, y: 206), control1: CGPoint(x: 176, y: 229), control2: CGPoint(x: 190, y: 222))
        frontOutline.addCurve(to: CGPoint(x: 188, y: 192), control1: CGPoint(x: 200, y: 197), control2: CGPoint(x: 196, y: 188))
        frontOutline.addCurve(to: CGPoint(x: 174, y: 202), control1: CGPoint(x: 184, y: 196), control2: CGPoint(x: 180, y: 204))
        frontOutline.addCurve(to: CGPoint(x: 154, y: 171), control1: CGPoint(x: 166, y: 198), control2: CGPoint(x: 158, y: 185))
        strokePath(ctx, path: frontOutline, color: ink, width: strokeW)

        // Crisp chin arc separating head cleanly from the front tentacle skirt (exact G1 tangent to headRect flat bottom x=102...154)
        let chinArc = CGMutablePath()
        chinArc.move(to: CGPoint(x: 102, y: 172))
        chinArc.addLine(to: CGPoint(x: 154, y: 172))
        strokePath(ctx, path: chinArc, color: ink, width: strokeW)
    }

    // MARK: - Layer 2: Sticky-Note Head + Body Pattern

    nonisolated static func drawHead(_ ctx: CGContext, pattern: OctopusPattern, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
        let headRect = CGRect(x: 68, y: 70, width: 120, height: 102)
        let headPath = CGPath(roundedRect: headRect, cornerWidth: 34, cornerHeight: 34, transform: nil)

        if pattern == .dualTone {
            fillLinearGradient(
                ctx, path: headPath,
                top: cgColor(p.top), bottom: cgColor(p.accent, alpha: 0.90),
                start: CGPoint(x: 128, y: 70), end: CGPoint(x: 128, y: 176)
            )
        } else {
            fillLinearGradient(
                ctx, path: headPath,
                top: cgColor(p.top), bottom: cgColor(p.bottom),
                start: CGPoint(x: 128, y: 70), end: CGPoint(x: 128, y: 172)
            )
        }

        ctx.saveGState()
        ctx.addPath(headPath)
        ctx.clip()

        // Optional clipped head pattern
        drawHeadPattern(ctx, pattern: pattern, palette: p)

        // Plush cel-shaded inner crescent shadow along bottom & right walls (matching brand logo volume)
        let shadeStroke = CGPath(roundedRect: headRect.offsetBy(dx: -7, dy: -8), cornerWidth: 34, cornerHeight: 34, transform: nil)
        ctx.saveGState()
        ctx.addRect(headRect.insetBy(dx: -8, dy: -8))
        ctx.addPath(shadeStroke)
        ctx.setFillColor(cgColor(p.shade, alpha: 0.28))
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()

        // Top soft specular rim highlight
        let sheen = CGPath(roundedRect: CGRect(x: 102, y: 75, width: 58, height: 10), cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.addPath(sheen)
        ctx.setFillColor(rgba(1, 1, 1, 0.34))
        ctx.fillPath()

        // Signature top-left peeled sticky-note corner with soft cast shadow underneath
        let foldShadow = CGMutablePath()
        foldShadow.move(to: CGPoint(x: 70, y: 108))
        foldShadow.addCurve(to: CGPoint(x: 106, y: 72), control1: CGPoint(x: 94, y: 108), control2: CGPoint(x: 103, y: 95))
        strokePath(ctx, path: foldShadow, color: cgColor(p.shade, alpha: 0.38), width: 7.0)

        let fold = CGMutablePath()
        fold.move(to: CGPoint(x: 68, y: 104))
        fold.addCurve(to: CGPoint(x: 102, y: 70), control1: CGPoint(x: 92, y: 104), control2: CGPoint(x: 100, y: 92))
        fold.addLine(to: CGPoint(x: 68, y: 70))
        fold.closeSubpath()
        ctx.addPath(fold)
        ctx.setFillColor(cgColor(p.foldHighlight))
        ctx.fillPath()

        let foldCrease = CGMutablePath()
        foldCrease.move(to: CGPoint(x: 68, y: 104))
        foldCrease.addCurve(to: CGPoint(x: 102, y: 70), control1: CGPoint(x: 92, y: 104), control2: CGPoint(x: 100, y: 92))
        strokePath(ctx, path: foldCrease, color: ink, width: 4.8)
        ctx.restoreGState()

        strokePath(ctx, path: headPath, color: ink, width: strokeW)
    }

    nonisolated static func drawHeadPattern(_ ctx: CGContext, pattern: OctopusPattern, palette p: OctopusColorPalette) {
        switch pattern {
        case .solid, .dualTone:
            return

        case .polkaDots:
            ctx.setFillColor(rgba(1, 1, 1, 0.26))
            let dots: [(CGFloat, CGFloat, CGFloat)] = [
                (128, 86, 6.5), (168, 92, 7.5), (180, 126, 6.0),
                (76, 152, 6.5), (176, 158, 7.0), (112, 164, 5.5),
            ]
            for (dx, dy, r) in dots {
                ctx.fillEllipse(in: CGRect(x: dx - r, y: dy - r, width: r * 2, height: r * 2))
            }

        case .stripes:
            ctx.setFillColor(rgba(1, 1, 1, 0.18))
            for y in stride(from: 84.0, through: 164.0, by: 20.0) {
                ctx.fill(CGRect(x: 64, y: y, width: 128, height: 8))
            }

        case .starSpots:
            let stars: [(CGFloat, CGFloat, CGFloat)] = [
                (136, 89, 7.0), (170, 96, 8.5), (178, 152, 7.5), (82, 158, 6.5),
            ]
            for (sx, sy, sr) in stars {
                drawMiniStar(ctx, center: CGPoint(x: sx, y: sy), radius: sr, fill: rgba(1.00, 0.94, 0.62, 0.55), stroke: nil)
            }

        case .freckles:
            ctx.setFillColor(cgColor(p.outline, alpha: 0.28))
            let pts: [(CGFloat, CGFloat)] = [
                (86, 129), (92, 132), (83, 134),
                (170, 129), (164, 132), (173, 134),
            ]
            for (fx, fy) in pts {
                ctx.fillEllipse(in: CGRect(x: fx - 2.0, y: fy - 2.0, width: 4.0, height: 4.0))
            }

        case .ruledLines:
            // Signature lined sticky-note paper motif
            let lines = CGMutablePath()
            for y in stride(from: 96.0, through: 164.0, by: 16.0) {
                lines.move(to: CGPoint(x: 72, y: y))
                lines.addLine(to: CGPoint(x: 184, y: y))
            }
            strokePath(ctx, path: lines, color: cgColor(p.outline, alpha: 0.14), width: 2.0)
        }
    }
}
