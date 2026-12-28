import AppKit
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

/// Clean divider-free Providers pane with uniform 30pt header action buttons.
struct ProvidersSettingsPane: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var draft = ProviderPaneDraft()

    var body: some View {
        SettingsPageTemplate(
            title: "供应商",
            subtitle: "管理已接入的模型供应商与密钥。"
        ) {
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
        } content: {
            // Added Providers List (divider-free flat surface strips)
            if viewModel.sortedAddedVendors.isEmpty {
                SettingsFlatRow {
                    VStack(spacing: 10) {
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
                    .padding(.vertical, 34)
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(viewModel.sortedAddedVendors) { vendor in
                        addedVendorRow(vendor)
                    }
                }
            }
        }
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

        SettingsFlatRow {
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
                    .tint(HarnessTheme.mintAccent)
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
                                        .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 7))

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
                                let updated = buildDraftConfig(for: vendor, isEnabled: cfg.isEnabled)
                                Task {
                                    await viewModel.saveProviderConfig(updated)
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
                                let updated = buildDraftConfig(for: vendor, isEnabled: cfg.isEnabled)
                                Task {
                                    await viewModel.saveProviderConfig(updated)
                                    viewModel.credentialTestResults[vendor] = "配置已保存（\(updated.baseURL)）"
                                    loadDrafts(for: vendor)
                                }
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
                    .padding(.top, 2)
                }
            }
        }
    }

    private func selectExpandedVendor(_ vendor: VendorID) {
        draft.expandedVendor = vendor
        loadDrafts(for: vendor)
    }

    private func buildDraftConfig(for vendor: VendorID, isEnabled: Bool) -> ProviderConfig {
        let trimmedURL = draft.baseURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let customs = draft.customModelsDraft
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return ProviderConfig(
            vendor: vendor,
            baseURL: trimmedURL.isEmpty ? vendor.defaultBaseURL : trimmedURL,
            authPreference: draft.authPref,
            customModelIDs: customs,
            isEnabled: isEnabled
        )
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

// MARK: - Divider-Free Osaurus Agents Settings Pane (Uniform Header Button + Per-Agent Tool Matrix)

private enum AvatarPartTab: String, CaseIterable, Identifiable {
    case bodyColor = "配色"
    case pattern = "花纹"
    case expression = "表情"
    case cheekStyle = "脸颊"
    case headwear = "头饰"
    case eyewear = "眼镜"
    case neckwear = "颈饰"
    case leftProp = "左手"
    case rightProp = "右手"
    case aura = "特效"
    case backdrop = "背景"

    var id: String { rawValue }
}

@MainActor
private final class AgentPaneDraft: ObservableObject {
    @Published var selectedAgentID: UUID = AgentProfile.tietiezhiID
    @Published var draftAgent: AgentProfile = AgentProfile.builtInPresets[0]
    @Published var showAvatarCustomizer = false
    @Published var activeAvatarTab: AvatarPartTab = .bodyColor
    @Published var showWebTools = true
    @Published var showMacOSTools = true
}

struct AgentsSettingsPane: View {
    @Bindable var viewModel: AppViewModel
    @StateObject private var state = AgentPaneDraft()

    private var coreTools: [ToolSettingItem] {
        ToolSettingItem.v1CoreToolIDs.compactMap { id in
            ToolSettingItem.builtInDefaults.first { $0.toolID == id }
        }
    }

    private var webTools: [ToolSettingItem] {
        ToolSettingItem.builtInDefaults.filter { $0.category == .webResearch }
    }

    private var macOSTools: [ToolSettingItem] {
        let coreSet = Set(ToolSettingItem.v1CoreToolIDs)
        return ToolSettingItem.builtInDefaults.filter {
            !coreSet.contains($0.toolID) && $0.category != .webResearch
        }
    }

    var body: some View {
        SettingsPageTemplate(
            title: "智能体",
            subtitle: "管理智能体角色、拟人头像、系统提示词与工具集。"
        ) {
            Button {
                let created = AgentProfile(
                    name: "自定义智能体",
                    summary: "自定义系统提示词与工具组合",
                    systemPrompt: "你是 Tietiezhi Harness 智能助手。",
                    enabledToolIDs: Set(ToolSettingItem.v1CoreToolIDs),
                    avatarID: AgentAvatarPreset.wizard.rawValue
                )
                Task { await viewModel.saveAgent(created); state.selectedAgentID = created.id }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                    Text("新建智能体")
                }
            }
            .buttonStyle(HarnessPrimaryButtonStyle())
        } content: {
            // Agent Selector Tabs with Octopus Squad Avatars
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(viewModel.agents) { agent in
                        let isSelected = state.selectedAgentID == agent.id
                        Button {
                            state.selectedAgentID = agent.id
                        } label: {
                            HStack(spacing: 6) {
                                AgentAvatarView(agent: agent, size: 18)
                                Text(agent.name)
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                            }
                            .padding(.horizontal, 11)
                            .frame(height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isSelected ? HarnessTheme.selectedRowFill : HarnessTheme.subtleSurface.opacity(0.6))
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if !state.draftAgent.isBuiltIn {
                        Button("删除") {
                            let id = state.draftAgent.id
                            Task {
                                await viewModel.deleteAgent(id: id)
                                state.selectedAgentID = viewModel.agents.first?.id ?? AgentProfile.tietiezhiID
                            }
                        }
                        .buttonStyle(HarnessSecondaryButtonStyle())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Profile Fields (zero divider lines — clean flat cards)
            SettingsFlatRow {
                let currentRecipe = state.draftAgent.resolvedAvatarRecipe
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 14) {
                        AgentAvatarView(recipe: currentRecipe, size: 54)
                            .id(currentRecipe.encodedID)
                            .frame(width: 68, height: 68)
                            .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(HarnessTheme.hairlineBorder, lineWidth: 1)
                            )

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text("角色头像 · \(currentRecipe.presetMatch?.displayName ?? "自定义拼装")")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    state.draftAgent.avatarID = OctopusAvatarRecipe.random().encodedID
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "die.face.5")
                                            .font(.system(size: 11))
                                        Text("随机组合")
                                    }
                                }
                                .buttonStyle(HarnessSecondaryButtonStyle(compact: true))

                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        state.showAvatarCustomizer.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "slider.horizontal.3")
                                            .font(.system(size: 10.5))
                                        Text(state.showAvatarCustomizer ? "收起拼装" : "自定义拼装")
                                    }
                                }
                                .buttonStyle(HarnessSecondaryButtonStyle(compact: true))
                            }

                            LazyVGrid(
                                columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 10),
                                alignment: .leading,
                                spacing: 6
                            ) {
                                ForEach(AgentAvatarPreset.allCases) { preset in
                                    let isPicked = currentRecipe == preset.recipe
                                    Button {
                                        state.draftAgent.avatarID = preset.rawValue
                                    } label: {
                                        AgentAvatarView(preset: preset, size: 26)
                                            .frame(width: 34, height: 34)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(isPicked ? HarnessTheme.selectedRowFill : HarnessTheme.canvasBackground)
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .stroke(isPicked ? HarnessTheme.mintAccent : Color.clear, lineWidth: 1.5)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .help(preset.displayName)
                                }
                            }
                        }
                    }

                    if state.showAvatarCustomizer {
                        modularAvatarStudio(currentRecipe: currentRecipe)
                    }

                    HStack(spacing: 10) {
                        labeledField("名称") { styledTextField("名称", text: $state.draftAgent.name) }
                        labeledField("简介") { styledTextField("简短描述角色定位", text: $state.draftAgent.summary) }
                    }

                    labeledField("系统提示词（System Prompt）") {
                        TextEditor(text: $state.draftAgent.systemPrompt)
                            .font(.system(size: 12.5))
                            .lineSpacing(3.5)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .frame(maxWidth: .infinity)
                            .frame(height: 106)
                            .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 8))
                    }

                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(format: "自动压缩阈值：%.0f%%", state.draftAgent.compactionThresholdRatio * 100))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Slider(value: $state.draftAgent.compactionThresholdRatio, in: 0.30...0.90, step: 0.05)
                                .tint(HarnessTheme.mintAccent)
                        }
                        .frame(maxWidth: .infinity)
                        Stepper("最大工具轮次：\(state.draftAgent.maxToolIterations)", value: $state.draftAgent.maxToolIterations, in: 1...30)
                            .font(.system(size: 12))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }

            // Per-Agent Tool Allocation Matrix
            SettingsFlatRow {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("可用工具集（已启用 \(state.draftAgent.enabledToolIDs.count) 项）")
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                    }

                    Text("核心工具")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    toolCheckboxGrid(coreTools)

                    if !webTools.isEmpty {
                        Text("网页与研究")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                        toolCheckboxGrid(webTools)
                    }

                    if !macOSTools.isEmpty {
                        Text("macOS 原生应用与目录")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                        toolCheckboxGrid(macOSTools)
                    }
                }
            }

            HStack {
                Spacer()
                Button("保存配置") {
                    Task { await viewModel.saveAgent(state.draftAgent) }
                }
                .buttonStyle(HarnessPrimaryButtonStyle())
            }
        }
        .onAppear { syncDraft() }
        .onChange(of: state.selectedAgentID) { _, _ in syncDraft() }
    }

    private func toolCheckboxGrid(_ tools: [ToolSettingItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(tools) { tool in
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

    @ViewBuilder
    private func modularAvatarStudio(currentRecipe: OctopusAvatarRecipe) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(AvatarPartTab.allCases) { tab in
                        let isActive = state.activeAvatarTab == tab
                        Button {
                            state.activeAvatarTab = tab
                        } label: {
                            Text(tab.rawValue)
                                .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                                .foregroundStyle(isActive ? .primary : .secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isActive ? HarnessTheme.selectedRowFill : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            switch state.activeAvatarTab {
            case .bodyColor:
                VStack(alignment: .leading, spacing: 8) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                        ForEach(OctopusBodyColor.allCases) { color in
                            let isSelected = currentRecipe.bodyTone == .preset(color)
                            let rgb = color.palette.top
                            Button {
                                var next = currentRecipe
                                next.bodyTone = .preset(color)
                                state.draftAgent.avatarID = next.encodedID
                            } label: {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(Color(red: rgb.r, green: rgb.g, blue: rgb.b))
                                        .frame(width: 13, height: 13)
                                        .overlay(
                                            Circle().stroke(
                                                Color(red: color.palette.outline.r, green: color.palette.outline.g, blue: color.palette.outline.b),
                                                lineWidth: 1.5
                                            )
                                        )
                                    Text(color.displayName)
                                        .font(.system(size: 11))
                                        .foregroundStyle(isSelected ? .primary : .secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isSelected ? HarnessTheme.selectedRowFill : HarnessTheme.subtleSurface.opacity(0.6))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(isSelected ? HarnessTheme.mintAccent : Color.clear, lineWidth: 1.2)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    let isCustomTone: Bool = {
                        if case .custom = currentRecipe.bodyTone { return true }
                        return false
                    }()
                    let activeSwatch = currentRecipe.bodyTone.swatchRGB

                    HStack(spacing: 10) {
                        ColorPicker(
                            selection: customColorBinding(for: currentRecipe),
                            supportsOpacity: false
                        ) {
                            HStack(spacing: 6) {
                                Image(systemName: "paintpalette")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(isCustomTone ? HarnessTheme.mintAccent : .secondary)
                                Text("自定义色盘")
                                    .font(.system(size: 11.5, weight: isCustomTone ? .semibold : .medium))
                                    .foregroundStyle(.primary)
                            }
                        }

                        Spacer()

                        if isCustomTone {
                            Text("已启用自定义颜色")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(HarnessTheme.mintAccent)
                        }

                        Text(activeSwatch.hexString)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isCustomTone ? HarnessTheme.selectedRowFill : HarnessTheme.subtleSurface.opacity(0.6))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(isCustomTone ? HarnessTheme.mintAccent : Color.clear, lineWidth: 1.2)
                    )
                }

            case .pattern:
                partPreviewGrid(items: OctopusPattern.allCases, label: \.displayName) { pattern in
                    var next = currentRecipe; next.pattern = pattern; return next
                } isSelected: { $0 == currentRecipe.pattern }

            case .expression:
                partPreviewGrid(items: OctopusExpression.allCases, label: \.displayName) { expr in
                    var next = currentRecipe; next.expression = expr; return next
                } isSelected: { $0 == currentRecipe.expression }

            case .cheekStyle:
                partPreviewGrid(items: OctopusCheekStyle.allCases, label: \.displayName) { cheek in
                    var next = currentRecipe; next.cheekStyle = cheek; return next
                } isSelected: { $0 == currentRecipe.cheekStyle }

            case .headwear:
                partPreviewGrid(items: OctopusHeadwear.allCases, label: \.displayName) { hat in
                    var next = currentRecipe; next.headwear = hat; return next
                } isSelected: { $0 == currentRecipe.headwear }

            case .eyewear:
                partPreviewGrid(items: OctopusEyewear.allCases, label: \.displayName) { eye in
                    var next = currentRecipe; next.eyewear = eye; return next
                } isSelected: { $0 == currentRecipe.eyewear }

            case .neckwear:
                partPreviewGrid(items: OctopusNeckwear.allCases, label: \.displayName) { neck in
                    var next = currentRecipe; next.neckwear = neck; return next
                } isSelected: { $0 == currentRecipe.neckwear }

            case .leftProp:
                partPreviewGrid(items: OctopusLeftProp.allCases, label: \.displayName) { prop in
                    var next = currentRecipe; next.leftProp = prop; return next
                } isSelected: { $0 == currentRecipe.leftProp }

            case .rightProp:
                partPreviewGrid(items: OctopusRightProp.allCases, label: \.displayName) { prop in
                    var next = currentRecipe; next.rightProp = prop; return next
                } isSelected: { $0 == currentRecipe.rightProp }

            case .aura:
                partPreviewGrid(items: OctopusAura.allCases, label: \.displayName) { aura in
                    var next = currentRecipe; next.aura = aura; return next
                } isSelected: { $0 == currentRecipe.aura }

            case .backdrop:
                partPreviewGrid(items: OctopusBackdrop.allCases, label: \.displayName) { backdrop in
                    var next = currentRecipe; next.backdrop = backdrop; return next
                } isSelected: { $0 == currentRecipe.backdrop }
            }
        }
        .padding(10)
        .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func customColorBinding(for currentRecipe: OctopusAvatarRecipe) -> Binding<Color> {
        Binding<Color>(
            get: {
                let rgb = currentRecipe.bodyTone.swatchRGB
                return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
            },
            set: { newColor in
                guard let srgb = NSColor(newColor).usingColorSpace(.sRGB) else { return }
                let hex = OctopusPaletteRGB(
                    Double(srgb.redComponent),
                    Double(srgb.greenComponent),
                    Double(srgb.blueComponent)
                ).hexString
                var next = currentRecipe
                next.bodyTone = .custom(hex: hex)
                state.draftAgent.avatarID = next.encodedID
            }
        )
    }

    @ViewBuilder
    private func partPreviewGrid<Item: Identifiable & Hashable>(
        items: [Item],
        label: KeyPath<Item, String>,
        previewRecipe: @escaping (Item) -> OctopusAvatarRecipe,
        isSelected: @escaping (Item) -> Bool
    ) -> some View {
        let columnCount = items.count > 10 ? 6 : 5
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columnCount), spacing: 6) {
            ForEach(items) { item in
                let selected = isSelected(item)
                let recipe = previewRecipe(item)
                Button {
                    state.draftAgent.avatarID = recipe.encodedID
                } label: {
                    VStack(spacing: 4) {
                        AgentAvatarView(recipe: recipe, size: 32)
                        Text(item[keyPath: label])
                            .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? .primary : .secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selected ? HarnessTheme.selectedRowFill : HarnessTheme.subtleSurface.opacity(0.6))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(selected ? HarnessTheme.mintAccent : Color.clear, lineWidth: 1.2)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func syncDraft() {
        if let found = viewModel.agents.first(where: { $0.id == state.selectedAgentID }) {
            state.draftAgent = found
        }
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
        .background(HarnessTheme.canvasBackground, in: RoundedRectangle(cornerRadius: 7))
}
