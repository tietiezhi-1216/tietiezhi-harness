import SwiftUI

public struct RightWorkspacePanelView: View {
    @Bindable var viewModel: AppViewModel
    @ObservedObject var layoutState: WorkspaceLayoutState

    public init(viewModel: AppViewModel, layoutState: WorkspaceLayoutState) {
        self.viewModel = viewModel
        self.layoutState = layoutState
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
            // Clearance for the unified 52pt titlebar row hosted in `UnifiedWorkspaceTitlebarRow`.
            // Use 53pt (52pt + 1pt) so macOS 26 `HostingScrollView` stays 1pt below the titlebar
            // safe-area boundary and never attaches `BackdropView` / `NSScrollPocket` on hover/scroll.
            Color.clear.frame(height: 53)

            // Reversed layout: File Editor on LEFT, File Tree on RIGHT
            if hasOpenFile {
                HStack(spacing: 0) {
                    FileEditorView(viewModel: viewModel)
                        .frame(minWidth: 160, maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)

                    if layoutState.isFileTreeVisibleWhenEditing {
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
                            selectedPath: viewModel.openFileTabs.first(where: { $0.id == viewModel.selectedFileTabID })?.path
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
