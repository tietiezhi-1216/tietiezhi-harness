import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class ProviderPaneDraft: ObservableObject {
    @Published var selectedVendor: VendorID = .openai
    @Published var hoveredVendor: VendorID?
    @Published var apiKeyInput = ""
    @Published var baseURLDraft = ""
    @Published var customModelsDraft = ""
    @Published var authPref: AuthSourcePreference = .auto
}

/// Completely borderless Providers & Credentials pane inside SettingsView (zero nested cards, zero capsules,
/// official `lobe-icons` logos, hidden scrollbars to prevent text obstruction).
struct ProvidersSettingsPane: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var draft = ProviderPaneDraft()

    var body: some View {
        HStack(spacing: 0) {
            // Left Vendor List
            VStack(spacing: 0) {
                HStack {
                    Text("厂商")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        viewModel.refreshDiscoveredCredentials()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("重新扫描本地 CLI / 环境变量凭据")
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 8)

                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(VendorID.allCases) { vendor in
                            let isSelected = draft.selectedVendor == vendor
                            let cred = viewModel.discoveredCredentials[vendor]
                            let isEnabledInPicker = viewModel.isVendorEnabledInModelPicker(vendor)
                            let statusLabel: String = {
                                if vendor == .ollama {
                                    return isEnabledInPicker ? "已启用 · 本地" : "未启用"
                                }
                                if let cred {
                                    return isEnabledInPicker ? cred.sourceKind.displayName : "已停用"
                                }
                                return "未配置"
                            }()
                            Button {
                                draft.selectedVendor = vendor
                            } label: {
                                HStack(spacing: 9) {
                                    VendorLogoView(vendor: vendor, size: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(vendor.shortName)
                                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(statusLabel)
                                            .font(.system(size: 10))
                                            .foregroundStyle(isEnabledInPicker ? HarnessTheme.statusSuccess : Color.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    if isEnabledInPicker {
                                        Circle()
                                            .fill(HarnessTheme.statusSuccess)
                                            .frame(width: 5.5, height: 5.5)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(
                                            isSelected
                                                ? HarnessTheme.selectedRowFill
                                                : (draft.hoveredVendor == vendor ? HarnessTheme.hoverRowFill : Color.clear)
                                        )
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in draft.hoveredVendor = hovering ? vendor : nil }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 16)
                }
                .scrollIndicators(.hidden)
            }
            .frame(width: 196)

            Divider().overlay(HarnessTheme.hairlineBorder)

            // Right Borderless Vendor Detail
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header
                    HStack(spacing: 12) {
                        VendorLogoView(vendor: draft.selectedVendor, size: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(draft.selectedVendor.displayName)
                                    .font(.system(size: 16.5, weight: .semibold))
                                Text(draft.selectedVendor.defaultWireProtocol.rawValue)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            if draft.selectedVendor == .ollama {
                                if viewModel.isVendorEnabledInModelPicker(.ollama) {
                                    HStack(spacing: 5) {
                                        Circle().fill(HarnessTheme.statusSuccess).frame(width: 5.5, height: 5.5)
                                        Text("已启用 · 本地 Ollama 模型已加入选择器")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(HarnessTheme.statusSuccess)
                                    }
                                } else {
                                    Text("默认关闭；打开右侧开关后才会出现在模型选择器中。")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                            } else if let cred = viewModel.discoveredCredentials[draft.selectedVendor] {
                                HStack(spacing: 5) {
                                    Circle().fill(HarnessTheme.statusSuccess).frame(width: 5.5, height: 5.5)
                                    Text("已就绪 · \(cred.sourceKind.displayName)（\(cred.maskedPreview)）")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(HarnessTheme.statusSuccess)
                                }
                            } else {
                                Text("暂未添加 API Key 或本地 CLI 登录，该厂商不会出现在模型选择器中。")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()

                        if draft.selectedVendor == .ollama {
                            Toggle("启用", isOn: Binding(
                                get: { viewModel.isOllamaExplicitlyEnabled },
                                set: { viewModel.setOllamaEnabled($0) }
                            ))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .labelsHidden()
                            .help("在模型选择器中启用或关闭本地 Ollama")
                        } else if viewModel.discoveredCredentials[draft.selectedVendor] != nil {
                            let cfg = viewModel.providerConfigs.first { $0.vendor == draft.selectedVendor } ?? ProviderConfig(vendor: draft.selectedVendor)
                            Toggle("启用", isOn: Binding(
                                get: { cfg.isEnabled },
                                set: { enabled in
                                    var updated = cfg
                                    updated.isEnabled = enabled
                                    Task { await viewModel.saveProviderConfig(updated) }
                                }
                            ))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .labelsHidden()
                            .help("在模型选择器中显示或隐藏此厂商")
                        }
                    }

                    Divider().overlay(HarnessTheme.hairlineBorder)

                    // Section 1: Endpoint & Models (borderless)
                    VStack(alignment: .leading, spacing: 14) {
                        Text("接口与模型")
                            .font(.system(size: 13, weight: .semibold))

                        labeledField("Base URL") {
                            HStack(spacing: 8) {
                                styledTextField("https://api.example.com/v1", text: $draft.baseURLDraft)
                                Button("重置") {
                                    draft.baseURLDraft = draft.selectedVendor.defaultBaseURL
                                }
                                .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                            }
                        }

                        labeledField("鉴权优先级") {
                            Picker("", selection: $draft.authPref) {
                                Text("自动发现（Keychain → CLI → 环境变量）").tag(AuthSourcePreference.auto)
                                Text("仅应用 Keychain").tag(AuthSourcePreference.keychain)
                                Text("仅本地 CLI 凭据").tag(AuthSourcePreference.cliCredential)
                                Text("仅环境变量").tag(AuthSourcePreference.environment)
                                Text("无鉴权（本地服务）").tag(AuthSourcePreference.none)
                            }
                            .labelsHidden()
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        labeledField("自定义模型 ID（逗号分隔）") {
                            styledTextField("例如：gpt-5.4, o3-mini", text: $draft.customModelsDraft)
                        }

                        HStack {
                            Spacer()
                            Button("保存厂商配置") {
                                let customs = draft.customModelsDraft
                                    .split(separator: ",")
                                    .map { $0.trimmingCharacters(in: .whitespaces) }
                                    .filter { !$0.isEmpty }
                                let cfg = ProviderConfig(
                                    vendor: draft.selectedVendor,
                                    baseURL: draft.baseURLDraft.isEmpty ? draft.selectedVendor.defaultBaseURL : draft.baseURLDraft,
                                    authPreference: draft.authPref,
                                    customModelIDs: customs,
                                    isEnabled: true
                                )
                                Task { await viewModel.saveProviderConfig(cfg) }
                            }
                            .buttonStyle(HarnessPrimaryButtonStyle())
                        }
                    }

                    Divider().overlay(HarnessTheme.hairlineBorder)

                    // Section 2: Keychain & CLI Discovery (borderless)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("API Key（Keychain）与 CLI 凭据检测")
                            .font(.system(size: 13, weight: .semibold))

                        HStack(spacing: 8) {
                            SecureField("输入 API Key（加密存入系统 Keychain）", text: $draft.apiKeyInput)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(HarnessTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                                )

                            Button("保存 Key") {
                                viewModel.saveAPIKey(draft.apiKeyInput, for: draft.selectedVendor)
                                draft.apiKeyInput = ""
                            }
                            .buttonStyle(HarnessPrimaryButtonStyle(compact: true))
                            .disabled(draft.apiKeyInput.trimmingCharacters(in: .whitespaces).isEmpty)

                            Button("清除") {
                                viewModel.clearAPIKey(for: draft.selectedVendor)
                            }
                            .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                        }

                        if let cred = viewModel.discoveredCredentials[draft.selectedVendor] {
                            Text("来源：\(cred.sourceDetail) · 模式：\(cred.authMode ?? "api_key")")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 8) {
                            Button("测试凭据解析") { viewModel.testCredential(for: draft.selectedVendor) }
                                .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                            Button("重新扫描 CLI") { viewModel.refreshDiscoveredCredentials() }
                                .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                        }

                        if let testStatus = viewModel.credentialTestResults[draft.selectedVendor] {
                            Text(testStatus)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(24)
            }
            .scrollIndicators(.hidden)
        }
        .background(HarnessTheme.canvasBackground)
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

// MARK: - Borderless Agents & Skills Pane (moved here from main sidebar)

@MainActor
private final class AgentPaneDraft: ObservableObject {
    @Published var selectedAgentID: UUID = AgentProfile.defaultDeveloperID
    @Published var hoveredAgentID: UUID?
    @Published var draftAgent: AgentProfile = AgentProfile.builtInPresets[0]
    @Published var workspaceSkillNames: [String] = []
}

struct AgentsSettingsPane: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var state = AgentPaneDraft()

    var body: some View {
        HStack(spacing: 0) {
            // Left Agent List
            VStack(spacing: 0) {
                HStack {
                    Text("Agent 角色")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        let created = AgentProfile(
                            name: "自定义 Agent",
                            summary: "自定义系统提示词与模型组合",
                            systemPrompt: "你是 Tietiezhi Harness 智能助手。",
                            enabledToolIDs: Set(ToolSettingItem.builtInDefaults.map(\.toolID))
                        )
                        Task { await viewModel.saveAgent(created); state.selectedAgentID = created.id }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("新建 Agent")
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 8)

                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(viewModel.agents) { agent in
                            let isSelected = state.selectedAgentID == agent.id
                            Button {
                                state.selectedAgentID = agent.id
                            } label: {
                                HStack(spacing: 8) {
                                    VendorLogoView(vendor: agent.defaultVendor, size: 16)
                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 5) {
                                            Text(agent.name)
                                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if agent.isBuiltIn {
                                                Text("内置")
                                                    .font(.system(size: 9.5))
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                        Text("\(agent.defaultVendor.shortName) · \(agent.defaultModelID)")
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(
                                            isSelected
                                                ? HarnessTheme.selectedRowFill
                                                : (state.hoveredAgentID == agent.id ? HarnessTheme.hoverRowFill : Color.clear)
                                        )
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in state.hoveredAgentID = hovering ? agent.id : nil }
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .scrollIndicators(.hidden)

                Divider().overlay(HarnessTheme.hairlineBorder)

                HStack(spacing: 8) {
                    Button("复制") {
                        Task { let copy = await viewModel.duplicateAgent(state.draftAgent); state.selectedAgentID = copy.id }
                    }
                    .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                    Spacer()
                    Button("删除") {
                        let id = state.draftAgent.id
                        Task {
                            await viewModel.deleteAgent(id: id)
                            state.selectedAgentID = viewModel.agents.first?.id ?? AgentProfile.defaultDeveloperID
                        }
                    }
                    .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                    .disabled(state.draftAgent.isBuiltIn)
                    .opacity(state.draftAgent.isBuiltIn ? 0.4 : 1.0)
                }
                .padding(10)
            }
            .frame(width: 196)

            Divider().overlay(HarnessTheme.hairlineBorder)

            // Right Borderless Agent Detail + Local Skills
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("角色设定与系统提示词")
                            .font(.system(size: 13, weight: .semibold))

                        HStack(spacing: 10) {
                            labeledField("Agent 名称") { styledTextField("名称", text: $state.draftAgent.name) }
                            labeledField("简介") { styledTextField("简短描述角色定位", text: $state.draftAgent.summary) }
                        }

                        labeledField("系统提示词（System Prompt）") {
                            TextEditor(text: $state.draftAgent.systemPrompt)
                                .font(.system(size: 12.5))
                                .lineSpacing(3.5)
                                .scrollContentBackground(.hidden)
                                .padding(8)
                                .frame(height: 120)
                                .background(HarnessTheme.codeBlockBackground, in: RoundedRectangle(cornerRadius: 7))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                                )
                        }
                    }

                    Divider().overlay(HarnessTheme.hairlineBorder)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("默认模型与推理参数")
                            .font(.system(size: 13, weight: .semibold))

                        HStack(spacing: 10) {
                            labeledField("默认厂商") {
                                Picker("", selection: Binding(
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
                                .labelsHidden()
                            }

                            let agentCustoms = viewModel.providerConfigs.first { $0.vendor == state.draftAgent.defaultVendor }?.customModelIDs ?? []
                            labeledField("默认模型") {
                                Picker("", selection: $state.draftAgent.defaultModelID) {
                                    ForEach(ModelCatalog.models(for: state.draftAgent.defaultVendor, customModelIDs: agentCustoms)) { m in
                                        Text(m.displayName).tag(m.id)
                                    }
                                }
                                .labelsHidden()
                            }

                            labeledField("思考等级") {
                                Picker("", selection: $state.draftAgent.defaultThinkingLevel) {
                                    ForEach(ThinkingLevel.allCases) { l in Text(l.displayName).tag(l) }
                                }
                                .labelsHidden()
                            }
                        }

                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(format: "自动压缩阈值：%.0f%%", state.draftAgent.compactionThresholdRatio * 100))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                Slider(value: $state.draftAgent.compactionThresholdRatio, in: 0.30...0.90, step: 0.05)
                                    .tint(HarnessTheme.mintAccent)
                            }
                            Stepper("最大工具轮次：\(state.draftAgent.maxToolIterations)", value: $state.draftAgent.maxToolIterations, in: 1...30)
                                .font(.system(size: 12))
                        }
                    }

                    Divider().overlay(HarnessTheme.hairlineBorder)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("可用工具集")
                            .font(.system(size: 13, weight: .semibold))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 8)], alignment: .leading, spacing: 8) {
                            ForEach(ToolSettingItem.builtInDefaults) { tool in
                                Toggle(tool.displayName, isOn: Binding(
                                    get: { state.draftAgent.enabledToolIDs.contains(tool.toolID) },
                                    set: { enabled in
                                        if enabled { state.draftAgent.enabledToolIDs.insert(tool.toolID) }
                                        else { state.draftAgent.enabledToolIDs.remove(tool.toolID) }
                                    }
                                ))
                                .font(.system(size: 12))
                                .toggleStyle(.checkbox)
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        Button("保存 Agent 配置") {
                            Task { await viewModel.saveAgent(state.draftAgent) }
                        }
                        .buttonStyle(HarnessPrimaryButtonStyle())
                    }

                    Divider().overlay(HarnessTheme.hairlineBorder)

                    // Workspace Skills (.agents/skills/)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("工作区技能记忆（.agents/skills）")
                            .font(.system(size: 13, weight: .semibold))
                        if state.workspaceSkillNames.isEmpty {
                            Text("当前工作区未检测到 .agents/skills/*/SKILL.md 专题技能文件。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.tertiary)
                        } else {
                            ForEach(state.workspaceSkillNames, id: \.self) { skill in
                                HStack(spacing: 8) {
                                    Image(systemName: "book.closed")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(HarnessTheme.mintAccent)
                                    Text(skill)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
                .padding(24)
            }
            .scrollIndicators(.hidden)
        }
        .background(HarnessTheme.canvasBackground)
        .onAppear {
            syncDraft()
            loadSkills()
        }
        .onChange(of: state.selectedAgentID) { _, _ in syncDraft() }
        .onChange(of: viewModel.workspacePath) { _, _ in loadSkills() }
    }

    private func syncDraft() {
        if let found = viewModel.agents.first(where: { $0.id == state.selectedAgentID }) {
            state.draftAgent = found
        }
    }

    private func loadSkills() {
        let skillsRoot = URL(fileURLWithPath: viewModel.workspacePath).appendingPathComponent(".agents/skills")
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: skillsRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            state.workspaceSkillNames = []
            return
        }
        state.workspaceSkillNames = entries
            .filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("SKILL.md").path) }
            .map(\.lastPathComponent)
            .sorted()
    }
}

// MARK: - Shared Form Field Helpers

private func labeledField<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 5) {
        Text(label)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)
        content()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
}

private func styledTextField(_ placeholder: String, text: Binding<String>) -> some View {
    TextField(placeholder, text: text)
        .textFieldStyle(.plain)
        .font(.system(size: 12.5))
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(HarnessTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
        )
}
