import SwiftUI

@MainActor
private final class RightPanelState: ObservableObject {
    @Published var showingTreeWhenFileOpen = false
}

/// Right-side inspector hosting the Project Directory Tree + File Editor, or the Built-in Browser.
/// Placed cleanly on the right side (per mainstream IDE/Harness conventions), keeping the left sidebar distraction-free.
public struct RightWorkspacePanelView: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var panelState = RightPanelState()

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    private var workspaceName: String {
        URL(fileURLWithPath: viewModel.workspacePath).lastPathComponent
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
        .background(HarnessTheme.canvasBackground)
    }

    private var filesInspectorContent: some View {
        GeometryReader { geo in
            let hasOpenFile = viewModel.selectedFileTabID != nil && !viewModel.openFileTabs.isEmpty
            let showSideBySide = hasOpenFile && geo.size.width >= 540

            VStack(spacing: 0) {
                // Minimal borderless header
                HStack(spacing: 8) {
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
                        }
                        .buttonStyle(HarnessGhostButtonStyle())
                    } else {
                        Image(systemName: "folder")
                            .font(.system(size: 12))
                            .foregroundStyle(HarnessTheme.secondaryText)
                        Text(workspaceName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(HarnessTheme.primaryText)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button {
                        viewModel.chooseWorkspaceFolder()
                    } label: {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 12))
                            .foregroundStyle(HarnessTheme.secondaryText)
                    }
                    .buttonStyle(HarnessGhostButtonStyle())
                    .help("切换项目目录")

                    Button {
                        viewModel.closeRightInspector()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(HarnessTheme.secondaryText)
                    }
                    .buttonStyle(HarnessGhostButtonStyle())
                    .help("收起右侧面板 (⌘E)")
                }
                .padding(.horizontal, 12)
                .frame(height: 38)

                Divider().overlay(HarnessTheme.hairlineBorder)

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
        }
        .onChange(of: viewModel.selectedFileTabID) { _, newValue in
            if newValue != nil {
                panelState.showingTreeWhenFileOpen = false
            }
        }
    }

    private var directoryTreeScroll: some View {
        ScrollView {
            FileBrowserSidebarView(
                workspacePath: viewModel.workspacePath,
                selectedPath: viewModel.openFileTabs.first(where: { $0.id == viewModel.selectedFileTabID })?.path
            ) { filePath in
                panelState.showingTreeWhenFileOpen = false
                viewModel.openFile(at: filePath)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
        }
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.none, for: .all)
    }
}
