import SwiftUI
import TietiezhiHarnessCore

/// Shared edge-to-edge scrolling container that centers Settings content cleanly inside the right pane
/// (matching Antigravity's airy centered column without top clipping bands).
struct SettingsCenteredPage<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                content
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(.horizontal, 36)
            .padding(.top, 30)
            .padding(.bottom, 36)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollIndicators(.automatic)
        .scrollEdgeEffectStyle(.none, for: .all)
    }
}

/// Shared Antigravity-style calm grouped settings container.
struct SettingsRowGroup<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(HarnessTheme.subtleSurface.opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
        )
    }
}

// MARK: - Notifications Settings Pane (Antigravity Style)

struct NotificationSettingsPane: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        SettingsCenteredPage {
            VStack(alignment: .leading, spacing: 4) {
                Text("通知")
                    .font(.system(size: 19, weight: .semibold))
                Text("管理您的通知偏好设置。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }

            // Section 1: 常规
            VStack(alignment: .leading, spacing: 8) {
                Text("常规")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                SettingsRowGroup {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("启用智能体通知")
                                .font(.system(size: 13, weight: .medium))
                            Text("在需要您处理或智能体完成任务时显示系统通知。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { viewModel.notificationPreferences.isAgentNotificationEnabled },
                            set: { val in
                                viewModel.notificationPreferences.isAgentNotificationEnabled = val
                                viewModel.saveNotificationPreferences()
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(HarnessTheme.mintAccent)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
            }

            // Section 2: 声音
            VStack(alignment: .leading, spacing: 8) {
                Text("声音")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                SettingsRowGroup {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("启用智能体提示音")
                                .font(.system(size: 13, weight: .medium))
                            Text("在需要您处理或智能体完成任务时播放提示音。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { viewModel.notificationPreferences.isSoundEnabled },
                            set: { val in
                                viewModel.notificationPreferences.isSoundEnabled = val
                                viewModel.saveNotificationPreferences()
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(HarnessTheme.mintAccent)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)

                    Divider().overlay(HarnessTheme.hairlineBorder)

                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("音量")
                                .font(.system(size: 13, weight: .medium))
                            Text("设置智能体提示音的音量。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        HStack(spacing: 10) {
                            Slider(
                                value: Binding(
                                    get: { viewModel.notificationPreferences.soundVolume },
                                    set: { val in
                                        viewModel.notificationPreferences.soundVolume = val
                                        viewModel.saveNotificationPreferences()
                                    }
                                ),
                                in: 0.0...1.0
                            )
                            .tint(HarnessTheme.mintAccent)
                            .frame(width: 140)
                            .disabled(!viewModel.notificationPreferences.isSoundEnabled)

                            Text("\(Int(round(viewModel.notificationPreferences.soundVolume * 100)))%")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(viewModel.notificationPreferences.isSoundEnabled ? .primary : .tertiary)
                                .frame(width: 38, alignment: .trailing)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
            }

            // Section 3: 通知
            VStack(alignment: .leading, spacing: 8) {
                Text("通知")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                SettingsRowGroup {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("通知设置")
                                .font(.system(size: 13, weight: .medium))
                            Text("如要修改通知设置，请打开操作系统的系统偏好设置。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("打开系统偏好设置") {
                            viewModel.openSystemNotificationSettings()
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
            }
        }
    }
}

// MARK: - MCP & Minimal Core Tools Pane

@MainActor
private final class MCPPaneDraft: ObservableObject {
    @Published var isAddingServer = false
    @Published var serverName = ""
    @Published var transport: MCPTransportKind = .stdio
    @Published var command = ""
    @Published var argsText = ""
    @Published var urlText = ""
    @Published var showExtendedTools = false
}

struct MCPAndToolsSettingsPane: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var draft = MCPPaneDraft()

    private var coreTools: [ToolSettingItem] {
        ToolSettingItem.v1CoreToolIDs.compactMap { id in
            viewModel.toolSettings.first { $0.toolID == id }
        }
    }

    private var extendedTools: [ToolSettingItem] {
        let coreSet = Set(ToolSettingItem.v1CoreToolIDs)
        return viewModel.toolSettings.filter { !coreSet.contains($0.toolID) }
    }

    var body: some View {
        SettingsCenteredPage {
            // Header
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("MCP 与工具")
                        .font(.system(size: 19, weight: .semibold))
                    Text("管理外部 MCP 服务器与内置核心工具；系统级权限仅在实际调用时按需触发。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("mcp.json") {
                    viewModel.openMCPConfigInEditor()
                }
                .buttonStyle(HarnessSecondaryButtonStyle(compact: true))

                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        draft.isAddingServer.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 10.5, weight: .semibold))
                        Text("添加 MCP")
                    }
                }
                .buttonStyle(HarnessPrimaryButtonStyle(compact: true))
            }
            .padding(.trailing, 10)

            // Section 1: MCP Servers
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("MCP 服务器")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("~/.tietiezhi/mcp.json")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                if draft.isAddingServer {
                    addMCPServerForm
                }

                if viewModel.mcpServers.isEmpty {
                    SettingsRowGroup {
                        HStack(spacing: 12) {
                            Image(systemName: "puzzlepiece.extension")
                                .font(.system(size: 16))
                                .foregroundStyle(.tertiary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("尚未配置外部 MCP 服务器")
                                    .font(.system(size: 13, weight: .medium))
                                Text("点击右上角「添加 MCP」接入本地 stdio 命令或远程 HTTP/SSE 服务，或直接编辑 mcp.json。")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                    }
                } else {
                    SettingsRowGroup {
                        ForEach(Array(viewModel.mcpServers.enumerated()), id: \.element.id) { idx, server in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 7) {
                                        Text(server.id)
                                            .font(.system(size: 13, weight: .medium))
                                        Text(server.transport.rawValue.uppercased())
                                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                    }
                                    Text(server.summaryText)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { server.isEnabled },
                                    set: { val in viewModel.toggleMCPServer(id: server.id, enabled: val) }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(HarnessTheme.mintAccent)
                                .controlSize(.small)

                                Button {
                                    viewModel.deleteMCPServer(id: server.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 24, height: 24)
                                }
                                .buttonStyle(.plain)
                                .help("移除服务器")
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            if idx < viewModel.mcpServers.count - 1 {
                                Divider().overlay(HarnessTheme.hairlineBorder)
                            }
                        }
                    }
                }
            }

            // Section 2: Minimal Optimal Core Tools (5 Tools)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("内置核心工具（\(coreTools.count)）")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("精简必需集 · 文件读写 / 精准编辑 / 搜索 / Shell")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }

                SettingsRowGroup {
                    ForEach(Array(coreTools.enumerated()), id: \.element.id) { idx, item in
                        toolRow(item)
                        if idx < coreTools.count - 1 {
                            Divider().overlay(HarnessTheme.hairlineBorder)
                        }
                    }
                }
            }

            // Section 3: Collapsible Optional System Tools (kept out of sight by default for v1 cleanliness)
            if !extendedTools.isEmpty {
                DisclosureGroup(isExpanded: $draft.showExtendedTools) {
                    SettingsRowGroup {
                        ForEach(Array(extendedTools.enumerated()), id: \.element.id) { idx, item in
                            toolRow(item)
                            if idx < extendedTools.count - 1 {
                                Divider().overlay(HarnessTheme.hairlineBorder)
                            }
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Text("更多系统工具（日历、提醒与目录 · \(extendedTools.count)）")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { viewModel.reloadMCPServers() }
    }

    private var addMCPServerForm: some View {
        SettingsRowGroup {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    TextField("服务器名称（例如：github）", text: $draft.serverName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8))

                    Picker("", selection: $draft.transport) {
                        ForEach(MCPTransportKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }

                if draft.transport == .stdio {
                    HStack(spacing: 10) {
                        TextField("启动命令（例如：npx）", text: $draft.command)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8))
                            .frame(width: 180)

                        TextField("参数（空格分隔，例如：-y @modelcontextprotocol/server-github）", text: $draft.argsText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8))
                    }
                } else {
                    TextField("远程端点 URL（例如：https://mcp.example.com/sse）", text: $draft.urlText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8))
                }

                HStack {
                    Spacer()
                    Button("取消") {
                        resetDraft()
                    }
                    .buttonStyle(HarnessSecondaryButtonStyle(compact: true))

                    Button("保存服务器") {
                        let args = draft.argsText
                            .split(whereSeparator: { $0.isWhitespace })
                            .map(String.init)
                        let server = MCPServerConfig(
                            id: draft.serverName,
                            transport: draft.transport,
                            command: draft.command.trimmingCharacters(in: .whitespaces),
                            args: args,
                            url: draft.urlText.trimmingCharacters(in: .whitespaces),
                            isEnabled: true
                        )
                        viewModel.saveMCPServer(server)
                        resetDraft()
                    }
                    .buttonStyle(HarnessPrimaryButtonStyle(compact: true))
                    .disabled(draft.serverName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(14)
        }
    }

    private func resetDraft() {
        draft.isAddingServer = false
        draft.serverName = ""
        draft.command = ""
        draft.argsText = ""
        draft.urlText = ""
    }

    private func toolRow(_ item: ToolSettingItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(item.displayName)
                            .font(.system(size: 13, weight: .medium))
                        Text(item.toolID)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    Text(item.description)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { item.isEnabled },
                    set: { val in
                        var updated = item
                        updated.isEnabled = val
                        Task { await viewModel.saveToolSetting(updated) }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(HarnessTheme.mintAccent)
                .controlSize(.small)
            }

            if !item.parameters.isEmpty {
                HStack(spacing: 14) {
                    ForEach(item.parameters.keys.sorted(), id: \.self) { key in
                        HStack(spacing: 6) {
                            Text(key)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                            TextField(key, text: Binding(
                                get: { item.parameters[key] ?? "" },
                                set: { newVal in
                                    var updated = item
                                    updated.parameters[key] = newVal
                                    Task { await viewModel.saveToolSetting(updated) }
                                }
                            ))
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .frame(width: 118)
                            .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                            )
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
