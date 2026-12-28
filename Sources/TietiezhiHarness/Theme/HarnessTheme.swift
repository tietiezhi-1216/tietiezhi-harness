import AppKit
import SwiftUI

/// Borderless macOS 26/27 adaptive design tokens.
/// Avoids nested cards-inside-cards and capsules; relies on native Liquid Glass chrome,
/// generous whitespace, and delicate hairline dividers.
public enum HarnessTheme {
    // MARK: - Surface Layers

    public static let canvasBackground = adaptive(
        dark: NSColor(srgbRed: 0.080, green: 0.084, blue: 0.095, alpha: 1.0),   // #141518
        light: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1.0)   // #FFFFFF
    )

    public static let subtleSurface = adaptive(
        dark: NSColor(srgbRed: 0.112, green: 0.118, blue: 0.135, alpha: 1.0),   // #1C1E22
        light: NSColor(srgbRed: 0.965, green: 0.969, blue: 0.978, alpha: 1.0)   // #F6F7F9
    )

    public static let codeBlockBackground = adaptive(
        dark: NSColor(srgbRed: 0.055, green: 0.059, blue: 0.075, alpha: 1.0),   // #0E0F13
        light: NSColor(srgbRed: 0.957, green: 0.965, blue: 0.976, alpha: 1.0)   // #F4F6F9
    )

    public static let userBubbleFill = adaptive(
        dark: NSColor(srgbRed: 0.135, green: 0.143, blue: 0.168, alpha: 1.0),   // #22242B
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

    // MARK: - Dividers & Hairlines

    public static let hairlineBorder = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.08),
        light: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.09)
    )

    public static let strongBorder = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.16),
        light: NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.16)
    )

    // MARK: - Explicit Adaptive Text (immune to macOS 26 NSGlassEffectView inspector vibrancy glitches)

    public static let primaryText = adaptive(
        dark: NSColor(srgbRed: 0.92, green: 0.93, blue: 0.95, alpha: 1.0),
        light: NSColor(srgbRed: 0.10, green: 0.11, blue: 0.13, alpha: 1.0)
    )

    public static let secondaryText = adaptive(
        dark: NSColor(srgbRed: 0.64, green: 0.66, blue: 0.71, alpha: 1.0),
        light: NSColor(srgbRed: 0.36, green: 0.39, blue: 0.44, alpha: 1.0)
    )

    public static let tertiaryText = adaptive(
        dark: NSColor(srgbRed: 0.46, green: 0.48, blue: 0.53, alpha: 1.0),
        light: NSColor(srgbRed: 0.54, green: 0.57, blue: 0.62, alpha: 1.0)
    )

    // MARK: - Brand & Monochrome Actions

    public static let mintAccent = adaptive(
        dark: NSColor(srgbRed: 0.31, green: 0.80, blue: 0.77, alpha: 1.0),
        light: NSColor(srgbRed: 0.11, green: 0.64, blue: 0.59, alpha: 1.0)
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

    // MARK: - Layout Metrics

    public static let chatMaxWidth: CGFloat = 780
    public static let composerCornerRadius: CGFloat = 16

    public static func adaptive(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }
}

// MARK: - Reusable Borderless Button Styles

public struct HarnessPrimaryButtonStyle: ButtonStyle {
    public var compact: Bool = false

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 12.5, weight: .medium))
            .foregroundStyle(HarnessTheme.primaryActionForeground)
            .padding(.horizontal, compact ? 11 : 13)
            .frame(minHeight: compact ? 26 : 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(HarnessTheme.primaryActionBackground.opacity(configuration.isPressed ? 0.82 : 1.0))
            )
    }
}

public struct HarnessSecondaryButtonStyle: ButtonStyle {
    public var compact: Bool = false

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 12.5, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, compact ? 10 : 13)
            .frame(minHeight: compact ? 26 : 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(configuration.isPressed ? HarnessTheme.selectedRowFill : HarnessTheme.subtleSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
            )
    }
}

public struct HarnessGhostButtonStyle: ButtonStyle {
    public var isActive: Bool = false

    public init(isActive: Bool = false) {
        self.isActive = isActive
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .regular))
            .foregroundStyle(isActive ? Color.primary : Color.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isActive
                            ? HarnessTheme.selectedRowFill
                            : (configuration.isPressed ? HarnessTheme.hoverRowFill : Color.clear)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// Plain hit-testing button style without macOS `PlainButtonStyle`'s press-dimming flash.
public struct HarnessNoPressFeedbackButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
