import SwiftUI
import TietiezhiHarnessCore

/// Sleek single-line inline composer selector (Codex / Claude Desktop style):
/// Displays Vendor Logo + Model + Thinking Level + Agent without duplicating controls in the top toolbar.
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
            HStack(spacing: 6) {
                VendorLogoView(vendor: conversation.vendor, size: 16, showBadgeBackground: false)

                Text(currentModel.displayName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text("·")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)

                Text(conversation.thinkingLevel.displayName)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                Text("·")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)

                Text(currentAgent.name)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isPresented.value ? HarnessTheme.selectedRowFill : HarnessTheme.secondarySurface.opacity(0.65))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented.value, arrowEdge: .top) {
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
            VStack(alignment: .leading, spacing: 16) {
                // 1. Agent Role
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        sectionHeader("Agent 角色")
                        Spacer()
                        Button("自定义提示词…") {
                            onEditAgentInSettings()
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(HarnessTheme.mintAccent)
                        .buttonStyle(.plain)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(viewModel.agents) { agent in
                                let isSelected = agent.id == conversation.agentID
                                Button {
                                    Task {
                                        await viewModel.updateActiveSelection(
                                            agentID: agent.id,
                                            vendor: agent.defaultVendor,
                                            modelID: agent.defaultModelID,
                                            thinkingLevel: agent.defaultThinkingLevel
                                        )
                                    }
                                } label: {
                                    Text(agent.name)
                                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(isSelected ? HarnessTheme.primaryActionForeground : .primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(isSelected ? HarnessTheme.primaryActionBackground : HarnessTheme.secondarySurface)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Text(selectedAgent.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(HarnessTheme.secondarySurface.opacity(0.6))
                        )
                }

                Divider().overlay(HarnessTheme.hairlineBorder)

                // 2. Vendor Grid
                VStack(alignment: .leading, spacing: 8) {
                    sectionHeader("模型厂商")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 6)], spacing: 6) {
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
                                HStack(spacing: 7) {
                                    VendorLogoView(vendor: vendor, size: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(vendor.shortName)
                                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(cred?.sourceKind.displayName ?? "未配置")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(cred != nil ? HarnessTheme.statusSuccess : Color.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                    if cred != nil {
                                        Circle()
                                            .fill(HarnessTheme.statusSuccess)
                                            .frame(width: 5.5, height: 5.5)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isSelected ? HarnessTheme.selectedRowFill : HarnessTheme.secondarySurface.opacity(0.45))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(isSelected ? vendor.brandColor.opacity(0.75) : HarnessTheme.hairlineBorder, lineWidth: isSelected ? 1.2 : 0.75)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().overlay(HarnessTheme.hairlineBorder)

                // 3. Model List
                VStack(alignment: .leading, spacing: 6) {
                    sectionHeader("模型 · \(conversation.vendor.displayName)")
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
                            HStack(spacing: 8) {
                                VendorLogoView(vendor: conversation.vendor, size: 15, showBadgeBackground: false)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(model.displayName)
                                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(.primary)
                                    Text("\(formatContext(model.contextWindow)) 上下文\(model.supportsThinking ? " · 推理思考" : "")")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(HarnessTheme.mintAccent)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isSelected ? HarnessTheme.selectedRowFill : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().overlay(HarnessTheme.hairlineBorder)

                // 4. Thinking Level
                VStack(alignment: .leading, spacing: 8) {
                    sectionHeader("思考等级")
                    HStack(spacing: 5) {
                        ForEach(ThinkingLevel.allCases) { level in
                            let supported = currentModel.supportedThinkingLevels.contains(level)
                            let isSelected = conversation.thinkingLevel == level
                            Button {
                                Task { await viewModel.updateActiveSelection(thinkingLevel: level) }
                            } label: {
                                Text(level.displayName)
                                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(isSelected ? HarnessTheme.primaryActionBackground : HarnessTheme.secondarySurface.opacity(0.7))
                                    )
                                    .foregroundStyle(isSelected ? HarnessTheme.primaryActionForeground : (supported ? .primary : .secondary))
                            }
                            .buttonStyle(.plain)
                            .disabled(!supported)
                            .opacity(supported ? 1.0 : 0.35)
                        }
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 450, height: 510)
        .background(HarnessTheme.elevatedSurface)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    private func formatContext(_ tokens: Int) -> String {
        tokens >= 1_000_000 ? "\(tokens / 1_000_000)M" : "\(tokens / 1_000)K"
    }
}
