import SwiftUI

@MainActor
private final class RightPanelState: ObservableObject {
    @Published var isFileTreeVisibleWhenEditing = true
}

/// Rock-solid right-side inspector hosting the File Editor (LEFT) + Project Directory Tree (RIGHT),
/// or the Built-in Browser.
/// - Zero `GeometryReader` threshold oscillation and zero `.overlay(... .ignoresSafeArea)` layering,
///   completely eliminating macOS 26 `.inspector` jitter and double-ghosting.
/// - Reversed layout when editing: File Editor sits on the LEFT and Material-icon File Tree on the RIGHT.
public struct RightWorkspacePanelView: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var panelState = RightPanelState()

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    private var workspaceName: String {
        viewModel.activeWorkspaceDisplayName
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
                    viewModel.closeRightInspector()
                }
            }
        }
        .transaction { $0.animation = nil }
        .background(HarnessTheme.canvasBackground)
    }

    private var filesInspectorContent: some View {
        let hasOpenFile = viewModel.selectedFileTabID != nil && !viewModel.openFileTabs.isEmpty

        return VStack(spacing: 0) {
            // Unified 52pt titlebar header row (eliminates dead top space; cleanly clears right toolbar buttons)
            HStack(spacing: 6) {
                MaterialFolderIcon(isOpen: true, size: 14, folderName: workspaceName, useSemanticColor: true)
                Text(workspaceName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(HarnessTheme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Button {
                    if let project = viewModel.activeProject, !viewModel.isActiveConversationStandalone {
                        viewModel.addFolderToProject(project.id)
                    } else {
                        viewModel.chooseWorkspaceFolder()
                    }
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 12))
                        .foregroundStyle(HarnessTheme.secondaryText)
                }
                .buttonStyle(HarnessGhostButtonStyle())
                .help(viewModel.activeProject != nil ? "向当前工作区添加文件夹" : "切换项目目录")

                Spacer(minLength: 4)

                if hasOpenFile {
                    Button {
                        panelState.isFileTreeVisibleWhenEditing.toggle()
                    } label: {
                        Image(systemName: "sidebar.right")
                            .font(.system(size: 12))
                            .foregroundStyle(
                                panelState.isFileTreeVisibleWhenEditing
                                    ? HarnessTheme.mintAccent
                                    : HarnessTheme.secondaryText
                            )
                    }
                    .buttonStyle(HarnessGhostButtonStyle())
                    .help(panelState.isFileTreeVisibleWhenEditing ? "隐藏右侧目录树" : "显示右侧目录树")

                    Rectangle()
                        .fill(HarnessTheme.hairlineBorder)
                        .frame(width: 1, height: 14)
                        .padding(.horizontal, 2)
                }

                WorkspaceTopActionButtons(viewModel: viewModel)
            }
            .padding(.leading, 12)
            .padding(.trailing, 12)
            .frame(height: 52, alignment: .center)
            .background(HarnessTheme.canvasBackground)

            // Reversed layout: File Editor on LEFT, File Tree on RIGHT
            if hasOpenFile {
                HStack(spacing: 0) {
                    FileEditorView(viewModel: viewModel)
                        .frame(minWidth: 160, maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)

                    if panelState.isFileTreeVisibleWhenEditing {
                        directoryTreeScroll
                            .frame(width: 176)
                            .background(HarnessTheme.subtleSurface.opacity(0.45))
                            .clipped()
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            } else {
                directoryTreeScroll
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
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
                                MaterialFolderIcon(isOpen: true, size: 13, folderName: name, useSemanticColor: true)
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
                            selectedPath: viewModel.openFileTabs.first(where: { $0.id == viewModel.selectedFileTabID })?.path
                        ) { filePath in
                            viewModel.openFile(at: filePath)
                        }
                    }
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 10)
            .padding(.horizontal, 6)
        }
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.none, for: .all)
    }
}
