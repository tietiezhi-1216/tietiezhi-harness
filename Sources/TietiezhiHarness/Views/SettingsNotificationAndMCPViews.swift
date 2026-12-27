import SwiftUI
import TietiezhiHarnessCore

/// Single unified Settings page template shared by ALL 7 Settings tabs
/// (`常规`, `通知`, `供应商`, `智能体`, `技能`, `MCP 与工具`, and every `项目` page) so every
/// title, 1-line subtitle, right-aligned header action, and content row aligns to the exact same pixel.
struct SettingsPageTemplate<Actions: View, Content: View>: View {
    let title: String
    let subtitle: String
    private let actions: Actions
    private let content: Content

    init(
        title: String,
        subtitle: String,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.actions = actions()
        self.content = content()
    }

    var body: some View {
        GeometryReader { geo in
            let horizontalPadding: CGFloat = 44
            let contentWidth = max(320, min(620, geo.size.width - horizontalPadding * 2))

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title)
                                .font(.system(size: 19, weight: .semibold))
                                .lineLimit(1)
                            Text(subtitle)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        Spacer(minLength: 8)
                        actions
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    content
                }
                .frame(width: contentWidth, alignment: .leading)
                .padding(.top, 38)
                .padding(.bottom, 36)
                .frame(width: geo.size.width, alignment: .center)
            }
            .scrollIndicators(.hidden)
            .scrollEdgeEffectStyle(.none, for: .all)
        }
    }
}

extension SettingsPageTemplate where Actions == EmptyView {
    init(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.actions = EmptyView()
        self.content = content()
    }
}

/// Clean divider-free surface strip used for every settings row (zero hairline dividers!).
struct SettingsFlatRow<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(HarnessTheme.subtleSurface.opacity(0.45))
            )
    }
}

// MARK: - Notifications Settings Pane (Antigravity Style, Zero Dividers)

struct NotificationSettingsPane: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        SettingsPageTemplate(
            title: "通知",
            subtitle: "管理桌面通知与提示音偏好设置。"
        ) {
            // Section 1: 常规
            VStack(alignment: .leading, spacing: 8) {
                Text("常规")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                SettingsFlatRow {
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
                }
            }

            // Section 2: 声音
            VStack(alignment: .leading, spacing: 8) {
                Text("声音")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                SettingsFlatRow {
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
                }

                SettingsFlatRow {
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
                }
            }

            // Section 3: 系统设置
            VStack(alignment: .leading, spacing: 8) {
                Text("通知")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                SettingsFlatRow {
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
                        .buttonStyle(HarnessSecondaryButtonStyle())
                    }
                }
            }
        }
    }
}

// MARK: - MCP & Osaurus Categorized Tools Pane (Zero Dividers, Uniform Header Buttons)

@MainActor
private final class MCPPaneDraft: ObservableObject {
    @Published var isAddingServer = false
    @Published var serverName = ""
    @Published var transport: MCPTransportKind = .stdio
    @Published var command = ""
    @Published var argsText = ""
    @Published var urlText = ""
    @Published var showWebTools = false
    @Published var showMacOSTools = false
}

struct MCPAndToolsSettingsPane: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var draft = MCPPaneDraft()

    private var coreTools: [ToolSettingItem] {
        ToolSettingItem.v1CoreToolIDs.compactMap { id in
            viewModel.toolSettings.first { $0.toolID == id }
        }
    }

    private var webTools: [ToolSettingItem] {
        viewModel.toolSettings.filter { $0.category == .webResearch }
    }

    private var macOSTools: [ToolSettingItem] {
        let coreSet = Set(ToolSettingItem.v1CoreToolIDs)
        return viewModel.toolSettings.filter {
            !coreSet.contains($0.toolID) && $0.category != .webResearch
        }
    }

    var body: some View {
        SettingsPageTemplate(
            title: "MCP 与工具",
            subtitle: "管理 MCP 服务器与内置工具开关。"
        ) {
            HStack(spacing: 8) {
                Button("mcp.json") {
                    viewModel.openMCPConfigInEditor()
                }
                .buttonStyle(HarnessSecondaryButtonStyle())

                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        draft.isAddingServer.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                        Text("添加 MCP")
                    }
                }
                .buttonStyle(HarnessPrimaryButtonStyle())
            }
        } content: {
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
                    SettingsFlatRow {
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
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                        }
                    }
                } else {
                    VStack(spacing: 6) {
                        ForEach(viewModel.mcpServers) { server in
                            SettingsFlatRow {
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
                            }
                        }
                    }
                }
            }

            // Section 2: Minimal Optimal Core Tools (5)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("内置核心工具（\(coreTools.count)）")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("工作区文件读写 / 精准编辑 / 搜索 / Shell")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                VStack(spacing: 6) {
                    ForEach(coreTools) { item in
                        toolRow(item)
                    }
                }
            }

            // Section 3: Web & Research Tools (Osaurus Fetch / Scout)
            if !webTools.isEmpty {
                DisclosureGroup(isExpanded: $draft.showWebTools) {
                    VStack(spacing: 6) {
                        ForEach(webTools) { item in
                            toolRow(item)
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Text("网页与研究工具（Osaurus Fetch / Scout · \(webTools.count)）")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            // Section 4: macOS Native App Tools (Osaurus Calendar / Reminders / Notes / Mail / Notifications)
            if !macOSTools.isEmpty {
                DisclosureGroup(isExpanded: $draft.showMacOSTools) {
                    VStack(spacing: 6) {
                        ForEach(macOSTools) { item in
                            toolRow(item)
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Text("macOS 原生应用工具（日历、提醒、备忘录、邮件与目录 · \(macOSTools.count)）")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .onAppear { viewModel.reloadMCPServers() }
    }

    private var addMCPServerForm: some View {
        SettingsFlatRow {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    TextField("服务器名称（例如：github）", text: $draft.serverName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 7))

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
                            .frame(width: 180)

                        TextField("参数（空格分隔）", text: $draft.argsText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 7))
                    }
                } else {
                    TextField("远程端点 URL（例如：https://mcp.example.com/sse）", text: $draft.urlText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 7))
                }

                HStack(spacing: 8) {
                    Spacer()
                    Button("取消") { resetDraft() }
                        .buttonStyle(HarnessSecondaryButtonStyle())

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
                    .buttonStyle(HarnessPrimaryButtonStyle())
                    .disabled(draft.serverName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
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
        SettingsFlatRow {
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
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], alignment: .leading, spacing: 8) {
                        ForEach(item.parameters.keys.sorted(), id: \.self) { key in
                            HStack(spacing: 6) {
                                Text(key)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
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
                                .frame(width: 108)
                                .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                }
            }
        }
    }
}
