import AppKit
import SwiftUI
import TietiezhiHarnessCore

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
/// to the left sidebar's `[🔍  ◫]` buttons and rendered inside `UnifiedWorkspaceTitlebarRow`.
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

/// Hosts `UnifiedWorkspaceTitlebarRow` inside a single borderless full-width `NSToolbarItem`
/// (`isBordered = false`, `minX = 92`, `width = windowWidth - 104`) in windowed mode so every
/// button and Browser URL `TextField` receives 100% direct `NSHostingView` hit-testing with zero
/// `windowmanager.dragserver` click hijacking, and detaches `window.toolbar = nil` on full-screen.
struct SeamlessTitlebarBridge: NSViewRepresentable {
    let viewModel: AppViewModel
    let sidebarMotion: SidebarMotionController
    let layoutState: WorkspaceLayoutState
    let colorScheme: ColorScheme
    let forceFullScreenLayout: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(
            viewModel: viewModel,
            sidebarMotion: sidebarMotion,
            layoutState: layoutState,
            colorScheme: colorScheme
        )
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
        let coordinator = context.coordinator
        coordinator.updateColorScheme(colorScheme)
        let forceFS = forceFullScreenLayout
        if let bridgeView = nsView as? WindowBridgeNSView {
            bridgeView.onWindowChange = { window in
                coordinator.attach(to: window, forceFullScreenLayout: forceFS)
            }
        }
        if let window = nsView.window {
            coordinator.attachIfNeeded(to: window, forceFullScreenLayout: forceFS)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSToolbarDelegate {
        private static let headerItemID = NSToolbarItem.Identifier("TietiezhiUnifiedHeaderItem")
        private static let barStartX: CGFloat = 92
        private static let barEndInset: CGFloat = 12

        private let viewModel: AppViewModel
        private let sidebarMotion: SidebarMotionController
        private let layoutState: WorkspaceLayoutState
        private var currentColorScheme: ColorScheme

        private weak var observedWindow: NSWindow?
        private var headerHostingView: NSHostingView<AnyView>?
        private var headerWidthConstraint: NSLayoutConstraint?
        private var headerToolbar: NSToolbar?
        private var desiredFullScreen = false
        private var isUpdatingToolbar = false

        nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
        nonisolated(unsafe) private var toolbarObservation: NSKeyValueObservation?

        init(
            viewModel: AppViewModel,
            sidebarMotion: SidebarMotionController,
            layoutState: WorkspaceLayoutState,
            colorScheme: ColorScheme
        ) {
            self.viewModel = viewModel
            self.sidebarMotion = sidebarMotion
            self.layoutState = layoutState
            self.currentColorScheme = colorScheme
        }

        deinit {
            toolbarObservation?.invalidate()
            for token in observers {
                NotificationCenter.default.removeObserver(token)
            }
        }

        func updateColorScheme(_ scheme: ColorScheme) {
            guard scheme != currentColorScheme else { return }
            currentColorScheme = scheme
            guard let host = headerHostingView else { return }
            host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            host.rootView = makeToolbarRootView()
        }

        func attachIfNeeded(to window: NSWindow, forceFullScreenLayout: Bool) {
            guard observedWindow !== window || (forceFullScreenLayout && !desiredFullScreen) else { return }
            attach(to: window, forceFullScreenLayout: forceFullScreenLayout)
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
                desiredFullScreen = forceFullScreenLayout || window.styleMask.contains(.fullScreen)
                ensureHeaderToolbar(for: window)
                syncWidth(from: window)

                toolbarObservation = window.observe(\.toolbar, options: [.new]) { [weak self, weak window] _, _ in
                    MainActor.assumeIsolated {
                        guard let self, let window, !self.isUpdatingToolbar else { return }
                        self.enforceToolbarState(on: window)
                    }
                }

                let center = NotificationCenter.default
                observers.append(center.addObserver(
                    forName: NSWindow.didResizeNotification,
                    object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window else { return }
                        self.syncWidth(from: window)
                    }
                })
                observers.append(center.addObserver(
                    forName: NSWindow.willEnterFullScreenNotification,
                    object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window else { return }
                        self.desiredFullScreen = true
                        self.enforceToolbarState(on: window)
                        self.layoutState.isFullScreen = true
                    }
                })
                observers.append(center.addObserver(
                    forName: NSWindow.didEnterFullScreenNotification,
                    object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window else { return }
                        self.desiredFullScreen = true
                        self.enforceToolbarState(on: window)
                        self.syncWidth(from: window)
                        self.layoutState.isFullScreen = true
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
                        self.syncWidth(from: window)
                        self.layoutState.isFullScreen = false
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
                        self.syncWidth(from: window)
                        self.layoutState.isFullScreen = false
                        DispatchQueue.main.async { [weak self, weak window] in
                            guard let self, let window, !self.desiredFullScreen else { return }
                            self.enforceToolbarState(on: window)
                            self.syncWidth(from: window)
                        }
                    }
                })
            } else if forceFullScreenLayout {
                desiredFullScreen = true
            }

            enforceToolbarState(on: window)
        }

        private func makeToolbarRootView() -> AnyView {
            AnyView(
                UnifiedWorkspaceTitlebarRow(
                    viewModel: viewModel,
                    sidebarMotion: sidebarMotion,
                    layoutState: layoutState,
                    barStartX: Self.barStartX,
                    barEndInset: Self.barEndInset
                )
                .environment(\.colorScheme, currentColorScheme)
                .preferredColorScheme(currentColorScheme)
            )
        }

        private func ensureHeaderToolbar(for window: NSWindow) {
            if headerToolbar == nil {
                let host = NSHostingView(rootView: makeToolbarRootView())
                host.appearance = NSAppearance(named: currentColorScheme == .dark ? .darkAqua : .aqua)
                host.translatesAutoresizingMaskIntoConstraints = false
                let widthC = host.widthAnchor.constraint(
                    equalToConstant: max(200, window.frame.width - Self.barStartX - Self.barEndInset)
                )
                widthC.priority = .defaultHigh
                widthC.isActive = true

                let tb = NSToolbar(identifier: NSToolbar.Identifier("TietiezhiUnifiedHeaderToolbar"))
                tb.delegate = self
                tb.displayMode = .iconOnly
                tb.isVisible = true

                headerHostingView = host
                headerWidthConstraint = widthC
                headerToolbar = tb
            }
        }

        private func syncWidth(from window: NSWindow) {
            let winW = max(1, window.frame.width)
            if abs(layoutState.totalWidth - winW) > 0.5 {
                layoutState.totalWidth = winW
            }
            let targetBarW = max(200, winW - Self.barStartX - Self.barEndInset)
            if let wc = headerWidthConstraint, abs(wc.constant - targetBarW) > 0.5 {
                wc.constant = targetBarW
            }
        }

        private func enforceToolbarState(on window: NSWindow) {
            isUpdatingToolbar = true
            defer { isUpdatingToolbar = false }

            var didMutate = false
            if desiredFullScreen {
                if window.toolbar != nil {
                    window.toolbar = nil
                    didMutate = true
                }
            } else {
                ensureHeaderToolbar(for: window)
                if window.titleVisibility != .hidden {
                    window.titleVisibility = .hidden
                    didMutate = true
                }
                if !window.titlebarAppearsTransparent {
                    window.titlebarAppearsTransparent = true
                    didMutate = true
                }
                if window.titlebarSeparatorStyle != .none {
                    window.titlebarSeparatorStyle = .none
                    didMutate = true
                }
                if window.toolbarStyle != .unified {
                    window.toolbarStyle = .unified
                    didMutate = true
                }
                if let tb = headerToolbar, window.toolbar !== tb {
                    tb.isVisible = true
                    window.toolbar = tb
                    didMutate = true
                } else if window.toolbar?.isVisible == false {
                    window.toolbar?.isVisible = true
                    didMutate = true
                }
            }

            if didMutate {
                window.layoutIfNeeded()
            }
        }

        func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
            [Self.headerItemID]
        }

        func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
            [Self.headerItemID]
        }

        func toolbar(
            _ toolbar: NSToolbar,
            itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
            willBeInsertedIntoToolbar flag: Bool
        ) -> NSToolbarItem? {
            guard itemIdentifier == Self.headerItemID, let host = headerHostingView else { return nil }
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.view = host
            item.isBordered = false
            return item
        }
    }
}
