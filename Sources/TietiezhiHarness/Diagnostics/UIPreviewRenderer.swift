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
        viewModel.conversations = [conv1, standaloneConv]
        viewModel.pinnedConversationIDs = [conv1.id]
        viewModel.archivedConversationIDs = []
        viewModel.selectedProjectID = project1.id
        viewModel.selectedConversationID = conv1.id
        viewModel.draftConversation = nil
        viewModel.workspacePath = primaryRepoPath
        viewModel.projectDisplayStyle = .antigravityFolder
        viewModel.isSettingsPresented = false

        // 1. Main Workspace — JSON Syntax Highlighted Editor (LEFT) + Material Folder Tree (RIGHT) + White-Cursor Terminal
        let sampleJSONPath = "\(primaryRepoPath)/changelog.json"
        if FileManager.default.fileExists(atPath: sampleJSONPath) {
            viewModel.openFile(at: sampleJSONPath)
        }
        viewModel.rightInspectorMode = .files
        viewModel.isTerminalDrawerVisible = true
        await render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1320, height: 800),
            appearance: .darkAqua,
            captureWindowFrame: true,
            settleSeconds: 0.7,
            to: dir.appendingPathComponent("01-workspace-editor-left-tree-right-terminal-dark.png")
        )

        // 2. Main Workspace — Built-in Browser Start Page (Zero forced GitHub load!)
        viewModel.isTerminalDrawerVisible = false
        viewModel.browserURLString = ""
        viewModel.rightInspectorMode = .browser
        await render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1220, height: 760),
            appearance: .darkAqua,
            captureWindowFrame: true,
            to: dir.appendingPathComponent("02-browser-startpage-dark.png")
        )

        viewModel.rightInspectorMode = nil

        // 3. Settings Modal — 常规 (Title Generation Model, Send Key, Default Browser, Capsule Search, Zero Dividers)
        viewModel.selectedSettingsTab = .general
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 940, height: 660),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("03-settings-general-dark.png")
        )

        // 4. Settings Modal — 智能体 (Osaurus 5-Agent Team, Uniform Button Size, Per-Agent Tools, Zero Dividers)
        viewModel.selectedSettingsTab = .agents
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 940, height: 660),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("04-settings-agents-osaurus-dark.png")
        )

        // 5. Settings Modal — MCP 与工具 (Uniform Header Buttons, Zero Dividers, Categorized Osaurus Tools)
        viewModel.selectedSettingsTab = .mcpTools
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 940, height: 660),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("05-settings-mcp-tools-dark.png")
        )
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
