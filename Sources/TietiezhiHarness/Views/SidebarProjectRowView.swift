import AppKit
import SwiftUI
import TietiezhiHarnessCore
import UniformTypeIdentifiers

@MainActor
final class ProjectDragCoordinator: ObservableObject {
    @Published var draggingProjectID: UUID?
    @Published var dropTargetProjectID: UUID?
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
    }

    func finishDrag() {
        pendingMoveTask?.cancel()
        pendingMoveTask = nil
        draggingProjectID = nil
        dropTargetProjectID = nil
    }
}

/// Renders a single collapsible `SidebarProject` row (supporting both Antigravity Folder style
/// and OpenCode Project Logo + vertical guide style) together with its nested conversations and delayed smooth drag-and-drop.
struct SidebarProjectRowView: View {
    @Bindable var viewModel: AppViewModel
    let project: SidebarProject
    @Binding var hoveredRowID: String?
    @ObservedObject var dragCoordinator: ProjectDragCoordinator
    let onRequestRenameConversation: (Conversation) -> Void
    let onRequestRenameProject: (SidebarProject) -> Void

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
        .opacity(dragCoordinator.draggingProjectID == project.id ? 0.45 : 1.0)
        .animation(.easeInOut(duration: 0.18), value: dragCoordinator.draggingProjectID)
        .animation(.easeInOut(duration: 0.14), value: dragCoordinator.dropTargetProjectID)
        .onDrag {
            dragCoordinator.draggingProjectID = project.id
            return NSItemProvider(object: project.id.uuidString as NSString)
        }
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
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    viewModel.toggleProjectCollapsed(project.id)
                }
            } label: {
                HStack(spacing: 8) {
                    projectLeadingIcon
                        .frame(width: 18, height: 18, alignment: .center)

                    Text(project.name)
                        .font(.system(size: 12.5, weight: isActiveProject ? .semibold : .medium))
                        .foregroundStyle(isActiveProject ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if project.isMultiFolderWorkspace {
                        Text("\(project.rootPaths.count)")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isHeaderHovered {
                Button {
                    Task { await viewModel.createNewConversation(inProjectID: project.id) }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .help("在「\(project.name)」中新建对话")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5.5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isHeaderHovered ? HarnessTheme.hoverRowFill : Color.clear)
        )
        .onHover { hovering in hoveredRowID = hovering ? headerRowID : nil }
        .help(projectTooltip)
        .contextMenu {
            Button("在此项目新建对话") {
                Task { await viewModel.createNewConversation(inProjectID: project.id) }
            }
            Button(project.isCollapsed ? "展开项目对话" : "折叠项目对话") {
                withAnimation(.easeInOut(duration: 0.16)) {
                    viewModel.toggleProjectCollapsed(project.id)
                }
            }
            Divider()
            Button("添加文件夹到此工作区…") {
                viewModel.addFolderToProject(project.id)
            }
            Button("重命名项目…") {
                onRequestRenameProject(project)
            }
            if !project.primaryPath.isEmpty {
                Button("在 Finder 中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: project.primaryPath)])
                }
            }
            Divider()
            Button("移出项目列表", role: .destructive) {
                viewModel.removeProject(project.id)
            }
        }
    }

    @ViewBuilder
    private var projectLeadingIcon: some View {
        switch viewModel.projectDisplayStyle {
        case .antigravityFolder:
            AnimatedFolderIcon(isOpen: !project.isCollapsed, size: 14.5)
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
                        indented: true,
                        showVendorLogo: false,
                        hoveredRowID: $hoveredRowID,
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
                            indented: false,
                            showVendorLogo: false,
                            hoveredRowID: $hoveredRowID,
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

/// Reusable borderless conversation row shared by project-nested threads and standalone `对话` threads.
struct SidebarConversationRowView: View {
    @Bindable var viewModel: AppViewModel
    let conversation: Conversation
    let indented: Bool
    let showVendorLogo: Bool
    @Binding var hoveredRowID: String?
    let onRequestRename: (Conversation) -> Void

    private var isSelected: Bool {
        !viewModel.isShowingAutomations && viewModel.selectedConversationID == conversation.id
    }

    private var isRunning: Bool {
        viewModel.runningConversationIDs.contains(conversation.id)
    }

    private var rowID: String {
        "conv-\(conversation.id.uuidString)"
    }

    var body: some View {
        Button {
            Task { await viewModel.selectConversation(conversation.id) }
        } label: {
            HStack(spacing: 8) {
                if isRunning {
                    ProgressView()
                        .scaleEffect(0.42)
                        .frame(width: 14, height: 14)
                } else if showVendorLogo {
                    VendorLogoView(vendor: conversation.vendor, size: 14)
                        .frame(width: 18, height: 14, alignment: .center)
                }

                Text(conversation.title)
                    .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Text(relativeTime(conversation.updatedAt))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize()
            }
            .padding(.leading, indented ? 26 : 8)
            .padding(.trailing, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isSelected
                            ? HarnessTheme.selectedRowFill
                            : (hoveredRowID == rowID ? HarnessTheme.hoverRowFill : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in hoveredRowID = hovering ? rowID : nil }
        .contextMenu {
            Button("重命名") { onRequestRename(conversation) }
            Divider()
            Button("删除对话", role: .destructive) {
                Task { await viewModel.deleteConversation(id: conversation.id) }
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

/// Handles both smooth delayed drag reordering of `SidebarProject` rows AND Finder folder drops onto a project.
@MainActor
struct ProjectRowDropDelegate: DropDelegate {
    let targetProject: SidebarProject
    let viewModel: AppViewModel
    let dragCoordinator: ProjectDragCoordinator

    func dropEntered(info: DropInfo) {
        guard let draggedID = dragCoordinator.draggingProjectID, draggedID != targetProject.id else { return }
        dragCoordinator.scheduleMove(draggedID: draggedID, targetID: targetProject.id) {
            viewModel.moveProject(draggedID: draggedID, targetID: targetProject.id)
        }
    }

    func dropExited(info: DropInfo) {
        dragCoordinator.cancelPendingMove(for: targetProject.id)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: dragCoordinator.draggingProjectID != nil ? .move : .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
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
