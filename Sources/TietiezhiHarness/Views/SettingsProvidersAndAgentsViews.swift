import SwiftUI
import TietiezhiHarnessCore

@MainActor
private final class ProviderPaneDraft: ObservableObject {
    @Published var expandedVendor: VendorID?
    @Published var isAddSheetPresented = false
    @Published var apiKeyInput = ""
    @Published var baseURLDraft = ""
    @Published var customModelsDraft = ""
    @Published var authPref: AuthSourcePreference = .auto
}

/// Clean 2-column Antigravity / OpenCode-inspired Providers & Models pane:
/// - Zero pre-added or auto-activated providers on fresh start.
/// - Shows ONLY added providers in a calm borderless list with inline expandable configuration
///   and live `/models` syncing, plus a clean "+ 添加供应商" modal sheet.
struct ProvidersSettingsPane: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var draft = ProviderPaneDraft()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Header
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("供应商与模型")
                            .font(.system(size: 18, weight: .semibold))
                        Text("仅此处已添加且启用的供应商才会出现在对话模型列表中，初始状态不含预装模型。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        draft.isAddSheetPresented = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .semibold))
                            Text("添加供应商")
                        }
                    }
                    .buttonStyle(HarnessPrimaryButtonStyle())
                }

                Divider().overlay(HarnessTheme.hairlineBorder)

                // Added Providers List
                if viewModel.sortedAddedVendors.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "cpu")
                            .font(.system(size: 26))
                            .foregroundStyle(.tertiary)
                        Text("尚未添加任何模型供应商")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.primary)
                        Text("点击右上角「添加供应商」，配置 API Key、自定义接口或导入本机已登录的 CLI 凭据。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 52)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(viewModel.sortedAddedVendors.enumerated()), id: \.element.id) { index, vendor in
                            addedVendorRow(vendor)
                            if index < viewModel.sortedAddedVendors.count - 1 {
                                Divider().overlay(HarnessTheme.hairlineBorder)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeEffectStyle(.none, for: .top)
        .sheet(isPresented: $draft.isAddSheetPresented) {
            AddProviderSheetView(viewModel: viewModel) { added in
                draft.isAddSheetPresented = false
                if let added {
                    selectExpandedVendor(added)
                }
            }
        }
    }

    @ViewBuilder
    private func addedVendorRow(_ vendor: VendorID) -> some View {
        let cfg = viewModel.providerConfigs.first { $0.vendor == vendor } ?? ProviderConfig(vendor: vendor)
        let cred = viewModel.discoveredCredentials[vendor]
        let isExpanded = draft.expandedVendor == vendor
        let modelCount = ModelCatalog.models(for: vendor, customModelIDs: cfg.customModelIDs).count

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                VendorLogoView(vendor: vendor, size: 22)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(vendor.displayName)
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("\(modelCount) 个模型")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }

                    if vendor == .ollama {
                        Text("本地服务 · \(cfg.baseURL)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if let cred {
                        Text("已连接 · \(cred.sourceKind.displayName)（\(cred.maskedPreview)）")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HarnessTheme.statusSuccess)
                            .lineLimit(1)
                    } else {
                        Text("未配置 API Key — 请展开填写密钥")
                            .font(.system(size: 11.5))
                            .foregroundStyle(HarnessTheme.statusWarning)
                    }
                }

                Spacer()

                Button(isExpanded ? "收起" : "配置") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        if isExpanded {
                            draft.expandedVendor = nil
                        } else {
                            selectExpandedVendor(vendor)
                        }
                    }
                }
                .buttonStyle(HarnessSecondaryButtonStyle(compact: true))

                Toggle("", isOn: Binding(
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
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 14) {
                    if vendor != .ollama {
                        labeledField("API Key（存入系统 Keychain）") {
                            HStack(spacing: 8) {
                                SecureField("输入 API Key", text: $draft.apiKeyInput)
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
                                    viewModel.saveAPIKey(draft.apiKeyInput, for: vendor)
                                    draft.apiKeyInput = ""
                                }
                                .buttonStyle(HarnessPrimaryButtonStyle(compact: true))
                                .disabled(draft.apiKeyInput.trimmingCharacters(in: .whitespaces).isEmpty)

                                Button("清除") {
                                    viewModel.clearAPIKey(for: vendor)
                                }
                                .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        labeledField("Base URL") {
                            styledTextField(vendor.defaultBaseURL, text: $draft.baseURLDraft)
                        }

                        labeledField("鉴权来源") {
                            Picker("", selection: $draft.authPref) {
                                Text("自动发现").tag(AuthSourcePreference.auto)
                                Text("应用 Keychain").tag(AuthSourcePreference.keychain)
                                Text("本地 CLI").tag(AuthSourcePreference.cliCredential)
                                Text("环境变量").tag(AuthSourcePreference.environment)
                                Text("无鉴权").tag(AuthSourcePreference.none)
                            }
                            .labelsHidden()
                        }
                        .frame(width: 150)
                    }

                    labeledField("模型 ID 列表（逗号分隔，或点击同步在线模型）") {
                        styledTextField("留空使用预设，或手动输入模型 ID", text: $draft.customModelsDraft)
                    }

                    HStack(spacing: 8) {
                        Button {
                            Task {
                                await viewModel.syncLiveModels(for: vendor)
                                loadDrafts(for: vendor)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                if viewModel.syncingModelsVendors.contains(vendor) {
                                    ProgressView().scaleEffect(0.45)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 11))
                                }
                                Text("同步在线模型")
                            }
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                        .disabled(viewModel.syncingModelsVendors.contains(vendor))

                        Button("移除供应商") {
                            draft.expandedVendor = nil
                            viewModel.removeVendor(vendor)
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))

                        Spacer()

                        Button("保存配置") {
                            let customs = draft.customModelsDraft
                                .split(separator: ",")
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                            let updated = ProviderConfig(
                                vendor: vendor,
                                baseURL: draft.baseURLDraft.isEmpty ? vendor.defaultBaseURL : draft.baseURLDraft,
                                authPreference: draft.authPref,
                                customModelIDs: customs,
                                isEnabled: cfg.isEnabled
                            )
                            Task { await viewModel.saveProviderConfig(updated) }
                        }
                        .buttonStyle(HarnessPrimaryButtonStyle(compact: true))
                    }

                    if let status = viewModel.credentialTestResults[vendor] {
                        Text(status)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 34)
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 14)
    }

    private func selectExpandedVendor(_ vendor: VendorID) {
        draft.expandedVendor = vendor
        loadDrafts(for: vendor)
    }

    private func loadDrafts(for vendor: VendorID) {
        let cfg = viewModel.providerConfigs.first { $0.vendor == vendor } ?? ProviderConfig(vendor: vendor)
        draft.baseURLDraft = cfg.baseURL
        draft.authPref = cfg.authPreference
        draft.customModelsDraft = cfg.customModelIDs.joined(separator: ", ")
        draft.apiKeyInput = ""
    }
}

