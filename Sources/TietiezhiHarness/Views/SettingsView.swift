import SwiftUI
import TietiezhiHarnessCore

public struct SettingsView: View {
    @Bindable var viewModel: AppViewModel

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        TabView(selection: $viewModel.selectedSettingsTab) {
            ProvidersSettingsTab(viewModel: viewModel)
                .tabItem { Label("厂商与凭据", systemImage: "key.fill") }
                .tag(SettingsTab.providers)

            AgentsSettingsTab(viewModel: viewModel)
                .tabItem { Label("Agent 与提示词", systemImage: "person.2.badge.gearshape") }
                .tag(SettingsTab.agents)

            ToolsSettingsTab(viewModel: viewModel)
                .tabItem { Label("工具集与 macOS 集成", systemImage: "wrench.and.screwdriver") }
                .tag(SettingsTab.tools)

            DiagnosticsSettingsTab(viewModel: viewModel)
                .tabItem { Label("诊断与性能基准", systemImage: "gauge.with.dots.needle.67percent") }
                .tag(SettingsTab.diagnostics)
        }
        .frame(width: 780, height: 540)
    }
}

@MainActor
private final class ProviderTabDraft: ObservableObject {
    @Published var selectedVendor: VendorID = .openai
    @Published var apiKeyInput = ""
    @Published var baseURLDraft = ""
    @Published var customModelsDraft = ""
    @Published var authPref: AuthSourcePreference = .auto
}

