import AppKit
import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class WorkspaceDialogState: ObservableObject {
    @Published var renamingConversation: Conversation?
    @Published var renameDraft = ""
    @Published var renamingProject: SidebarProject?
    @Published var projectRenameDraft = ""
    @Published var isCreateProjectSheetPresented = false
    @Published var rightTreeWidth: CGFloat = 280
    @Published var rightWideWidth: CGFloat = 480
}

/// Native macOS 26/27 root window using `NavigationSplitView` + `.toolbar` + `.inspector`.
/// Zero custom titlebar/drag hacks, authentic Tahoe Liquid Glass sidebar & traffic lights,
/// right-side project directory tree & file editor, and aligned native toolbar actions.
public struct MainWorkspaceView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.colorScheme) private var colorScheme

    @StateObject private var dialogState = WorkspaceDialogState()
    @StateObject private var sidebarMotion: SidebarMotionController

    public init(viewModel: AppViewModel, initialSidebarCollapsed: Bool = false) {
        self.viewModel = viewModel
        _sidebarMotion = StateObject(wrappedValue: SidebarMotionController(initiallyCollapsed: initialSidebarCollapsed))
    }

    private var detailTitle: String {
        if viewModel.isShowingAutomations {
            return "定时自动化"
        }
        return viewModel.activeConversation?.title ?? "新对话"
    }

    private var workspaceBasename: String {
        viewModel.activeWorkspaceDisplayName
    }

    private var isEditingFileInInspector: Bool {
        viewModel.rightInspectorMode == .files
            && viewModel.selectedFileTabID != nil
            && !viewModel.openFileTabs.isEmpty
    }

    private var isWideRightPanel: Bool {
        isEditingFileInInspector || viewModel.rightInspectorMode == .browser
    }

    private struct WorkspaceColumnMetrics {
        let totalWidth: CGFloat
        let hasSidebar: Bool
        let hasRight: Bool
        let maxAllowedSidebarW: CGFloat
        let sidebarW: CGFloat
        let sidebarInnerW: CGFloat
        let rightMinW: CGFloat
        let rightCap: CGFloat
        let rightW: CGFloat
        let centerW: CGFloat
    }

    private func computeColumnMetrics(totalWidth rawWidth: CGFloat) -> WorkspaceColumnMetrics {
        let totalWidth = max(1, rawWidth)
        let hasSidebar = sidebarMotion.displayedWidth > 0.5
        let hasRight = viewModel.rightInspectorMode != nil
        let dividerCount: CGFloat = (hasSidebar ? 1 : 0) + (hasRight ? 1 : 0)
        let minCenterWidth: CGFloat = 340
        let rightMinW: CGFloat = hasRight ? (isWideRightPanel ? 360 : 260) : 0
        let maxAllowedSidebarW = max(0, totalWidth - dividerCount - minCenterWidth - rightMinW)
        let sidebarW: CGFloat = hasSidebar ? min(sidebarMotion.displayedWidth, maxAllowedSidebarW) : 0
        let sidebarInnerW: CGFloat = sidebarW >= sidebarMotion.minWidth ? sidebarW : sidebarMotion.innerLayoutWidth
        let maxAllowedRightW = max(0, totalWidth - dividerCount - minCenterWidth - sidebarW)
        let rightCap = min(isWideRightPanel ? 720 : 440, maxAllowedRightW)
        let rightW: CGFloat
        if hasRight {
            let preferred = isWideRightPanel ? dialogState.rightWideWidth : dialogState.rightTreeWidth
            rightW = max(min(rightMinW, rightCap), min(rightCap, preferred))
        } else {
            rightW = 0
        }
        let centerW = max(1, totalWidth - dividerCount - sidebarW - rightW)
        return WorkspaceColumnMetrics(
            totalWidth: totalWidth,
            hasSidebar: hasSidebar,
            hasRight: hasRight,
            maxAllowedSidebarW: maxAllowedSidebarW,
            sidebarW: sidebarW,
            sidebarInnerW: sidebarInnerW,
            rightMinW: rightMinW,
            rightCap: rightCap,
            rightW: rightW,
            centerW: centerW
        )
    }

    public var body: some View {
        GeometryReader { rootGeo in
            let m = computeColumnMetrics(totalWidth: rootGeo.size.width)

            HStack(spacing: 0) {
                if m.hasSidebar {
                    WorkspaceSidebarView(
                        viewModel: viewModel,
                        onOpenSettings: { tab in
                            viewModel.openSettings(tab)
                        },
                        onRequestRename: { conv in
                            dialogState.renameDraft = conv.title
                            dialogState.renamingConversation = conv
                        },
                        onRequestRenameProject: { project in
                            dialogState.projectRenameDraft = project.name
                            dialogState.renamingProject = project
                        },
                        onRequestCreateProject: {
                            dialogState.isCreateProjectSheetPresented = true
                        },
                        onToggleSidebar: {
                            sidebarMotion.setCollapsed(true)
                        }
                    )
                    .frame(width: m.sidebarInnerW, alignment: .trailing)
                    .opacity(sidebarMotion.contentOpacity)
                    .frame(width: m.sidebarW, alignment: .trailing)
                    .clipped()
                    .background(SidebarMaterialBackground())
                    .ignoresSafeArea(.container, edges: .top)
                    .environment(\.colorScheme, colorScheme)

                    Rectangle()
                        .fill(HarnessTheme.hairlineBorder)
                        .frame(width: 1)
                        .ignoresSafeArea(.container, edges: .top)
                        .overlay {
                            if !sidebarMotion.isCollapsed {
                                SidebarResizeHandle(motion: sidebarMotion, maxAllowedWidth: m.maxAllowedSidebarW)
                                    .frame(width: 9)
                                    .ignoresSafeArea(.container, edges: .top)
                            }
                        }
                        .zIndex(10)
                }

                VSplitView {
                    primaryStage
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if viewModel.isTerminalDrawerVisible {
                        TerminalDrawerView(viewModel: viewModel)
                            .frame(minHeight: 180, idealHeight: 240, maxHeight: 420)
                    }
                }
                .frame(width: m.centerW)
                .frame(maxHeight: .infinity)
                .clipped()
                .background(HarnessTheme.canvasBackground.ignoresSafeArea(.container, edges: .top))
                .overlay(alignment: .topLeading) {
                    detailTitlebarHeader
                        .frame(height: 52, alignment: .center)
                        .ignoresSafeArea(.container, edges: .top)
                }

                if m.hasRight {
                    Rectangle()
                        .fill(HarnessTheme.hairlineBorder)
                        .frame(width: 1)
                        .ignoresSafeArea(.container, edges: .top)
                        .overlay {
                            RightPanelResizeHandle(
                                currentWidth: { m.rightW },
                                onUpdateWidth: { newWidth in
                                    let clamped = max(min(m.rightMinW, m.rightCap), min(m.rightCap, newWidth))
                                    if isWideRightPanel {
                                        dialogState.rightWideWidth = clamped
                                    } else {
                                        dialogState.rightTreeWidth = clamped
                                    }
                                }
                            )
                            .frame(width: 9)
                            .ignoresSafeArea(.container, edges: .top)
                        }
                        .zIndex(10)

                    RightWorkspacePanelView(viewModel: viewModel)
                        .frame(width: m.rightW)
                        .frame(maxHeight: .infinity)
                        .clipped()
                        .ignoresSafeArea(.container, edges: .top)
                        .environment(\.colorScheme, colorScheme)
                }
            }
            .frame(width: m.totalWidth, height: rootGeo.size.height, alignment: .leading)
        }
        .coordinateSpace(name: "workspace-root")
        .navigationTitle("")
        .toolbar(removing: .title)
        .toolbar {
            if sidebarMotion.isCollapsed {
                ToolbarItem(placement: .navigation) {
                    Button {
                        sidebarMotion.setCollapsed(false)
                    } label: {
                        Label("显示边栏", systemImage: "sidebar.leading")
                    }
                    .help("显示边栏")
                }
                .sharedBackgroundVisibility(.hidden)
            }

            ToolbarSpacer(.flexible)

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await viewModel.createNewConversation() }
                } label: {
                    Label("新建对话", systemImage: "square.and.pencil")
                }
                .help("新建对话 (⌘N)")

                Button {
                    viewModel.toggleRightInspector(.files)
                } label: {
                    Label("项目文件", systemImage: "sidebar.right")
                }
                .help("展开/收起右侧项目目录树与编辑器 (⌘E)")

                Button {
                    viewModel.toggleRightInspector(.browser)
                } label: {
                    Label("内置浏览器", systemImage: "globe")
                }
                .help("内置浏览器 (⌘B)")

                Button {
                    viewModel.toggleTerminalDrawer()
                } label: {
                    Label("终端", systemImage: "terminal")
                }
                .help("显示/隐藏交互式终端 (⌘J)")
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .containerBackground(HarnessTheme.canvasBackground, for: .window)
        .background(SeamlessTitlebarBridge())
        .onDisappear { sidebarMotion.stopAllTimers() }
        .overlay {
            if viewModel.isSettingsPresented {
                GeometryReader { geo in
                    ZStack {
                        Color.black.opacity(0.46)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    viewModel.isSettingsPresented = false
                                }
                            }

                        SettingsView(viewModel: viewModel) {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                viewModel.isSettingsPresented = false
                            }
                        }
                        .frame(
                            width: min(960, max(760, geo.size.width - 56)),
                            height: min(680, max(520, geo.size.height - 56))
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
                .zIndex(50)
            }
        }
        .animation(.easeInOut(duration: 0.16), value: viewModel.isSettingsPresented)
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
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HarnessTheme.subtleSurface)
                        .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                )
                .padding(16)
                .onTapGesture { viewModel.statusNotice = nil }
            }
        }
        .sheet(isPresented: $dialogState.isCreateProjectSheetPresented) {
            CreateProjectSheetView(viewModel: viewModel) {
                dialogState.isCreateProjectSheetPresented = false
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
        .alert("重命名项目", isPresented: Binding(
            get: { dialogState.renamingProject != nil },
            set: { if !$0 { dialogState.renamingProject = nil } }
        )) {
            TextField("新项目名称", text: $dialogState.projectRenameDraft)
            Button("取消", role: .cancel) { dialogState.renamingProject = nil }
            Button("保存") {
                if let target = dialogState.renamingProject {
                    let name = dialogState.projectRenameDraft
                    dialogState.renamingProject = nil
                    viewModel.renameProject(target.id, name: name)
                }
            }
        }
    }

    private var detailTitlebarHeader: some View {
        let reveal = sidebarMotion.collapsedRevealProgress
        return VStack(alignment: .leading, spacing: 1) {
            Text(detailTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(workspaceBasename)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.leading, 16 + 126 * reveal)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var primaryStage: some View {
        if viewModel.isShowingAutomations {
            AutomationsView(viewModel: viewModel)
        } else {
            ChatView(viewModel: viewModel) { tab in
                viewModel.openSettings(tab)
            }
        }
    }
}

struct ConversationSearchPopover: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("搜索历史对话…", text: $viewModel.conversationSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                if !viewModel.conversationSearchQuery.isEmpty {
                    Button {
                        viewModel.conversationSearchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider().overlay(HarnessTheme.hairlineBorder)

            ScrollView {
                LazyVStack(spacing: 2) {
                    if viewModel.filteredConversations.isEmpty {
                        Text("无匹配对话")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(viewModel.filteredConversations) { conv in
                            Button {
                                viewModel.isSearchPopoverPresented = false
                                Task { await viewModel.selectConversation(conv.id) }
                            } label: {
                                HStack(spacing: 8) {
                                    VendorLogoView(vendor: conv.vendor, size: 15)
                                    Text(conv.title)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(conv.modelID)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(HarnessGhostButtonStyle(isActive: viewModel.selectedConversationID == conv.id))
                        }
                    }
                }
                .padding(8)
            }
            .scrollIndicators(.hidden)
        }
        .frame(width: 320, height: 300)
        .background(HarnessTheme.canvasBackground)
    }
}

/// Configures native macOS 26 window titlebar transparency without modifying `styleMask`
/// or traffic-light placement — eliminating the shaded top strip, 1px hairline, and hover darkening.
struct SeamlessTitlebarBridge: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { [weak view] in
            Self.configure(view?.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        Self.configure(nsView.window)
    }

    @MainActor
    private static func configure(_ window: NSWindow?) {
        guard let window else { return }
        if window.titleVisibility != .hidden {
            window.titleVisibility = .hidden
        }
        if !window.titlebarAppearsTransparent {
            window.titlebarAppearsTransparent = true
        }
        if window.titlebarSeparatorStyle != .none {
            window.titlebarSeparatorStyle = .none
        }
    }
}
