import SwiftUI

@MainActor
private final class RightPanelState: ObservableObject {
    @Published var showingTreeWhenFileOpen = false
}

/// Compact right-side inspector hosting the Project Directory Tree + File Editor, or the Built-in Browser.
/// Integrates its compact folder title right into the top 52px band alongside the toolbar pill
/// (eliminating the wasted double header row).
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
        .background(HarnessTheme.canvasBackground.ignoresSafeArea(.container, edges: .top))
    }

    private var filesInspectorContent: some View {
        GeometryReader { geo in
            let hasOpenFile = viewModel.selectedFileTabID != nil && !viewModel.openFileTabs.isEmpty
            let showSideBySide = hasOpenFile && geo.size.width >= 540

            VStack(spacing: 0) {
                if showSideBySide {
                    HStack(spacing: 0) {
                        directoryTreeScroll
                            .frame(width: 210)
                        Divider().overlay(HarnessTheme.hairlineBorder)
                        FileEditorView(viewModel: viewModel)
                    }
                } else if hasOpenFile && !panelState.showingTreeWhenFileOpen {
                    FileEditorView(viewModel: viewModel)
                } else {
                    directoryTreeScroll
                }
            }
            // Single-row compact title embedded into the existing top 52px titlebar band (zero second row!)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 6) {
                    if hasOpenFile && !showSideBySide {
                        Button {
                            panelState.showingTreeWhenFileOpen.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: panelState.showingTreeWhenFileOpen ? "doc.text" : "list.bullet.indent")
                                    .font(.system(size: 11.5))
                                Text(panelState.showingTreeWhenFileOpen ? "文件" : "目录树")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(HarnessTheme.primaryText)
                        }
                        .buttonStyle(HarnessGhostButtonStyle())
                    } else {
                        Image(systemName: "folder")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HarnessTheme.secondaryText)
                        Text(workspaceName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(HarnessTheme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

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
                    }
                    .buttonStyle(HarnessGhostButtonStyle())
                    .help(viewModel.activeProject != nil ? "向当前工作区添加文件夹" : "切换项目目录")

                    Spacer(minLength: 0)
                }
                .padding(.leading, 12)
                .padding(.trailing, 174)
                .frame(height: 52, alignment: .center)
                .ignoresSafeArea(.container, edges: .top)
            }
        }
        .onChange(of: viewModel.selectedFileTabID) { _, newValue in
            if newValue != nil {
                panelState.showingTreeWhenFileOpen = false
            }
        }
    }

    private var directoryTreeScroll: some View {
        ScrollView {
            let roots = inspectorRootPaths
            VStack(alignment: .leading, spacing: 10) {
                ForEach(roots, id: \.self) { rootPath in
                    VStack(alignment: .leading, spacing: 2) {
                        if roots.count > 1 {
                            HStack(spacing: 6) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(HarnessTheme.secondaryText)
                                Text(URL(fileURLWithPath: rootPath).lastPathComponent)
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
                            panelState.showingTreeWhenFileOpen = false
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
