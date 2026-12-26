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
            HStack(spacing: 8) {
                Circle()
                    .fill(viewModel.terminalSnapshot.isRunning ? HarnessTheme.statusSuccess : HarnessTheme.statusWarning)
                    .frame(width: 6.5, height: 6.5)

                Text("终端")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Text(URL(fileURLWithPath: viewModel.workspacePath).lastPathComponent)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)

                Spacer()

                Button {
                    viewModel.sendTerminalInput("\u{03}")
                } label: {
                    Text("^C")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(HarnessTheme.secondarySurface, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("发送 Ctrl+C")

                Button {
                    viewModel.clearTerminal()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(HarnessIconToggleStyle())
                .help("清屏")

                Button {
                    viewModel.restartTerminal()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(HarnessIconToggleStyle())
                .help("重启 Shell")

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.isTerminalDrawerVisible = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11))
                }
                .buttonStyle(HarnessIconToggleStyle())
                .help("隐藏终端 (⌘J)")
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(HarnessTheme.sidebarBackground)

            Rectangle().fill(HarnessTheme.hairlineBorder).frame(height: 1)

            GeometryReader { geo in
                let cols = max(20, Int((geo.size.width - 24) / 7.4))
                let rows = max(4, Int((geo.size.height - 20) / 16.0))
                let gridSize = "\(cols)x\(rows)"
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(viewModel.terminalSnapshot.attributedText)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(white: 0.90))
                            .lineSpacing(2.5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .id("terminal-bottom")
                    }
                    .background(Color(red: 0.055, green: 0.059, blue: 0.075))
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

            Rectangle().fill(HarnessTheme.hairlineBorder).frame(height: 1)

            HStack(spacing: 8) {
                Text("❯")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(HarnessTheme.mintAccent)

                TextField("输入命令后按 Return…", text: $commandInput.value)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .onSubmit {
                        let cmd = commandInput.value
                        commandInput.value = ""
                        viewModel.sendTerminalInput(cmd + "\n")
                    }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(HarnessTheme.elevatedSurface)
        }
    }
}
