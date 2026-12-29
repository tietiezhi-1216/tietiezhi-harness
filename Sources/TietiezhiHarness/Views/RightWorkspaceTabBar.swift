import SwiftUI

/// Antigravity-style unified top tab bar for the right workspace panel:
/// - Combines open file tabs + switchable built-in Browser tab + `+` feature launcher menu.
/// - Right side provides `⤢` expand/restore width toggle, inner file-tree toggle (`◫`),
///   and preserves `WorkspaceTopActionButtons` (`[📝  ◫  🌐  >_]`) anchored at the far right.
struct RightWorkspaceTabBar: View {
    @Bindable var viewModel: AppViewModel
    @ObservedObject var sidebarMotion: SidebarMotionController
    @ObservedObject var layoutState: WorkspaceLayoutState
    let workspaceBasename: String
    let hasOpenFile: Bool

    @StateObject private var hoveredTabID = LocalState<String?>(nil)

    private var showUnifiedTabs: Bool {
        !viewModel.openFileTabs.isEmpty
            || viewModel.isBrowserTabOpen
            || viewModel.rightInspectorMode == .browser
    }

    private var trailingPad: CGFloat {
        layoutState.isFullScreen ? 12 : 0
    }

    var body: some View {
        HStack(spacing: 6) {
            if showUnifiedTabs {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(viewModel.openFileTabs) { tab in
                            fileTabPill(tab)
                        }

                        if viewModel.isBrowserTabOpen || viewModel.rightInspectorMode == .browser {
                            browserTabPill
                        }

                        addTabMenuButton
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
            } else {
                HStack(spacing: 6) {
                    MaterialFolderIcon(isOpen: true, size: 15, folderName: workspaceBasename, isRoot: true, useSemanticColor: true)
                    Text(workspaceBasename)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(HarnessTheme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    addTabMenuButton
                }
            }

            Spacer(minLength: 4)

            // Expand / restore right workspace pane width (Antigravity `⤢`)
            Button {
                toggleExpandedWidth()
            } label: {
                Image(systemName: layoutState.isRightPanelExpanded
                    ? "arrow.down.right.and.arrow.up.left"
                    : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(
                        layoutState.isRightPanelExpanded
                            ? HarnessTheme.mintAccent
                            : HarnessTheme.secondaryText
                    )
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(hoveredTabID.value == "expand-right" ? HarnessTheme.hoverRowFill : Color.clear)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())
            .onHover { hovering in
                if hovering { hoveredTabID.value = "expand-right" }
                else if hoveredTabID.value == "expand-right" { hoveredTabID.value = nil }
            }
            .help(layoutState.isRightPanelExpanded ? "还原右侧工作区宽度" : "宽屏展开右侧工作区")

            if viewModel.rightInspectorMode == .files && hasOpenFile {
                Button {
                    layoutState.isFileTreeVisibleWhenEditing.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(
                            layoutState.isFileTreeVisibleWhenEditing
                                ? HarnessTheme.mintAccent
                                : HarnessTheme.secondaryText
                        )
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(hoveredTabID.value == "toggle-tree" ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                .onHover { hovering in
                    if hovering { hoveredTabID.value = "toggle-tree" }
                    else if hoveredTabID.value == "toggle-tree" { hoveredTabID.value = nil }
                }
                .help(layoutState.isFileTreeVisibleWhenEditing ? "隐藏右侧目录树" : "显示右侧目录树")
            }

            Rectangle()
                .fill(HarnessTheme.hairlineBorder)
                .frame(width: 1, height: 14)
                .padding(.horizontal, 2)

            WorkspaceTopActionButtons(viewModel: viewModel)
        }
        .padding(.leading, 10)
        .padding(.trailing, trailingPad)
    }

    private func fileTabPill(_ tab: OpenFileTab) -> some View {
        let key = "file-\(tab.id.uuidString)"
        let isActive = viewModel.rightInspectorMode == .files && viewModel.selectedFileTabID == tab.id
        let isHovered = hoveredTabID.value == key

        return HStack(spacing: 5) {
            Button {
                viewModel.selectedFileTabID = tab.id
                viewModel.rightInspectorMode = .files
                viewModel.activeDetailTab = .editor
            } label: {
                HStack(spacing: 5) {
                    if tab.isDirty {
                        Circle()
                            .fill(HarnessTheme.statusWarning)
                            .frame(width: 5.5, height: 5.5)
                    } else {
                        Image(systemName: fileTabSymbol(for: tab.title))
                            .font(.system(size: 10.5))
                            .foregroundStyle(isActive ? HarnessTheme.primaryText : HarnessTheme.tertiaryText)
                    }
                    Text(tab.title)
                        .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(isActive ? HarnessTheme.primaryText : HarnessTheme.secondaryText)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())

            Button {
                viewModel.closeFileTab(id: tab.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(HarnessTheme.tertiaryText)
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())
            .opacity(isActive || isHovered ? 1 : 0.45)
        }
        .padding(.horizontal, 9)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    isActive
                        ? HarnessTheme.selectedRowFill
                        : (isHovered ? HarnessTheme.hoverRowFill : Color.clear)
                )
        )
        .onHover { hovering in
            if hovering { hoveredTabID.value = key }
            else if hoveredTabID.value == key { hoveredTabID.value = nil }
        }
        .help(tab.path)
    }

    private var browserTabPill: some View {
        let key = "tab-browser"
        let isActive = viewModel.rightInspectorMode == .browser
        let isHovered = hoveredTabID.value == key
        let displayTitle = viewModel.browserTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = displayTitle.isEmpty ? "浏览器" : displayTitle

        return HStack(spacing: 5) {
            Button {
                viewModel.openBrowserTab()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "globe")
                        .font(.system(size: 10.5))
                        .foregroundStyle(isActive ? HarnessTheme.mintAccent : HarnessTheme.secondaryText)
                    Text(label)
                        .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(isActive ? HarnessTheme.primaryText : HarnessTheme.secondaryText)
                        .lineLimit(1)
                        .frame(maxWidth: 110, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())

            Button {
                viewModel.closeBrowserTab()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(HarnessTheme.tertiaryText)
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())
            .opacity(isActive || isHovered ? 1 : 0.45)
        }
        .padding(.horizontal, 9)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    isActive
                        ? HarnessTheme.selectedRowFill
                        : (isHovered ? HarnessTheme.hoverRowFill : Color.clear)
                )
        )
        .onHover { hovering in
            if hovering { hoveredTabID.value = key }
            else if hoveredTabID.value == key { hoveredTabID.value = nil }
        }
    }

    private var addTabMenuButton: some View {
        Menu {
            Button {
                viewModel.openBrowserTab()
            } label: {
                Label("打开内置浏览器", systemImage: "globe")
            }

            Button {
                viewModel.toggleTerminalDrawer()
            } label: {
                Label(
                    viewModel.isTerminalDrawerVisible ? "隐藏底部交互终端" : "打开底部交互终端",
                    systemImage: "terminal"
                )
            }

            Button {
                viewModel.rightInspectorMode = .files
                layoutState.isFileTreeVisibleWhenEditing = true
            } label: {
                Label("显示项目文件目录", systemImage: "folder")
            }

            Divider()

            Button {
                if let project = viewModel.activeProject, !viewModel.isActiveConversationStandalone {
                    viewModel.addFolderToProject(project.id)
                } else {
                    viewModel.chooseWorkspaceFolder()
                }
            } label: {
                Label(
                    viewModel.activeProject != nil ? "向当前工作区添加文件夹…" : "切换项目目录…",
                    systemImage: "folder.badge.plus"
                )
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(HarnessTheme.secondaryText)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hoveredTabID.value == "add-tab" ? HarnessTheme.hoverRowFill : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering in
            if hovering { hoveredTabID.value = "add-tab" }
            else if hoveredTabID.value == "add-tab" { hoveredTabID.value = nil }
        }
        .help("切换浏览器、终端或工作区功能")
    }

    private func toggleExpandedWidth() {
        if layoutState.isRightPanelExpanded {
            layoutState.isRightPanelExpanded = false
            layoutState.rightWideWidth = layoutState.savedRightWideWidthBeforeExpand
        } else {
            layoutState.savedRightWideWidthBeforeExpand = layoutState.rightWideWidth
            layoutState.isRightPanelExpanded = true
            if layoutState.totalWidth < 1440 && !sidebarMotion.isCollapsed {
                sidebarMotion.setCollapsed(true)
            }
        }
    }

    private func fileTabSymbol(for name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "swift": return "swift"
        case "md", "markdown": return "doc.richtext"
        case "json", "plist", "yml", "yaml": return "curlybraces"
        case "sh", "zsh", "py": return "terminal"
        default: return "doc.text"
        }
    }
}
