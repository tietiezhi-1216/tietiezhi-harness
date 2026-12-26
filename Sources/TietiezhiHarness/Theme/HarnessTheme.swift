import AppKit
import SwiftUI

/// Cohesive macOS native design tokens inspired by Codex Desktop, Claude Desktop, and OpenCode.
/// Adapts seamlessly to Dark and Light appearances without garish default system fills.
public enum HarnessTheme {
    // MARK: - Surface Layers

    public static let canvasBackground = adaptive(
        dark: NSColor(srgbRed: 0.082, green: 0.086, blue: 0.098, alpha: 1.0),   // #151619
        light: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1.0)   // #FFFFFF
    )

    public static let sidebarBackground = adaptive(
        dark: NSColor(srgbRed: 0.106, green: 0.110, blue: 0.125, alpha: 1.0),   // #1B1C20
        light: NSColor(srgbRed: 0.961, green: 0.965, blue: 0.973, alpha: 1.0)   // #F5F6F8
    )

    public static let elevatedSurface = adaptive(
        dark: NSColor(srgbRed: 0.125, green: 0.131, blue: 0.151, alpha: 1.0),   // #202127
        light: NSColor(srgbRed: 0.976, green: 0.980, blue: 0.986, alpha: 1.0)   // #F9FAFB
    )

    public static let secondarySurface = adaptive(
        dark: NSColor(srgbRed: 0.155, green: 0.163, blue: 0.188, alpha: 1.0),   // #272A30
        light: NSColor(srgbRed: 0.937, green: 0.945, blue: 0.961, alpha: 1.0)   // #EFF1F5
    )

    public static let codeBlockBackground = adaptive(
        dark: NSColor(srgbRed: 0.059, green: 0.063, blue: 0.078, alpha: 1.0),   // #0F1014
        light: NSColor(srgbRed: 0.957, green: 0.965, blue: 0.976, alpha: 1.0)   // #F4F6F9
    )

    public static let userBubbleFill = adaptive(
        dark: NSColor(srgbRed: 0.149, green: 0.157, blue: 0.184, alpha: 1.0),   // #26282F
        light: NSColor(srgbRed: 0.945, green: 0.953, blue: 0.969, alpha: 1.0)   // #F1F3F7
    )

    public static let selectedRowFill = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.085),
        light: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.075)
    )

    public static let hoverRowFill = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.048),
        light: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.045)
    )

    // MARK: - Borders & Dividers

    public static let hairlineBorder = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.065),
        light: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.085)
    )

    public static let structuralDivider = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.07),
        light: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.09)
    )

    public static let strongBorder = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.16),
        light: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.16)
    )

    // MARK: - Brand & Monochrome Actions

    /// Signature Tietiezhi Mint-Teal derived from the octopus mascot.
    public static let mintAccent = adaptive(
        dark: NSColor(srgbRed: 0.34, green: 0.82, blue: 0.76, alpha: 1.0),
        light: NSColor(srgbRed: 0.12, green: 0.64, blue: 0.58, alpha: 1.0)
    )

    public static let primaryActionBackground = adaptive(
        dark: NSColor(srgbRed: 0.94, green: 0.95, blue: 0.97, alpha: 1.0),
        light: NSColor(srgbRed: 0.10, green: 0.11, blue: 0.13, alpha: 1.0)
    )

    public static let primaryActionForeground = adaptive(
        dark: NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0),
        light: NSColor(white: 1.0, alpha: 1.0)
    )

    public static let statusSuccess = adaptive(
        dark: NSColor(srgbRed: 0.27, green: 0.80, blue: 0.55, alpha: 1.0),
        light: NSColor(srgbRed: 0.11, green: 0.62, blue: 0.38, alpha: 1.0)
    )

    public static let statusWarning = adaptive(
        dark: NSColor(srgbRed: 0.96, green: 0.68, blue: 0.25, alpha: 1.0),
        light: NSColor(srgbRed: 0.82, green: 0.48, blue: 0.05, alpha: 1.0)
    )

    public static let statusDanger = adaptive(
        dark: NSColor(srgbRed: 0.95, green: 0.38, blue: 0.38, alpha: 1.0),
        light: NSColor(srgbRed: 0.82, green: 0.20, blue: 0.22, alpha: 1.0)
    )

    // MARK: - Typography & Layout Metrics

    public static let chatMaxWidth: CGFloat = 780
    public static let headerHeight: CGFloat = 44
    public static let sidebarDefaultWidth: CGFloat = 252
    public static let cardCornerRadius: CGFloat = 12
    public static let composerCornerRadius: CGFloat = 18

    public static func adaptive(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }
}

// MARK: - Reusable Button Styles

/// Crisp monochrome primary action button (like Codex / Claude / Linear).
public struct HarnessPrimaryButtonStyle: ButtonStyle {
    public var compact: Bool = false

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 12.5, weight: .medium))
            .foregroundStyle(HarnessTheme.primaryActionForeground)
            .padding(.horizontal, compact ? 11 : 14)
            .padding(.vertical, compact ? 5.5 : 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(HarnessTheme.primaryActionBackground.opacity(configuration.isPressed ? 0.82 : 1.0))
            )
    }
}

/// Subtle bordered secondary action button.
public struct HarnessSecondaryButtonStyle: ButtonStyle {
    public var compact: Bool = false

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 12.5, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, compact ? 10 : 12)
            .padding(.vertical, compact ? 5 : 6.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(configuration.isPressed ? HarnessTheme.selectedRowFill : HarnessTheme.secondarySurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 1)
            )
    }
}

/// Minimal ghost icon toggle for headers and sidebars.
public struct HarnessIconToggleStyle: ButtonStyle {
    public var isActive: Bool

    public init(isActive: Bool = false) {
        self.isActive = isActive
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13.5, weight: .regular))
            .foregroundStyle(isActive ? Color.primary : Color.secondary)
            .frame(width: 28, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isActive
                            ? HarnessTheme.selectedRowFill
                            : (configuration.isPressed ? HarnessTheme.hoverRowFill : Color.clear)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// Subtle container card modifier for Settings and Inspector views.
public struct HarnessCardModifier: ViewModifier {
    public var cornerRadius: CGFloat
    public var padding: CGFloat

    public init(cornerRadius: CGFloat = HarnessTheme.cardCornerRadius, padding: CGFloat = 16) {
        self.cornerRadius = cornerRadius
        self.padding = padding
    }

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(HarnessTheme.elevatedSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 1)
            )
    }
}

public extension View {
    func harnessCard(cornerRadius: CGFloat = HarnessTheme.cardCornerRadius, padding: CGFloat = 16) -> some View {
        modifier(HarnessCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}

/// Configures the hosting macOS NSWindow for a seamless modern titlebar (like Codex / Linear / Zed).
public struct WindowChromeConfigurator: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            guard let window = view?.window else { return }
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = false
            window.backgroundColor = NSColor(HarnessTheme.canvasBackground)
        }
        return view
    }

    public func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Enables dragging the window by custom header areas.
public struct WindowDragArea: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> NSView {
        DraggableHeaderNSView()
    }

    public func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DraggableHeaderNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
    }
}
