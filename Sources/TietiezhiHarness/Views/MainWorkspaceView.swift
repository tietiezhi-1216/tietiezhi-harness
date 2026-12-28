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
    @Published var terminalHeight: CGFloat = 240
    @Published var isFullScreen = false
    @Published var isRestoreButtonHovered = false

    init(initiallyFullScreen: Bool = false) {
        self.isFullScreen = initiallyFullScreen
    }
}

/// Native macOS 26/27 root window with unified 52pt single-row titlebar across both windowed
/// and full-screen modes (detaching the empty `NSToolbar` on full-screen so macOS never inserts
/// an empty `NSToolbarFullScreenWindow` strip over the workspace header).
public struct MainWorkspaceView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.colorScheme) private var colorScheme

    @StateObject private var dialogState: WorkspaceDialogState
    @StateObject private var sidebarMotion: SidebarMotionController
    private let forceFullScreenLayout: Bool

    public init(
        viewModel: AppViewModel,
        initialSidebarCollapsed: Bool = false,
        initialIsFullScreen: Bool = false
    ) {
        self.viewModel = viewModel
        self.forceFullScreenLayout = initialIsFullScreen
        _dialogState = StateObject(wrappedValue: WorkspaceDialogState(initiallyFullScreen: initialIsFullScreen))
        _sidebarMotion = StateObject(wrappedValue: SidebarMotionController(initiallyCollapsed: initialSidebarCollapsed))
    }

    private var detailTitle: String {
        if viewModel.isShowingAutomations {
            return "自动化"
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
                        isFullScreen: dialogState.isFullScreen,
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
                    .environment(\.colorScheme, colorScheme)

                    Rectangle()
                        .fill(HarnessTheme.hairlineBorder)
                        .frame(width: 1)
                        .overlay {
                            if !sidebarMotion.isCollapsed {
                                SidebarResizeHandle(motion: sidebarMotion, maxAllowedWidth: m.maxAllowedSidebarW)
                                    .frame(width: 9)
                            }
                        }
                        .zIndex(10)
                }

                VStack(spacing: 0) {
                    centerTitlebarHeader(hasRightPanel: m.hasRight)
                        .frame(height: 52, alignment: .center)
                        .zIndex(2)

                    primaryStage
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if viewModel.isTerminalDrawerVisible {
                        let maxTerminalH = max(180, min(440, rootGeo.size.height - 260))
                        let clampedTerminalH = max(160, min(maxTerminalH, dialogState.terminalHeight))
                        TerminalDrawerView(viewModel: viewModel)
                            .frame(height: clampedTerminalH)
                            .overlay(alignment: .top) {
                                TerminalResizeHandle(
                                    currentHeight: { clampedTerminalH },
                                    onUpdateHeight: { newHeight in
                                        dialogState.terminalHeight = max(160, min(maxTerminalH, newHeight))
                                    }
                                )
                                .frame(height: 8)
                                .offset(y: -4)
                            }
                    }
                }
                .frame(width: m.centerW)
                .frame(maxHeight: .infinity)
                .background(HarnessTheme.canvasBackground)
                .clipped()

                if m.hasRight {
                    Rectangle()
                        .fill(HarnessTheme.hairlineBorder)
                        .frame(width: 1)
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
                        }
                        .zIndex(10)

                    RightWorkspacePanelView(viewModel: viewModel)
                        .frame(width: m.rightW)
                        .frame(maxHeight: .infinity)
                        .clipped()
                        .environment(\.colorScheme, colorScheme)
                }
            }
            .frame(width: m.totalWidth, height: rootGeo.size.height, alignment: .leading)
        }
        .ignoresSafeArea(.container, edges: .top)
        .coordinateSpace(name: "workspace-root")
        .navigationTitle("")
        .toolbar(removing: .title)
        .toolbar {
            ToolbarSpacer(.flexible)
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .containerBackground(HarnessTheme.canvasBackground, for: .window)
        .background(
            SeamlessTitlebarBridge(forceFullScreenLayout: forceFullScreenLayout) { isFS in
                dialogState.isFullScreen = isFS
            }
        )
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

    private func centerTitlebarHeader(hasRightPanel: Bool) -> some View {
        let reveal = sidebarMotion.collapsedRevealProgress
        let leadingClearance: CGFloat = dialogState.isFullScreen ? 16 : (16 + 68 * reveal)

        return HStack(spacing: 10) {
            if reveal > 0.02 {
                Button {
                    sidebarMotion.setCollapsed(false)
                } label: {
                    Image(systemName: "sidebar.leading")
                        .font(.system(size: 14.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(dialogState.isRestoreButtonHovered ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in dialogState.isRestoreButtonHovered = hovering }
                .opacity(Double(reveal))
                .allowsHitTesting(sidebarMotion.isCollapsed)
                .help("显示边栏")
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(detailTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(workspaceBasename)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if !hasRightPanel {
                WorkspaceTopActionButtons(viewModel: viewModel)
            }
        }
        .padding(.leading, leadingClearance)
        .padding(.trailing, 12)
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

/// Uniform borderless top-right workspace action icons (`[📝  ◫  🌐  >_]`), styled identically
/// to the left sidebar's `[🔍  ◫]` buttons and rendered inside the unified 52pt top header row
/// so windowed mode and macOS full-screen mode behave identically.
struct WorkspaceTopActionButtons: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var hoveredID = LocalState<String?>(nil)

    var body: some View {
        HStack(spacing: 4) {
            actionButton(
                id: "new-chat",
                symbol: "square.and.pencil",
                isActive: false,
                help: "新建对话 (⌘N)"
            ) {
                Task { await viewModel.createNewConversation() }
            }

            actionButton(
                id: "files",
                symbol: "sidebar.right",
                isActive: viewModel.rightInspectorMode == .files,
                help: "展开/收起右侧项目目录树与编辑器 (⌘E)"
            ) {
                viewModel.toggleRightInspector(.files)
            }

            actionButton(
                id: "browser",
                symbol: "globe",
                isActive: viewModel.rightInspectorMode == .browser,
                help: "内置浏览器 (⌘B)"
            ) {
                viewModel.toggleRightInspector(.browser)
            }

            actionButton(
                id: "terminal",
                symbol: "terminal",
                isActive: viewModel.isTerminalDrawerVisible,
                help: "显示/隐藏交互式终端 (⌘J)"
            ) {
                viewModel.toggleTerminalDrawer()
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func actionButton(
        id: String,
        symbol: String,
        isActive: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(isActive ? .primary : .secondary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            hoveredID.value == id
                                ? HarnessTheme.hoverRowFill
                                : (isActive ? HarnessTheme.selectedRowFill.opacity(0.65) : Color.clear)
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in hoveredID.value = hovering ? id : nil }
        .help(help)
    }
}

private final class WindowBridgeNSView: NSView {
    var onWindowChange: (@MainActor (NSWindow?) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let currentWindow = window
        let callback = onWindowChange
        DispatchQueue.main.async {
            callback?(currentWindow)
        }
    }
}

/// Configures native macOS 26 window titlebar transparency and full-screen transitions:
/// - Windowed mode: keeps SwiftUI's `.toolbar { ToolbarSpacer(.flexible) }` (`items == 1`), which
///   preserves authentic 52pt concentric Tahoe traffic lights (`closeX=19, closeMidY=26`) AND passes
///   100% of mouse clicks across `y = 0...52` through `NSToolbarItemViewer` to our SwiftUI buttons
///   (never fabricating a manual 0-item `NSToolbar`, whose `NSToolbarView` swallows all clicks).
/// - Full-screen mode: saves SwiftUI's toolbar and sets `window.toolbar = nil` on
///   `willEnterFullScreenNotification` so AppKit never inserts a grey `NSToolbarFullScreenWindow`
///   strip, then re-attaches that exact `savedSwiftUIToolbar` on exit.
struct SeamlessTitlebarBridge: NSViewRepresentable {
    let forceFullScreenLayout: Bool
    let onFullScreenChange: @MainActor (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFullScreenChange: onFullScreenChange)
    }

    func makeNSView(context: Context) -> NSView {
        let view = WindowBridgeNSView(frame: .zero)
        let coordinator = context.coordinator
        let forceFS = forceFullScreenLayout
        view.onWindowChange = { window in
            coordinator.attach(to: window, forceFullScreenLayout: forceFS)
        }
        DispatchQueue.main.async { [weak view] in
            coordinator.attach(to: view?.window, forceFullScreenLayout: forceFS)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onFullScreenChange = onFullScreenChange
        let forceFS = forceFullScreenLayout
        if let bridgeView = nsView as? WindowBridgeNSView {
            let coordinator = context.coordinator
            bridgeView.onWindowChange = { window in
                coordinator.attach(to: window, forceFullScreenLayout: forceFS)
            }
        }
        context.coordinator.attach(to: nsView.window, forceFullScreenLayout: forceFS)
    }

    @MainActor
    final class Coordinator: NSObject {
        var onFullScreenChange: @MainActor (Bool) -> Void
        private weak var observedWindow: NSWindow?
        private var savedSwiftUIToolbar: NSToolbar?
        private var desiredFullScreen = false
        private var isUpdatingToolbar = false
        nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
        nonisolated(unsafe) private var toolbarObservation: NSKeyValueObservation?

        init(onFullScreenChange: @escaping @MainActor (Bool) -> Void) {
            self.onFullScreenChange = onFullScreenChange
        }

        deinit {
            toolbarObservation?.invalidate()
            for token in observers {
                NotificationCenter.default.removeObserver(token)
            }
        }

        private func captureToolbarIfAvailable(from window: NSWindow) {
            guard let tb = window.toolbar else { return }
            if savedSwiftUIToolbar == nil || !tb.items.isEmpty {
                savedSwiftUIToolbar = tb
            }
        }

        func attach(to window: NSWindow?, forceFullScreenLayout: Bool) {
            guard let window else { return }

            if observedWindow !== window {
                toolbarObservation?.invalidate()
                toolbarObservation = nil
                for token in observers {
                    NotificationCenter.default.removeObserver(token)
                }
                observers.removeAll()
                observedWindow = window
                savedSwiftUIToolbar = nil
                desiredFullScreen = forceFullScreenLayout || window.styleMask.contains(.fullScreen)
                captureToolbarIfAvailable(from: window)

                toolbarObservation = window.observe(\.toolbar, options: [.new]) { [weak self, weak window] _, _ in
                    MainActor.assumeIsolated {
                        guard let self, let window, !self.isUpdatingToolbar else { return }
                        self.captureToolbarIfAvailable(from: window)
                        self.enforceToolbarState(on: window)
                    }
                }

                let center = NotificationCenter.default
                observers.append(center.addObserver(
                    forName: NSWindow.willEnterFullScreenNotification,
                    object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window else { return }
                        self.captureToolbarIfAvailable(from: window)
                        self.desiredFullScreen = true
                        self.enforceToolbarState(on: window)
                        self.onFullScreenChange(true)
                    }
                })
                observers.append(center.addObserver(
                    forName: NSWindow.didEnterFullScreenNotification,
                    object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window else { return }
                        self.captureToolbarIfAvailable(from: window)
                        self.desiredFullScreen = true
                        self.enforceToolbarState(on: window)
                        self.onFullScreenChange(true)
                    }
                })
                observers.append(center.addObserver(
                    forName: NSWindow.willExitFullScreenNotification,
                    object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window else { return }
                        self.desiredFullScreen = false
                        self.enforceToolbarState(on: window)
                        self.onFullScreenChange(false)
                    }
                })
                observers.append(center.addObserver(
                    forName: NSWindow.didExitFullScreenNotification,
                    object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window else { return }
                        self.desiredFullScreen = false
                        self.enforceToolbarState(on: window)
                        self.onFullScreenChange(false)
                        DispatchQueue.main.async { [weak self, weak window] in
                            guard let self, let window, !self.desiredFullScreen else { return }
                            self.enforceToolbarState(on: window)
                        }
                    }
                })
            } else {
                captureToolbarIfAvailable(from: window)
                if forceFullScreenLayout {
                    desiredFullScreen = true
                }
            }

            enforceToolbarState(on: window)
        }

        private func enforceToolbarState(on window: NSWindow) {
            isUpdatingToolbar = true
            defer { isUpdatingToolbar = false }

            if desiredFullScreen {
                captureToolbarIfAvailable(from: window)
                if window.toolbar != nil {
                    window.toolbar = nil
                }
            } else {
                applyWindowedTitlebar(to: window)
            }
        }

        private func applyWindowedTitlebar(to window: NSWindow) {
            if window.titleVisibility != .hidden {
                window.titleVisibility = .hidden
            }
            if !window.titlebarAppearsTransparent {
                window.titlebarAppearsTransparent = true
            }
            if window.titlebarSeparatorStyle != .none {
                window.titlebarSeparatorStyle = .none
            }
            if window.toolbar == nil, let restored = savedSwiftUIToolbar {
                restored.isVisible = true
                window.toolbar = restored
            } else if window.toolbar?.isVisible == false {
                window.toolbar?.isVisible = true
            }
            window.layoutIfNeeded()
        }
    }
}
