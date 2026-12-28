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

    private nonisolated static func cgColor(_ rgb: OctopusPaletteRGB, alpha: CGFloat = 1.0) -> CGColor {
        CGColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: alpha)
    }

    private nonisolated static func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    private nonisolated static func fillLinearGradient(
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

    private nonisolated static func strokePath(_ ctx: CGContext, path: CGPath, color: CGColor, width: CGFloat) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private nonisolated static func fillAndStroke(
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

    private nonisolated static func drawMiniStar(_ ctx: CGContext, center: CGPoint, radius: CGFloat, fill: CGColor, stroke: CGColor?) {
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

    private nonisolated static func drawMiniHeart(_ ctx: CGContext, center: CGPoint, size: CGFloat, fill: CGColor, stroke: CGColor?) {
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

    private nonisolated static func drawFourPointSparkle(_ ctx: CGContext, center: CGPoint, radius: CGFloat, fill: CGColor) {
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

    private nonisolated static func drawBackdrop(_ ctx: CGContext, backdrop: OctopusBackdrop, palette p: OctopusColorPalette, ink: CGColor) {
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

    private nonisolated static func drawBackAccessories(_ ctx: CGContext, recipe: OctopusAvatarRecipe, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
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

    private nonisolated static func drawTentacles(_ ctx: CGContext, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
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

    private nonisolated static func drawFrontTentacles(_ ctx: CGContext, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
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

    private nonisolated static func drawHead(_ ctx: CGContext, pattern: OctopusPattern, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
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

    private nonisolated static func drawHeadPattern(_ ctx: CGContext, pattern: OctopusPattern, palette p: OctopusColorPalette) {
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

    // MARK: - Layer 4: Cheeks & Expressions

    private nonisolated static func drawCheeks(_ ctx: CGContext, style: OctopusCheekStyle, palette p: OctopusColorPalette, ink: CGColor) {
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

    private nonisolated static func drawExpression(_ ctx: CGContext, expression: OctopusExpression, palette p: OctopusColorPalette, ink: CGColor) {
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

    private nonisolated static func drawEyewear(_ ctx: CGContext, eyewear: OctopusEyewear, palette p: OctopusColorPalette, ink: CGColor) {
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

    private nonisolated static func drawNeckwear(_ ctx: CGContext, neckwear: OctopusNeckwear, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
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

    private nonisolated static func drawHeadwear(_ ctx: CGContext, headwear: OctopusHeadwear, palette p: OctopusColorPalette, ink: CGColor, strokeW: CGFloat) {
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

    // MARK: - Layer 8: Left & Right Tentacle Props (14 Each)

    private nonisolated static func drawLeftProp(_ ctx: CGContext, prop: OctopusLeftProp, palette p: OctopusColorPalette, ink: CGColor) {
        let accent = cgColor(p.accent)
        let accentDark = cgColor(p.accentDark)
        let cx: CGFloat = 38
        let cy: CGFloat = 128

        switch prop {
        case .none:
            return

        case .pen:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.46)
            let body = CGPath(roundedRect: CGRect(x: -6, y: -22, width: 12, height: 34), cornerWidth: 4, cornerHeight: 4, transform: nil)
            fillAndStroke(ctx, path: body, fill: rgba(0.95, 0.98, 1.0), stroke: ink, width: 3.8)
            let eraser = CGPath(roundedRect: CGRect(x: -6, y: -25, width: 12, height: 8), cornerWidth: 3, cornerHeight: 3, transform: nil)
            fillAndStroke(ctx, path: eraser, fill: accent, stroke: ink, width: 3.4)
            let tip = CGMutablePath()
            tip.move(to: CGPoint(x: -6, y: 12)); tip.addLine(to: CGPoint(x: 6, y: 12)); tip.addLine(to: CGPoint(x: 0, y: 24)); tip.closeSubpath()
            fillAndStroke(ctx, path: tip, fill: rgba(0.32, 0.68, 0.86), stroke: ink, width: 3.6)
            ctx.restoreGState()

        case .wrench:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.32)
            let handle = CGPath(roundedRect: CGRect(x: -5.5, y: -14, width: 11, height: 36), cornerWidth: 5, cornerHeight: 5, transform: nil)
            fillAndStroke(ctx, path: handle, fill: rgba(0.84, 0.90, 0.93), stroke: ink, width: 3.8)
            let head = CGPath(ellipseIn: CGRect(x: -13, y: -28, width: 26, height: 22), transform: nil)
            fillAndStroke(ctx, path: head, fill: rgba(0.84, 0.90, 0.93), stroke: ink, width: 3.8)
            let notch = CGPath(roundedRect: CGRect(x: -5, y: -30, width: 10, height: 13), cornerWidth: 3, cornerHeight: 3, transform: nil)
            ctx.setFillColor(ink); ctx.addPath(notch); ctx.fillPath()
            ctx.restoreGState()

        case .magnifier:
            let handle = CGMutablePath()
            handle.move(to: CGPoint(x: 42, y: 132)); handle.addLine(to: CGPoint(x: 48, y: 152))
            strokePath(ctx, path: handle, color: ink, width: 8.0)
            let lens = CGPath(ellipseIn: CGRect(x: 18, y: 94, width: 36, height: 36), transform: nil)
            fillAndStroke(ctx, path: lens, fill: rgba(0.84, 0.97, 0.99), stroke: ink, width: 5.0)
            let gleam = CGMutablePath()
            gleam.move(to: CGPoint(x: 26, y: 112)); gleam.addQuadCurve(to: CGPoint(x: 34, y: 102), control: CGPoint(x: 26, y: 103))
            strokePath(ctx, path: gleam, color: rgba(1, 1, 1, 0.9), width: 3.4)

        case .clock:
            let bellL = CGPath(ellipseIn: CGRect(x: 16, y: 100, width: 14, height: 12), transform: nil)
            let bellR = CGPath(ellipseIn: CGRect(x: 44, y: 100, width: 14, height: 12), transform: nil)
            fillAndStroke(ctx, path: bellL, fill: accent, stroke: ink, width: 3.4)
            fillAndStroke(ctx, path: bellR, fill: accent, stroke: ink, width: 3.4)
            let outer = CGPath(ellipseIn: CGRect(x: 17, y: 106, width: 40, height: 40), transform: nil)
            fillAndStroke(ctx, path: outer, fill: accent, stroke: ink, width: 4.2)
            let face = CGPath(ellipseIn: CGRect(x: 23, y: 112, width: 28, height: 28), transform: nil)
            fillAndStroke(ctx, path: face, fill: rgba(1.00, 0.98, 0.92), stroke: ink, width: 2.6)
            let hands = CGMutablePath()
            hands.move(to: CGPoint(x: 37, y: 126)); hands.addLine(to: CGPoint(x: 37, y: 117))
            hands.move(to: CGPoint(x: 37, y: 126)); hands.addLine(to: CGPoint(x: 44, y: 126))
            strokePath(ctx, path: hands, color: ink, width: 3.0)

        case .wand:
            let stick = CGMutablePath()
            stick.move(to: CGPoint(x: 44, y: 150)); stick.addLine(to: CGPoint(x: 32, y: 108))
            strokePath(ctx, path: stick, color: accentDark, width: 6.5)
            strokePath(ctx, path: stick, color: rgba(0.84, 0.62, 0.36), width: 3.2)
            drawMiniStar(ctx, center: CGPoint(x: 30, y: 102), radius: 16.0, fill: rgba(1.00, 0.87, 0.34), stroke: accentDark)

        case .shield:
            let shield = CGMutablePath()
            shield.move(to: CGPoint(x: 38, y: 102)); shield.addLine(to: CGPoint(x: 58, y: 110))
            shield.addCurve(to: CGPoint(x: 38, y: 150), control1: CGPoint(x: 58, y: 132), control2: CGPoint(x: 48, y: 144))
            shield.addCurve(to: CGPoint(x: 18, y: 110), control1: CGPoint(x: 28, y: 144), control2: CGPoint(x: 18, y: 132))
            shield.closeSubpath()
            fillAndStroke(ctx, path: shield, fill: accent, stroke: ink, width: 4.4)
            let inner = CGMutablePath()
            inner.move(to: CGPoint(x: 38, y: 109)); inner.addLine(to: CGPoint(x: 51, y: 114))
            inner.addCurve(to: CGPoint(x: 38, y: 142), control1: CGPoint(x: 51, y: 130), control2: CGPoint(x: 44, y: 138))
            inner.addCurve(to: CGPoint(x: 25, y: 114), control1: CGPoint(x: 32, y: 138), control2: CGPoint(x: 25, y: 130))
            inner.closeSubpath()
            fillAndStroke(ctx, path: inner, fill: cgColor(p.top), stroke: ink, width: 2.6)

        case .coffee:
            let handle = CGPath(ellipseIn: CGRect(x: 16, y: 120, width: 14, height: 16), transform: nil)
            strokePath(ctx, path: handle, color: ink, width: 4.0)
            let cup = CGPath(roundedRect: CGRect(x: 24, y: 114, width: 28, height: 30), cornerWidth: 7, cornerHeight: 7, transform: nil)
            fillAndStroke(ctx, path: cup, fill: rgba(1.00, 0.97, 0.90), stroke: ink, width: 4.0)
            let band = CGPath(roundedRect: CGRect(x: 26, y: 124, width: 24, height: 10), cornerWidth: 2, cornerHeight: 2, transform: nil)
            ctx.saveGState(); ctx.addPath(band); ctx.setFillColor(accent); ctx.fillPath(); ctx.restoreGState()
            let steam = CGMutablePath()
            steam.move(to: CGPoint(x: 33, y: 108)); steam.addQuadCurve(to: CGPoint(x: 33, y: 98), control: CGPoint(x: 29, y: 103))
            steam.move(to: CGPoint(x: 43, y: 108)); steam.addQuadCurve(to: CGPoint(x: 43, y: 98), control: CGPoint(x: 39, y: 103))
            strokePath(ctx, path: steam, color: rgba(0.75, 0.85, 0.88), width: 2.8)

        case .stickyNotes:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: -0.14)
            let back = CGPath(roundedRect: CGRect(x: -14, y: -14, width: 32, height: 32), cornerWidth: 5, cornerHeight: 5, transform: nil)
            fillAndStroke(ctx, path: back, fill: accent, stroke: ink, width: 3.8)
            let front = CGPath(roundedRect: CGRect(x: -18, y: -20, width: 32, height: 32), cornerWidth: 5, cornerHeight: 5, transform: nil)
            fillAndStroke(ctx, path: front, fill: rgba(1.00, 0.95, 0.68), stroke: ink, width: 3.8)
            ctx.restoreGState()

        case .star:
            drawMiniStar(ctx, center: CGPoint(x: 36, y: 120), radius: 17.0, fill: rgba(1.00, 0.87, 0.34), stroke: accentDark)

        case .gamepad:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: -0.14)
            let body = CGPath(roundedRect: CGRect(x: -21, y: -12, width: 42, height: 24), cornerWidth: 11, cornerHeight: 11, transform: nil)
            fillAndStroke(ctx, path: body, fill: rgba(0.24, 0.30, 0.38), stroke: ink, width: 3.8)
            let dpad = CGMutablePath()
            dpad.move(to: CGPoint(x: -14, y: 0)); dpad.addLine(to: CGPoint(x: -6, y: 0))
            dpad.move(to: CGPoint(x: -10, y: -4)); dpad.addLine(to: CGPoint(x: -10, y: 4))
            strokePath(ctx, path: dpad, color: rgba(0.95, 0.98, 1.0), width: 3.0)
            ctx.setFillColor(accent); ctx.fillEllipse(in: CGRect(x: 7, y: -6, width: 6, height: 6))
            ctx.setFillColor(rgba(0.45, 0.88, 0.84)); ctx.fillEllipse(in: CGRect(x: 12, y: 1, width: 6, height: 6))
            ctx.restoreGState()

        case .flower:
            let stem = CGMutablePath()
            stem.move(to: CGPoint(x: 42, y: 148)); stem.addLine(to: CGPoint(x: 36, y: 120))
            strokePath(ctx, path: stem, color: rgba(0.28, 0.64, 0.34), width: 4.5)
            for i in 0..<5 {
                let a = CGFloat(i) * (.pi * 2.0 / 5.0)
                let petal = CGPath(ellipseIn: CGRect(x: 36 + cos(a) * 10 - 7, y: 112 + sin(a) * 10 - 7, width: 14, height: 14), transform: nil)
                fillAndStroke(ctx, path: petal, fill: rgba(1.00, 0.68, 0.78), stroke: ink, width: 2.6)
            }
            let center = CGPath(ellipseIn: CGRect(x: 29, y: 105, width: 14, height: 14), transform: nil)
            fillAndStroke(ctx, path: center, fill: rgba(1.00, 0.88, 0.36), stroke: ink, width: 2.6)

        case .lightning:
            let bolt = CGMutablePath()
            bolt.move(to: CGPoint(x: 42, y: 98)); bolt.addLine(to: CGPoint(x: 22, y: 126))
            bolt.addLine(to: CGPoint(x: 36, y: 126)); bolt.addLine(to: CGPoint(x: 30, y: 150))
            bolt.addLine(to: CGPoint(x: 52, y: 120)); bolt.addLine(to: CGPoint(x: 38, y: 120))
            bolt.closeSubpath()
            fillAndStroke(ctx, path: bolt, fill: rgba(1.00, 0.87, 0.28), stroke: accentDark, width: 3.8)

        case .mic:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: -0.26)
            let handle = CGPath(roundedRect: CGRect(x: -4.5, y: 0, width: 9, height: 22), cornerWidth: 4, cornerHeight: 4, transform: nil)
            fillAndStroke(ctx, path: handle, fill: rgba(0.24, 0.32, 0.40), stroke: ink, width: 3.4)
            let head = CGPath(ellipseIn: CGRect(x: -11, y: -22, width: 22, height: 24), transform: nil)
            fillAndStroke(ctx, path: head, fill: rgba(0.84, 0.90, 0.94), stroke: ink, width: 3.8)
            let band = CGMutablePath()
            band.move(to: CGPoint(x: -10, y: -10)); band.addLine(to: CGPoint(x: 10, y: -10))
            strokePath(ctx, path: band, color: accent, width: 3.4)
            ctx.restoreGState()
        }
    }

    private nonisolated static func drawRightProp(_ ctx: CGContext, prop: OctopusRightProp, palette p: OctopusColorPalette, ink: CGColor) {
        let accent = cgColor(p.accent)
        let accentDark = cgColor(p.accentDark)
        let cx: CGFloat = 216
        let cy: CGFloat = 128

        switch prop {
        case .none:
            return

        case .stickyNote:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.14)
            let sheet3 = CGPath(roundedRect: CGRect(x: -11, y: -8, width: 32, height: 30), cornerWidth: 5, cornerHeight: 5, transform: nil)
            fillAndStroke(ctx, path: sheet3, fill: rgba(0.32, 0.76, 0.78), stroke: ink, width: 3.8)
            let sheet2 = CGPath(roundedRect: CGRect(x: -14, y: -13, width: 32, height: 30), cornerWidth: 5, cornerHeight: 5, transform: nil)
            fillAndStroke(ctx, path: sheet2, fill: accent, stroke: ink, width: 3.8)
            let front = CGPath(roundedRect: CGRect(x: -18, y: -19, width: 32, height: 30), cornerWidth: 5, cornerHeight: 5, transform: nil)
            fillAndStroke(ctx, path: front, fill: rgba(0.99, 0.96, 0.72), stroke: ink, width: 3.8)
            let plus = CGMutablePath()
            plus.move(to: CGPoint(x: -8, y: -4)); plus.addLine(to: CGPoint(x: 4, y: -4))
            plus.move(to: CGPoint(x: -2, y: -10)); plus.addLine(to: CGPoint(x: -2, y: 2))
            strokePath(ctx, path: plus, color: ink, width: 3.4)
            ctx.restoreGState()

        case .gear:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.14)
            let tile = CGPath(roundedRect: CGRect(x: -18, y: -18, width: 36, height: 36), cornerWidth: 8, cornerHeight: 8, transform: nil)
            fillAndStroke(ctx, path: tile, fill: cgColor(p.top), stroke: ink, width: 4.0)
            let teeth = CGMutablePath()
            for i in 0..<8 {
                let a = CGFloat(i) * (.pi / 4.0)
                teeth.move(to: CGPoint(x: cos(a) * 8.5, y: sin(a) * 8.5))
                teeth.addLine(to: CGPoint(x: cos(a) * 12.2, y: sin(a) * 12.2))
            }
            strokePath(ctx, path: teeth, color: accentDark, width: 4.6)
            strokePath(ctx, path: teeth, color: accent, width: 2.4)
            let ring = CGPath(ellipseIn: CGRect(x: -9.5, y: -9.5, width: 19, height: 19), transform: nil)
            fillAndStroke(ctx, path: ring, fill: accent, stroke: accentDark, width: 2.8)
            let hole = CGPath(ellipseIn: CGRect(x: -4, y: -4, width: 8, height: 8), transform: nil)
            fillAndStroke(ctx, path: hole, fill: cgColor(p.top), stroke: accentDark, width: 2.0)
            ctx.restoreGState()

        case .clipboard:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.14)
            let board = CGPath(roundedRect: CGRect(x: -16, y: -20, width: 32, height: 40), cornerWidth: 6, cornerHeight: 6, transform: nil)
            fillAndStroke(ctx, path: board, fill: rgba(1.00, 0.95, 0.74), stroke: ink, width: 3.8)
            let clip = CGPath(roundedRect: CGRect(x: -8, y: -24, width: 16, height: 8), cornerWidth: 3, cornerHeight: 3, transform: nil)
            fillAndStroke(ctx, path: clip, fill: rgba(0.68, 0.78, 0.82), stroke: ink, width: 3.0)
            let lines = CGMutablePath()
            lines.move(to: CGPoint(x: -8, y: -6)); lines.addLine(to: CGPoint(x: 9, y: -6))
            lines.move(to: CGPoint(x: -8, y: 2)); lines.addLine(to: CGPoint(x: 9, y: 2))
            lines.move(to: CGPoint(x: -8, y: 10)); lines.addLine(to: CGPoint(x: 5, y: 10))
            strokePath(ctx, path: lines, color: ink, width: 2.8)
            ctx.restoreGState()

        case .compass:
            let ring = CGPath(ellipseIn: CGRect(x: 196, y: 106, width: 40, height: 40), transform: nil)
            fillAndStroke(ctx, path: ring, fill: accent, stroke: ink, width: 4.2)
            let dial = CGPath(ellipseIn: CGRect(x: 202, y: 112, width: 28, height: 28), transform: nil)
            fillAndStroke(ctx, path: dial, fill: rgba(1.00, 0.97, 0.88), stroke: ink, width: 2.6)
            let needle = CGMutablePath()
            needle.move(to: CGPoint(x: 222, y: 118)); needle.addLine(to: CGPoint(x: 218, y: 129))
            needle.addLine(to: CGPoint(x: 210, y: 134)); needle.addLine(to: CGPoint(x: 214, y: 123))
            needle.closeSubpath()
            fillAndStroke(ctx, path: needle, fill: rgba(0.92, 0.36, 0.32), stroke: ink, width: 2.0)

        case .folder:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.10)
            let tab = CGPath(roundedRect: CGRect(x: -18, y: -18, width: 16, height: 10), cornerWidth: 3, cornerHeight: 3, transform: nil)
            fillAndStroke(ctx, path: tab, fill: accent, stroke: ink, width: 3.4)
            let body = CGPath(roundedRect: CGRect(x: -18, y: -12, width: 36, height: 28), cornerWidth: 6, cornerHeight: 6, transform: nil)
            fillAndStroke(ctx, path: body, fill: rgba(0.46, 0.82, 0.80), stroke: ink, width: 4.0)
            ctx.restoreGState()

        case .envelope:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.14)
            let rect = CGPath(roundedRect: CGRect(x: -20, y: -14, width: 40, height: 28), cornerWidth: 5, cornerHeight: 5, transform: nil)
            fillAndStroke(ctx, path: rect, fill: rgba(1.00, 0.97, 0.90), stroke: ink, width: 4.0)
            let flap = CGMutablePath()
            flap.move(to: CGPoint(x: -19, y: -12)); flap.addLine(to: CGPoint(x: 0, y: 2)); flap.addLine(to: CGPoint(x: 19, y: -12))
            strokePath(ctx, path: flap, color: ink, width: 3.4)
            let seal = CGPath(ellipseIn: CGRect(x: -5.5, y: -3.5, width: 11, height: 11), transform: nil)
            fillAndStroke(ctx, path: seal, fill: accent, stroke: accentDark, width: 2.2)
            ctx.restoreGState()

        case .book:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.12)
            let cover = CGPath(roundedRect: CGRect(x: -17, y: -19, width: 34, height: 38), cornerWidth: 5, cornerHeight: 5, transform: nil)
            fillAndStroke(ctx, path: cover, fill: rgba(0.28, 0.58, 0.66), stroke: ink, width: 4.0)
            let pages = CGPath(roundedRect: CGRect(x: -11, y: -15, width: 24, height: 30), cornerWidth: 3, cornerHeight: 3, transform: nil)
            fillAndStroke(ctx, path: pages, fill: rgba(1.00, 0.97, 0.90), stroke: ink, width: 2.6)
            let ribbon = CGPath(roundedRect: CGRect(x: -2, y: -15, width: 5, height: 14), cornerWidth: 1, cornerHeight: 1, transform: nil)
            ctx.saveGState(); ctx.addPath(ribbon); ctx.setFillColor(accent); ctx.fillPath(); ctx.restoreGState()
            ctx.restoreGState()

        case .codeCard:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.12)
            let card = CGPath(roundedRect: CGRect(x: -19, y: -16, width: 38, height: 32), cornerWidth: 7, cornerHeight: 7, transform: nil)
            fillAndStroke(ctx, path: card, fill: rgba(0.14, 0.28, 0.33), stroke: ink, width: 4.0)
            let brackets = CGMutablePath()
            brackets.move(to: CGPoint(x: -5, y: -7)); brackets.addLine(to: CGPoint(x: -11, y: 0)); brackets.addLine(to: CGPoint(x: -5, y: 7))
            brackets.move(to: CGPoint(x: 5, y: -7)); brackets.addLine(to: CGPoint(x: 11, y: 0)); brackets.addLine(to: CGPoint(x: 5, y: 7))
            brackets.move(to: CGPoint(x: 2, y: -8)); brackets.addLine(to: CGPoint(x: -2, y: 8))
            strokePath(ctx, path: brackets, color: rgba(0.68, 0.96, 0.90), width: 3.0)
            ctx.restoreGState()

        case .star:
            drawMiniStar(ctx, center: CGPoint(x: 218, y: 120), radius: 17.0, fill: rgba(1.00, 0.87, 0.34), stroke: accentDark)

        case .camera:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.12)
            let topBump = CGPath(roundedRect: CGRect(x: -8, y: -19, width: 16, height: 8), cornerWidth: 3, cornerHeight: 3, transform: nil)
            fillAndStroke(ctx, path: topBump, fill: rgba(0.32, 0.38, 0.46), stroke: ink, width: 3.2)
            let body = CGPath(roundedRect: CGRect(x: -20, y: -14, width: 40, height: 28), cornerWidth: 6, cornerHeight: 6, transform: nil)
            fillAndStroke(ctx, path: body, fill: rgba(0.32, 0.38, 0.46), stroke: ink, width: 4.0)
            let lens = CGPath(ellipseIn: CGRect(x: -9, y: -9, width: 18, height: 18), transform: nil)
            fillAndStroke(ctx, path: lens, fill: rgba(0.62, 0.90, 0.96), stroke: ink, width: 3.2)
            ctx.setFillColor(accent); ctx.fillEllipse(in: CGRect(x: 11, y: -10, width: 5, height: 5))
            ctx.restoreGState()

        case .boba:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.10)
            let straw = CGPath(roundedRect: CGRect(x: -3, y: -30, width: 6, height: 18), cornerWidth: 2, cornerHeight: 2, transform: nil)
            fillAndStroke(ctx, path: straw, fill: accent, stroke: ink, width: 2.8)
            let cup = CGMutablePath()
            cup.move(to: CGPoint(x: -14, y: -14)); cup.addLine(to: CGPoint(x: 14, y: -14))
            cup.addLine(to: CGPoint(x: 10, y: 18)); cup.addLine(to: CGPoint(x: -10, y: 18)); cup.closeSubpath()
            fillAndStroke(ctx, path: cup, fill: rgba(0.95, 0.84, 0.68), stroke: ink, width: 3.8)
            let lid = CGPath(roundedRect: CGRect(x: -16, y: -18, width: 32, height: 6), cornerWidth: 3, cornerHeight: 3, transform: nil)
            fillAndStroke(ctx, path: lid, fill: rgba(1, 1, 1, 0.95), stroke: ink, width: 3.0)
            ctx.setFillColor(ink)
            for (px, py) in [(-6.0, 10.0), (0.0, 12.0), (6.0, 10.0), (-3.0, 5.0), (4.0, 5.0)] {
                ctx.fillEllipse(in: CGRect(x: px - 2.3, y: py - 2.3, width: 4.6, height: 4.6))
            }
            ctx.restoreGState()

        case .trophy:
            ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: 0.10)
            let base = CGPath(roundedRect: CGRect(x: -10, y: 13, width: 20, height: 6), cornerWidth: 2, cornerHeight: 2, transform: nil)
            fillAndStroke(ctx, path: base, fill: accentDark, stroke: ink, width: 3.0)
            let stem = CGPath(roundedRect: CGRect(x: -3.5, y: 4, width: 7, height: 10), cornerWidth: 2, cornerHeight: 2, transform: nil)
            fillAndStroke(ctx, path: stem, fill: rgba(1.00, 0.84, 0.34), stroke: ink, width: 3.0)
            let bowl = CGMutablePath()
            bowl.move(to: CGPoint(x: -15, y: -18)); bowl.addLine(to: CGPoint(x: 15, y: -18))
            bowl.addCurve(to: CGPoint(x: 0, y: 6), control1: CGPoint(x: 15, y: -2), control2: CGPoint(x: 10, y: 6))
            bowl.addCurve(to: CGPoint(x: -15, y: -18), control1: CGPoint(x: -10, y: 6), control2: CGPoint(x: -15, y: -2))
            bowl.closeSubpath()
            fillAndStroke(ctx, path: bowl, fill: rgba(1.00, 0.86, 0.36), stroke: ink, width: 3.8)
            ctx.restoreGState()

        case .heart:
            drawMiniHeart(ctx, center: CGPoint(x: 218, y: 122), size: 32, fill: rgba(0.98, 0.42, 0.52), stroke: ink)
        }
    }

    // MARK: - Layer 9: Foreground Mood Aura (7 Styles)

    private nonisolated static func drawAura(_ ctx: CGContext, aura: OctopusAura, palette p: OctopusColorPalette, ink: CGColor) {
        switch aura {
        case .none:
            return

        case .sparkles:
            drawFourPointSparkle(ctx, center: CGPoint(x: 42, y: 54), radius: 13, fill: rgba(1.00, 0.88, 0.36))
            drawFourPointSparkle(ctx, center: CGPoint(x: 62, y: 38), radius: 7, fill: rgba(1.00, 0.94, 0.68))
            drawFourPointSparkle(ctx, center: CGPoint(x: 214, y: 64), radius: 11, fill: rgba(1.00, 0.88, 0.36))
            drawFourPointSparkle(ctx, center: CGPoint(x: 202, y: 46), radius: 6, fill: rgba(1.00, 0.94, 0.68))

        case .floatingHearts:
            drawMiniHeart(ctx, center: CGPoint(x: 46, y: 56), size: 18, fill: rgba(0.98, 0.45, 0.56), stroke: ink)
            drawMiniHeart(ctx, center: CGPoint(x: 212, y: 60), size: 15, fill: rgba(1.00, 0.62, 0.72), stroke: ink)
            drawMiniHeart(ctx, center: CGPoint(x: 64, y: 36), size: 11, fill: rgba(1.00, 0.62, 0.72), stroke: nil)

        case .musicNotes:
            func drawNote(x: CGFloat, y: CGFloat, color: CGColor) {
                let stem = CGMutablePath()
                stem.move(to: CGPoint(x: x + 5, y: y)); stem.addLine(to: CGPoint(x: x + 5, y: y - 18))
                stem.addLine(to: CGPoint(x: x + 15, y: y - 15))
                strokePath(ctx, path: stem, color: ink, width: 3.6)
                let head = CGPath(ellipseIn: CGRect(x: x - 4, y: y - 5, width: 11, height: 9), transform: nil)
                fillAndStroke(ctx, path: head, fill: color, stroke: ink, width: 2.6)
            }
            drawNote(x: 40, y: 62, color: cgColor(p.accent))
            drawNote(x: 204, y: 66, color: rgba(0.45, 0.85, 0.88))

        case .ideaBulb:
            let cx: CGFloat = 212, cy: CGFloat = 56
            let bulb = CGPath(ellipseIn: CGRect(x: cx - 12, y: cy - 14, width: 24, height: 24), transform: nil)
            fillAndStroke(ctx, path: bulb, fill: rgba(1.00, 0.90, 0.40), stroke: ink, width: 3.2)
            let base = CGPath(roundedRect: CGRect(x: cx - 6, y: cy + 8, width: 12, height: 8), cornerWidth: 3, cornerHeight: 3, transform: nil)
            fillAndStroke(ctx, path: base, fill: rgba(0.76, 0.82, 0.86), stroke: ink, width: 2.6)
            let rays = CGMutablePath()
            for a in [-2.3, -1.57, -0.8, 0.0, 3.14] as [CGFloat] {
                rays.move(to: CGPoint(x: cx + cos(a) * 16, y: cy - 2 + sin(a) * 16))
                rays.addLine(to: CGPoint(x: cx + cos(a) * 21, y: cy - 2 + sin(a) * 21))
            }
            strokePath(ctx, path: rays, color: rgba(1.00, 0.82, 0.28), width: 3.0)

        case .zzz:
            func drawZ(x: CGFloat, y: CGFloat, s: CGFloat) {
                let z = CGMutablePath()
                z.move(to: CGPoint(x: x, y: y)); z.addLine(to: CGPoint(x: x + s, y: y))
                z.addLine(to: CGPoint(x: x, y: y + s)); z.addLine(to: CGPoint(x: x + s, y: y + s))
                strokePath(ctx, path: z, color: rgba(0.60, 0.78, 0.98), width: max(2.6, s * 0.24))
            }
            drawZ(x: 192, y: 62, s: 10)
            drawZ(x: 205, y: 44, s: 14)
            drawZ(x: 220, y: 26, s: 11)

        case .waterBubbles:
            let spots: [(CGFloat, CGFloat, CGFloat)] = [(42, 62, 10), (56, 42, 6.5), (212, 64, 9), (200, 44, 5.5)]
            for (bx, by, br) in spots {
                let b = CGPath(ellipseIn: CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2), transform: nil)
                fillAndStroke(ctx, path: b, fill: rgba(0.74, 0.95, 1.00, 0.55), stroke: rgba(0.32, 0.72, 0.86, 0.90), width: 2.4)
                ctx.saveGState(); ctx.setFillColor(rgba(1, 1, 1, 0.9)); ctx.fillEllipse(in: CGRect(x: bx - br * 0.45, y: by - br * 0.45, width: br * 0.45, height: br * 0.45)); ctx.restoreGState()
            }
        }
    }
}
