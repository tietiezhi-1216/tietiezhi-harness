import AppKit
import SwiftUI
import TietiezhiHarnessCore
import UniformTypeIdentifiers

@MainActor
final class ProjectDragCoordinator: ObservableObject {
    @Published var draggingProjectID: UUID?
    @Published var dropTargetProjectID: UUID?
    @Published var draggingConversationID: UUID?
    @Published var conversationDropTargetProjectID: UUID?
    @Published var isConversationDropTargetingStandalone = false
    private var pendingMoveTask: Task<Void, Never>?

    func scheduleMove(draggedID: UUID, targetID: UUID, action: @escaping @MainActor () -> Void) {
        dropTargetProjectID = targetID
        pendingMoveTask?.cancel()
        pendingMoveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard !Task.isCancelled, draggingProjectID == draggedID else { return }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                action()
            }
            dropTargetProjectID = nil
        }
    }

    func cancelPendingMove(for targetID: UUID) {
        if dropTargetProjectID == targetID {
            dropTargetProjectID = nil
            pendingMoveTask?.cancel()
            pendingMoveTask = nil
        }
        if conversationDropTargetProjectID == targetID {
            conversationDropTargetProjectID = nil
        }
    }

    func finishDrag() {
        pendingMoveTask?.cancel()
        pendingMoveTask = nil
        draggingProjectID = nil
        dropTargetProjectID = nil
        draggingConversationID = nil
        conversationDropTargetProjectID = nil
        isConversationDropTargetingStandalone = false
    }
}

/// Renders a single collapsible `SidebarProject` row (supporting both Antigravity Folder style
/// and OpenCode Project Logo + vertical guide style) together with its nested conversations.
/// `.onDrag` is strictly scoped to `projectHeaderRow` so dragging a conversation NEVER drags the project.
struct SidebarProjectRowView: View {
    @Bindable var viewModel: AppViewModel
    let project: SidebarProject
    @Binding var hoveredRowID: String?
    @ObservedObject var dragCoordinator: ProjectDragCoordinator
    let onOpenSettings: (SettingsTab) -> Void
    let onRequestRenameConversation: (Conversation) -> Void
    let onRequestRenameProject: (SidebarProject) -> Void

    @StateObject private var projectMenuAnchor = NativeMenuAnchorBox()
    @StateObject private var hoveredButton = LocalState<String?>(nil)
    @StateObject private var isMenuOpen = LocalState<Bool>(false)

    private var projectConversations: [Conversation] {
        viewModel.conversations(for: project)
    }

    private var isActiveProject: Bool {
        viewModel.selectedProjectID == project.id && !viewModel.isActiveConversationStandalone
    }

    private var headerRowID: String {
        "project-\(project.id.uuidString)"
    }

    private var isHeaderHovered: Bool {
        hoveredRowID == headerRowID
    }

    private var showHeaderActions: Bool {
        isHeaderHovered || isMenuOpen.value
    }

