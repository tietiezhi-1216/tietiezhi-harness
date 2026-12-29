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

        // 1. Compact Window Stress Test (1120x740) — Long-line JSON Editor (LEFT) + Full Material Tree (RIGHT) + Full Sidebar + Chat
        let longJSONContent = """
        {
          "projects": {
            "/Users/tietiezhi/Library/Application Support/TietiezhiHarness/scratch-workspaces/1ebc1099-d6c8-465c-9bed-2282ac435e83/scratch-2026-12-27": {
              "allowedTools": ["file_read", "file_write", "file_edit", "file_search", "shell_run"],
              "hasTrustDialogAccepted": true,
              "hasClaudeMdExternalIncludesApproved": false,
              "grantLeadsTo": "/Users/tietiezhi/projects/tietiezhi",
              "maxTokens": 128000
            },
            "/Users/tietiezhi/projects/earnly": {
              "allowedTools": [],
              "hasTrustDialogAccepted": true,
              "mcpServers": ["github", "filesystem"]
            }
          }
        }
        """
        let sampleTab = OpenFileTab(path: "\(primaryRepoPath)/sample-config.json", content: longJSONContent)
        viewModel.openFileTabs = [sampleTab]
        viewModel.selectedFileTabID = sampleTab.id
        viewModel.rightInspectorMode = .files
        viewModel.isTerminalDrawerVisible = false
        await render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1120, height: 740),
            appearance: .darkAqua,
            captureWindowFrame: true,
            settleSeconds: 0.6,
            to: dir.appendingPathComponent("01-compact-1120-editor-left-tree-right-dark.png")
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

        // 2b. Collapsed Sidebar Titlebar Verification
        await render(
            MainWorkspaceView(viewModel: viewModel, initialSidebarCollapsed: true),
            size: NSSize(width: 1120, height: 740),
            appearance: .darkAqua,
            captureWindowFrame: true,
            to: dir.appendingPathComponent("03-collapsed-sidebar-dark.png")
        )

        // 2c. Full-Screen Unified 52pt Header Verification (Zero NSToolbarFullScreenWindow grey strip!)
        viewModel.openFileTabs = [sampleTab]
        viewModel.selectedFileTabID = sampleTab.id
        viewModel.rightInspectorMode = .files
        await render(
            MainWorkspaceView(viewModel: viewModel, initialIsFullScreen: true),
            size: NSSize(width: 1440, height: 860),
            appearance: .darkAqua,
            captureWindowFrame: false,
            simulateFullScreen: true,
            to: dir.appendingPathComponent("04-fullscreen-dark.png")
        )
        viewModel.rightInspectorMode = nil

        // 2d. Rich GFM Markdown + Per-Message Telemetry & Fork Footer Verification
        let markdownConv = Conversation(
            title: "工具清单与 HTTP 服务",
            workspacePath: primaryRepoPath,
            agentID: AgentProfile.defaultDeveloperID,
            vendor: .magpie,
            modelID: "group/deepseek-v4.1-flash",
            thinkingLevel: .high,
            totalUsage: TokenUsage(inputTokens: 31_400, outputTokens: 1_203, reasoningTokens: 420),
            updatedAt: Date()
        )
        let richMarkdownReply = """
        这些是我能直接调用的工具（工具调用接口）：

        ### 文件与代码

        | 工具 | 用途 | 支持参数 |
        | :--- | :--- | :---: |
        | `file_read` | 读取文件（支持行范围），或传入目录路径列出目录树 | 行范围 / 目录树 |
        | `file_write` | 写入或覆盖文件，会自动创建父目录 | 自动建目录 |
        | `file_edit` | 对目标文本片段做精确替换（支持单次或批量 `edits`） | 原子多段替换 |
        | `file_search` | 在工作区搜索关键字或正则 | Regex |

        > 所有文件与终端工具均运行在当前工作区内，零额外弹窗。

        ### 示例：零依赖 HTTP 服务

        ```js
        // server.js — 零依赖 HTTP 服务
        const http = require('node:http');
        const server = http.createServer((req, res) => {
          if (req.url === '/health') {
            res.writeHead(200, { 'Content-Type': 'application/json' });
            return res.end(JSON.stringify({ ok: true, ts: Date.now() }));
          }
          res.writeHead(404);
          res.end('Not Found');
        });
        server.listen(3000, '127.0.0.1');
        ```

        1. 运行 `node server.js` 启动本地服务
        2. 验证健康检查端点 `GET /health`

        - [x] GFM 表格与列对齐渲染
        - [ ] 按需继续 Fork 分叉实验
        """
        let sampleUserMsg = ChatMessage(
            conversationID: markdownConv.id,
            sequence: 1,
            role: .user,
            content: "你可以调用哪些工具？顺便给一个最小 Node HTTP 服务示例。",
            createdAt: Date().addingTimeInterval(-35)
        )
        let sampleAssistantMsg = ChatMessage(
            conversationID: markdownConv.id,
            sequence: 2,
            role: .assistant,
            content: richMarkdownReply,
            reasoningContent: "先整理内置工作区工具清单，再用 GFM 表格与最小 JS 代码块返回。",
            usage: TokenUsage(inputTokens: 31_400, outputTokens: 1_203, reasoningTokens: 420, cachedInputTokens: 28_000),
            createdAt: Date(),
            responseModelID: "deepseek-v4.1-flash",
            durationMs: 2_410
        )
        viewModel.conversations = [markdownConv, conv1, standaloneConv]
        viewModel.messagesByConversation[markdownConv.id] = [sampleUserMsg, sampleAssistantMsg]
        viewModel.selectedConversationID = markdownConv.id
        await render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1220, height: 1000),
            appearance: .darkAqua,
            captureWindowFrame: true,
            settleSeconds: 0.6,
            to: dir.appendingPathComponent("05-markdown-and-message-footer-dark.png")
        )
        viewModel.conversations = [conv1, standaloneConv]
        viewModel.selectedConversationID = conv1.id

        // 3. Settings Modal — 常规 (Unified SettingsPageTemplate)
        viewModel.selectedSettingsTab = .general
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 940, height: 660),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("01-settings-general-dark.png")
        )

        // 4. Settings Modal — 智能体 (Unified SettingsPageTemplate)
        viewModel.selectedSettingsTab = .agents
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 940, height: 660),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("02-settings-agents-dark.png")
        )

        // 5. Settings Modal — MCP 与工具 (Unified SettingsPageTemplate)
        viewModel.selectedSettingsTab = .mcpTools
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 940, height: 660),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("03-settings-mcp-tools-dark.png")
        )

        // 6. Settings Modal — 项目 (Unified SettingsPageTemplate, Zero Header Folder Icon)
        viewModel.selectedSettingsTab = .project(project1.id)
        await render(
            SettingsView(viewModel: viewModel, onClose: {}),
            size: NSSize(width: 940, height: 660),
            appearance: .darkAqua,
            captureWindowFrame: false,
            to: dir.appendingPathComponent("04-settings-project-dark.png")
        )
    }

    private static func render<V: View>(
        _ rootView: V,
        size: NSSize,
        appearance name: NSAppearance.Name,
        captureWindowFrame: Bool,
        simulateFullScreen: Bool = false,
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

        let styleMask: NSWindow.StyleMask = simulateFullScreen
            ? [.borderless]
            : [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        window.appearance = appearance
        window.title = "Tietiezhi Harness"
        if !simulateFullScreen {
            window.toolbarStyle = .unified
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
        }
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
