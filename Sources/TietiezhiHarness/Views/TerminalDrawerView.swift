import AppKit
import SwiftTerm
import SwiftUI

/// Real interactive VT100/xterm-256color native macOS terminal backed by SwiftTerm's `LocalProcessTerminalView`.
/// Uses a single subtle top divider and a unified seamless dark canvas (no double header borders).
public struct TerminalDrawerView: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var isRunning = LocalState(true)
    @StateObject private var clearToken = LocalState(UUID())

    private static let terminalSurface = Color(nsColor: NSColor(srgbRed: 0.063, green: 0.067, blue: 0.078, alpha: 1.0))

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            Divider().overlay(HarnessTheme.hairlineBorder)

            // Seamless header melting directly into the terminal canvas (zero bottom divider line!)
            HStack(spacing: 8) {
                Text("zsh")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(HarnessTheme.secondaryText)

                Text(URL(fileURLWithPath: viewModel.workspacePath).lastPathComponent)
                    .font(.system(size: 11))
                    .foregroundStyle(HarnessTheme.tertiaryText)
                    .lineLimit(1)

                Spacer()

                Button {
                    clearToken.value = UUID()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5))
                        .foregroundStyle(HarnessTheme.tertiaryText)
                }
                .buttonStyle(HarnessGhostButtonStyle())
                .help("清屏")

                Button {
                    isRunning.value = true
                    viewModel.restartTerminal()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5))
                        .foregroundStyle(HarnessTheme.tertiaryText)
                }
                .buttonStyle(HarnessGhostButtonStyle())
                .help("重启 Shell")

                Button {
                    viewModel.isTerminalDrawerVisible = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5))
                        .foregroundStyle(HarnessTheme.tertiaryText)
                }
                .buttonStyle(HarnessGhostButtonStyle())
                .help("隐藏终端 (⌘J)")
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 2)

            InteractiveSwiftTermView(
                workspacePath: viewModel.workspacePath,
                restartToken: viewModel.terminalRestartToken,
                clearToken: clearToken.value,
                onRunningStateChanged: { running in
                    isRunning.value = running
                }
            )
            .id("\(viewModel.workspacePath)-\(viewModel.terminalRestartToken.uuidString)")
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .background(Self.terminalSurface)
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
        let terminalView = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 640, height: 220))
        terminalView.autoresizingMask = [.width, .height]
        terminalView.processDelegate = context.coordinator
        terminalView.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        let bgColor = NSColor(srgbRed: 0.063, green: 0.067, blue: 0.078, alpha: 1.0)
        terminalView.wantsLayer = true
        terminalView.layer?.backgroundColor = bgColor.cgColor
        terminalView.nativeBackgroundColor = bgColor
        terminalView.nativeForegroundColor = NSColor(srgbRed: 0.90, green: 0.92, blue: 0.95, alpha: 1.0)
        terminalView.selectedTextBackgroundColor = NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.24)
        terminalView.caretColor = NSColor(srgbRed: 0.94, green: 0.95, blue: 0.97, alpha: 1.0)
        terminalView.feed(text: "\u{1B}[5 q")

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
            terminalView.nativeBackgroundColor = bgColor
            terminalView.selectedTextBackgroundColor = NSColor(white: 1.0, alpha: 0.24)
            terminalView.caretColor = NSColor(white: 0.94, alpha: 0.95)
            terminalView.feed(text: "\u{1B}[5 q")
            terminalView.window?.makeFirstResponder(terminalView)
        }
        return terminalView
    }

    func updateNSView(_ nsView: LocalProcessTerminalView, context: Context) {
        if context.coordinator.lastClearToken != clearToken {
            context.coordinator.lastClearToken = clearToken
            nsView.send(txt: "\u{0C}")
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