private struct AddProviderSheetView: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var hoveredVendor = LocalState<VendorID?>(nil)
    let onFinish: (VendorID?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("添加模型供应商")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button { onFinish(nil) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
            }

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(VendorID.allCases) { vendor in
                        let isAdded = viewModel.addedVendors.contains(vendor)
                        let cliHint = (vendor != .ollama) ? viewModel.discoveredCredentials[vendor]?.sourceKind.displayName : nil
                        Button {
                            viewModel.addVendor(vendor)
                            onFinish(vendor)
                        } label: {
                            HStack(spacing: 10) {
                                VendorLogoView(vendor: vendor, size: 18)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(vendor.displayName)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.primary)
                                    if let cliHint {
                                        Text("检测到本地凭据：\(cliHint)")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(HarnessTheme.statusSuccess)
                                    } else {
                                        Text(vendor.defaultBaseURL)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                if isAdded {
                                    Text("已添加")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tertiary)
                                } else {
                                    Image(systemName: "plus")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(hoveredVendor.value == vendor ? HarnessTheme.hoverRowFill : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isAdded)
                        .opacity(isAdded ? 0.55 : 1.0)
                        .onHover { hovering in hoveredVendor.value = hovering ? vendor : nil }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(height: 340)
        }
        .padding(20)
        .frame(width: 420)
        .background(HarnessTheme.canvasBackground)
    }
}

// MARK: - Borderless Agents & Skills Pane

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
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Agent 与技能")
                            .font(.system(size: 18, weight: .semibold))
                        Text("默认内置 Build 与 Plan 两个模式，支持自定义系统提示词与工具组合。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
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
                        HStack(spacing: 5) {
                            Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                            Text("新建 Agent")
                        }
                    }
                    .buttonStyle(HarnessPrimaryButtonStyle(compact: true))
                }

                // Clean horizontal agent selector bar (no cramped 3rd column!)
                HStack(spacing: 6) {
                    ForEach(viewModel.agents) { agent in
                        let isSelected = state.selectedAgentID == agent.id
                        Button {
                            state.selectedAgentID = agent.id
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: agent.id == AgentProfile.plannerID ? "list.bullet.clipboard" : (agent.id == AgentProfile.defaultDeveloperID ? "hammer" : "sparkles"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(isSelected ? HarnessTheme.mintAccent : .secondary)
                                Text(agent.name)
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isSelected ? HarnessTheme.selectedRowFill : HarnessTheme.subtleSurface)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    if !state.draftAgent.isBuiltIn {
                        Button("删除") {
                            let id = state.draftAgent.id
                            Task {
                                await viewModel.deleteAgent(id: id)
                                state.selectedAgentID = viewModel.agents.first?.id ?? AgentProfile.defaultDeveloperID
                            }
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                    }
                }

                Divider().overlay(HarnessTheme.hairlineBorder)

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
                        .frame(height: 110)
                        .background(HarnessTheme.codeBlockBackground, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
                        )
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
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeEffectStyle(.none, for: .top)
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
