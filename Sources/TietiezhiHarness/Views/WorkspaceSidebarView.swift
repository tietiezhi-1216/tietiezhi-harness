import AppKit
import SwiftUI
import TietiezhiHarnessCore
import UniformTypeIdentifiers

@MainActor
private final class SidebarUIState: ObservableObject {
    @Published var hoveredRowID: String?
    @Published var isProjectsHeaderHovered = false
    @Published var isStandaloneHeaderHovered = false
}

/// Native macOS 26 multi-project & standalone-conversation sidebar:
/// - Clean top-left titlebar with Search (`🔍`) placed right beside the sidebar toggle (zero cluttering logo/title).
/// - Pinned primary nav containing strictly ONLY "新建对话" & "自动化".
/// - Collapsible `项目` section supporting BOTH Antigravity Folder style (animated open/closed folder)
///   and OpenCode Project Logo style, with unified "创建项目" modal, delayed smooth drag reordering,
///   Finder folder drops, and customize/sort/filter menu.
/// - Collapsible `对话` section for standalone conversations (virtual scratch workspace).
/// - Clean full-width bottom Settings row (zero green dot / CLI status clutter, zero divider line).
public struct WorkspaceSidebarView: View {
    @Bindable var viewModel: AppViewModel
    let isFullScreen: Bool
    let onOpenSettings: (SettingsTab) -> Void
    let onRequestRename: (Conversation) -> Void
    let onRequestRenameProject: (SidebarProject) -> Void
    let onRequestCreateProject: () -> Void
    let onToggleSidebar: () -> Void

    @StateObject private var ui = SidebarUIState()
    @StateObject private var dragCoordinator = ProjectDragCoordinator()
    @StateObject private var customizeAnchor = NativeMenuAnchorBox()

    public init(
        viewModel: AppViewModel,
        isFullScreen: Bool = false,
        onOpenSettings: @escaping (SettingsTab) -> Void,
        onRequestRename: @escaping (Conversation) -> Void,
        onRequestRenameProject: @escaping (SidebarProject) -> Void = { _ in },
        onRequestCreateProject: @escaping () -> Void = {},
        onToggleSidebar: @escaping () -> Void = {}
    ) {
        self.viewModel = viewModel
        self.isFullScreen = isFullScreen
        self.onOpenSettings = onOpenSettings
        self.onRequestRename = onRequestRename
        self.onRequestRenameProject = onRequestRenameProject
        self.onRequestCreateProject = onRequestCreateProject
        self.onToggleSidebar = onToggleSidebar
    }