    private var isConversationDropTargeted: Bool {
        dragCoordinator.conversationDropTargetProjectID == project.id && dragCoordinator.draggingConversationID != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if dragCoordinator.dropTargetProjectID == project.id,
               dragCoordinator.draggingProjectID != project.id {
                Rectangle()
                    .fill(HarnessTheme.mintAccent.opacity(0.85))
                    .frame(height: 1.5)
                    .padding(.horizontal, 10)
                    .transition(.opacity)
            }

            projectHeaderRow

            if !project.isCollapsed && !projectConversations.isEmpty {
                nestedConversationList
            }
        }
        .padding(.vertical, isConversationDropTargeted ? 2 : 0)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isConversationDropTargeted ? HarnessTheme.mintAccent.opacity(0.06) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isConversationDropTargeted ? HarnessTheme.mintAccent.opacity(0.75) : Color.clear,
                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                )
        )
        .opacity(dragCoordinator.draggingProjectID == project.id ? 0.45 : 1.0)
        .animation(.easeInOut(duration: 0.16), value: dragCoordinator.draggingProjectID)
        .animation(.easeInOut(duration: 0.14), value: dragCoordinator.dropTargetProjectID)
        .animation(.easeInOut(duration: 0.14), value: isConversationDropTargeted)
        .onDrop(
            of: [.text, .fileURL],
            delegate: ProjectRowDropDelegate(
                targetProject: project,
                viewModel: viewModel,
                dragCoordinator: dragCoordinator
            )
        )
    }

    private var projectHeaderRow: some View {
        let isMoreHighlighted = hoveredButton.value == "more" || isMenuOpen.value
        return ZStack {
            // Layer 1: Full-pill hit target covering 100% of width & 30pt height
            Button {
                if projectConversations.isEmpty {
                    viewModel.openDraftConversation(inProjectID: project.id, switchToChat: true)
                } else {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.toggleProjectCollapsed(project.id)
                    }
                }
            } label: {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(showHeaderActions ? HarnessTheme.hoverRowFill : Color.clear)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())

            // Layer 2: Foreground icon/title (pass-through) + interactive hover action buttons on top
            HStack(spacing: 4) {
                HStack(spacing: 8) {
                    projectLeadingIcon
                        .frame(width: 18, height: 18, alignment: .center)
                        .animation(nil, value: isActiveProject)

                    Text(project.name)
                        .font(.system(size: 12.5, weight: isActiveProject ? .semibold : .medium))
                        .foregroundStyle(isActiveProject ? .primary : .secondary)
                        .animation(nil, value: isActiveProject)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if project.isMultiFolderWorkspace {
                        Text("\(project.rootPaths.count)")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }

                    Spacer(minLength: 2)
                }
                .allowsHitTesting(false)

                if showHeaderActions {
                    HStack(spacing: 2) {
                        Button {
                            presentProjectMoreMenu()
                        } label: {
                            Image(systemName: "ellipsis")
                                .rotationEffect(.degrees(90))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(isMoreHighlighted ? .primary : .secondary)
                                .frame(width: 22, height: 22)
                                .background(
                                    Circle()
                                        .fill(isMoreHighlighted ? HarnessTheme.selectedRowFill : Color.clear)
                                )
                                .contentShape(Circle())
                        }
                        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                        .onHover { hovering in
                            if hovering {
                                hoveredButton.value = "more"
                            } else if hoveredButton.value == "more" {
                                hoveredButton.value = nil
                            }
                        }
                        .background(NativeMenuAnchorView(box: projectMenuAnchor))
                        .help("项目操作")

                        Button {
                            Task { await viewModel.createNewConversation(inProjectID: project.id) }
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(hoveredButton.value == "add" ? .primary : .secondary)
                                .frame(width: 22, height: 22)
                                .background(
                                    Circle()
                                        .fill(hoveredButton.value == "add" ? HarnessTheme.selectedRowFill : Color.clear)
                                )
                                .contentShape(Circle())
                        }
                        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                        .onHover { hovering in
                            if hovering {
                                hoveredButton.value = "add"
                            } else if hoveredButton.value == "add" {
                                hoveredButton.value = nil
                            }
                        }
                        .help("在「\(project.name)」中新建对话")
                    }
                    .animation(.easeOut(duration: 0.12), value: hoveredButton.value)
                } else if project.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 2)
                        .allowsHitTesting(false)
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, showHeaderActions ? 4 : 8)
        }
        .frame(height: 30)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                hoveredRowID = headerRowID
            } else {
                if hoveredRowID == headerRowID {
                    hoveredRowID = nil
                }
                if !isMenuOpen.value {
                    hoveredButton.value = nil
                }
            }
        }
        .onDrag {
            dragCoordinator.draggingConversationID = nil
            dragCoordinator.draggingProjectID = project.id
            return NSItemProvider(object: "proj:\(project.id.uuidString)" as NSString)
        }
        .help(projectTooltip)
        .contextMenu {
            Button(project.isPinned ? "取消固定项目" : "固定项目") {
                viewModel.toggleProjectPinned(project.id)
            }
            Button("复制项目名称") {
                viewModel.copyToPasteboard(project.name, notice: "已复制项目名称")
            }
            if !project.primaryPath.isEmpty {
                Button("复制项目路径") {
                    viewModel.copyToPasteboard(project.primaryPath, notice: "已复制项目路径")
                }
            }
            Button("重命名项目…") { onRequestRenameProject(project) }
            Button("项目设置") { onOpenSettings(.project(project.id)) }
            if !project.primaryPath.isEmpty {
                Button("在「访达」中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: project.primaryPath)])
                }
            }
            Divider()
            Button("删除项目", role: .destructive) {
                viewModel.removeProject(project.id)
            }
        }
    }

    private func presentProjectMoreMenu() {
        guard let anchorView = projectMenuAnchor.anchorView else { return }
        isMenuOpen.value = true
        defer {
            isMenuOpen.value = false
            hoveredButton.value = nil
        }
        let dispatcher = MenuActionDispatcher()
        let menu = NSMenu(title: "项目操作")
        menu.autoenablesItems = false
        menu.appearance = anchorView.effectiveAppearance

        menu.addItem(makeMenuItem(
            title: project.isPinned ? "取消固定项目" : "固定项目",
            symbol: project.isPinned ? "pin.slash" : "pin",
            dispatcher: dispatcher
        ) {
            viewModel.toggleProjectPinned(project.id)
        })

        menu.addItem(makeMenuItem(title: "复制项目名称", symbol: "doc.on.doc", dispatcher: dispatcher) {
            viewModel.copyToPasteboard(project.name, notice: "已复制项目名称")
        })

        if !project.primaryPath.isEmpty {
            menu.addItem(makeMenuItem(title: "复制项目路径", symbol: "folder", dispatcher: dispatcher) {
                viewModel.copyToPasteboard(project.primaryPath, notice: "已复制项目路径")
            })
        }

        menu.addItem(makeMenuItem(title: "重命名项目…", symbol: "pencil", dispatcher: dispatcher) {
            onRequestRenameProject(project)
        })

        menu.addItem(makeMenuItem(title: "项目设置", symbol: "gearshape", dispatcher: dispatcher) {
            onOpenSettings(.project(project.id))
        })

        if !project.primaryPath.isEmpty {
            menu.addItem(makeMenuItem(title: "在「访达」中显示", symbol: "macwindow", dispatcher: dispatcher) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: project.primaryPath)])
            })
        }

        menu.addItem(.separator())

        menu.addItem(makeMenuItem(title: "删除项目", symbol: "trash", dispatcher: dispatcher) {
            viewModel.removeProject(project.id)
        })

        let point = NSPoint(x: 0, y: anchorView.isFlipped ? anchorView.bounds.height + 4 : -4)
        _ = withExtendedLifetime(dispatcher) {
            menu.popUp(positioning: nil, at: point, in: anchorView)
        }
    }

    @ViewBuilder
    private var projectLeadingIcon: some View {
        switch viewModel.projectDisplayStyle {
        case .antigravityFolder:
            AnimatedFolderIcon(isOpen: !project.isCollapsed && !projectConversations.isEmpty, size: 14.5)
                .foregroundStyle(isActiveProject ? .primary : .secondary)

        case .openCodeLogo:
            if let img = ProjectLogoDiscoverer.icon(for: project) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 17, height: 17)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            } else {
                Text(ProjectLogoDiscoverer.monogram(for: project.name))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 17, height: 17)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(HarnessTheme.subtleSurface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                    )
            }
        }
    }

    @ViewBuilder
    private var nestedConversationList: some View {
        switch viewModel.projectDisplayStyle {
        case .antigravityFolder:
            VStack(spacing: 1) {
                ForEach(projectConversations) { conv in
                    SidebarConversationRowView(
                        viewModel: viewModel,
                        conversation: conv,
                        owningProject: project,
                        indented: true,
                        showVendorLogo: false,
                        hoveredRowID: $hoveredRowID,
                        dragCoordinator: dragCoordinator,
                        onRequestRename: onRequestRenameConversation
                    )
                }
            }

        case .openCodeLogo:
            HStack(alignment: .top, spacing: 0) {
                Rectangle()
                    .fill(HarnessTheme.hairlineBorder)
                    .frame(width: 1)
                    .padding(.leading, 16.5)
                    .padding(.vertical, 4)

                VStack(spacing: 1) {
                    ForEach(projectConversations) { conv in
                        SidebarConversationRowView(
                            viewModel: viewModel,
                            conversation: conv,
                            owningProject: project,
                            indented: false,
                            showVendorLogo: false,
                            hoveredRowID: $hoveredRowID,
                            dragCoordinator: dragCoordinator,
                            onRequestRename: onRequestRenameConversation
                        )
                    }
                }
                .padding(.leading, 8)
            }
        }
    }

    private var projectTooltip: String {
        if project.isMultiFolderWorkspace {
            return "\(project.name)（\(project.rootPaths.count) 个目录）：\n" + project.rootPaths.joined(separator: "\n")
        }
        return project.primaryPath
    }
}

