import AppKit
import SwiftTerm
import SwiftUI

/// Real interactive VT100/xterm-256color native macOS terminal backed by SwiftTerm's `LocalProcessTerminalView`.
/// Click directly into the terminal canvas and type naturally (Tab completion, arrows, Ctrl+C/D/L, vim, ANSI colors).
public struct TerminalDrawerView: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var isRunning = LocalState(true)
    @StateObject private var clearToken = LocalState(UUID())

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            Divider().overlay(HarnessTheme.hairlineBorder)

            HStack(spacing: 8) {
                Circle()
                    .fill(isRunning.value ? HarnessTheme.statusSuccess : HarnessTheme.statusWarning)
                    .frame(width: 6, height: 6)

                Text("终端")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Text(URL(fileURLWithPath: viewModel.workspacePath).lastPathComponent)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)

                Spacer()

                Button {
                    clearToken.value = UUID()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(HarnessGhostButtonStyle())
                .help("清屏")

                Button {
                    isRunning.value = true
                    viewModel.restartTerminal()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(HarnessGhostButtonStyle())
                .help("重启 Shell")

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.isTerminalDrawerVisible = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11))
                }
                .buttonStyle(HarnessGhostButtonStyle())
                .help("隐藏终端 (⌘J)")
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(HarnessTheme.canvasBackground)

            Divider().overlay(HarnessTheme.hairlineBorder)

            InteractiveSwiftTermView(
                workspacePath: viewModel.workspacePath,
                restartToken: viewModel.terminalRestartToken,
                clearToken: clearToken.value,
                onRunningStateChanged: { running in
                    isRunning.value = running
                }
            )
            .id("\(viewModel.workspacePath)-\(viewModel.terminalRestartToken.uuidString)")
        }
        .background(HarnessTheme.codeBlockBackground)
    }
}

private struct InteractiveSwiftTermView: NSViewRepresentable {
    let workspacePath: String
    let restartToken: UUID
    let clearToken: UUID
    let onRunningStateChanged: @MainActor @Sendable (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onRunningStateChanged: onRunningStateChanged)
    }

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        let terminalView = LocalProcessTerminalView(frame: .zero)
        terminalView.processDelegate = context.coordinator
        terminalView.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        terminalView.nativeBackgroundColor = NSColor(srgbRed: 0.055, green: 0.059, blue: 0.075, alpha: 1.0)
        terminalView.nativeForegroundColor = NSColor(srgbRed: 0.90, green: 0.92, blue: 0.95, alpha: 1.0)
        terminalView.caretColor = NSColor(srgbRed: 0.31, green: 0.80, blue: 0.77, alpha: 1.0)

        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        let envArray = env.map { "\($0.key)=\($0.value)" }

        let shell = env["SHELL"]?.isEmpty == false ? env["SHELL"]! : "/bin/zsh"
        let quotedDir = shellQuote(workspacePath)
        terminalView.startProcess(
            executable: shell,
            args: ["-lc", "cd \(quotedDir) && exec \(shellQuote(shell)) -l"],
            environment: envArray,
            execName: URL(fileURLWithPath: shell).lastPathComponent
        )
        context.coordinator.lastClearToken = clearToken

        DispatchQueue.main.async {
            terminalView.window?.makeFirstResponder(terminalView)
        }
        return terminalView
    }

    func updateNSView(_ nsView: LocalProcessTerminalView, context: Context) {
        if context.coordinator.lastClearToken != clearToken {
            context.coordinator.lastClearToken = clearToken
            nsView.send(txt: "\u{0C}") // Ctrl+L clear screen
        }
    }

    static func dismantleNSView(_ nsView: LocalProcessTerminalView, coordinator: Coordinator) {
        nsView.terminate()
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    final class Coordinator: NSObject, LocalProcessTerminalViewDelegate {
        nonisolated let onRunningStateChanged: @MainActor @Sendable (Bool) -> Void
        var lastClearToken: UUID?

        init(onRunningStateChanged: @escaping @MainActor @Sendable (Bool) -> Void) {
            self.onRunningStateChanged = onRunningStateChanged
        }

        nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

        nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

        nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

        nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
            let callback = onRunningStateChanged
            Task { @MainActor in
                callback(false)
            }
        }
    }
}
