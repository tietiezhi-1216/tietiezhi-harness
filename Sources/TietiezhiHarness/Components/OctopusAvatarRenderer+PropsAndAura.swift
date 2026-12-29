import AppKit
import CoreGraphics
import Foundation
import TietiezhiHarnessCore

extension OctopusAvatarRenderer {
    // MARK: - Layer 8: Left & Right Tentacle Props (14 Each)

    nonisolated static func drawLeftProp(_ ctx: CGContext, prop: OctopusLeftProp, palette p: OctopusColorPalette, ink: CGColor) {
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

    nonisolated static func drawRightProp(_ ctx: CGContext, prop: OctopusRightProp, palette p: OctopusColorPalette, ink: CGColor) {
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

    nonisolated static func drawAura(_ ctx: CGContext, aura: OctopusAura, palette p: OctopusColorPalette, ink: CGColor) {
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
