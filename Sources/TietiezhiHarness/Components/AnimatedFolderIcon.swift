import SwiftUI

/// Crisp vector folder icon whose front flap smoothly tilts open when expanded
/// and closes flat when collapsed (replacing chevron arrows on project rows).
public struct AnimatedFolderIcon: View {
    public var isOpen: Bool
    public var size: CGFloat = 14

    public init(isOpen: Bool, size: CGFloat = 14) {
        self.isOpen = isOpen
        self.size = size
    }

    public var body: some View {
        AnimatedFolderShape(openProgress: isOpen ? 1.0 : 0.0)
            .stroke(style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size * 0.86)
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isOpen)
    }
}

private struct AnimatedFolderShape: Shape {
    var openProgress: CGFloat

    var animatableData: CGFloat {
        get { openProgress }
        set { openProgress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let t = max(0, min(1, openProgress))

        let topY = rect.minY + h * 0.08
        let tabBottomY = rect.minY + h * 0.28
        let bottomY = rect.maxY - h * 0.06
        let leftX = rect.minX + w * 0.06
        let rightX = rect.maxX - w * 0.06
        let tabEndX = rect.minX + w * 0.40
        let tabSlopeX = rect.minX + w * 0.50

        var p = Path()

        // 1. Folder back body (tab + top rim + back wall)
        p.move(to: CGPoint(x: leftX, y: bottomY))
        p.addLine(to: CGPoint(x: leftX, y: topY + h * 0.10))
        p.addQuadCurve(
            to: CGPoint(x: leftX + w * 0.09, y: topY),
            control: CGPoint(x: leftX, y: topY)
        )
        p.addLine(to: CGPoint(x: tabEndX, y: topY))
        p.addLine(to: CGPoint(x: tabSlopeX, y: tabBottomY))
        p.addLine(to: CGPoint(x: rightX - w * 0.09, y: tabBottomY))
        p.addQuadCurve(
            to: CGPoint(x: rightX, y: tabBottomY + h * 0.10),
            control: CGPoint(x: rightX, y: tabBottomY)
        )

        if t <= 0.02 {
            // Closed folder: clean flat rectangle front
            p.addLine(to: CGPoint(x: rightX, y: bottomY - h * 0.09))
            p.addQuadCurve(
                to: CGPoint(x: rightX - w * 0.09, y: bottomY),
                control: CGPoint(x: rightX, y: bottomY)
            )
            p.addLine(to: CGPoint(x: leftX + w * 0.09, y: bottomY))
            p.addQuadCurve(
                to: CGPoint(x: leftX, y: bottomY - h * 0.09),
                control: CGPoint(x: leftX, y: bottomY)
            )
            p.closeSubpath()
        } else {
            // Back right edge stops slightly above open flap
            let flapTopY = tabBottomY + h * (0.20 * t)
            let flapLeftX = leftX + w * (0.10 * t)
            let flapRightX = rightX + w * (0.04 * t)

            p.addLine(to: CGPoint(x: rightX, y: flapTopY))

            // 2. Open tilted front flap
            p.move(to: CGPoint(x: leftX, y: bottomY))
            p.addLine(to: CGPoint(x: flapLeftX, y: flapTopY))
            p.addLine(to: CGPoint(x: flapRightX, y: flapTopY))
            p.addLine(to: CGPoint(x: rightX - w * (0.05 * t), y: bottomY))
            p.closeSubpath()
        }

        return p
    }
}