    public var body: some View {
        VStack(spacing: 0) {
            // 0. Top 52pt titlebar row:
            //    - Windowed mode: clears authentic macOS 26 Tahoe traffic lights (x=19..77, midY=26)
            //      and aligns [🔍  ◫] dead-level at midY=26.
            //    - Full-screen mode: traffic lights disappear, so expand search into a full-width
            //      trigger bar alongside [◫] to eliminate top-left emptiness.
            HStack(spacing: isFullScreen ? 6 : 4) {
                if isFullScreen {
                    Button {
                        viewModel.isSearchPopoverPresented.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12, weight: .regular))
                                .foregroundStyle(.secondary)
                            Text("搜索对话…")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("⌘K")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(
                                    ui.hoveredRowID == "sidebar-search"
                                        ? HarnessTheme.hoverRowFill
                                        : HarnessTheme.subtleSurface.opacity(0.65)
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(HarnessTheme.hairlineBorder.opacity(0.85), lineWidth: 0.7)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in ui.hoveredRowID = hovering ? "sidebar-search" : nil }
                    .help("搜索历史对话 (⌘K)")
                    .popover(isPresented: $viewModel.isSearchPopoverPresented, arrowEdge: .bottom) {
                        ConversationSearchPopover(viewModel: viewModel)
                    }
                } else {
                    Spacer(minLength: 88)

                    Button {
                        viewModel.isSearchPopoverPresented.toggle()
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14.5, weight: .regular))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(ui.hoveredRowID == "sidebar-search" ? HarnessTheme.hoverRowFill : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in ui.hoveredRowID = hovering ? "sidebar-search" : nil }
                    .help("搜索历史对话 (⌘K)")
                    .popover(isPresented: $viewModel.isSearchPopoverPresented, arrowEdge: .bottom) {
                        ConversationSearchPopover(viewModel: viewModel)
                    }
                }

                Button {
                    onToggleSidebar()
                } label: {
                    Image(systemName: "sidebar.leading")
                        .font(.system(size: 14.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(ui.hoveredRowID == "sidebar-toggle" ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in ui.hoveredRowID = hovering ? "sidebar-toggle" : nil }
                .help("隐藏或显示边栏")
            }
            .padding(.leading, isFullScreen ? 12 : 0)
            .padding(.trailing, 12)
            .frame(height: 52, alignment: .center)

            // 1. Pinned Primary Nav — strictly ONLY "新建对话" & "自动化"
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
                    title: "自动化",
                    trailingText: viewModel.automationJobs.isEmpty ? nil : "\(viewModel.automationJobs.count)",
                    isActive: viewModel.isShowingAutomations
                ) {
                    viewModel.showAutomationsView()
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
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

            // 3. Full-width Borderless Settings Row (ZERO divider line, ZERO CLI green dot clutter)
            Button {
                onOpenSettings(.general)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, alignment: .center)
                    Text("设置")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(ui.hoveredRowID == "footer-settings" ? HarnessTheme.hoverRowFill : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in ui.hoveredRowID = hovering ? "footer-settings" : nil }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .help("偏好设置 (⌘,)")
        }
    }

    // MARK: - Collapsible `项目` Section

    private var projectsSection: some View {
        let showCustomize = ui.isProjectsHeaderHovered || viewModel.projectFilter != .all
        return VStack(alignment: .leading, spacing: 3) {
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
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(viewModel.isProjectsSectionCollapsed ? 0 : 90))
                            .opacity(viewModel.isProjectsSectionCollapsed || ui.isProjectsHeaderHovered ? 1 : 0)
                            .animation(.easeInOut(duration: 0.14), value: viewModel.isProjectsSectionCollapsed)
                            .animation(.easeInOut(duration: 0.14), value: ui.isProjectsHeaderHovered)
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("折叠或展开项目列表")

                Spacer()

                Button(action: onRequestCreateProject) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(ui.hoveredRowID == "projects-add" ? .primary : .secondary)
                        .frame(width: 22, height: 22)
                        .background(
                            Circle()
                                .fill(ui.hoveredRowID == "projects-add" ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in ui.hoveredRowID = hovering ? "projects-add" : nil }
                .opacity(ui.isProjectsHeaderHovered ? 1 : 0)
                .allowsHitTesting(ui.isProjectsHeaderHovered)
                .animation(.easeInOut(duration: 0.14), value: ui.isProjectsHeaderHovered)
                .help("创建新项目")

                Button {
                    presentCustomizeSidebarMenu()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(viewModel.projectFilter != .all ? HarnessTheme.mintAccent : (customizeAnchor.isHovered ? .primary : .secondary))
                        .frame(width: 22, height: 22)
                        .background(
                            Circle()
                                .fill(customizeAnchor.isHovered ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in customizeAnchor.isHovered = hovering }
                .background(NativeMenuAnchorView(box: customizeAnchor))
                .opacity(showCustomize ? 1 : 0)
                .allowsHitTesting(showCustomize)
                .animation(.easeInOut(duration: 0.14), value: showCustomize)
                .help("自定义边栏：切换样式、排序、筛选与折叠")
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .contentShape(Rectangle())
            .onHover { hovering in ui.isProjectsHeaderHovered = hovering }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                handleFolderDropToAddProject(providers)
            }

            if !viewModel.isProjectsSectionCollapsed {
                ForEach(viewModel.displayedSidebarProjects) { project in
                    SidebarProjectRowView(
                        viewModel: viewModel,
                        project: project,
                        hoveredRowID: $ui.hoveredRowID,
                        dragCoordinator: dragCoordinator,
                        onOpenSettings: onOpenSettings,
                        onRequestRenameConversation: onRequestRename,
                        onRequestRenameProject: onRequestRenameProject
                    )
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
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(viewModel.isStandaloneSectionCollapsed ? 0 : 90))
                            .opacity(viewModel.isStandaloneSectionCollapsed || ui.isStandaloneHeaderHovered ? 1 : 0)
                            .animation(.easeInOut(duration: 0.14), value: viewModel.isStandaloneSectionCollapsed)
                            .animation(.easeInOut(duration: 0.14), value: ui.isStandaloneHeaderHovered)
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("折叠或展开独立对话")

                Spacer()

                Button {
                    Task { await viewModel.createStandaloneConversation() }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(ui.hoveredRowID == "standalone-add" ? .primary : .secondary)
                        .frame(width: 22, height: 22)
                        .background(
                            Circle()
                                .fill(ui.hoveredRowID == "standalone-add" ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in ui.hoveredRowID = hovering ? "standalone-add" : nil }
                .opacity(ui.isStandaloneHeaderHovered ? 1 : 0)
                .allowsHitTesting(ui.isStandaloneHeaderHovered)
                .animation(.easeInOut(duration: 0.14), value: ui.isStandaloneHeaderHovered)
                .help("新建独立对话")
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .contentShape(Rectangle())
            .onHover { hovering in ui.isStandaloneHeaderHovered = hovering }

            if !viewModel.isStandaloneSectionCollapsed && !viewModel.standaloneConversations.isEmpty {
                VStack(spacing: 1) {
                    ForEach(viewModel.standaloneConversations) { conv in
                        SidebarConversationRowView(
                            viewModel: viewModel,
                            conversation: conv,
                            owningProject: nil,
                            indented: false,
                            showVendorLogo: false,
                            hoveredRowID: $ui.hoveredRowID,
                            dragCoordinator: dragCoordinator,
                            onRequestRename: onRequestRename
                        )
                    }
                }
            }
        }
        .padding(.vertical, dragCoordinator.isConversationDropTargetingStandalone ? 2 : 0)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(dragCoordinator.isConversationDropTargetingStandalone ? HarnessTheme.mintAccent.opacity(0.06) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    dragCoordinator.isConversationDropTargetingStandalone ? HarnessTheme.mintAccent.opacity(0.75) : Color.clear,
                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                )
        )
        .onDrop(
            of: [.text],
            delegate: StandaloneSectionDropDelegate(viewModel: viewModel, dragCoordinator: dragCoordinator)
        )
    }

    // MARK: - Customize Sidebar Menu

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

        let toggleArchived = NSMenuItem(
            title: "显示已归档对话",
            action: #selector(MenuActionDispatcher.invoke(_:)),
            keyEquivalent: ""
        )
        toggleArchived.target = dispatcher
        toggleArchived.state = viewModel.showArchivedConversations ? .on : .off
        toggleArchived.representedObject = MenuClosureAction {
            viewModel.toggleShowArchivedConversations()
        }
        menu.addItem(toggleArchived)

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
