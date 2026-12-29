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
}

/// Native macOS 26/27 root window with a unified 52pt 3-column titlebar:
/// - Windowed mode: `SeamlessTitlebarBridge` hosts `UnifiedWorkspaceTitlebarRow` inside a single
///   borderless full-width `NSToolbarItem` (`isBordered = false`), giving 100% direct hit-testing
///   for all top-bar buttons and the Browser URL `TextField` with zero drag-server hijacking.
/// - Full-screen mode: `SeamlessTitlebarBridge` sets `window.toolbar = nil` (zero grey strip) and
///   `MainWorkspaceView` overlays `UnifiedWorkspaceTitlebarRow` inline at `y = 0...52`.
public struct MainWorkspaceView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.colorScheme) private var colorScheme

    @StateObject private var dialogState = WorkspaceDialogState()
    @StateObject private var layoutState: WorkspaceLayoutState
    @StateObject private var sidebarMotion: SidebarMotionController
    private let forceFullScreenLayout: Bool

    public init(
        viewModel: AppViewModel,
        initialSidebarCollapsed: Bool = false,
        initialIsFullScreen: Bool = false
    ) {
        self.viewModel = viewModel
        self.forceFullScreenLayout = initialIsFullScreen
        _layoutState = StateObject(wrappedValue: WorkspaceLayoutState(initiallyFullScreen: initialIsFullScreen))
        _sidebarMotion = StateObject(wrappedValue: SidebarMotionController(initiallyCollapsed: initialSidebarCollapsed))
    }

    private var isEditingFileInInspector: Bool {
        viewModel.rightInspectorMode == .files
            && viewModel.selectedFileTabID != nil
            && !viewModel.openFileTabs.isEmpty
    }

    private var isWideRightPanel: Bool {
        isEditingFileInInspector || viewModel.rightInspectorMode == .browser
    }

    public var body: some View {
        GeometryReader { rootGeo in
            let m = WorkspaceColumnMetrics.compute(
                totalWidth: rootGeo.size.width,
                sidebarMotion: sidebarMotion,
                rightInspectorMode: viewModel.rightInspectorMode,
                isWideRightPanel: isWideRightPanel,
                rightTreeWidth: layoutState.rightTreeWidth,
                rightWideWidth: layoutState.rightWideWidth,
                isRightPanelExpanded: layoutState.isRightPanelExpanded
            )

            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    if m.hasSidebar {
                        WorkspaceSidebarView(
                            viewModel: viewModel,
                            isFullScreen: layoutState.isFullScreen,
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
                        // Use 53pt (52pt + 1pt) so macOS 26 `HostingScrollView` in ChatView stays 1pt below
                        // the titlebar safe-area edge and never attaches `BackdropView` / `NSScrollPocket`.
                        Color.clear.frame(height: 53)

                        primaryStage
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if viewModel.isTerminalDrawerVisible {
                            let maxTerminalH = max(180, min(440, rootGeo.size.height - 260))
                            let clampedTerminalH = max(160, min(maxTerminalH, layoutState.terminalHeight))
                            TerminalDrawerView(viewModel: viewModel)
                                .frame(height: clampedTerminalH)
                                .overlay(alignment: .top) {
                                    TerminalResizeHandle(
                                        currentHeight: { clampedTerminalH },
                                        onUpdateHeight: { newHeight in
                                            layoutState.terminalHeight = max(160, min(maxTerminalH, newHeight))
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
                                        layoutState.isRightPanelExpanded = false
                                        let clamped = max(min(m.rightMinW, m.rightCap), min(m.rightCap, newWidth))
                                        if isWideRightPanel {
                                            layoutState.rightWideWidth = clamped
                                        } else {
                                            layoutState.rightTreeWidth = clamped
                                        }
                                    }
                                )
                                .frame(width: 9)
                            }
                            .zIndex(10)

                        RightWorkspacePanelView(viewModel: viewModel, layoutState: layoutState)
                            .frame(width: m.rightW)
                            .frame(maxHeight: .infinity)
                            .clipped()
                            .environment(\.colorScheme, colorScheme)
                    }
                }
                .frame(width: m.totalWidth, height: rootGeo.size.height, alignment: .leading)

                if layoutState.isFullScreen {
                    UnifiedWorkspaceTitlebarRow(
                        viewModel: viewModel,
                        sidebarMotion: sidebarMotion,
                        layoutState: layoutState,
                        barStartX: 0,
                        barEndInset: 0
                    )
                    .frame(width: m.totalWidth, height: 52, alignment: .leading)
                    .zIndex(20)
                }
            }
            .frame(width: m.totalWidth, height: rootGeo.size.height, alignment: .topLeading)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { _, newWidth in
            if abs(layoutState.totalWidth - newWidth) > 0.5 {
                layoutState.totalWidth = newWidth
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .coordinateSpace(name: "workspace-root")
        .navigationTitle("")
        .containerBackground(HarnessTheme.canvasBackground, for: .window)
        .background(
            SeamlessTitlebarBridge(
                viewModel: viewModel,
                sidebarMotion: sidebarMotion,
                layoutState: layoutState,
                colorScheme: colorScheme,
                forceFullScreenLayout: forceFullScreenLayout
            )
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
        .sheet(isPresented: Binding(
            get: { viewModel.updateController.isUpdateSheetPresented },
            set: { viewModel.updateController.isUpdateSheetPresented = $0 }
        )) {
            AppUpdateSheetView(controller: viewModel.updateController)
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
