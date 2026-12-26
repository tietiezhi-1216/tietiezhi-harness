import SwiftUI
import TietiezhiHarnessCore

public struct ModelSelectorPopover: View {
    public let viewModel: AppViewModel
    public let conversation: Conversation
    public let onEditAgentInSettings: () -> Void

    @StateObject private var isPresented = LocalState(false)

    public init(
        viewModel: AppViewModel,
        conversation: Conversation,
        onEditAgentInSettings: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.conversation = conversation
        self.onEditAgentInSettings = onEditAgentInSettings
    }

    private var currentAgent: AgentProfile {
        viewModel.agents.first { $0.id == conversation.agentID } ?? AgentProfile.builtInPresets[0]
    }

    private var currentModel: ModelDescriptor {
        viewModel.modelDescriptor(for: conversation)
    }

    public var body: some View {
        Button {
            isPresented.value.toggle()
        } label: {
            HStack(spacing: 8) {
                VendorLogoView(vendor: conversation.vendor, size: 20)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(currentAgent.name)
                            .font(.system(size: 11, weight: .semibold))
                        Text("·")
                            .foregroundStyle(.secondary)
                        Text(currentModel.displayName)
                            .font(.system(size: 11, weight: .medium))
                    }
                    HStack(spacing: 6) {
                        Text(conversation.vendor.shortName)
                        Text("思考：\(conversation.thinkingLevel.displayName)")
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented.value, arrowEdge: .bottom) {
            ModelSelectorSheetBody(
                viewModel: viewModel,
                conversation: conversation,
                onDismiss: { isPresented.value = false },
                onEditAgentInSettings: {
                    isPresented.value = false
                    onEditAgentInSettings()
                }
            )
        }
    }
}

private struct ModelSelectorSheetBody: View {
    let viewModel: AppViewModel
    let conversation: Conversation
    let onDismiss: () -> Void
    let onEditAgentInSettings: () -> Void

    private var selectedAgent: AgentProfile {
        viewModel.agents.first { $0.id == conversation.agentID } ?? AgentProfile.builtInPresets[0]
    }

    private var availableModels: [ModelDescriptor] {
        let customIDs = viewModel.providerConfigs.first { $0.vendor == conversation.vendor }?.customModelIDs ?? []
        return ModelCatalog.models(for: conversation.vendor, customModelIDs: customIDs)
    }

    private var currentModel: ModelDescriptor {
        viewModel.modelDescriptor(for: conversation)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 1. Agent Preset
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Agent 角色")
                            .font(.headline)
                        Spacer()
                        Button("配置系统提示词…") {
                            onEditAgentInSettings()
                        }
                        .font(.caption)
                    }

                    Picker("Agent", selection: Binding(
                        get: { conversation.agentID },
                        set: { newID in
                            if let agent = viewModel.agents.first(where: { $0.id == newID }) {
                                Task {
                                    await viewModel.updateActiveSelection(
                                        agentID: agent.id,
                                        vendor: agent.defaultVendor,
                                        modelID: agent.defaultModelID,
                                        thinkingLevel: agent.defaultThinkingLevel
                                    )
                                }
                            }
                        }
                    )) {
                        ForEach(viewModel.agents) { agent in
                            Text(agent.name).tag(agent.id)
                        }
                    }
                    .labelsHidden()

                    Text(selectedAgent.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                }

                Divider()

                // 2. Vendor Grid
                VStack(alignment: .leading, spacing: 6) {
                    Text("AI 厂商与凭据状态")
                        .font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 6)], spacing: 6) {
                        ForEach(VendorID.allCases) { vendor in
                            let cred = viewModel.discoveredCredentials[vendor]
                            let isSelected = vendor == conversation.vendor
                            Button {
                                let defaultModel = ModelCatalog.defaultModel(for: vendor)
                                let nextThinking = defaultModel.supportedThinkingLevels.contains(conversation.thinkingLevel)
                                    ? conversation.thinkingLevel
                                    : (defaultModel.supportedThinkingLevels.last ?? .off)
                                Task {
                                    await viewModel.updateActiveSelection(
                                        vendor: vendor,
                                        modelID: defaultModel.id,
                                        thinkingLevel: nextThinking
                                    )
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    VendorLogoView(vendor: vendor, size: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(vendor.shortName)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(1)
                                        Text(cred?.sourceKind.displayName ?? "未配置")
                                            .font(.system(size: 9))
                                            .foregroundStyle(cred != nil ? .green : .secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                    Circle()
                                        .fill(cred != nil ? Color.green : Color.orange.opacity(0.6))
                                        .frame(width: 6, height: 6)
                                }
                                .padding(6)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isSelected ? vendor.brandColor.opacity(0.16) : Color.secondary.opacity(0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(isSelected ? vendor.brandColor : Color.clear, lineWidth: 1.2)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

                // 3. Model List
                VStack(alignment: .leading, spacing: 6) {
                    Text("模型（\(conversation.vendor.displayName)）")
                        .font(.headline)
                    ForEach(availableModels) { model in
                        let isSelected = model.id == conversation.modelID
                        Button {
                            let nextThinking = model.supportedThinkingLevels.contains(conversation.thinkingLevel)
                                ? conversation.thinkingLevel
                                : (model.supportedThinkingLevels.last ?? .off)
                            Task {
                                await viewModel.updateActiveSelection(
                                    modelID: model.id,
                                    thinkingLevel: nextThinking
                                )
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(model.displayName)
                                        .font(.callout.weight(isSelected ? .semibold : .regular))
                                    Text("上下文 \(formatContext(model.contextWindow)) · \(model.supportsThinking ? "支持思考链" : "标准推理")")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider()

                // 4. Thinking Level
                VStack(alignment: .leading, spacing: 6) {
                    Text("思考等级（Thinking Level）")
                        .font(.headline)
                    HStack(spacing: 6) {
                        ForEach(ThinkingLevel.allCases) { level in
                            let supported = currentModel.supportedThinkingLevels.contains(level)
                            let isSelected = conversation.thinkingLevel == level
                            Button {
                                Task {
                                    await viewModel.updateActiveSelection(thinkingLevel: level)
                                }
                            } label: {
                                Text(level.displayName)
                                    .font(.caption.weight(isSelected ? .semibold : .regular))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.1))
                                    )
                                    .foregroundStyle(isSelected ? .white : (supported ? .primary : .secondary))
                            }
                            .buttonStyle(.plain)
                            .disabled(!supported)
                            .opacity(supported ? 1.0 : 0.45)
                        }
                    }
                }

                HStack {
                    Spacer()
                    Button("完成") { onDismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(14)
        }
        .frame(width: 460, height: 520)
    }

    private func formatContext(_ tokens: Int) -> String {
        tokens >= 1_000_000 ? "\(tokens / 1_000_000)M" : "\(tokens / 1_000)K"
    }
}
