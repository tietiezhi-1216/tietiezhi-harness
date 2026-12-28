import AppKit
import SwiftUI
import TietiezhiHarnessCore

@MainActor
public final class WorkspaceLayoutState: ObservableObject {
    @Published public var totalWidth: CGFloat = 1260
    @Published public var rightTreeWidth: CGFloat = 280
    @Published public var rightWideWidth: CGFloat = 480
    @Published public var terminalHeight: CGFloat = 240
    @Published public var isFullScreen: Bool
    @Published public var isFileTreeVisibleWhenEditing = true

    public init(initiallyFullScreen: Bool = false) {
        self.isFullScreen = initiallyFullScreen
    }
}

struct WorkspaceColumnMetrics {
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

    @MainActor
    static func compute(
        totalWidth rawWidth: CGFloat,
        sidebarMotion: SidebarMotionController,
        rightInspectorMode: RightInspectorMode?,
        isWideRightPanel: Bool,
        rightTreeWidth: CGFloat,
        rightWideWidth: CGFloat
    ) -> WorkspaceColumnMetrics {
        let totalWidth = max(1, rawWidth)
        let hasSidebar = sidebarMotion.displayedWidth > 0.5
        let hasRight = rightInspectorMode != nil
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
            let preferred = isWideRightPanel ? rightWideWidth : rightTreeWidth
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
}

/// Allows dragging empty titlebar areas inside our borderless full-width `NSToolbarItem`
/// without intercepting clicks on interactive SwiftUI buttons or text fields placed above it.
struct WindowDragBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DragBackgroundNSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragBackgroundNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

/// Unified 3-column 52pt titlebar row rendered inside a borderless full-width `NSToolbarItem`
/// in windowed mode (giving 100% direct `NSHostingView` hit-testing with zero `NSToolbarView`
/// drag-hijacking) and rendered inline at `y = 0...52` in macOS Full-Screen mode (zero grey strip).
struct UnifiedWorkspaceTitlebarRow: View {
    @Bindable var viewModel: AppViewModel
    @ObservedObject var sidebarMotion: SidebarMotionController
    @ObservedObject var layoutState: WorkspaceLayoutState
    let barStartX: CGFloat
    let barEndInset: CGFloat

    @StateObject private var hoveredID = LocalState<String?>(nil)

    private var detailTitle: String {
        if viewModel.isShowingAutomations {
            return "自动化"
        }
        return viewModel.activeConversation?.title ?? "新对话"
    }

    private var workspaceBasename: String {
        viewModel.activeWorkspaceDisplayName
    }

    private var hasOpenFile: Bool {
        viewModel.selectedFileTabID != nil && !viewModel.openFileTabs.isEmpty
    }

    private var isWideRightPanel: Bool {
        (viewModel.rightInspectorMode == .files && hasOpenFile)
            || viewModel.rightInspectorMode == .browser
    }

