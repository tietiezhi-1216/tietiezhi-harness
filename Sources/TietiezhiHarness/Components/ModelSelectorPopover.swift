import SwiftUI
import TietiezhiHarnessCore

@MainActor
final class ModelPickerState: ObservableObject {
    @Published var isPresented = false
    @Published var searchQuery = ""
    @Published var expandedModelKey: String?
    @Published var hoveredModelKey: String?
}

/// GPT / Codex / Cursor style unified flat model selector:
/// Renders ALL models across all vendors directly in one searchable list,
/// and expands reasoning-capable models inline right beneath each model to choose Thinking Level.
public struct ModelSelectorPopover: View {
    public let viewModel: AppViewModel
    public let conversation: Conversation

    @StateObject private var state = ModelPickerState()

    public init(viewModel: AppViewModel, conversation: Conversation) {
        self.viewModel = viewModel
        self.conversation = conversation
    }

    private var currentModel: ModelDescriptor {
        viewModel.modelDescriptor(for: conversation)
    }

    public var body: some View {
        Button {
            state.expandedModelKey = "\(conversation.vendor.rawValue)::\(conversation.modelID)"
            state.isPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                VendorLogoView(vendor: conversation.vendor, size: 15)

                Text(currentModel.displayName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if currentModel.supportsThinking && conversation.thinkingLevel != .off {
                    Text(conversation.thinkingLevel.displayName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(state.isPresented ? HarnessTheme.selectedRowFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $state.isPresented, arrowEdge: .top) {
            UnifiedModelListPopover(
                viewModel: viewModel,
                conversation: conversation,
                state: state,
                onDismiss: { state.isPresented = false }
            )
        }
    }
}

struct UnifiedModelListPopover: View {
    let viewModel: AppViewModel
    let conversation: Conversation
    @ObservedObject var state: ModelPickerState
    let onDismiss: () -> Void

    private struct VendorGroup: Identifiable {
        let vendor: VendorID
        let isReady: Bool
        let sourceName: String?
        let models: [ModelDescriptor]
        var id: VendorID { vendor }
    }

    private var filteredGroups: [VendorGroup] {
        let query = state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Ready/configured vendors first, preserving natural order within ready & unconfigured groups
        let orderedVendors = VendorID.allCases.sorted { lhs, rhs in
            let lReady = viewModel.discoveredCredentials[lhs] != nil
            let rReady = viewModel.discoveredCredentials[rhs] != nil
            if lReady != rReady { return lReady && !rReady }
            return false
        }

        return orderedVendors.compactMap { vendor in
            let customIDs = viewModel.providerConfigs.first { $0.vendor == vendor }?.customModelIDs ?? []
            let allModels = ModelCatalog.models(for: vendor, customModelIDs: customIDs)
            let matched: [ModelDescriptor]
            if query.isEmpty {
                matched = allModels
            } else {
                matched = allModels.filter { model in
                    model.displayName.lowercased().contains(query)
                        || model.id.lowercased().contains(query)
                        || vendor.displayName.lowercased().contains(query)
                        || vendor.shortName.lowercased().contains(query)
                }
            }
            guard !matched.isEmpty else { return nil }
            let cred = viewModel.discoveredCredentials[vendor]
            return VendorGroup(
                vendor: vendor,
                isReady: cred != nil,
                sourceName: cred?.sourceKind.displayName,
                models: matched
            )
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Search header
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("搜索全部模型或厂商…", text: $state.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !state.searchQuery.isEmpty {
                    Button {
                        state.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider().overlay(HarnessTheme.hairlineBorder)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if filteredGroups.isEmpty {
                        Text("未找到匹配的模型")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                    } else {
                        ForEach(filteredGroups) { group in
                            VStack(alignment: .leading, spacing: 2) {
                                // Clean flat vendor section header
                                HStack(spacing: 6) {
                                    VendorLogoView(vendor: group.vendor, size: 13)
                                    Text(group.vendor.displayName)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    if let source = group.sourceName {
                                        Circle()
                                            .fill(HarnessTheme.statusSuccess)
                                            .frame(width: 5, height: 5)
                                        Text(source)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.top, 4)
                                .padding(.bottom, 3)

                                ForEach(group.models) { model in
                                    modelRow(model: model, vendor: group.vendor)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 6)
            }
            .scrollIndicators(.hidden)
        }
        .frame(width: 360, height: 460)
        .background(HarnessTheme.canvasBackground)
    }

    @ViewBuilder
    private func modelRow(model: ModelDescriptor, vendor: VendorID) -> some View {
        let key = "\(vendor.rawValue)::\(model.id)"
        let isSelected = conversation.vendor == vendor && conversation.modelID == model.id
        let isExpanded = model.supportsThinking && (state.expandedModelKey == key)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    let nextThinking = model.supportedThinkingLevels.contains(conversation.thinkingLevel)
                        ? conversation.thinkingLevel
                        : (model.supportedThinkingLevels.last ?? .off)
                    Task {
                        await viewModel.updateActiveSelection(
                            vendor: vendor,
                            modelID: model.id,
                            thinkingLevel: nextThinking
                        )
                    }
                    if model.supportsThinking {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            state.expandedModelKey = key
                        }
                    } else {
                        onDismiss()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(model.displayName)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text(formatContext(model.contextWindow))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)

                        Spacer(minLength: 4)

                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(HarnessTheme.mintAccent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if model.supportsThinking {
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            state.expandedModelKey = (state.expandedModelKey == key) ? nil : key
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(isSelected ? conversation.thinkingLevel.displayName : "思考")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("展开选择该模型的思考等级")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isSelected
                            ? HarnessTheme.selectedRowFill
                            : (state.hoveredModelKey == key ? HarnessTheme.hoverRowFill : Color.clear)
                    )
            )
            .onHover { hovering in
                state.hoveredModelKey = hovering ? key : nil
            }

            // Inline expandable per-model thinking effort options
            if isExpanded {
                HStack(spacing: 4) {
                    Text("思考等级")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 4)

                    ForEach(model.supportedThinkingLevels) { level in
                        let isLevelActive = isSelected && conversation.thinkingLevel == level
                        Button {
                            Task {
                                await viewModel.updateActiveSelection(
                                    vendor: vendor,
                                    modelID: model.id,
                                    thinkingLevel: level
                                )
                            }
                            onDismiss()
                        } label: {
                            Text(level.displayName)
                                .font(.system(size: 11, weight: isLevelActive ? .semibold : .regular))
                                .foregroundStyle(isLevelActive ? HarnessTheme.primaryActionForeground : .secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(isLevelActive ? HarnessTheme.primaryActionBackground : HarnessTheme.subtleSurface)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 18)
                .padding(.trailing, 10)
                .padding(.top, 4)
                .padding(.bottom, 6)
            }
        }
    }

    private func formatContext(_ tokens: Int) -> String {
        tokens >= 1_000_000 ? "\(tokens / 1_000_000)M" : "\(tokens / 1_000)K"
    }
}
