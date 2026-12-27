import AppKit
import SwiftUI
import TietiezhiHarnessCore
import UniformTypeIdentifiers

@MainActor
private final class SidebarUIState: ObservableObject {
    @Published var hoveredRowID: String?
    @Published var draggingProjectID: UUID?
}

/// Native macOS 26 multi-project & standalone-conversation sidebar:
/// - Top-left brand title (`Tietiezhi Harness` + transparent octopus mascot) on a unified 18px left grid.
/// - Pinned primary nav containing strictly ONLY "新建对话" & "定时自动化".
/// - Collapsible `项目` section supporting BOTH Antigravity Folder style (default, multi-folder workspaces)
///   and OpenCode Project Logo style (local project icons + vertical thread guide), with per-project collapse,
///   drag-and-drop project reordering, Finder folder drops, `+` add/create menu, and customize/sort/filter menu.
/// - Collapsible `对话` section for standalone conversations backed by a virtual scratch workspace (Antigravity style).
/// - Divider-free borderless bottom Settings footer.
public struct WorkspaceSidebarView: View {
    @Bindable var viewModel: AppViewModel
    let onOpenSettings: (SettingsTab) -> Void
    let onRequestRename: (Conversation) -> Void
    let onRequestRenameProject: (SidebarProject) -> Void

    @StateObject private var ui = SidebarUIState()
    @StateObject private var addProjectAnchor = NativeMenuAnchorBox()
    @StateObject private var customizeAnchor = NativeMenuAnchorBox()

