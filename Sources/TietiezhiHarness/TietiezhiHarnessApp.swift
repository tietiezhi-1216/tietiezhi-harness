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
                .frame(minWidth: 960, minHeight: 620)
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
                    if isSmokeMode {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        NSApplication.shared.terminate(nil)
                    }
                }
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("设置…") {
                    viewModel.openSettings(.providers)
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
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.toggleRightInspector(.files)
                    }
                }
                .keyboardShortcut("e", modifiers: .command)

                Button(viewModel.rightInspectorMode == .browser ? "关闭内置浏览器" : "打开内置浏览器") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.toggleRightInspector(.browser)
                    }
                }
                .keyboardShortcut("b", modifiers: .command)

                Button(viewModel.isTerminalDrawerVisible ? "隐藏终端" : "显示终端") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.toggleTerminalDrawer()
                    }
                }
                .keyboardShortcut("j", modifiers: .command)
            }
        }
    }
}
