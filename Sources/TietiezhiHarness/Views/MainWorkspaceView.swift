import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class WorkspaceDialogState: ObservableObject {
    @Published var renamingConversation: Conversation?
    @Published var renameDraft = ""
}

public struct MainWorkspaceView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.openSettings) private var openSettings

    @StateObject private var dialogState = WorkspaceDialogState()

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 240, ideal: 270, max: 340)
        } detail: {
            detailContent
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Picker("工作视图", selection: $viewModel.activeDetailTab) {
                    ForEach(DetailWorkspaceTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 310)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if let conv = viewModel.activeConversation {
                    ModelSelectorPopover(
                        viewModel: viewModel,
                        conversation: conv,
                        onEditAgentInSettings: {
                            viewModel.selectedSettingsTab = .agents
                            openSettings()
                        }
                    )
                }

                TokenUsageMeterView(
                    metrics: viewModel.activeUsageMetrics,
                    totalLedger: viewModel.totalUsageSummary
                )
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

    // MARK: - Sidebar

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            // Workspace folder selector
            HStack(spacing: 8) {
                Image(systemName: "folder.badge.gearshape")
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(URL(fileURLWithPath: viewModel.workspacePath).lastPathComponent)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text(viewModel.workspacePath)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button("切换") {
                    viewModel.chooseWorkspaceFolder()
                }
                .controlSize(.small)
            }
            .padding(10)
            .background(Color.secondary.opacity(0.06))

            Divider()

            Picker("侧边栏模式", selection: $viewModel.sidebarMode) {
                ForEach(SidebarMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Divider()

            if viewModel.sidebarMode == .conversations {
                conversationsSidebar
            } else {
                FileBrowserSidebarView(workspacePath: viewModel.workspacePath) { filePath in
                    viewModel.openFile(at: filePath)
                }
            }

            Divider()

            // Footer quick toggles
            HStack(spacing: 6) {
                Button {
                    viewModel.toggleTerminalDrawer()
                } label: {
                    Label("终端", systemImage: "terminal")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .tint(viewModel.isTerminalDrawerVisible ? .accentColor : nil)
                .help("显示/隐藏终端抽屉 (⌘J)")

                Button {
                    viewModel.activeDetailTab = .browser
                } label: {
                    Label("浏览器", systemImage: "globe")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .tint(viewModel.activeDetailTab == .browser ? .accentColor : nil)
                .help("内置浏览器 (⌘B)")

                Button {
                    viewModel.activeDetailTab = .automations
                } label: {
                    Label("定时", systemImage: "clock")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .tint(viewModel.activeDetailTab == .automations ? .accentColor : nil)
                .help("定时自动化任务")

                Spacer()

                Button {
                    openSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("设置 (⌘,)")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private var conversationsSidebar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("搜索对话…", text: $viewModel.conversationSearchQuery)
                        .textFieldStyle(.plain)
                        .font(.caption)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))

                Button {
                    Task { await viewModel.createNewConversation() }
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("新建对话 (⌘N)")
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)

            List(selection: Binding(
                get: { viewModel.selectedConversationID },
                set: { newID in
                    if let newID {
                        Task { await viewModel.selectConversation(newID) }
                    }
                }
            )) {
                ForEach(viewModel.filteredConversations) { conv in
                    let isRunning = viewModel.runningConversationIDs.contains(conv.id)
                    HStack(spacing: 8) {
                        VendorLogoView(vendor: conv.vendor, size: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(conv.title)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(1)
                                if isRunning {
                                    ProgressView()
                                        .scaleEffect(0.45)
                                        .frame(width: 12, height: 12)
                                }
                            }
                            HStack(spacing: 6) {
                                Text(conv.modelID)
                                    .lineLimit(1)
                                Spacer()
                                if conv.totalUsage.totalTokens > 0 {
                                    Text("\(conv.totalUsage.totalTokens) tok")
                                        .font(.system(size: 10, design: .monospaced))
                                }
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    .tag(conv.id)
                    .contextMenu {
                        Button("重命名") {
                            dialogState.renameDraft = conv.title
                            dialogState.renamingConversation = conv
                        }
                        Divider()
                        Button("删除对话", role: .destructive) {
                            Task { await viewModel.deleteConversation(id: conv.id) }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }

    // MARK: - Detail Pane + Terminal Drawer

    private var detailContent: some View {
        VSplitView {
            Group {
                switch viewModel.activeDetailTab {
                case .chat:
                    ChatView(viewModel: viewModel) {
                        viewModel.selectedSettingsTab = .agents
                        openSettings()
                    }
                case .editor:
                    FileEditorView(viewModel: viewModel)
                case .browser:
                    BrowserView(viewModel: viewModel)
                case .automations:
                    AutomationsView(viewModel: viewModel)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if viewModel.isTerminalDrawerVisible {
                TerminalDrawerView(viewModel: viewModel)
                    .frame(minHeight: 170, idealHeight: 230, maxHeight: 380)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let notice = viewModel.statusNotice {
                Text(notice)
                    .font(.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(12)
                    .onTapGesture { viewModel.statusNotice = nil }
            }
        }
    }
}