private struct ProvidersSettingsTab: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var draft = ProviderTabDraft()

    var body: some View {
        HSplitView {
            List(VendorID.allCases, selection: $draft.selectedVendor) { vendor in
                HStack(spacing: 8) {
                    VendorLogoView(vendor: vendor, size: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(vendor.shortName).font(.callout.weight(.medium))
                        Text(viewModel.discoveredCredentials[vendor]?.sourceKind.displayName ?? "未检测到凭据")
                            .font(.caption2)
                            .foregroundStyle(viewModel.discoveredCredentials[vendor] != nil ? .green : .secondary)
                    }
                    Spacer()
                }
                .tag(vendor)
            }
            .frame(minWidth: 210, maxWidth: 240)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        VendorLogoView(vendor: draft.selectedVendor, size: 28)
                        VStack(alignment: .leading) {
                            Text(draft.selectedVendor.displayName).font(.headline)
                            Text("默认协议：\(draft.selectedVendor.defaultWireProtocol.rawValue)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    GroupBox("连接与模型配置") {
                        VStack(alignment: .leading, spacing: 10) {
                            TextField("Base URL", text: $draft.baseURLDraft).textFieldStyle(.roundedBorder)
                            Picker("鉴权优先级", selection: $draft.authPref) {
                                Text("自动发现").tag(AuthSourcePreference.auto)
                                Text("仅应用 Keychain").tag(AuthSourcePreference.keychain)
                                Text("仅 CLI 凭据").tag(AuthSourcePreference.cliCredential)
                                Text("仅环境变量").tag(AuthSourcePreference.environment)
                                Text("无鉴权").tag(AuthSourcePreference.none)
                            }
                            TextField("自定义模型 ID（逗号分隔）", text: $draft.customModelsDraft)
                                .textFieldStyle(.roundedBorder)
                            HStack {
                                Button("保存厂商配置") {
                                    let customs = draft.customModelsDraft.split(separator: ",")
                                        .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                                    let cfg = ProviderConfig(
                                        vendor: draft.selectedVendor,
                                        baseURL: draft.baseURLDraft.isEmpty ? draft.selectedVendor.defaultBaseURL : draft.baseURLDraft,
                                        authPreference: draft.authPref, customModelIDs: customs, isEnabled: true
                                    )
                                    Task { await viewModel.saveProviderConfig(cfg) }
                                }
                                .buttonStyle(.borderedProminent)
                                Button("重置默认 URL") { draft.baseURLDraft = draft.selectedVendor.defaultBaseURL }
                            }
                        }
                        .padding(6)
                    }

                    GroupBox("应用 Keychain API Key 与 CLI 凭据发现") {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                SecureField("输入新的 API Key（仅存入系统 Keychain）", text: $draft.apiKeyInput)
                                    .textFieldStyle(.roundedBorder)
                                Button("保存 Key") {
                                    viewModel.saveAPIKey(draft.apiKeyInput, for: draft.selectedVendor)
                                    draft.apiKeyInput = ""
                                }
                                .disabled(draft.apiKeyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                                Button("清除 Key", role: .destructive) {
                                    viewModel.clearAPIKey(for: draft.selectedVendor)
                                }
                            }

                            if let cred = viewModel.discoveredCredentials[draft.selectedVendor] {
                                VStack(alignment: .leading, spacing: 3) {
                                    Label("当前生效：\(cred.sourceKind.displayName)", systemImage: "checkmark.shield.fill")
                                        .foregroundStyle(.green).font(.callout.weight(.medium))
                                    Text("来源：\(cred.sourceDetail) · 模式：\(cred.authMode ?? "api_key") · 预览：\(cred.maskedPreview)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } else {
                                Label("暂未发现可用凭据", systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(.orange).font(.callout)
                            }

                            HStack {
                                Button("测试凭据解析") { viewModel.testCredential(for: draft.selectedVendor) }
                                Button("重新扫描 CLI") { viewModel.refreshDiscoveredCredentials() }
                            }

                            if let testStatus = viewModel.credentialTestResults[draft.selectedVendor] {
                                Text(testStatus).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(6)
                    }
                }
                .padding(16)
            }
        }
        .onAppear { loadDrafts(for: draft.selectedVendor) }
        .onChange(of: draft.selectedVendor) { _, v in loadDrafts(for: v) }
    }

    private func loadDrafts(for vendor: VendorID) {
        let cfg = viewModel.providerConfigs.first { $0.vendor == vendor } ?? ProviderConfig(vendor: vendor)
        draft.baseURLDraft = cfg.baseURL
        draft.authPref = cfg.authPreference
        draft.customModelsDraft = cfg.customModelIDs.joined(separator: ", ")
        draft.apiKeyInput = ""
    }
}

@MainActor
private final class AgentTabDraft: ObservableObject {
    @Published var selectedAgentID: UUID = AgentProfile.defaultDeveloperID
    @Published var draftAgent: AgentProfile = AgentProfile.builtInPresets[0]
}

private struct AgentsSettingsTab: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var state = AgentTabDraft()

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                List(viewModel.agents, selection: $state.selectedAgentID) { agent in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(agent.name).font(.callout.weight(.medium))
                            if agent.isBuiltIn { Text("内置").font(.caption2).foregroundStyle(.secondary) }
                        }
                        Text("\(agent.defaultVendor.shortName) · \(agent.defaultModelID)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .tag(agent.id)
                }
                Divider()
                HStack {
                    Button("新建") {
                        let created = AgentProfile(
                            name: "自定义 Agent", summary: "自定义提示词与工具组合",
                            systemPrompt: "你是 Tietiezhi Harness 智能助手。",
                            enabledToolIDs: Set(ToolSettingItem.builtInDefaults.map(\.toolID))
                        )
                        Task { await viewModel.saveAgent(created); state.selectedAgentID = created.id }
                    }
                    Button("复制") {
                        Task { let copy = await viewModel.duplicateAgent(state.draftAgent); state.selectedAgentID = copy.id }
                    }
                    Button("删除", role: .destructive) {
                        let id = state.draftAgent.id
                        Task {
                            await viewModel.deleteAgent(id: id)
                            state.selectedAgentID = viewModel.agents.first?.id ?? AgentProfile.defaultDeveloperID
                        }
                    }
                    .disabled(state.draftAgent.isBuiltIn)
                }
                .padding(8)
            }
            .frame(minWidth: 210, maxWidth: 240)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Agent 名称", text: $state.draftAgent.name).textFieldStyle(.roundedBorder)
                    TextField("简介", text: $state.draftAgent.summary).textFieldStyle(.roundedBorder)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("系统提示词（System Prompt）").font(.caption.weight(.semibold))
                        TextEditor(text: $state.draftAgent.systemPrompt)
                            .font(.system(size: 12)).frame(height: 110).border(Color.secondary.opacity(0.2))
                    }

                    HStack {
                        Picker("默认厂商", selection: Binding(
                            get: { state.draftAgent.defaultVendor },
                            set: { newVendor in
                                state.draftAgent.defaultVendor = newVendor
                                let customs = viewModel.providerConfigs.first { $0.vendor == newVendor }?.customModelIDs ?? []
                                let models = ModelCatalog.models(for: newVendor, customModelIDs: customs)
                                if !models.contains(where: { $0.id == state.draftAgent.defaultModelID }) {
                                    state.draftAgent.defaultModelID = models.first?.id ?? ModelCatalog.defaultModel(for: newVendor).id
                                }
                            }
                        )) {
                            ForEach(VendorID.allCases) { v in Text(v.shortName).tag(v) }
                        }
                        let agentCustoms = viewModel.providerConfigs.first { $0.vendor == state.draftAgent.defaultVendor }?.customModelIDs ?? []
                        Picker("默认模型", selection: $state.draftAgent.defaultModelID) {
                            ForEach(ModelCatalog.models(for: state.draftAgent.defaultVendor, customModelIDs: agentCustoms)) { m in
                                Text(m.displayName).tag(m.id)
                            }
                        }
                        Picker("思考", selection: $state.draftAgent.defaultThinkingLevel) {
                            ForEach(ThinkingLevel.allCases) { l in Text(l.displayName).tag(l) }
                        }
                    }

                    HStack {
                        Text(String(format: "自动压缩阈值：%.0f%%", state.draftAgent.compactionThresholdRatio * 100))
                        Slider(value: $state.draftAgent.compactionThresholdRatio, in: 0.30...0.90, step: 0.05)
                        Stepper("最大工具轮次：\(state.draftAgent.maxToolIterations)", value: $state.draftAgent.maxToolIterations, in: 1...30)
                    }

                    Text("允许调用的工具").font(.caption.weight(.semibold))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160))], alignment: .leading, spacing: 6) {
                        ForEach(ToolSettingItem.builtInDefaults) { tool in
                            Toggle(tool.displayName, isOn: Binding(
                                get: { state.draftAgent.enabledToolIDs.contains(tool.toolID) },
                                set: { enabled in
                                    if enabled { state.draftAgent.enabledToolIDs.insert(tool.toolID) }
                                    else { state.draftAgent.enabledToolIDs.remove(tool.toolID) }
                                }
                            ))
                            .font(.caption)
                        }
                    }

                    Button("保存 Agent 配置") {
                        Task { await viewModel.saveAgent(state.draftAgent) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(16)
            }
        }
        .onAppear { syncDraft() }
        .onChange(of: state.selectedAgentID) { _, _ in syncDraft() }
    }

    private func syncDraft() {
        if let found = viewModel.agents.first(where: { $0.id == state.selectedAgentID }) {
            state.draftAgent = found
        }
    }
}

