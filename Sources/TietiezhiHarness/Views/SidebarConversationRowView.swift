import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Reusable Antigravity-style conversation row shared by project-nested and standalone `对话` threads:
/// - Tight selection/hover pill (indentation applied OUTSIDE the pill background so there is zero wide left gap).
/// - Isolated single-conversation `.onDrag` (dragging a conversation moves ONLY that conversation, never its parent project).
/// - On hover, swaps timestamp for 2 quick buttons: Archive (`archivebox`) + More (`⋮`) native cascading menu
///   featuring Rename, Pin conversation/project, Copy submenu (title / ID / project name / path), Archive, and Delete.
struct SidebarConversationRowView: View {
    @Bindable var viewModel: AppViewModel
    let conversation: Conversation
    let owningProject: SidebarProject?
    let indented: Bool
    let showVendorLogo: Bool
    @Binding var hoveredRowID: String?
    @ObservedObject var dragCoordinator: ProjectDragCoordinator
    let onRequestRename: (Conversation) -> Void

    @StateObject private var menuAnchor = NativeMenuAnchorBox()
    @StateObject private var hoveredButton = LocalState<String?>(nil)
    @StateObject private var isMenuOpen = LocalState<Bool>(false)
    @StateObject private var isEditingTitle = LocalState<Bool>(false)

    private var isSelected: Bool {
        !viewModel.isShowingAutomations && viewModel.selectedConversationID == conversation.id
    }

    private var isRunning: Bool {
        viewModel.runningConversationIDs.contains(conversation.id)
    }

    private var isPinned: Bool {
        viewModel.pinnedConversationIDs.contains(conversation.id)
    }

    private var isArchived: Bool {
        viewModel.archivedConversationIDs.contains(conversation.id)
    }

    private var rowID: String {
        "conv-\(conversation.id.uuidString)"
    }

    private var isHovered: Bool {
        hoveredRowID == rowID
    }

    private var showActions: Bool {
        isHovered || isMenuOpen.value
    }

    private var isMoreHighlighted: Bool {
        hoveredButton.value == "more" || isMenuOpen.value
    }

    private var isDraggingThis: Bool {
        dragCoordinator.draggingConversationID == conversation.id
    }

    private var displayTitle: String {
        viewModel.conversations.first(where: { $0.id == conversation.id })?.title ?? conversation.title
    }

    var body: some View {
        Group {
            if isEditingTitle.value {
                editingRow
            } else {
                displayRow
            }
        }
    }

