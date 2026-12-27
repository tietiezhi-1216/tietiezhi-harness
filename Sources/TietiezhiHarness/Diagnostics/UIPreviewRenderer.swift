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

        // 1. Main Welcome Screen (Dark — no token usage, no 3 cards, only 新建对话 & 定时自动化)
        viewModel.rightInspectorMode = nil
        viewModel.isTerminalDrawerVisible = false
        await render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1180, height: 740),
            appearance: .darkAqua,
            captureWindowFrame: true,
            to: dir.appendingPathComponent("01-main-welcome-dark.png")
        )

        // 2. Main Welcome Screen (Light)
        await render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1180, height: 740),
            appearance: .aqua,
            captureWindowFrame: true,
            to: dir.appendingPathComponent("04-main-welcome-light.png")
        )

        // 3. Settings Center — Providers (Dark — completely borderless, official lobe-icons logos)
        viewModel.selectedSettingsTab = .providers
        await render(
            SettingsView(viewModel: viewModel),
            size: NSSize(width: 860, height: 580),
            appearance: .darkAqua,
            captureWindowFrame: true,
            to: dir.appendingPathComponent("03-settings-providers-dark.png")
        )

        // 4. Settings Center — Agents & Skills (Dark)
        viewModel.selectedSettingsTab = .agents
        await render(
            SettingsView(viewModel: viewModel),
            size: NSSize(width: 860, height: 580),
            appearance: .darkAqua,
            captureWindowFrame: true,
            to: dir.appendingPathComponent("06-settings-agents-dark.png")
        )

        // 5. GPT/Codex Unified Model Selector with inline expanded Thinking Levels (Dark)
        if let conv = viewModel.activeConversation {
            let pickerState = ModelPickerState()
            pickerState.expandedModelKey = "\(conv.vendor.rawValue)::\(conv.modelID)"
            await render(
                UnifiedModelListPopover(
                    viewModel: viewModel,
                    conversation: conv,
                    state: pickerState,
                    onDismiss: {}
                ),
                size: NSSize(width: 360, height: 460),
                appearance: .darkAqua,
                captureWindowFrame: false,
                to: dir.appendingPathComponent("05-model-selector-dark.png")
            )
        }

        // 6. Active Chat with in-composer context usage + Right-side Project Directory Tree
        let originalWorkspace = viewModel.workspacePath
        let cwd = FileManager.default.currentDirectoryPath
        if FileManager.default.fileExists(atPath: "\(cwd)/Package.swift") {
            viewModel.workspacePath = cwd
        }
        if let convID = viewModel.selectedConversationID {
            viewModel.messagesByConversation[convID] = [
                ChatMessage(
                    conversationID: convID,
                    sequence: 1,
                    role: .user,
                    content: "帮我检查一下 Package.swift 的 macOS 26 配置，并给一段 Swift 并发示例。"
                ),
                ChatMessage(
                    conversationID: convID,
                    sequence: 2,
                    role: .assistant,
                    content: """
                    ## macOS 26 原生架构概览

                    项目已升级至 `swift-tools-version: 6.2` 与 `.macOS(.v26)`，拆分为以下核心模块：
                    - `TietiezhiHarnessCore`：SQLite WAL 持久化、多厂商流式客户端、无审批工具与定时调度
                    - `TietiezhiHarness`：原生 macOS 26 SwiftUI 工作区、右侧项目目录树、`SwiftTerm` 真实交互终端与 `WKWebView` 浏览器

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
                            output: "// swift-tools-version: 6.2\nlet package = Package(name: \"TietiezhiHarness\", ...)",
                            isError: false,
                            durationMs: 4
                        ),
                    ],
                    usage: TokenUsage(inputTokens: 1420, outputTokens: 386, reasoningTokens: 112, estimatedCostUSD: 0.0084)
                ),
            ]
        }
        viewModel.selectedFileTabID = nil
        viewModel.rightInspectorMode = .files
        await render(
            MainWorkspaceView(viewModel: viewModel),
            size: NSSize(width: 1260, height: 760),
            appearance: .darkAqua,
            captureWindowFrame: true,
            settleSeconds: 0.6,
            to: dir.appendingPathComponent("02-main-chat-right-files-dark.png")
        )
        viewModel.workspacePath = originalWorkspace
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
