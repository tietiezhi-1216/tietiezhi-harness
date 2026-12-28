import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Renders bundled stylized Tietiezhi Octopus Squad character avatars from `Bundle.module/AgentAvatars`.
public struct AgentAvatarView: View {
    public let preset: AgentAvatarPreset
    public var size: CGFloat = 20

    public init(preset: AgentAvatarPreset, size: CGFloat = 20) {
        self.preset = preset
        self.size = size
    }

    public init(agent: AgentProfile, size: CGFloat = 20) {
        self.preset = agent.resolvedAvatarPreset
        self.size = size
    }

    public var body: some View {
        Group {
            if let image = Self.avatarImage(for: preset) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: preset.fallbackSymbol)
                    .font(.system(size: size * 0.65, weight: .medium))
                    .foregroundStyle(HarnessTheme.mintAccent)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(preset.displayName)
    }

    @MainActor
    private static var imageCache: [String: NSImage] = [:]

    @MainActor
    public static func avatarImage(for preset: AgentAvatarPreset) -> NSImage? {
        let key = preset.resourceName
        if let cached = imageCache[key] {
            return cached
        }
        guard let url = Bundle.module.url(
            forResource: key,
            withExtension: "png",
            subdirectory: "AgentAvatars"
        ), let img = NSImage(contentsOf: url) else {
            return nil
        }
        imageCache[key] = img
        return img
    }

    @MainActor
    public static func menuIcon(for agent: AgentProfile, pointSize: CGFloat = 18) -> NSImage? {
        menuIcon(for: agent.resolvedAvatarPreset, pointSize: pointSize)
    }

    @MainActor
    public static func menuIcon(for preset: AgentAvatarPreset, pointSize: CGFloat = 18) -> NSImage? {
        guard let source = avatarImage(for: preset) else { return nil }
        let targetSize = NSSize(width: pointSize, height: pointSize)
        let image = NSImage(size: targetSize, flipped: false) { dstRect in
            NSGraphicsContext.current?.imageInterpolation = .high
            source.draw(
                in: dstRect,
                from: NSRect(origin: .zero, size: source.size),
                operation: .sourceOver,
                fraction: 1.0
            )
            return true
        }
        image.isTemplate = false
        return image
    }
}
