import SwiftUI
import TietiezhiHarnessCore

public struct TerminalDrawerView: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var commandInput = LocalState("")

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Label("原生终端（zsh PTY）", systemImage: "terminal.fill")
                    .font(.caption.weight(.semibold))

                Text(viewModel.workspacePath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Circle()
                    .fill(viewModel.terminalSnapshot.isRunning ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(viewModel.terminalSnapshot.isRunning ? "运行中" : "已退出")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Ctrl+C") {
                    viewModel.sendTerminalInput("\u{03}")
                }
                .controlSize(.small)

                Button("清屏") {
                    viewModel.clearTerminal()
                }
                .controlSize(.small)

                Button("重启 Shell") {
                    viewModel.restartTerminal()
                }
                .controlSize(.small)

                Button {
                    viewModel.isTerminalDrawerVisible = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            GeometryReader { geo in
                let cols = max(20, Int((geo.size.width - 20) / 7.4))
                let rows = max(4, Int((geo.size.height - 20) / 16.0))
                let gridSize = "\(cols)x\(rows)"
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(viewModel.terminalSnapshot.attributedText)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(white: 0.92))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .id("terminal-bottom")
                    }
                    .background(Color(red: 0.08, green: 0.09, blue: 0.11))
                    .onChange(of: viewModel.terminalSnapshot.plainText) { _, _ in
                        proxy.scrollTo("terminal-bottom", anchor: .bottom)
                    }
                    .onAppear {
                        viewModel.resizeTerminal(cols: cols, rows: rows)
                    }
                    .onChange(of: gridSize) { _, _ in
                        viewModel.resizeTerminal(cols: cols, rows: rows)
                    }
                }
            }

            Divider()

            HStack(spacing: 8) {
                Text("$")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(.green)

                TextField("输入命令后按 Return 发送到 PTY…", text: $commandInput.value)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .onSubmit {
                        let cmd = commandInput.value
                        commandInput.value = ""
                        viewModel.sendTerminalInput(cmd + "\n")
                    }

                Button("发送") {
                    let cmd = commandInput.value
                    commandInput.value = ""
                    viewModel.sendTerminalInput(cmd + "\n")
                }
                .controlSize(.small)
                .disabled(commandInput.value.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor))
        }
    }
}
