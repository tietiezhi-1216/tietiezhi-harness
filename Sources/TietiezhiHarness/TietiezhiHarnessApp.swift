import SwiftUI
import TietiezhiHarnessCore

@main
struct TietiezhiHarnessApp: App {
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
                .background(WindowChromeConfigurator())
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
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 760)
        .commands {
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

            CommandGroup(after: .sidebar) {
                Button(viewModel.isSidebarVisible ? "收起侧边栏" : "展开侧边栏") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.isSidebarVisible.toggle()
                    }
                }
                .keyboardShortcut("\\", modifiers: .command)

                Button(viewModel.isTerminalDrawerVisible ? "隐藏终端" : "显示终端") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.toggleTerminalDrawer()
                    }
                }
                .keyboardShortcut("j", modifiers: .command)

                Button(viewModel.rightInspectorMode == .browser ? "关闭内置浏览器" : "打开内置浏览器") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.toggleRightInspector(.browser)
                    }
                }
                .keyboardShortcut("b", modifiers: .command)
            }
        }

        Settings {
            SettingsView(viewModel: viewModel)
        }
        .windowStyle(.hiddenTitleBar)
    }
}
