import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class SidebarUIState: ObservableObject {
    @Published var hoveredRowID: String?
    @Published var isAgentPopoverPresented = false
    @Published var hoveredAgentID: UUID?
}

/// Minimal native macOS 26 left sidebar:
/// - Primary nav contains ONLY "新建对话" and "定时自动化".
/// - Clean borderless conversation list for the active workspace (project files live on the RIGHT).
/// - Bottom left Agent role switcher (switchable before & during conversations) + Settings footer.
public struct WorkspaceSidebarView: View {
    @Bindable var viewModel: AppViewModel
    let onOpenSettings: (SettingsTab) -> Void
    let onRequestRename: (Conversation) -> Void

    @StateObject private var ui = SidebarUIState()

    public init(
        viewModel: AppViewModel,
        onOpenSettings: @escaping (SettingsTab) -> Void,
        onRequestRename: @escaping (Conversation) -> Void
    ) {
        self.viewModel = viewModel
        self.onOpenSettings = onOpenSettings
        self.onRequestRename = onRequestRename
    }

    private var workspaceName: String {
        URL(fileURLWithPath: viewModel.workspacePath).lastPathComponent
    }

    private var activeAgent: AgentProfile {
        if let activeID = viewModel.activeConversation?.agentID,
           let match = viewModel.agents.first(where: { $0.id == activeID }) {
            return match
        }
        return viewModel.agents.first ?? AgentProfile.builtInPresets[0]
    }

    private var readyVendorCount: Int {
        viewModel.discoveredCredentials.count
    }

    private var activeProviderLabel: String {
        if let active = viewModel.activeConversation,
           let cred = viewModel.discoveredCredentials[active.vendor] {
            return cred.sourceKind.displayName
        }
        return readyVendorCount > 0 ? "\(readyVendorCount) 已就绪" : "未配置"
    }

