import AppKit
import SwiftUI

/// Pixel-accurate Google Material Icons `folder` SVG geometry normalized to a 24×24 coordinate space.
/// Used for monochrome UI chrome (`useSemanticColor == false`) and fallback safety.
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
struct MaterialFolderOpenShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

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

        p.move(to: pt(4, 8))
        p.addLine(to: pt(20, 8))
        p.addLine(to: pt(20, 18))
        p.addLine(to: pt(4, 18))
        p.closeSubpath()
        return p
    }
}

/// Cached loader for bundled MIT-licensed VS Code `material-icon-theme` SVG folder icons,
/// rendered natively at vector Retina resolution via macOS `NSImage` (`_NSSVGImageRep`).
@MainActor
final class MaterialFolderIconLibrary {
    static let shared = MaterialFolderIconLibrary()

    private struct FolderIconsManifest: Decodable {
        let `default`: String
        let defaultExpanded: String
        let root: String
        let rootExpanded: String
        let folderNames: [String: String]
        let lightFolderNames: [String: String]
    }

    private let manifest: FolderIconsManifest
    private var imageCache: [String: NSImage] = [:]

    private init() {
        if let url = Bundle.module.url(
            forResource: "folder-icons-map",
            withExtension: "json",
            subdirectory: "MaterialFolderIcons"
        ),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(FolderIconsManifest.self, from: data) {
            self.manifest = decoded
        } else {
            self.manifest = FolderIconsManifest(
                default: "folder",
                defaultExpanded: "folder-open",
                root: "folder-root",
                rootExpanded: "folder-root-open",
                folderNames: [:],
                lightFolderNames: [:]
            )
        }
    }

    func iconName(
        folderName: String?,
        parentFolderName: String?,
        isOpen: Bool,
        isRoot: Bool,
        isLight: Bool
    ) -> String {
        if isRoot {
            return isOpen ? manifest.rootExpanded : manifest.root
        }

        if let rawName = folderName, !rawName.isEmpty {
            let lowerName = rawName.lowercased()
            var candidateKeys: [String] = []
            if let rawParent = parentFolderName?.lowercased(), !rawParent.isEmpty {
                candidateKeys.append("\(rawParent)/\(lowerName)")
                if rawParent.hasPrefix(".") {
                    candidateKeys.append("\(rawParent.dropFirst())/\(lowerName)")
                }
            }
            candidateKeys.append(lowerName)

            for key in candidateKeys {
                let matched = (isLight ? manifest.lightFolderNames[key] : nil) ?? manifest.folderNames[key]
                if let base = matched {
                    if isOpen {
                        if base.hasSuffix("_light") {
                            return base.replacingOccurrences(of: "_light", with: "-open_light")
                        }
                        return "\(base)-open"
                    }
                    return base
                }
            }
        }

        return isOpen ? manifest.defaultExpanded : manifest.default
    }

    func image(
        folderName: String?,
        parentFolderName: String?,
        isOpen: Bool,
        isRoot: Bool,
        isLight: Bool
    ) -> NSImage? {
        let resolved = iconName(
            folderName: folderName,
            parentFolderName: parentFolderName,
            isOpen: isOpen,
            isRoot: isRoot,
            isLight: isLight
        )
        if let img = loadSVG(named: resolved) {
            return img
        }
        let fallback = isOpen ? manifest.defaultExpanded : manifest.default
        if resolved != fallback {
            return loadSVG(named: fallback)
        }
        return nil
    }

    private func loadSVG(named name: String) -> NSImage? {
        if let cached = imageCache[name] {
            return cached
        }
        guard let url = Bundle.module.url(
            forResource: name,
            withExtension: "svg",
            subdirectory: "MaterialFolderIcons"
        ),
              let img = NSImage(contentsOf: url) else {
            return nil
        }
        img.isTemplate = false
        imageCache[name] = img
        return img
    }
}

/// Unified folder icon:
/// - `useSemanticColor == false`: clean monochrome Material silhouette for sidebar chrome & settings.
/// - `useSemanticColor == true`: authentic VS Code Material Icon Theme SVG with closed/open, light/dark,
///   root folder, and `parent/child` path rules.
public struct MaterialFolderIcon: View {
    public let isOpen: Bool
    public let size: CGFloat
    public let folderName: String?
    public let parentFolderName: String?
    public let isRoot: Bool
    public let useSemanticColor: Bool

    @Environment(\.colorScheme) private var colorScheme

    public init(
        isOpen: Bool = false,
        size: CGFloat = 15,
        folderName: String? = nil,
        parentFolderName: String? = nil,
        isRoot: Bool = false,
        useSemanticColor: Bool = false
    ) {
        self.isOpen = isOpen
        self.size = size
        self.folderName = folderName
        self.parentFolderName = parentFolderName
        self.isRoot = isRoot
        self.useSemanticColor = useSemanticColor
    }

    public var body: some View {
        if useSemanticColor,
           let svgImage = MaterialFolderIconLibrary.shared.image(
               folderName: folderName,
               parentFolderName: parentFolderName,
               isOpen: isOpen,
               isRoot: isRoot,
               isLight: colorScheme == .light
           ) {
            Image(nsImage: svgImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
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
    }

    public static func semanticColor(for folderName: String?) -> Color {
        guard let raw = folderName?.lowercased() else {
            return Color(red: 0.56, green: 0.64, blue: 0.68)
        }
        switch raw {
        case "sources", "src", "lib", "core":
            return Color(red: 0.30, green: 0.76, blue: 0.68)
        case "tests", "test", "__tests__", "spec":
            return Color(red: 0.45, green: 0.78, blue: 0.48)
        case "resources", "assets", "public", "static", "images", "icons":
            return Color(red: 0.94, green: 0.72, blue: 0.30)
        case ".agents", ".github", ".vscode", ".claude", ".cursor", "skills":
            return Color(red: 0.63, green: 0.55, blue: 0.92)
        case "scripts", "bin", "tools", "cli":
            return Color(red: 0.33, green: 0.74, blue: 0.92)
        case "views", "components", "ui", "theme":
            return Color(red: 0.44, green: 0.66, blue: 0.96)
        case "models", "persistence", "runtime", "services":
            return Color(red: 0.92, green: 0.52, blue: 0.44)
        case "docs", "documentation":
            return Color(red: 0.36, green: 0.76, blue: 0.84)
        default:
            return Color(red: 0.58, green: 0.66, blue: 0.72)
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
