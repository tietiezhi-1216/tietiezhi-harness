import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Compact native in-composer Agent selector (`Tietiezhi` default + `Builder` / `Planner` / `Scout` / `Keeper` / `Courier` + custom user agents).
/// Works seamlessly both before starting a conversation and mid-conversation.
public struct AgentModeSelector: View {
    public let viewModel: AppViewModel
    public let conversation: Conversation
    public let onOpenSettings: (SettingsTab) -> Void

    @StateObject private var anchor = NativeMenuAnchorBox()

    public init(
        viewModel: AppViewModel,
        conversation: Conversation,
        onOpenSettings: @escaping (SettingsTab) -> Void = { _ in }
    ) {
        self.viewModel = viewModel
        self.conversation = conversation
        self.onOpenSettings = onOpenSettings
    }

    private var activeAgent: AgentProfile {
        if let match = viewModel.agents.first(where: { $0.id == conversation.agentID }) {
            return match
        }
        return viewModel.agents.first ?? AgentProfile.builtInPresets[0]
    }

    public var body: some View {
        Button {
            presentMenu()
        } label: {
            HStack(spacing: 5) {
                AgentAvatarView(agent: activeAgent, size: 18)

                Text(activeAgent.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Image(systemName: "chevron.up")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(anchor.isHovered ? HarnessTheme.hoverRowFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in anchor.isHovered = hovering }
        .background(NativeMenuAnchorView(box: anchor))
        .help("切换智能体（对话进行中亦可随时切换）")
    }

    private func presentMenu() {
        guard let anchorView = anchor.anchorView else { return }

        let dispatcher = MenuActionDispatcher()
        let menu = NSMenu(title: "智能体")
        menu.autoenablesItems = false
        menu.showsStateColumn = true
        menu.appearance = anchorView.effectiveAppearance

        menu.addItem(.sectionHeader(title: "智能体"))

        for agent in viewModel.agents {
            let isSelected = agent.id == activeAgent.id
            let item = NSMenuItem(
                title: agent.name,
                action: #selector(MenuActionDispatcher.invoke(_:)),
                keyEquivalent: ""
            )
            item.target = dispatcher
            item.state = isSelected ? .on : .off
            item.toolTip = agent.summary
            item.image = AgentAvatarView.menuIcon(for: agent, pointSize: 18)
                ?? NSImage(systemSymbolName: agent.resolvedAvatarPreset.fallbackSymbol, accessibilityDescription: nil)
            item.forceImageVisible()
            item.representedObject = MenuClosureAction {
                Task {
                    await viewModel.updateActiveSelection(agentID: agent.id)
                }
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())
        let manageItem = NSMenuItem(
            title: "管理智能体…",
            action: #selector(MenuActionDispatcher.invoke(_:)),
            keyEquivalent: ""
        )
        manageItem.target = dispatcher
        manageItem.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        manageItem.forceImageVisible()
        manageItem.representedObject = MenuClosureAction {
            onOpenSettings(.agents)
        }
        menu.addItem(manageItem)

        popUpMenuAboveAnchor(menu, anchorView: anchorView, dispatcher: dispatcher)
    }
}
