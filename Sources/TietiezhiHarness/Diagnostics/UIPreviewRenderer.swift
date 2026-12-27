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
            updatedAt: Date().addingTimeInterval(-3600 * 3)
        )
        let standaloneConv = Conversation(
            title: "Tailscale M4 Main 连接",
            workspacePath: scratchPath,
            agentID: AgentProfile.defaultDeveloperID,
            vendor: .openai,
            modelID: "gpt-5.4",
            thinkingLevel: .medium,
            updatedAt: Date().addingTimeInterval(-3600 * 16)
        )

        viewModel.addedVendors = []
        viewModel.sidebarProjects = [project1, project2]
        viewModel.conversations = [conv1, standaloneConv]
        viewModel.selectedProjectID = project1.id
        viewModel.selectedConversationID = nil
        viewModel.draftConversation = viewModel.makeDraftConversation(workspacePath: primaryRepoPath)
        viewModel.workspacePath = primaryRepoPath
        viewModel.projectDisplayStyle = .antigravityFolder
        viewModel.rightInspectorMode = nil
        viewModel.isTerminalDrawerVisible = false

        // 1. In-App Antigravity-Style Centered Settings Modal — 供应商与模型
        viewModel.selectedSettingsTab = .providers
        viewModel.isSettingsPresented = true
        await render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1180, height: 740),
            appearance: .darkAqua,
            captureWindowFrame: true,
            to: dir.appendingPathComponent("01-settings-modal-providers-dark.png")
        )

        // 2. Settings Modal — Agent (equal-width Build / Plan icons)
        viewModel.selectedSettingsTab = .agents
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 860, height: 580),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("02-settings-agents-dark.png")
        )

        // 3. Settings Modal — Per-Project Layer (tietiezhi: folders, .agents/skills, project Tools overrides)
        viewModel.selectedSettingsTab = .project(project1.id)
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 860, height: 580),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("03-settings-project-dark.png")
        )

        // 4. Settings Modal — Global Tools (clean Tools naming, zero manual permission block)
        viewModel.selectedSettingsTab = .tools
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 860, height: 580),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("04-settings-tools-dark.png")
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
