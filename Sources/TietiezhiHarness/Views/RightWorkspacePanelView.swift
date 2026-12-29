import SwiftUI

public struct RightWorkspacePanelView: View {
    @Bindable var viewModel: AppViewModel
    @ObservedObject var layoutState: WorkspaceLayoutState

    public init(viewModel: AppViewModel, layoutState: WorkspaceLayoutState) {
        self.viewModel = viewModel
        self.layoutState = layoutState
    }

    private var inspectorRootPaths: [String] {
        if !viewModel.isActiveConversationStandalone,
           let project = viewModel.activeProject,
           !project.rootPaths.isEmpty {
            return project.rootPaths
        }
        return [viewModel.workspacePath]
    }

    public var body: some View {
        Group {
            switch viewModel.rightInspectorMode ?? .files {
            case .files:
                filesInspectorContent
            case .browser:
                BrowserView(viewModel: viewModel) {
                    viewModel.closeBrowserTab()
                }
            }
        }
        .transaction { $0.animation = nil }
        .background(HarnessTheme.canvasBackground)
    }

    private var filesInspectorContent: some View {
        let hasOpenFile = viewModel.selectedFileTabID != nil && !viewModel.openFileTabs.isEmpty

        return VStack(spacing: 0) {
            // Clearance for the unified 52pt titlebar row hosted in `UnifiedWorkspaceTitlebarRow`.
            // Use 53pt (52pt + 1pt) so macOS 26 `HostingScrollView` stays 1pt below the titlebar
            // safe-area boundary and never attaches `BackdropView` / `NSScrollPocket` on hover/scroll.
            Color.clear.frame(height: 53)

            // Antigravity layout: File Editor on LEFT, Resizable Directory Tree on FAR RIGHT
            if hasOpenFile {
                HStack(spacing: 0) {
                    FileEditorView(viewModel: viewModel)
                        .frame(minWidth: 200, maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)

                    if layoutState.isFileTreeVisibleWhenEditing {
                        Rectangle()
                            .fill(HarnessTheme.hairlineBorder)
                            .frame(width: 1)
                            .overlay {
                                RightPanelResizeHandle(
                                    currentWidth: { layoutState.fileTreeSidebarWidth },
                                    onUpdateWidth: { newWidth in
                                        layoutState.fileTreeSidebarWidth = max(150, min(400, newWidth))
                                    }
                                )
                                .frame(width: 9)
                            }
                            .zIndex(5)

                        fileTreePanel
                            .frame(width: layoutState.fileTreeSidebarWidth)
                            .background(HarnessTheme.subtleSurface.opacity(0.38))
                            .clipped()
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            } else {
                fileTreePanel
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private var fileTreePanel: some View {
        VStack(spacing: 0) {
            // Compact Antigravity-style workspace header + filter search
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Text("工作区")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(HarnessTheme.secondaryText)
                    Spacer()

                    Button {
                        if let project = viewModel.activeProject, !viewModel.isActiveConversationStandalone {
                            viewModel.addFolderToProject(project.id)
                        } else {
                            viewModel.chooseWorkspaceFolder()
                        }
                    } label: {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HarnessTheme.secondaryText)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                    .help(viewModel.activeProject != nil ? "向当前工作区添加文件夹" : "切换项目目录")

                    Button {
                        layoutState.fileTreeRefreshToken = UUID()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11))
                            .foregroundStyle(HarnessTheme.secondaryText)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                    .help("刷新目录树")
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5))
                        .foregroundStyle(HarnessTheme.tertiaryText)
                    TextField("筛选文件…", text: $layoutState.fileTreeFilterQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                    if !layoutState.fileTreeFilterQuery.isEmpty {
                        Button {
                            layoutState.fileTreeFilterQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(HarnessTheme.tertiaryText)
                        }
                        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(HarnessTheme.subtleSurface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.7)
                )
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 6)

            directoryTreeScroll
        }
    }

    private var directoryTreeScroll: some View {
        ScrollView {
            let roots = inspectorRootPaths
            VStack(alignment: .leading, spacing: 10) {
                ForEach(roots, id: \.self) { rootPath in
                    VStack(alignment: .leading, spacing: 2) {
                        if roots.count > 1 {
                            let name = URL(fileURLWithPath: rootPath).lastPathComponent
                            HStack(spacing: 6) {
                                MaterialFolderIcon(isOpen: true, size: 15, folderName: name, isRoot: true, useSemanticColor: true)
                                Text(name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(HarnessTheme.secondaryText)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.top, 4)
                        }

                        FileBrowserSidebarView(
                            workspacePath: rootPath,
                            selectedPath: viewModel.openFileTabs.first(where: { $0.id == viewModel.selectedFileTabID })?.path,
                            filterQuery: layoutState.fileTreeFilterQuery,
                            refreshToken: layoutState.fileTreeRefreshToken
                        ) { filePath in
                            viewModel.openFile(at: filePath)
                        }
                    }
                }
            }
            .padding(.top, 3)
            .padding(.bottom, 10)
            .padding(.horizontal, 6)
        }
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.none, for: .all)
    }
}