    public init(
        viewModel: AppViewModel,
        onOpenSettings: @escaping (SettingsTab) -> Void,
        onRequestRename: @escaping (Conversation) -> Void,
        onRequestRenameProject: @escaping (SidebarProject) -> Void = { _ in }
    ) {
        self.viewModel = viewModel
        self.onOpenSettings = onOpenSettings
        self.onRequestRename = onRequestRename
        self.onRequestRenameProject = onRequestRenameProject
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
            .padding(.bottom, 14)

            // 2. Scrollable Collapsible `项目` + `对话` Sections
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    projectsSection

                    if viewModel.showStandaloneConversationsSection {
                        standaloneSection
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.none, for: .all)

            // 3. Borderless Settings Footer (ZERO divider line above)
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

    // MARK: - Collapsible `项目` Section

    private var projectsSection: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.toggleProjectsSectionCollapsed()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("项目")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        if viewModel.isProjectsSectionCollapsed || ui.hoveredRowID == "section-projects" {
                            Image(systemName: viewModel.isProjectsSectionCollapsed ? "chevron.right" : "chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("折叠或展开项目列表")

                Spacer()

                Button {
                    presentAddProjectMenu()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(addProjectAnchor.isHovered ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in addProjectAnchor.isHovered = hovering }
                .background(NativeMenuAnchorView(box: addProjectAnchor))
                .help("添加项目文件夹或创建多文件夹工作区")

                Button {
                    presentCustomizeSidebarMenu()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(viewModel.projectFilter != .all ? HarnessTheme.mintAccent : .secondary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(customizeAnchor.isHovered ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in customizeAnchor.isHovered = hovering }
                .background(NativeMenuAnchorView(box: customizeAnchor))
                .help("自定义边栏：切换样式、排序、筛选与折叠")
            }
            .padding(.horizontal, 8)
            .onHover { hovering in ui.hoveredRowID = hovering ? "section-projects" : nil }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                handleFolderDropToAddProject(providers)
            }

            if !viewModel.isProjectsSectionCollapsed {
                if viewModel.displayedSidebarProjects.isEmpty {
                    Button {
                        viewModel.addProjectFromFolderPanel()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                                .frame(width: 18, alignment: .center)
                            Text(viewModel.projectFilter == .withConversations ? "暂无包含对话的项目" : "点击添加项目文件夹…")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    ForEach(viewModel.displayedSidebarProjects) { project in
                        SidebarProjectRowView(
                            viewModel: viewModel,
                            project: project,
                            hoveredRowID: $ui.hoveredRowID,
                            draggingProjectID: $ui.draggingProjectID,
                            onRequestRenameConversation: onRequestRename,
                            onRequestRenameProject: onRequestRenameProject
                        )
                    }
                }
            }
        }
    }

    // MARK: - Collapsible `对话` Section (Antigravity Standalone Conversations)

    private var standaloneSection: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.toggleStandaloneSectionCollapsed()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("对话")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        if viewModel.isStandaloneSectionCollapsed || ui.hoveredRowID == "section-standalone" {
                            Image(systemName: viewModel.isStandaloneSectionCollapsed ? "chevron.right" : "chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("折叠或展开独立对话（使用虚拟工作区）")

                Spacer()

                Button {
                    Task { await viewModel.createStandaloneConversation() }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(ui.hoveredRowID == "standalone-add" ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in ui.hoveredRowID = hovering ? "standalone-add" : nil }
                .help("新建独立对话（不绑定本地项目，运行于独立虚拟目录）")
            }
            .padding(.horizontal, 8)
            .onHover { hovering in ui.hoveredRowID = hovering ? "section-standalone" : nil }

            if !viewModel.isStandaloneSectionCollapsed {
                if viewModel.standaloneConversations.isEmpty {
                    Text("点击右侧 + 开始独立对话")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 1) {
                        ForEach(viewModel.standaloneConversations) { conv in
                            SidebarConversationRowView(
                                viewModel: viewModel,
                                conversation: conv,
                                indented: false,
                                showVendorLogo: false,
                                hoveredRowID: $ui.hoveredRowID,
                                onRequestRename: onRequestRename
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - Native macOS 26 Sidebar Action Menus

    private func presentAddProjectMenu() {
        guard let anchorView = addProjectAnchor.anchorView else { return }
        let dispatcher = MenuActionDispatcher()
        let menu = NSMenu(title: "添加项目")
        menu.autoenablesItems = false
        menu.appearance = anchorView.effectiveAppearance

        let addSingle = NSMenuItem(
            title: "添加项目文件夹…",
            action: #selector(MenuActionDispatcher.invoke(_:)),
            keyEquivalent: ""
        )
        addSingle.target = dispatcher
        addSingle.image = NSImage(systemSymbolName: "folder.badge.plus", accessibilityDescription: nil)
        addSingle.representedObject = MenuClosureAction {
            viewModel.addProjectFromFolderPanel()
        }
        menu.addItem(addSingle)

        let addMulti = NSMenuItem(
            title: "新建多文件夹工作区…",
            action: #selector(MenuActionDispatcher.invoke(_:)),
            keyEquivalent: ""
        )
        addMulti.target = dispatcher
        addMulti.image = NSImage(systemSymbolName: "rectangle.stack.badge.plus", accessibilityDescription: nil)
        addMulti.representedObject = MenuClosureAction {
            viewModel.createMultiFolderWorkspaceFromPanel()
        }
        menu.addItem(addMulti)

        let point = NSPoint(x: 0, y: anchorView.isFlipped ? anchorView.bounds.height + 4 : -4)
        _ = withExtendedLifetime(dispatcher) {
            menu.popUp(positioning: nil, at: point, in: anchorView)
        }
    }

    private func presentCustomizeSidebarMenu() {
        guard let anchorView = customizeAnchor.anchorView else { return }
        let dispatcher = MenuActionDispatcher()
        let menu = NSMenu(title: "自定义边栏")
        menu.autoenablesItems = false
        menu.appearance = anchorView.effectiveAppearance

        menu.addItem(.sectionHeader(title: "项目展示样式"))
        for style in SidebarProjectDisplayStyle.allCases {
            let item = NSMenuItem(
                title: style.displayName,
                action: #selector(MenuActionDispatcher.invoke(_:)),
                keyEquivalent: ""
            )
            item.target = dispatcher
            item.state = viewModel.projectDisplayStyle == style ? .on : .off
            item.representedObject = MenuClosureAction {
                withAnimation(.easeInOut(duration: 0.14)) {
                    viewModel.setProjectDisplayStyle(style)
                }
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "项目排序"))
        for order in SidebarProjectSortOrder.allCases {
            let item = NSMenuItem(
                title: order.displayName,
                action: #selector(MenuActionDispatcher.invoke(_:)),
                keyEquivalent: ""
            )
            item.target = dispatcher
            item.state = viewModel.projectSortOrder == order ? .on : .off
            item.representedObject = MenuClosureAction {
                withAnimation(.easeInOut(duration: 0.14)) {
                    viewModel.setProjectSortOrder(order)
                }
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "筛选与折叠"))
        for filter in SidebarProjectFilter.allCases {
            let item = NSMenuItem(
                title: filter.displayName,
                action: #selector(MenuActionDispatcher.invoke(_:)),
                keyEquivalent: ""
            )
            item.target = dispatcher
            item.state = viewModel.projectFilter == filter ? .on : .off
            item.representedObject = MenuClosureAction {
                viewModel.setProjectFilter(filter)
            }
            menu.addItem(item)
        }

        let expandAll = NSMenuItem(
            title: "展开全部项目",
            action: #selector(MenuActionDispatcher.invoke(_:)),
            keyEquivalent: ""
        )
        expandAll.target = dispatcher
        expandAll.representedObject = MenuClosureAction {
            withAnimation(.easeInOut(duration: 0.16)) {
                viewModel.setAllProjectsCollapsed(false)
            }
        }
        menu.addItem(expandAll)

        let collapseAll = NSMenuItem(
            title: "折叠全部项目",
            action: #selector(MenuActionDispatcher.invoke(_:)),
            keyEquivalent: ""
        )
        collapseAll.target = dispatcher
        collapseAll.representedObject = MenuClosureAction {
            withAnimation(.easeInOut(duration: 0.16)) {
                viewModel.setAllProjectsCollapsed(true)
            }
        }
        menu.addItem(collapseAll)

        menu.addItem(.separator())
        let toggleStandalone = NSMenuItem(
            title: "显示独立「对话」分区",
            action: #selector(MenuActionDispatcher.invoke(_:)),
            keyEquivalent: ""
        )
        toggleStandalone.target = dispatcher
        toggleStandalone.state = viewModel.showStandaloneConversationsSection ? .on : .off
        toggleStandalone.representedObject = MenuClosureAction {
            viewModel.toggleShowStandaloneSection()
        }
        menu.addItem(toggleStandalone)

        let point = NSPoint(x: 0, y: anchorView.isFlipped ? anchorView.bounds.height + 4 : -4)
        _ = withExtendedLifetime(dispatcher) {
            menu.popUp(positioning: nil, at: point, in: anchorView)
        }
    }

    private func handleFolderDropToAddProject(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else {
                    url = item as? URL
                }
                guard let path = url?.path else { return }
                Task { @MainActor in
                    viewModel.addOrAttachFolder(path: path, toProjectID: nil)
                }
            }
        }
        return true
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
}
