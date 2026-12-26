import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class WorkspaceDialogState: ObservableObject {
    @Published var renamingConversation: Conversation?
    @Published var renameDraft = ""
}

/// Root window layout modeled on Codex Desktop, Antigravity, and Claude Desktop:
/// Unified left sidebar + calm main conversation stage + on-demand right inspector (editor/browser) + on-demand bottom terminal drawer.
public struct MainWorkspaceView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.openSettings) private var openSettings

    @StateObject private var dialogState = WorkspaceDialogState()

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        HStack(spacing: 0) {
            if viewModel.isSidebarVisible {
                WorkspaceSidebarView(
                    viewModel: viewModel,
                    onOpenSettings: { tab in
                        viewModel.selectedSettingsTab = tab
                        openSettings()
                    },
                    onRequestRename: { conv in
                        dialogState.renameDraft = conv.title
                        dialogState.renamingConversation = conv
                    }
                )
                .frame(width: HarnessTheme.sidebarDefaultWidth)

                Rectangle()
                    .fill(HarnessTheme.structuralDivider)
                    .frame(width: 1)
            }

            // Main Stage Area (Header + Center Canvas + Optional Right Panel + Optional Bottom Terminal)
            VStack(spacing: 0) {
                mainHeaderBar

                Rectangle()
                    .fill(HarnessTheme.hairlineBorder)
                    .frame(height: 1)

                VSplitView {
                    HSplitView {
                        primaryStage
                            .frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity)

                        if let inspector = viewModel.rightInspectorMode {
                            rightInspectorPane(mode: inspector)
                                .frame(minWidth: 340, idealWidth: 460, maxWidth: 720, maxHeight: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if viewModel.isTerminalDrawerVisible {
                        TerminalDrawerView(viewModel: viewModel)
                            .frame(minHeight: 165, idealHeight: 230, maxHeight: 380)
                    }
                }
            }
            .background(HarnessTheme.canvasBackground)
        }
        .background(HarnessTheme.canvasBackground)
        .ignoresSafeArea(.container, edges: .top)
        .overlay(alignment: .bottomTrailing) {
            if let notice = viewModel.statusNotice {
                HStack(spacing: 6) {
                    Circle()
                        .fill(HarnessTheme.mintAccent)
                        .frame(width: 6, height: 6)
                    Text(notice)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(HarnessTheme.elevatedSurface)
                        .shadow(color: Color.black.opacity(0.24), radius: 10, y: 4)
                )
                .overlay(
                    Capsule().strokeBorder(HarnessTheme.strongBorder, lineWidth: 0.8)
                )
                .padding(16)
                .onTapGesture { viewModel.statusNotice = nil }
            }
        }
        .alert("重命名对话", isPresented: Binding(
            get: { dialogState.renamingConversation != nil },
            set: { if !$0 { dialogState.renamingConversation = nil } }
        )) {
            TextField("新标题", text: $dialogState.renameDraft)
            Button("取消", role: .cancel) { dialogState.renamingConversation = nil }
            Button("保存") {
                if let target = dialogState.renamingConversation {
                    let title = dialogState.renameDraft
                    dialogState.renamingConversation = nil
                    Task { await viewModel.renameConversation(id: target.id, title: title) }
                }
            }
        }
    }

    // MARK: - Minimal Top Header Bar

    private var mainHeaderBar: some View {
        ZStack {
            WindowDragArea()

            HStack(spacing: 10) {
                if !viewModel.isSidebarVisible {
                    Spacer().frame(width: 68)
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.isSidebarVisible = true
                        }
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .buttonStyle(HarnessIconToggleStyle())
                    .help("展开侧边栏 (⌘\\)")
                }

                if viewModel.isShowingAutomations {
                    Button {
                        viewModel.showChatView()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .semibold))
                            Text("对话")
                                .font(.system(size: 12.5))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)

                    Text("·").foregroundStyle(.tertiary)

                    Text("定时自动化")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                } else {
                    Text(viewModel.activeConversation?.title ?? "Tietiezhi Harness")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Button {
                        viewModel.chooseWorkspaceFolder()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "folder")
                                .font(.system(size: 10.5))
                            Text(URL(fileURLWithPath: viewModel.workspacePath).lastPathComponent)
                                .font(.system(size: 11.5))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(HarnessTheme.secondarySurface.opacity(0.65), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("当前工作区：\(viewModel.workspacePath)（点击切换）")
                }

                Spacer(minLength: 12)

                TokenUsageMeterView(
                    metrics: viewModel.activeUsageMetrics,
                    totalLedger: viewModel.totalUsageSummary
                )

                Rectangle()
                    .fill(HarnessTheme.hairlineBorder)
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 2)

                HStack(spacing: 3) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.toggleRightInspector(.editor)
                        }
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "doc.text")
                            if !viewModel.openFileTabs.isEmpty && viewModel.rightInspectorMode != .editor {
                                Circle()
                                    .fill(HarnessTheme.mintAccent)
                                    .frame(width: 5, height: 5)
                                    .offset(x: 3, y: -2)
                            }
                        }
                    }
                    .buttonStyle(HarnessIconToggleStyle(isActive: viewModel.rightInspectorMode == .editor))
                    .help("显示/隐藏文件编辑器")

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.toggleRightInspector(.browser)
                        }
                    } label: {
                        Image(systemName: "globe")
                    }
                    .buttonStyle(HarnessIconToggleStyle(isActive: viewModel.rightInspectorMode == .browser))
                    .help("显示/隐藏内置浏览器 (⌘B)")

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.toggleTerminalDrawer()
                        }
                    } label: {
                        Image(systemName: "terminal")
                    }
                    .buttonStyle(HarnessIconToggleStyle(isActive: viewModel.isTerminalDrawerVisible))
                    .help("显示/隐藏终端抽屉 (⌘J)")
                }
            }
            .padding(.horizontal, 14)
        }
        .frame(height: HarnessTheme.headerHeight)
        .background(HarnessTheme.canvasBackground)
    }

    // MARK: - Primary & Right Inspector Stages

    @ViewBuilder
    private var primaryStage: some View {
        if viewModel.isShowingAutomations {
            AutomationsView(viewModel: viewModel)
        } else {
            ChatView(viewModel: viewModel) {
                viewModel.selectedSettingsTab = .agents
                openSettings()
            }
        }
    }

    @ViewBuilder
    private func rightInspectorPane(mode: RightInspectorMode) -> some View {
        switch mode {
        case .editor:
            FileEditorView(viewModel: viewModel) {
                withAnimation(.easeInOut(duration: 0.16)) {
                    viewModel.closeRightInspector()
                }
            }
        case .browser:
            BrowserView(viewModel: viewModel) {
                withAnimation(.easeInOut(duration: 0.16)) {
                    viewModel.closeRightInspector()
                }
            }
        }
    }
}