    private var hasActiveBrowserURL: Bool {
        !viewModel.browserURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let m = WorkspaceColumnMetrics.compute(
            totalWidth: layoutState.totalWidth,
            sidebarMotion: sidebarMotion,
            rightInspectorMode: viewModel.rightInspectorMode,
            isWideRightPanel: isWideRightPanel,
            rightTreeWidth: layoutState.rightTreeWidth,
            rightWideWidth: layoutState.rightWideWidth
        )
        let barStart = barStartX
        let barEnd = max(barStart, m.totalWidth - barEndInset)
        let barTotalW = max(1, barEnd - barStart)

        let centerStart: CGFloat = m.hasSidebar ? (m.sidebarW + 1) : 0
        let centerEnd: CGFloat = centerStart + m.centerW
        let rightStart: CGFloat = centerEnd + (m.hasRight ? 1 : 0)

        let barSidebarW: CGFloat = m.hasSidebar ? max(0, min(m.sidebarW, barEnd) - barStart) : 0
        let barLeftDivW: CGFloat = (m.hasSidebar && m.sidebarW >= barStart && m.sidebarW < barEnd) ? 1 : 0
        let barCenterW: CGFloat = max(0, min(centerEnd, barEnd) - max(centerStart, barStart))
        let barRightDivW: CGFloat = (m.hasRight && centerEnd >= barStart && centerEnd < barEnd) ? 1 : 0
        let barRightW: CGFloat = m.hasRight ? max(0, barEnd - max(rightStart, barStart)) : 0

        let content = HStack(spacing: 0) {
            if barSidebarW > 0.5 {
                sidebarHeaderSlot
                    .frame(width: barSidebarW)
                    .clipped()
            }

            if barLeftDivW > 0 {
                Color.clear.frame(width: 1)
            }

            if barCenterW > 0.5 {
                centerHeaderSlot(
                    hasRightPanel: m.hasRight,
                    startsAfterTrafficLights: !layoutState.isFullScreen && centerStart < barStart
                )
                .frame(width: barCenterW)
                .clipped()
            }

            if barRightDivW > 0 {
                Color.clear.frame(width: 1)
            }

            if barRightW > 0.5 {
                rightHeaderSlot
                    .frame(width: barRightW)
                    .clipped()
            }
        }
        .frame(width: barTotalW, height: layoutState.isFullScreen ? 52 : 38, alignment: .leading)
        .background {
            if !layoutState.isFullScreen {
                WindowDragBackground()
            }
        }

        if layoutState.isFullScreen {
            content
        } else {
            content
                .opacity(viewModel.isSettingsPresented ? 0.35 : 1.0)
                .allowsHitTesting(!viewModel.isSettingsPresented)
        }
    }