private struct ToolsSettingsTab: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("全局工具开关与参数（无权限弹窗拦截）") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(viewModel.toolSettings) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Toggle(isOn: Binding(
                                    get: { item.isEnabled },
                                    set: { val in
                                        var updated = item; updated.isEnabled = val
                                        Task { await viewModel.saveToolSetting(updated) }
                                    }
                                )) {
                                    HStack {
                                        Text(item.displayName).font(.callout.weight(.medium))
                                        Text(item.category.displayName)
                                            .font(.caption2).padding(.horizontal, 6).padding(.vertical, 1)
                                            .background(Color.secondary.opacity(0.14), in: Capsule())
                                        Text(item.toolID)
                                            .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                                    }
                                }
                                Text(item.description).font(.caption).foregroundStyle(.secondary)
                                if !item.parameters.isEmpty {
                                    HStack(spacing: 12) {
                                        ForEach(item.parameters.keys.sorted(), id: \.self) { key in
                                            HStack(spacing: 4) {
                                                Text("\(key):").font(.caption2).foregroundStyle(.secondary)
                                                TextField(key, text: Binding(
                                                    get: { item.parameters[key] ?? "" },
                                                    set: { newVal in
                                                        var updated = item; updated.parameters[key] = newVal
                                                        Task { await viewModel.saveToolSetting(updated) }
                                                    }
                                                ))
                                                .textFieldStyle(.roundedBorder).frame(width: 130)
                                            }
                                        }
                                    }
                                }
                            }
                            Divider()
                        }
                    }
                    .padding(8)
                }

                GroupBox("macOS 原生系统集成状态（按需懒授权）") {
                    VStack(alignment: .leading, spacing: 8) {
                        LabeledContent("系统日历 (EventKit)", value: viewModel.macOSStatus.calendarStatus)
                        LabeledContent("提醒事项 (EventKit)", value: viewModel.macOSStatus.reminderStatus)
                        LabeledContent("本地通知 (UserNotifications)", value: viewModel.macOSStatus.notificationStatus)
                        Button("检测并请求日历 / 提醒 / 通知状态") {
                            Task { await viewModel.testMacOSIntegrations(requestAccessIfNeeded: true) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(8)
                }
            }
            .padding(16)
        }
    }
}

