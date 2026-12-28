import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Renders any modular Tietiezhi Octopus Squad avatar combination (750,000+ layered vector variations).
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
        let img = OctopusAvatarRenderer.image(for: recipe, pointSize: pointSize)
        img.size = NSSize(width: pointSize, height: pointSize)
        img.isTemplate = false
        return img
    }
}