    private var sidebarHeaderSlot: some View {
        HStack(spacing: layoutState.isFullScreen ? 6 : 4) {
            if layoutState.isFullScreen {
                Button {
                    viewModel.isSearchPopoverPresented.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(.secondary)
                        Text("搜索对话…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("⌘K")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                hoveredID.value == "sidebar-search"
                                    ? HarnessTheme.hoverRowFill
                                    : HarnessTheme.subtleSurface.opacity(0.65)
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(HarnessTheme.hairlineBorder.opacity(0.85), lineWidth: 0.7)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in hoveredID.value = hovering ? "sidebar-search" : nil }
                .help("搜索历史对话 (⌘K)")
                .popover(isPresented: $viewModel.isSearchPopoverPresented, arrowEdge: .bottom) {
                    ConversationSearchPopover(viewModel: viewModel)
                }
            } else {
                Spacer(minLength: 0)

                Button {
                    viewModel.isSearchPopoverPresented.toggle()
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(hoveredID.value == "sidebar-search" ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in hoveredID.value = hovering ? "sidebar-search" : nil }
                .help("搜索历史对话 (⌘K)")
                .popover(isPresented: $viewModel.isSearchPopoverPresented, arrowEdge: .bottom) {
                    ConversationSearchPopover(viewModel: viewModel)
                }
            }

            Button {
                sidebarMotion.setCollapsed(true)
            } label: {
                Image(systemName: "sidebar.leading")
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(hoveredID.value == "sidebar-toggle" ? HarnessTheme.hoverRowFill : Color.clear)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in hoveredID.value = hovering ? "sidebar-toggle" : nil }
            .help("隐藏或显示边栏")
        }
        .padding(.leading, layoutState.isFullScreen ? 12 : 0)
        .padding(.trailing, 12)
        .opacity(sidebarMotion.contentOpacity)
    }

    private func centerHeaderSlot(hasRightPanel: Bool, startsAfterTrafficLights: Bool) -> some View {
        let reveal = sidebarMotion.collapsedRevealProgress
        let leadingPad: CGFloat = startsAfterTrafficLights ? 0 : 16
        let trailingPad: CGFloat = hasRightPanel ? 12 : (layoutState.isFullScreen ? 12 : 0)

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
                                .fill(hoveredID.value == "restore-sidebar" ? HarnessTheme.hoverRowFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in hoveredID.value = hovering ? "restore-sidebar" : nil }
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
        .padding(.leading, leadingPad)
        .padding(.trailing, trailingPad)
    }

    @ViewBuilder
    private var rightHeaderSlot: some View {
        let trailingPad: CGFloat = layoutState.isFullScreen ? 12 : 0
        switch viewModel.rightInspectorMode ?? .files {
        case .files:
            HStack(spacing: 6) {
                MaterialFolderIcon(isOpen: true, size: 15, folderName: workspaceBasename, isRoot: true, useSemanticColor: true)
                Text(workspaceBasename)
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
                        layoutState.isFileTreeVisibleWhenEditing.toggle()
                    } label: {
                        Image(systemName: "sidebar.right")
                            .font(.system(size: 12))
                            .foregroundStyle(
                                layoutState.isFileTreeVisibleWhenEditing
                                    ? HarnessTheme.mintAccent
                                    : HarnessTheme.secondaryText
                            )
                    }
                    .buttonStyle(HarnessGhostButtonStyle())
                    .help(layoutState.isFileTreeVisibleWhenEditing ? "隐藏右侧目录树" : "显示右侧目录树")

                    Rectangle()
                        .fill(HarnessTheme.hairlineBorder)
                        .frame(width: 1, height: 14)
                        .padding(.horizontal, 2)
                }

                WorkspaceTopActionButtons(viewModel: viewModel)
            }
            .padding(.leading, 12)
            .padding(.trailing, trailingPad)

        case .browser:
            HStack(spacing: 4) {
                Button {
                    viewModel.browserCommandToken = (UUID(), .back)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(HarnessGhostButtonStyle())
                .disabled(!hasActiveBrowserURL || !viewModel.browserCanGoBack)
                .opacity(hasActiveBrowserURL && viewModel.browserCanGoBack ? 1 : 0.35)

                Button {
                    viewModel.browserCommandToken = (UUID(), .forward)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(HarnessGhostButtonStyle())
                .disabled(!hasActiveBrowserURL || !viewModel.browserCanGoForward)
                .opacity(hasActiveBrowserURL && viewModel.browserCanGoForward ? 1 : 0.35)

                Button {
                    let configuredHome = viewModel.generalPreferences.defaultBrowserURL.trimmingCharacters(in: .whitespacesAndNewlines)
                    if configuredHome.isEmpty {
                        viewModel.browserURLString = ""
                        viewModel.browserAddressDraft = ""
                        viewModel.browserIsLoading = false
                    } else {
                        viewModel.navigateBrowser(to: configuredHome)
                    }
                } label: {
                    Image(systemName: "house")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(HarnessGhostButtonStyle())
                .help("返回起始页")

                if hasActiveBrowserURL {
                    Button {
                        viewModel.browserCommandToken = (UUID(), .reload)
                    } label: {
                        Image(systemName: viewModel.browserIsLoading ? "xmark" : "arrow.clockwise")
                    }
                    .buttonStyle(HarnessGhostButtonStyle())
                }

                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    TextField("输入网址、localhost:端口 或关键词…", text: $viewModel.browserAddressDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .onSubmit { viewModel.navigateBrowser(to: viewModel.browserAddressDraft) }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(HarnessTheme.subtleSurface)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                )

                if hasActiveBrowserURL {
                    Button {
                        viewModel.browserCaptureRequestID = UUID()
                    } label: {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(HarnessGhostButtonStyle())
                    .help("将当前网页标题、URL 与选中文本发送到对话输入框")
                }

                Rectangle()
                    .fill(HarnessTheme.hairlineBorder)
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 4)

                WorkspaceTopActionButtons(viewModel: viewModel)
            }
            .padding(.leading, 10)
            .padding(.trailing, trailingPad)
        }
    }
}