/// Handles smooth delayed project reordering, conversation-to-project drops, and Finder folder drops.
@MainActor
struct ProjectRowDropDelegate: DropDelegate {
    let targetProject: SidebarProject
    let viewModel: AppViewModel
    let dragCoordinator: ProjectDragCoordinator

    func dropEntered(info: DropInfo) {
        if dragCoordinator.draggingConversationID != nil {
            dragCoordinator.conversationDropTargetProjectID = targetProject.id
            return
        }
        guard let draggedID = dragCoordinator.draggingProjectID, draggedID != targetProject.id else { return }
        dragCoordinator.scheduleMove(draggedID: draggedID, targetID: targetProject.id) {
            viewModel.moveProject(draggedID: draggedID, targetID: targetProject.id)
        }
    }

    func dropExited(info: DropInfo) {
        dragCoordinator.cancelPendingMove(for: targetProject.id)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if dragCoordinator.draggingConversationID != nil || dragCoordinator.draggingProjectID != nil {
            return DropProposal(operation: .move)
        }
        return DropProposal(operation: .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        if let convID = dragCoordinator.draggingConversationID {
            let dest = targetProject.primaryPath
            dragCoordinator.finishDrag()
            if !dest.isEmpty {
                Task { await viewModel.moveConversation(convID, toWorkspacePath: dest) }
            }
            return true
        }
        if let draggedID = dragCoordinator.draggingProjectID {
            if draggedID != targetProject.id {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                    viewModel.moveProject(draggedID: draggedID, targetID: targetProject.id)
                }
            }
            dragCoordinator.finishDrag()
            return true
        }
        let providers = info.itemProviders(for: [.fileURL])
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
                    viewModel.addOrAttachFolder(path: path, toProjectID: targetProject.id)
                }
            }
        }
        return true
    }
}

/// Handles dropping a conversation onto the standalone `对话` section to detach it from a project.
@MainActor
struct StandaloneSectionDropDelegate: DropDelegate {
    let viewModel: AppViewModel
    let dragCoordinator: ProjectDragCoordinator

    func dropEntered(info: DropInfo) {
        if dragCoordinator.draggingConversationID != nil {
            dragCoordinator.isConversationDropTargetingStandalone = true
        }
    }

    func dropExited(info: DropInfo) {
        dragCoordinator.isConversationDropTargetingStandalone = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: dragCoordinator.draggingConversationID != nil ? .move : .forbidden)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let convID = dragCoordinator.draggingConversationID else { return false }
        dragCoordinator.finishDrag()
        Task {
            await viewModel.moveConversation(convID, toWorkspacePath: AppViewModel.scratchWorkspacePath)
        }
        return true
    }
}
