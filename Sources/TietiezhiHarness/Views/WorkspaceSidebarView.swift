import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class SidebarUIState: ObservableObject {
    @Published var hoveredRowID: String?
}

/// Minimal native macOS 26 left sidebar:
/// - Top-left app brand title (`Tietiezhi Harness` + transparent octopus mascot).
/// - Unified 18px icon-column alignment grid across title, primary nav, workspace folder header, conversations, and Settings.
/// - Primary nav strictly contains ONLY "新建对话" and "定时自动化".
/// - Zero bottom divider line (floating cleanly like Antigravity / OpenCode).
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

    private var enabledVendorCount: Int {
        viewModel.enabledModelVendors.count
    }

    private var activeProviderLabel: String {
        if let active = viewModel.activeConversation,
           viewModel.isVendorEnabledInModelPicker(active.vendor),
           let cred = viewModel.discoveredCredentials[active.vendor] {
            return cred.sourceKind.displayName
        }
        return enabledVendorCount > 0 ? "\(enabledVendorCount) 已就绪" : "未配置"
    }

    public var body: some View {
        VStack(spacing: 0) {
            // 0. Top-left Brand Title (strict 18px left grid)
            HStack(spacing: 8) {
                AppMascotView(size: 18)
                    .frame(width: 18, alignment: .center)
                Text("Tietiezhi Harness")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 10)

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
            .padding(.bottom, 12)

            // 2. Workspace Directory Header + Conversations (same 18px leading icon column)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    Button {
                        viewModel.chooseWorkspaceFolder()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "folder")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(width: 18, alignment: .center)
                            Text(workspaceName)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                            if ui.hoveredRowID == "workspace-header" {
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(ui.hoveredRowID == "workspace-header" ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in ui.hoveredRowID = hovering ? "workspace-header" : nil }
                    .help("点击切换当前工作区目录：\(viewModel.workspacePath)")

                    ForEach(viewModel.conversations) { conv in
                        conversationRow(conv)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.none, for: .all)

            // 3. Borderless Settings Footer (ZERO divider line above, unified 18px left icon grid)
            HStack(spacing: 8) {
                Button {
                    onOpenSettings(.providers)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, alignment: .center)
                        Text("设置")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 8)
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
                            .fill(enabledVendorCount > 0 ? HarnessTheme.statusSuccess : HarnessTheme.statusWarning)
                            .frame(width: 6, height: 6)
                        Text(activeProviderLabel)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .help("查看厂商凭据与 API 配置")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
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
                    .frame(width: 18, alignment: .center)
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
            .padding(.horizontal, 8)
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
                Group {
                    if isRunning {
                        ProgressView()
                            .scaleEffect(0.42)
                    } else {
                        VendorLogoView(vendor: conv.vendor, size: 14)
                    }
                }
                .frame(width: 18, height: 14, alignment: .center)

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
            .padding(.horizontal, 8)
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
