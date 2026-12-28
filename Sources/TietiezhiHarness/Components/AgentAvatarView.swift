import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Renders any modular 11-dimension Tietiezhi Octopus Squad avatar combination.
public struct AgentAvatarView: View {
    public let recipe: OctopusAvatarRecipe
    public var size: CGFloat = 20

    public init(recipe: OctopusAvatarRecipe, size: CGFloat = 20) {
        self.recipe = recipe
        self.size = size
    }

    public init(preset: AgentAvatarPreset, size: CGFloat = 20) {
        self.recipe = preset.recipe
        self.size = size
    }

    public init(agent: AgentProfile, size: CGFloat = 20) {
        self.recipe = agent.resolvedAvatarRecipe
        self.size = size
    }

    public var body: some View {
        Image(nsImage: OctopusAvatarRenderer.image(for: recipe, pointSize: size))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityLabel(recipe.presetMatch?.displayName ?? "章鱼角色头像")
    }

    @MainActor
    public static func menuIcon(for agent: AgentProfile, pointSize: CGFloat = 18) -> NSImage? {
        menuIcon(for: agent.resolvedAvatarRecipe, pointSize: pointSize)
    }

    @MainActor
    public static func menuIcon(for preset: AgentAvatarPreset, pointSize: CGFloat = 18) -> NSImage? {
        menuIcon(for: preset.recipe, pointSize: pointSize)
    }

    @MainActor
    public static func menuIcon(for recipe: OctopusAvatarRecipe, pointSize: CGFloat = 18) -> NSImage? {
        let source = OctopusAvatarRenderer.image(for: recipe, pointSize: pointSize * 2)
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
