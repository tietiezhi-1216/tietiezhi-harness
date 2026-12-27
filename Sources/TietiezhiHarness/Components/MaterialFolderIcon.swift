import SwiftUI

/// Pixel-accurate Google Material Icons `folder` SVG geometry normalized to a 24×24 coordinate space.
/// SVG path: M10 4H4c-1.1 0-1.99.9-1.99 2L2 18c0 1.1.9 2 2 2h16c1.1 0 2-.9 2-2V8c0-1.1-.9-2-2-2h-8l-2-2z
struct MaterialFolderClosedShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        var p = Path()
        p.move(to: pt(10, 4))
        p.addLine(to: pt(4, 4))
        p.addCurve(to: pt(2.01, 6), control1: pt(2.9, 4), control2: pt(2.01, 4.9))
        p.addLine(to: pt(2, 18))
        p.addCurve(to: pt(4, 20), control1: pt(2, 19.1), control2: pt(2.9, 20))
        p.addLine(to: pt(20, 20))
        p.addCurve(to: pt(22, 18), control1: pt(21.1, 20), control2: pt(22, 19.1))
        p.addLine(to: pt(22, 8))
        p.addCurve(to: pt(20, 6), control1: pt(22, 6.9), control2: pt(21.1, 6))
        p.addLine(to: pt(12, 6))
        p.closeSubpath()
        return p
    }
}

/// Pixel-accurate Google Material Icons `folder_open` SVG geometry normalized to a 24×24 coordinate space.
/// Back silhouette + hollowed interior matching Material Icons `folder_open` (outlined open flap feel).
struct MaterialFolderOpenShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

        // Outer shell
        var p = Path()
        p.move(to: pt(20, 6))
        p.addLine(to: pt(12, 6))
        p.addLine(to: pt(10, 4))
        p.addLine(to: pt(4, 4))
        p.addCurve(to: pt(2, 6), control1: pt(2.9, 4), control2: pt(2, 4.9))
        p.addLine(to: pt(2, 18))
        p.addCurve(to: pt(4, 20), control1: pt(2, 19.1), control2: pt(2.9, 20))
        p.addLine(to: pt(20, 20))
        p.addCurve(to: pt(22, 18), control1: pt(21.1, 20), control2: pt(22, 19.1))
        p.addLine(to: pt(22, 8))
        p.addCurve(to: pt(20, 6), control1: pt(22, 6.9), control2: pt(21.1, 6))
        p.closeSubpath()

        // Open inner cutout (eoFill cuts out cleanly like Material `folder_open`)
        p.move(to: pt(4, 8))
        p.addLine(to: pt(20, 8))
        p.addLine(to: pt(20, 18))
        p.addLine(to: pt(4, 18))
        p.closeSubpath()
        return p
    }
}

/// Unified Material Icons folder icon used across sidebar projects, file tree, inspector, and Settings.
public struct MaterialFolderIcon: View {
    public let isOpen: Bool
    public let size: CGFloat
    public let folderName: String?
    public let useSemanticColor: Bool

    public init(
        isOpen: Bool = false,
        size: CGFloat = 15,
        folderName: String? = nil,
        useSemanticColor: Bool = false
    ) {
        self.isOpen = isOpen
        self.size = size
        self.folderName = folderName
        self.useSemanticColor = useSemanticColor
    }

    public var body: some View {
        ZStack {
            if isOpen {
                MaterialFolderOpenShape()
                    .fill(style: FillStyle(eoFill: true))
            } else {
                MaterialFolderClosedShape()
                    .fill()
            }
        }
        .frame(width: size, height: size)
        .modifier(SemanticFolderTintModifier(folderName: folderName, enabled: useSemanticColor))
    }

    public static func semanticColor(for folderName: String?) -> Color {
        guard let raw = folderName?.lowercased() else {
            return Color(red: 0.56, green: 0.64, blue: 0.68)
        }
        switch raw {
        case "sources", "src", "lib", "core":
            return Color(red: 0.30, green: 0.76, blue: 0.68)      // Material Teal
        case "tests", "test", "__tests__", "spec":
            return Color(red: 0.45, green: 0.78, blue: 0.48)      // Material Green
        case "resources", "assets", "public", "static", "images", "icons":
            return Color(red: 0.94, green: 0.72, blue: 0.30)      // Material Amber
        case ".agents", ".github", ".vscode", ".claude", ".cursor", "skills":
            return Color(red: 0.63, green: 0.55, blue: 0.92)      // Material Deep Purple
        case "scripts", "bin", "tools", "cli":
            return Color(red: 0.33, green: 0.74, blue: 0.92)      // Material Light Blue
        case "views", "components", "ui", "theme":
            return Color(red: 0.44, green: 0.66, blue: 0.96)      // Material Blue
        case "models", "persistence", "runtime", "services":
            return Color(red: 0.92, green: 0.52, blue: 0.44)      // Material Coral
        case "docs", "documentation":
            return Color(red: 0.36, green: 0.76, blue: 0.84)      // Material Cyan
        default:
            return Color(red: 0.58, green: 0.66, blue: 0.72)      // Material Blue-Grey
        }
    }
}

private struct SemanticFolderTintModifier: ViewModifier {
    let folderName: String?
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.foregroundStyle(MaterialFolderIcon.semanticColor(for: folderName))
        } else {
            content
        }
    }
}