private struct DiagnosticsSettingsTab: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("纯原生 Swift / SQLite WAL 运行时", systemImage: "cpu").font(.headline)
                Text("0 Node.js / Electron 依赖")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.green.opacity(0.16), in: Capsule())
                    .foregroundStyle(.green)
                Spacer()
                Button { Task { await viewModel.runBenchmarks() } } label: {
                    if viewModel.isRunningBenchmark { ProgressView().scaleEffect(0.7) }
                    else { Label("运行性能基准测试", systemImage: "play.fill") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isRunningBenchmark)
            }

            if let report = viewModel.lastBenchmarkReport {
                GroupBox("最新基准度量结果") {
                    Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                        GridRow {
                            Text("冷启动建库与 Seed 耗时").foregroundStyle(.secondary)
                            Text(String(format: "%.2f ms", report.coldOpenAndSeedMs)).font(.system(.body, design: .monospaced))
                        }
                        GridRow {
                            Text("多会话并发 WAL 读写吞吐").foregroundStyle(.secondary)
                            Text(String(format: "%.0f ops/s (%d 并发会话 / %.1f ms)", report.concurrentReadWriteOpsPerSec, report.concurrentSessions, report.concurrentWriteMs))
                                .font(.system(.body, design: .monospaced))
                        }
                        GridRow {
                            Text("上下文自动压缩延迟").foregroundStyle(.secondary)
                            Text(String(format: "%.2f ms（压缩 %d 条消息）", report.compactionLatencyMs, report.compactedMessagesCount))
                                .font(.system(.body, design: .monospaced))
                        }
                        GridRow {
                            Text("当前进程常驻内存 (RSS)").foregroundStyle(.secondary)
                            Text(String(format: "%.1f MB", report.residentMemoryMB)).font(.system(.body, design: .monospaced))
                        }
                        GridRow {
                            Text("Node.js / Electron 子进程").foregroundStyle(.secondary)
                            Text(report.hasNodeOrElectronChildProcess ? "检测到" : "无（纯原生 Swift）")
                                .foregroundStyle(report.hasNodeOrElectronChildProcess ? .red : .green)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ContentUnavailableView(
                    "尚未运行基准测试", systemImage: "speedometer",
                    description: Text("点击右上角“运行性能基准测试”实时测量冷启动、SQLite 并发吞吐、压缩延迟与内存占用。")
                )
            }
            Spacer()
        }
        .padding(16)
    }
}
