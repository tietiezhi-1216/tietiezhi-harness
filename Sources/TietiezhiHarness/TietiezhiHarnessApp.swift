import AppKit
import SwiftUI
import TietiezhiHarnessCore

@MainActor
final class HarnessAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure direct CLI invocation (`Contents/MacOS/TietiezhiHarness --smoke-ui`, etc.)
        // activates as a regular macOS 26 app so SwiftUI materializes the WindowGroup immediately.
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate()
    }
}

@main
struct TietiezhiHarnessApp: App {
    @NSApplicationDelegateAdaptor(HarnessAppDelegate.self) private var appDelegate
    @StateObject private var viewModelHolder = LocalState(AppViewModel())

    private var viewModel: AppViewModel { viewModelHolder.value }

    private var isSmokeMode: Bool {
        CommandLine.arguments.contains("--smoke-ui")
    }

    private var isBenchmarkMode: Bool {
        CommandLine.arguments.contains("--benchmark")
    }

    private var previewOutputDir: String? {
        guard let idx = CommandLine.arguments.firstIndex(of: "--render-preview"),
              idx + 1 < CommandLine.arguments.count else { return nil }
        return CommandLine.arguments[idx + 1]
    }

    var body: some Scene {
        WindowGroup("Tietiezhi Harness") {
            MainWorkspaceView(viewModel: viewModel)
                .frame(minWidth: 1040, minHeight: 620)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    viewModel.shutdown()
                }
                .task {
                    if isBenchmarkMode {
                        if let report = try? await BenchmarkRunner.runAll(),
                           let data = try? JSONEncoder().encode(report),
                           let text = String(data: data, encoding: .utf8) {
                            print(text)
                        }
                        NSApplication.shared.terminate(nil)
                        return
                    }
                    if let outDir = previewOutputDir {
                        await viewModel.bootstrap(isSmokeMode: true)
                        await UIPreviewRenderer.renderAll(to: outDir, viewModel: viewModel)
                        NSApplication.shared.terminate(nil)
                        return
                    }
                    await viewModel.bootstrap(isSmokeMode: isSmokeMode)
                    if !isSmokeMode && viewModel.generalPreferences.autoCheckForUpdates {
                        let controller = viewModel.updateController
                        Task { await controller.checkForUpdates(userInitiated: false) }
                    }
                    if isSmokeMode {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        if let window = NSApp.windows.first(where: { $0.styleMask.contains(.titled) }) {
                            let frameH = window.frame.height
                            let titlebarH = frameH - window.contentLayoutRect.maxY
                            let closeBtn = window.standardWindowButton(.closeButton)
                            let closeX = closeBtn.flatMap { b in b.superview.map { $0.convert(b.frame, to: nil).minX } } ?? -1
                            let closeMidY = closeBtn.flatMap { b in b.superview.map { frameH - $0.convert(b.frame, to: nil).midY } } ?? -1
                            let itemsCount = window.toolbar?.items.count ?? -1
                            print("SMOKE_TITLEBAR toolbar=\(window.toolbar != nil) items=\(itemsCount) titlebarH=\(titlebarH) closeX=\(closeX) closeMidY=\(closeMidY)")

                            // Verify live browser button click-through (open -> close) in the 52pt toolbar
                            let browserBtnX = window.frame.width - 12 - 28 - 4 - 14
                            let winPt = NSPoint(x: browserBtnX, y: frameH - 26)
                            let sendToggleClick = {
                                let ts = ProcessInfo.processInfo.systemUptime
                                if let down = NSEvent.mouseEvent(with: .leftMouseDown, location: winPt, modifierFlags: [], timestamp: ts, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1.0),
                                   let up = NSEvent.mouseEvent(with: .leftMouseUp, location: winPt, modifierFlags: [], timestamp: ts + 0.02, windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0.0) {
                                    window.sendEvent(down)
                                    window.sendEvent(up)
                                }
                            }
                            sendToggleClick()
                            try? await Task.sleep(nanoseconds: 120_000_000)
                            let opened = (viewModel.rightInspectorMode == .browser)
                            sendToggleClick()
                            try? await Task.sleep(nanoseconds: 120_000_000)
                            let closed = (viewModel.rightInspectorMode == nil)
                            print("SMOKE_BROWSER_TOGGLE opened=\(opened) closed=\(closed)")
                        }
                        NSApplication.shared.terminate(nil)
                    }
                }
        }
        .defaultSize(width: 1260, height: 780)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("关于 Tietiezhi Harness") {
                    viewModel.openSettings(.about)
                }
                Divider()
                Button("检查更新…") {
                    viewModel.checkForUpdatesFromUI()
                }
            }

            CommandGroup(replacing: .appSettings) {
                Button("设置…") {
                    viewModel.openSettings(.general)
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(replacing: .newItem) {
                Button("新建对话") {
                    Task { await viewModel.createNewConversation() }
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("保存文件") {
                    viewModel.saveSelectedFileTab()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(viewModel.selectedFileTabID == nil)
            }

            CommandGroup(after: .toolbar) {
                Button("搜索对话") {
                    viewModel.isSearchPopoverPresented.toggle()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button(viewModel.rightInspectorMode == .files ? "隐藏右侧项目文件" : "显示右侧项目文件") {
                    viewModel.toggleRightInspector(.files)
                }
                .keyboardShortcut("e", modifiers: .command)

                Button(viewModel.rightInspectorMode == .browser ? "关闭内置浏览器" : "打开内置浏览器") {
                    viewModel.toggleRightInspector(.browser)
                }
                .keyboardShortcut("b", modifiers: .command)

                Button(viewModel.isTerminalDrawerVisible ? "隐藏终端" : "显示终端") {
                    viewModel.toggleTerminalDrawer()
                }
                .keyboardShortcut("j", modifiers: .command)
            }
        }
    }
}