    private var editingRow: some View {
        HStack(spacing: 6) {
            leadingStatusOrLogo
            InlineRenameTextField(
                initialText: displayTitle,
                fontSize: 12.5,
                fontWeight: isSelected ? .medium : .regular,
                onCommit: { newTitle in
                    commitInlineRename(newTitle)
                },
                onCancel: {
                    isEditingTitle.value = false
                }
            )
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(HarnessTheme.selectedRowFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(HarnessTheme.strongBorder, lineWidth: 1)
        )
        .padding(.leading, indented ? 14 : 0)
    }

    @ViewBuilder
    private var leadingStatusOrLogo: some View {
        if isRunning {
            ProgressView()
                .scaleEffect(0.42)
                .frame(width: 14, height: 14)
        } else if showVendorLogo {
            VendorLogoView(vendor: conversation.vendor, size: 14)
                .frame(width: 16, height: 14, alignment: .center)
        }
    }

    private var displayRow: some View {
        ZStack {
            // Layer 1: Full-pill hit target covering 100% of width & 30pt height (zero edge/padding dead zones)
            Button {
                let event = NSApp.currentEvent
                let isDoubleClick = (event?.type == .leftMouseUp || event?.type == .leftMouseDown)
                    && (event?.clickCount ?? 0) >= 2
                if isDoubleClick {
                    beginInlineRename()
                } else {
                    Task { await viewModel.selectConversation(conversation.id) }
                }
            } label: {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? HarnessTheme.selectedRowFill
                            : (showActions ? HarnessTheme.hoverRowFill : Color.clear)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())

            // Layer 2: Foreground title/status/timestamp (pass-through) + interactive hover action buttons on top
            HStack(spacing: 4) {
                HStack(spacing: 6) {
                    leadingStatusOrLogo

                    Text(displayTitle)
                        .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isArchived ? .tertiary : (isSelected ? .primary : .secondary))
                        .animation(nil, value: isSelected)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 2)
                }
                .allowsHitTesting(false)

                if showActions {
                    HStack(spacing: 2) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                viewModel.toggleConversationArchived(conversation.id)
                            }
                        } label: {
                            Image(systemName: isArchived ? "tray.and.arrow.up" : "archivebox")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(hoveredButton.value == "archive" ? .primary : .secondary)
                                .frame(width: 22, height: 22)
                                .background(
                                    Circle()
                                        .fill(hoveredButton.value == "archive" ? HarnessTheme.selectedRowFill : Color.clear)
                                )
                                .contentShape(Circle())
                        }
                        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                        .onHover { hovering in
                            if hovering {
                                hoveredButton.value = "archive"
                            } else if hoveredButton.value == "archive" {
                                hoveredButton.value = nil
                            }
                        }
                        .help(isArchived ? "取消归档" : "归档对话")

                        Button {
                            presentMoreMenu()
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
                        .background(NativeMenuAnchorView(box: menuAnchor))
                        .help("更多操作")
                    }
                    .animation(.easeOut(duration: 0.12), value: hoveredButton.value)
                } else {
                    HStack(spacing: 5) {
                        if isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        if isArchived {
                            Image(systemName: "archivebox")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.tertiary)
                        }
                        Text(relativeTime(conversation.updatedAt))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .fixedSize()
                    }
                    .allowsHitTesting(false)
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, showActions ? 4 : 8)
        }
        .frame(height: 30)
        .padding(.leading, indented ? 14 : 0)
        .opacity(isDraggingThis ? 0.45 : 1.0)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                hoveredRowID = rowID
            } else {
                if hoveredRowID == rowID {
                    hoveredRowID = nil
                }
                if !isMenuOpen.value {
                    hoveredButton.value = nil
                }
            }
        }
        .onDrag {
            dragCoordinator.draggingProjectID = nil
            dragCoordinator.draggingConversationID = conversation.id
            return NSItemProvider(object: "conv:\(conversation.id.uuidString)" as NSString)
        }
        .contextMenu {
            Button("重命名") { beginInlineRename() }
            Button(isPinned ? "取消固定" : "固定此对话") {
                viewModel.toggleConversationPinned(conversation.id)
            }
            if let project = owningProject {
                Button(project.isPinned ? "取消固定整个项目" : "固定整个项目") {
                    viewModel.toggleProjectPinned(project.id)
                }
            }
            Divider()
            Menu("复制") {
                Button("对话名称") {
                    viewModel.copyToPasteboard(conversation.title, notice: "已复制对话名称")
                }
                Button("对话 ID") {
                    viewModel.copyToPasteboard(conversation.id.uuidString, notice: "已复制对话 ID")
                }
                Button("项目名称") {
                    viewModel.copyToPasteboard(owningProject?.name ?? "独立对话", notice: "已复制项目名称")
                }
                Button("项目路径") {
                    viewModel.copyToPasteboard(conversation.workspacePath, notice: "已复制项目路径")
                }
            }
            Divider()
            Button(isArchived ? "取消归档" : "归档") {
                viewModel.toggleConversationArchived(conversation.id)
            }
            Button("删除", role: .destructive) {
                Task { await viewModel.deleteConversation(id: conversation.id) }
            }
        }
    }

    private func presentMoreMenu() {
        guard let anchorView = menuAnchor.anchorView else { return }
        isMenuOpen.value = true
        defer {
            isMenuOpen.value = false
            hoveredButton.value = nil
        }
        let dispatcher = MenuActionDispatcher()
        let menu = NSMenu(title: "对话操作")
        menu.autoenablesItems = false
        menu.appearance = anchorView.effectiveAppearance

        menu.addItem(makeMenuItem(title: "重命名", symbol: "pencil", dispatcher: dispatcher) {
            beginInlineRename()
        })

        menu.addItem(makeMenuItem(
            title: isPinned ? "取消固定" : "固定此对话",
            symbol: isPinned ? "pin.slash" : "pin",
            dispatcher: dispatcher
        ) {
            viewModel.toggleConversationPinned(conversation.id)
        })

        if let project = owningProject {
            menu.addItem(makeMenuItem(
                title: project.isPinned ? "取消固定整个项目" : "固定整个项目",
                symbol: project.isPinned ? "pin.slash" : "pin",
                dispatcher: dispatcher
            ) {
                viewModel.toggleProjectPinned(project.id)
            })
        }

        menu.addItem(.separator())

        // Cascading `复制 >` submenu matching Antigravity
        let copyItem = NSMenuItem(title: "复制", action: nil, keyEquivalent: "")
        copyItem.image = menuSymbolImage("doc.on.doc")
        let copySubmenu = NSMenu(title: "复制")
        copySubmenu.autoenablesItems = false
        copySubmenu.appearance = anchorView.effectiveAppearance

        copySubmenu.addItem(makeMenuItem(title: "对话名称", symbol: nil, dispatcher: dispatcher) {
            viewModel.copyToPasteboard(conversation.title, notice: "已复制对话名称")
        })
        copySubmenu.addItem(makeMenuItem(title: "对话 ID", symbol: nil, dispatcher: dispatcher) {
            viewModel.copyToPasteboard(conversation.id.uuidString, notice: "已复制对话 ID")
        })
        copySubmenu.addItem(makeMenuItem(title: "项目名称", symbol: nil, dispatcher: dispatcher) {
            viewModel.copyToPasteboard(owningProject?.name ?? "独立对话", notice: "已复制项目名称")
        })
        copySubmenu.addItem(makeMenuItem(title: "项目路径", symbol: nil, dispatcher: dispatcher) {
            viewModel.copyToPasteboard(conversation.workspacePath, notice: "已复制项目路径")
        })
        copyItem.submenu = copySubmenu
        menu.addItem(copyItem)

        menu.addItem(.separator())

        menu.addItem(makeMenuItem(
            title: isArchived ? "取消归档" : "归档",
            symbol: isArchived ? "tray.and.arrow.up" : "archivebox",
            dispatcher: dispatcher
        ) {
            withAnimation(.easeInOut(duration: 0.16)) {
                viewModel.toggleConversationArchived(conversation.id)
            }
        })

        menu.addItem(makeMenuItem(title: "删除", symbol: "trash", dispatcher: dispatcher) {
            Task { await viewModel.deleteConversation(id: conversation.id) }
        })

        let point = NSPoint(x: 0, y: anchorView.isFlipped ? anchorView.bounds.height + 4 : -4)
        _ = withExtendedLifetime(dispatcher) {
            menu.popUp(positioning: nil, at: point, in: anchorView)
        }
    }

    private func beginInlineRename() {
        hoveredButton.value = nil
        isEditingTitle.value = true
        if !isSelected {
            Task { await viewModel.selectConversation(conversation.id) }
        }
    }

    private func commitInlineRename(_ rawTitle: String) {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != displayTitle {
            viewModel.commitConversationRename(id: conversation.id, title: trimmed)
        }
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            isEditingTitle.value = false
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

@MainActor
func makeMenuItem(
    title: String,
    symbol: String?,
    dispatcher: MenuActionDispatcher,
    handler: @escaping @MainActor () -> Void
) -> NSMenuItem {
    let item = NSMenuItem(
        title: title,
        action: #selector(MenuActionDispatcher.invoke(_:)),
        keyEquivalent: ""
    )
    item.target = dispatcher
    item.representedObject = MenuClosureAction(handler)
    if let symbol {
        item.image = menuSymbolImage(symbol)
    }
    return item
}

@MainActor
func menuSymbolImage(_ symbolName: String) -> NSImage? {
    let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .regular)
    let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
        .withSymbolConfiguration(config)
    img?.isTemplate = true
    return img
}