    public var body: some View {
        VStack(spacing: 0) {
            // 1. Pinned Primary Nav — strictly ONLY "新建对话" & "定时自动化"
            VStack(spacing: 2) {
                sidebarNavRow(
                    id: "nav-new",
                    icon: "square.and.pencil",
                    title: "新建对话",
                    isActive: false
                ) {
                    Task { await viewModel.createNewConversation() }
                }

                sidebarNavRow(
                    id: "nav-automations",
                    icon: "clock",
                    title: "定时自动化",
                    trailingText: viewModel.automationJobs.isEmpty ? nil : "\(viewModel.automationJobs.count)",
                    isActive: viewModel.isShowingAutomations
                ) {
                    viewModel.showAutomationsView()
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 12)

            // 2. Conversations for Current Workspace
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(workspaceName)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button {
                            viewModel.chooseWorkspaceFolder()
                        } label: {
                            Image(systemName: "folder")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("切换工作区目录：\(viewModel.workspacePath)")
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 2)

                    VStack(spacing: 1) {
                        ForEach(viewModel.conversations) { conv in
                            conversationRow(conv)
                        }
                    }
                    .padding(.horizontal, 10)
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.none, for: .all)

            Divider().overlay(HarnessTheme.hairlineBorder)

            // 3. Left Agent Role Switcher (left-aligned popover) + Settings Footer (Borderless, zero capsules)
            VStack(spacing: 2) {
                Button {
                    ui.isAgentPopoverPresented.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12.5))
                            .foregroundStyle(HarnessTheme.mintAccent)
                            .frame(width: 16)
                        Text(activeAgent.name)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                ui.isAgentPopoverPresented
                                    ? HarnessTheme.selectedRowFill
                                    : (ui.hoveredRowID == "footer-agent" ? HarnessTheme.hoverRowFill : Color.clear)
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in ui.hoveredRowID = hovering ? "footer-agent" : nil }
                .help("切换当前对话的 Agent 角色（对话进行中也可随时切换）")
                .popover(isPresented: $ui.isAgentPopoverPresented, arrowEdge: .trailing) {
                    agentRolePopover
                }

                HStack(spacing: 8) {
                    Button {
                        onOpenSettings(.providers)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "gearshape")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .frame(width: 16)
                            Text("设置")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(ui.hoveredRowID == "footer-settings" ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in ui.hoveredRowID = hovering ? "footer-settings" : nil }
                    .help("偏好设置 (⌘,)")

                    Spacer()

                    Button {
                        onOpenSettings(.providers)
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(readyVendorCount > 0 ? HarnessTheme.statusSuccess : HarnessTheme.statusWarning)
                                .frame(width: 6, height: 6)
                            Text(activeProviderLabel)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .help("查看厂商凭据与配置")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
    }

    private var agentRolePopover: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("切换 Agent 角色")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)

            Divider().overlay(HarnessTheme.hairlineBorder)

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(viewModel.agents) { agent in
                        let isSelected = agent.id == activeAgent.id
                        Button {
                            ui.isAgentPopoverPresented = false
                            Task {
                                await viewModel.updateActiveSelection(agentID: agent.id)
                            }
                        } label: {
                            HStack(spacing: 9) {
                                VendorLogoView(vendor: agent.defaultVendor, size: 15)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(agent.name)
                                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(agent.summary)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(HarnessTheme.mintAccent)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6.5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? HarnessTheme.selectedRowFill
                                            : (ui.hoveredAgentID == agent.id ? HarnessTheme.hoverRowFill : Color.clear)
                                    )
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in ui.hoveredAgentID = hovering ? agent.id : nil }
                    }
                }
                .padding(6)
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: 240)

            Divider().overlay(HarnessTheme.hairlineBorder)

            Button {
                ui.isAgentPopoverPresented = false
                onOpenSettings(.agents)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text("在设置中管理 Agent 与技能…")
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 268)
        .background(HarnessTheme.canvasBackground)
    }

    private func sidebarNavRow(
        id: String,
        icon: String,
        title: String,
        trailingText: String? = nil,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(isActive ? Color.primary : Color.secondary)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: isActive ? .medium : .regular))
                    .foregroundStyle(.primary)
                Spacer()
                if let trailingText {
                    Text(trailingText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isActive
                            ? HarnessTheme.selectedRowFill
                            : (ui.hoveredRowID == id ? HarnessTheme.hoverRowFill : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in ui.hoveredRowID = hovering ? id : nil }
    }

    private func conversationRow(_ conv: Conversation) -> some View {
        let isSelected = !viewModel.isShowingAutomations && viewModel.selectedConversationID == conv.id
        let isRunning = viewModel.runningConversationIDs.contains(conv.id)
        let rowID = "conv-\(conv.id.uuidString)"

        return Button {
            Task { await viewModel.selectConversation(conv.id) }
        } label: {
            HStack(spacing: 8) {
                if isRunning {
                    ProgressView()
                        .scaleEffect(0.42)
                        .frame(width: 14, height: 14)
                } else {
                    VendorLogoView(vendor: conv.vendor, size: 14)
                }

                Text(conv.title)
                    .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Text(relativeTime(conv.updatedAt))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize()
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isSelected
                            ? HarnessTheme.selectedRowFill
                            : (ui.hoveredRowID == rowID ? HarnessTheme.hoverRowFill : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in ui.hoveredRowID = hovering ? rowID : nil }
        .contextMenu {
            Button("重命名") { onRequestRename(conv) }
            Divider()
            Button("删除对话", role: .destructive) {
                Task { await viewModel.deleteConversation(id: conv.id) }
            }
        }
    }

    private func relativeTime(_ date: Date) -> String {
        let sec = Int(Date().timeIntervalSince(date))
        if sec < 60 { return "刚刚" }
        if sec < 3600 { return "\(sec / 60)m" }
        if sec < 86_400 { return "\(sec / 3600)h" }
        return "\(sec / 86_400)d"
    }
}
