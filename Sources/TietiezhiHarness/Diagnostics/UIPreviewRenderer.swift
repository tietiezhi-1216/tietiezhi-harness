import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Offscreen AppKit/SwiftUI window renderer invoked via `--render-preview <dir>`
/// so developers and CI/agents can visually inspect macOS 26/27 Dark & Light UI layouts.
@MainActor
enum UIPreviewRenderer {
    static func renderAll(to directoryPath: String, viewModel: AppViewModel) async {
        let dir = URL(fileURLWithPath: directoryPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let cwd = FileManager.default.currentDirectoryPath
        let primaryRepoPath = FileManager.default.fileExists(atPath: "\(cwd)/Package.swift") ? cwd : viewModel.workspacePath
        let secondaryPath = "/Users/tietiezhi/projects/earnly"
        let scratchPath = AppViewModel.scratchWorkspacePath

        let project1 = SidebarProject(
            name: "tietiezhi",
            rootPaths: [primaryRepoPath],
            isCollapsed: false,
            isPinned: true,
            sortOrder: 0
        )
        let project2 = SidebarProject(
            name: "earnly",
            rootPaths: [secondaryPath],
            isCollapsed: false,
            sortOrder: 1
        )
        let conv1 = Conversation(
            title: "查看当前目录文件",
            workspacePath: primaryRepoPath,
            agentID: AgentProfile.defaultDeveloperID,
            vendor: .openai,
            modelID: "gpt-5.4",
            thinkingLevel: .medium,
            updatedAt: Date().addingTimeInterval(-60 * 14)
        )
        let conv2 = Conversation(
            title: "重构侧边栏拖拽与设置弹窗",
            workspacePath: primaryRepoPath,
            agentID: AgentProfile.defaultDeveloperID,
            vendor: .openai,
            modelID: "gpt-5.4",
            thinkingLevel: .medium,
            updatedAt: Date().addingTimeInterval(-3600 * 2)
        )
        let standaloneConv = Conversation(
            title: "Disk Space Cleanup Guide",
            workspacePath: scratchPath,
            agentID: AgentProfile.defaultDeveloperID,
            vendor: .openai,
            modelID: "gpt-5.4",
            thinkingLevel: .medium,
            updatedAt: Date().addingTimeInterval(-60 * 13)
        )

        viewModel.addedVendors = []
        viewModel.sidebarProjects = [project1, project2]
        viewModel.conversations = [conv1, conv2, standaloneConv]
        viewModel.pinnedConversationIDs = [conv1.id]
        viewModel.archivedConversationIDs = []
        viewModel.selectedProjectID = project1.id
        viewModel.selectedConversationID = conv1.id
        viewModel.draftConversation = nil
        viewModel.workspacePath = primaryRepoPath
        viewModel.projectDisplayStyle = .antigravityFolder
        viewModel.rightInspectorMode = nil
        viewModel.isTerminalDrawerVisible = false
        viewModel.isSettingsPresented = false

        // 1. Main Workspace — Tight Conversation Selection Pill + Pinned Row + Clean Sidebar
        await render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1220, height: 760),
            appearance: .darkAqua,
            captureWindowFrame: true,
            to: dir.appendingPathComponent("01-sidebar-main-dark.png")
        )

        // 2. Settings Modal — 通知 (Antigravity Style, No Middle Divider, Centered 640px Column, Top Fade)
        viewModel.selectedSettingsTab = .notifications
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 940, height: 660),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("02-settings-notifications-dark.png")
        )

        // 3. Settings Modal — MCP 与工具 (MCP Servers + Minimal 5 Core Tools)
        viewModel.selectedSettingsTab = .mcpTools
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 940, height: 660),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("03-settings-mcp-tools-dark.png")
        )

        // 4. Settings Modal — 智能体 (Build/Plan Equal Icons, Minimal Core Tools, Centered Column)
        viewModel.selectedSettingsTab = .agents
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 940, height: 660),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("04-settings-agents-dark.png")
        )

        // 5. Larger Centered Settings Modal overlaid on Main Workspace — 供应商
        viewModel.selectedSettingsTab = .providers
        viewModel.isSettingsPresented = true
        await render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1220, height: 760),
            appearance: .darkAqua,
            captureWindowFrame: true,
            to: dir.appendingPathComponent("05-settings-providers-dark.png")
        )

        viewModel.isSettingsPresented = false
    }

    private static func render<V: View>(
        _ rootView: V,
        size: NSSize,
        appearance name: NSAppearance.Name,
        captureWindowFrame: Bool,
        settleSeconds: TimeInterval = 0.4,
        to url: URL
    ) async {
        let previousAppAppearance = NSApp.appearance
        let appearance = NSAppearance(named: name)
        let colorScheme: ColorScheme = (name == .darkAqua) ? .dark : .light
        NSApp.appearance = appearance

        let wrapped = rootView
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, colorScheme)
            .preferredColorScheme(colorScheme)

        let host = NSHostingView(rootView: wrapped)
        host.appearance = appearance
        host.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.appearance = appearance
        window.toolbarStyle = .unified
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFront(nil)
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()

        try? await Task.sleep(nanoseconds: UInt64(settleSeconds * 1_000_000_000))
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()

        let captureView: NSView = captureWindowFrame ? (window.contentView?.superview ?? host) : host
        captureView.layoutSubtreeIfNeeded()
        if let rep = captureView.bitmapImageRepForCachingDisplay(in: captureView.bounds) {
            captureView.cacheDisplay(in: captureView.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: url)
            }
        }
        window.orderOut(nil)
        NSApp.appearance = previousAppAppearance
    }
}
