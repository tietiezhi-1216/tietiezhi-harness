import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class SidebarUIState: ObservableObject {
    @Published var isProjectExpanded = true
    @Published var isFilesExpanded = false
    @Published var isSearchVisible = false
    @Published var hoveredRowID: String?
}

/// Unified Codex / Antigravity / Claude Desktop style left sidebar:
/// Clean top actions -> Expandable Project Workspace (Threads + Collapsible Project Folder Tree) -> Minimal Settings footer.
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

    private var readyVendorCount: Int {
        viewModel.discoveredCredentials.count
    }

    private var activeProviderBadge: String {
        if let active = viewModel.activeConversation,
           let cred = viewModel.discoveredCredentials[active.vendor] {
            return cred.sourceKind.displayName
        }
        return readyVendorCount > 0 ? "\(readyVendorCount) 厂商就绪" : "配置厂商"
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Top bar integrated with macOS traffic lights
            ZStack {
                WindowDragArea()
                HStack(spacing: 4) {
                    Spacer().frame(width: 70) // Clear macOS traffic lights
                    Spacer()

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.isSidebarVisible = false
                        }
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .buttonStyle(HarnessIconToggleStyle())
                    .help("收起侧边栏 (⌘\\)")

                    Button {
                        Task { await viewModel.createNewConversation() }
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .buttonStyle(HarnessIconToggleStyle())
                    .help("新建对话 (⌘N)")
                }
                .padding(.trailing, 10)
            }
            .frame(height: HarnessTheme.headerHeight)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. Primary Quick Actions (Codex / Claude style)
                    VStack(spacing: 2) {
                        sidebarActionRow(
                            id: "nav-new-chat",
                            icon: "square.and.pencil",
                            title: "新建对话",
                            isActive: false
                        ) {
                            Task { await viewModel.createNewConversation() }
                        }

                        sidebarActionRow(
                            id: "nav-automations",
                            icon: "clock.arrow.circlepath",
                            title: "定时自动化",
                            badge: viewModel.automationJobs.isEmpty ? nil : "\(viewModel.automationJobs.count)",
                            isActive: viewModel.isShowingAutomations
                        ) {
                            viewModel.showAutomationsView()
                        }

                        sidebarActionRow(
                            id: "nav-agents",
                            icon: "sparkles",
                            title: "Agent 与技能",
                            isActive: false
                        ) {
                            onOpenSettings(.agents)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 4)

                    // 2. Projects Section (Expandable Workspace -> Threads + Folder Tree)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("项目")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.tertiary)
                            Spacer()
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    ui.isSearchVisible.toggle()
                                    if !ui.isSearchVisible { viewModel.conversationSearchQuery = "" }
                                }
                            } label: {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(ui.isSearchVisible ? HarnessTheme.mintAccent : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("筛选对话")

                            Button {
                                viewModel.chooseWorkspaceFolder()
                            } label: {
                                Image(systemName: "folder.badge.plus")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("切换项目目录")
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 2)

                        if ui.isSearchVisible {
                            HStack(spacing: 6) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                                TextField("搜索对话…", text: $viewModel.conversationSearchQuery)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12))
                                if !viewModel.conversationSearchQuery.isEmpty {
                                    Button {
                                        viewModel.conversationSearchQuery = ""
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(HarnessTheme.secondarySurface.opacity(0.7))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                            )
                            .padding(.horizontal, 10)
                            .padding(.bottom, 4)
                        }

                        // Expandable Project Header Row
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Image(systemName: ui.isProjectExpanded ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 10)
                                Image(systemName: ui.isProjectExpanded ? "folder.fill" : "folder")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                                Text(workspaceName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button {
                                    Task { await viewModel.createNewConversation() }
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("在此项目新建对话")
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(ui.hoveredRowID == "project-root" ? HarnessTheme.hoverRowFill : Color.clear)
                            )
                            .contentShape(Rectangle())
                            .onHover { hovering in ui.hoveredRowID = hovering ? "project-root" : nil }
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    ui.isProjectExpanded.toggle()
                                }
                            }
                            .padding(.horizontal, 8)

                            if ui.isProjectExpanded {
                                // Conversations inside this project
                                VStack(spacing: 1) {
                                    ForEach(viewModel.filteredConversations) { conv in
                                        conversationRow(conv)
                                    }
                                }
                                .padding(.leading, 14)
                                .padding(.trailing, 8)

                                // Collapsible Project Folder Tree right inside the sidebar
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Image(systemName: ui.isFilesExpanded ? "chevron.down" : "chevron.right")
                                            .font(.system(size: 8.5, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                            .frame(width: 10)
                                        Image(systemName: "doc.on.doc")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                        Text("项目文件")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        if !viewModel.openFileTabs.isEmpty {
                                            Text("\(viewModel.openFileTabs.count)")
                                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(HarnessTheme.secondarySurface, in: Capsule())
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(ui.hoveredRowID == "project-files" ? HarnessTheme.hoverRowFill : Color.clear)
                                    )
                                    .contentShape(Rectangle())
                                    .onHover { hovering in ui.hoveredRowID = hovering ? "project-files" : nil }
                                    .onTapGesture {
                                        withAnimation(.easeInOut(duration: 0.16)) {
                                            ui.isFilesExpanded.toggle()
                                        }
                                    }

                                    if ui.isFilesExpanded {
                                        FileBrowserSidebarView(
                                            workspacePath: viewModel.workspacePath,
                                            selectedPath: viewModel.openFileTabs.first(where: { $0.id == viewModel.selectedFileTabID })?.path
                                        ) { filePath in
                                            viewModel.openFile(at: filePath)
                                        }
                                        .padding(.leading, 8)
                                        .padding(.top, 2)
                                    }
                                }
                                .padding(.leading, 14)
                                .padding(.trailing, 8)
                                .padding(.top, 6)
                            }
                        }
                    }
                }
                .padding(.bottom, 12)
            }

            Divider().overlay(HarnessTheme.hairlineBorder)

            // 3. Minimal Single-Row Footer (Settings + Connected Provider Status)
            HStack(spacing: 8) {
                Button {
                    onOpenSettings(.providers)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Text("设置")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(ui.hoveredRowID == "footer-settings" ? HarnessTheme.hoverRowFill : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .onHover { hovering in ui.hoveredRowID = hovering ? "footer-settings" : nil }
                .help("打开设置 (⌘,)")

                Spacer()

                Button {
                    onOpenSettings(.providers)
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(readyVendorCount > 0 ? HarnessTheme.statusSuccess : HarnessTheme.statusWarning)
                            .frame(width: 6, height: 6)
                        Text(activeProviderBadge)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(HarnessTheme.secondarySurface.opacity(0.65))
                    )
                }
                .buttonStyle(.plain)
                .help("管理模型厂商与凭据")
            }
            .padding(.horizontal, 10)
            .frame(height: 44)
        }
        .background(HarnessTheme.sidebarBackground)
    }

    private func sidebarActionRow(
        id: String,
        icon: String,
        title: String,
        badge: String? = nil,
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
                if let badge {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(HarnessTheme.secondarySurface, in: Capsule())
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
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
                    VendorLogoView(vendor: conv.vendor, size: 14, showBadgeBackground: false)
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
            .padding(.horizontal, 10)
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
