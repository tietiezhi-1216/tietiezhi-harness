import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Offscreen AppKit/SwiftUI window renderer invoked via `--render-preview <dir>`
/// so developers and CI/agents can visually inspect Dark & Light UI layouts without Screen Recording permissions.
@MainActor
enum UIPreviewRenderer {
    static func renderAll(to directoryPath: String, viewModel: AppViewModel) async {
        let dir = URL(fileURLWithPath: directoryPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // 1. Main Welcome Screen (Dark)
        render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1180, height: 740),
            appearance: .darkAqua,
            to: dir.appendingPathComponent("01-main-welcome-dark.png")
        )

        // 2. Main Welcome Screen (Light)
        render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1180, height: 740),
            appearance: .aqua,
            to: dir.appendingPathComponent("02-main-welcome-light.png")
        )

        // 3. Settings Center (Dark)
        viewModel.selectedSettingsTab = .providers
        render(
            SettingsView(viewModel: viewModel),
            size: NSSize(width: 860, height: 580),
            appearance: .darkAqua,
            to: dir.appendingPathComponent("03-settings-providers-dark.png")
        )

        // 4. Active Chat with Markdown, Tool Call & Right Editor + Terminal (Dark)
        if let convID = viewModel.selectedConversationID {
            viewModel.messagesByConversation[convID] = [
                ChatMessage(
                    conversationID: convID,
                    sequence: 1,
                    role: .user,
                    content: "帮我检查一下 Package.swift 的模块划分，并给一段 Swift 并发示例。"
                ),
                ChatMessage(
                    conversationID: convID,
                    sequence: 2,
                    role: .assistant,
                    content: """
                    ## 模块架构概览

                    项目采用纯 Apple 原生零依赖设计，拆分为以下核心模块：
                    - `TietiezhiHarnessCore`：SQLite WAL 持久化、多厂商流式客户端、无审批工具与定时调度
                    - `TietiezhiHarness`：原生 SwiftUI 工作区界面、文件编辑器、PTY 终端与 `WKWebView` 浏览器

                    ```swift
                    public actor HarnessSessionCoordinator {
                        public func run(conversationID: UUID) async throws {
                            try await Task.checkCancellation()
                        }
                    }
                    ```
                    """,
                    reasoningContent: "先读取 Package.swift 确认 target 划分与平台版本，再整理简洁结构说明。",
                    toolCalls: [
                        ToolCallRecord(
                            id: "call_demo_1",
                            name: "read_file",
                            argumentsJSON: #"{"path":"Package.swift"}"#,
                            output: "// swift-tools-version: 6.0\nlet package = Package(name: \"TietiezhiHarness\", ...)",
                            isError: false,
                            durationMs: 4
                        ),
                    ],
                    usage: TokenUsage(inputTokens: 1420, outputTokens: 386, reasoningTokens: 112, estimatedCostUSD: 0.0084)
                ),
            ]
        }
        viewModel.openFileTabs = [
            OpenFileTab(
                path: "\(viewModel.workspacePath)/Package.swift",
                content: """
                // swift-tools-version: 6.0
                import PackageDescription

                let package = Package(
                    name: "TietiezhiHarness",
                    platforms: [.macOS(.v14)],
                    products: [
                        .library(name: "TietiezhiHarnessCore", targets: ["TietiezhiHarnessCore"]),
                        .executable(name: "TietiezhiHarness", targets: ["TietiezhiHarness"]),
                    ]
                )
                """
            ),
        ]
        viewModel.selectedFileTabID = viewModel.openFileTabs.first?.id
        viewModel.rightInspectorMode = .editor
        render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1260, height: 760),
            appearance: .darkAqua,
            to: dir.appendingPathComponent("04-main-chat-and-editor-dark.png")
        )
    }

    private static func render<V: View>(
        _ rootView: V,
        size: NSSize,
        appearance name: NSAppearance.Name,
        to url: URL
    ) {
        let appearance = NSAppearance(named: name)
        let host = NSHostingView(rootView: rootView.frame(width: size.width, height: size.height))
        host.appearance = appearance
        host.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.appearance = appearance
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.contentView = host
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()

        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        host.layoutSubtreeIfNeeded()

        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
        window.orderOut(nil)
    }
}
