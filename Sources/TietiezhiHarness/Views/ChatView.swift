import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Borderless, calm conversation canvas:
/// - Empty state: optically centered octopus mascot + greeting + workspace label (ZERO boxed suggestion cards).
/// - Active state: editorial prose + Markdown code blocks + subtle collapsible thinking/tool disclosures.
/// - Floating Composer: GPT/Codex unified model selector + conditional in-composer context usage (shown ONLY after chat starts).
public struct ChatView: View {
    @Bindable var viewModel: AppViewModel
    let onOpenSettings: (SettingsTab) -> Void
    @StateObject private var inertia = CenterInertiaState()

    public init(viewModel: AppViewModel, onOpenSettings: @escaping (SettingsTab) -> Void = { _ in }) {
        self.viewModel = viewModel
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        Group {
            if let conversation = viewModel.activeConversation {
            let visibleMessages = viewModel.activeMessages
            let isEmptyThread = visibleMessages.isEmpty
                && !viewModel.isActiveConversationRunning
                && (conversation.compactedSummary?.isEmpty ?? true)

            VStack(spacing: 0) {
                if let banner = viewModel.compactionBannerByConversation[conversation.id] {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 12))
                            .foregroundStyle(HarnessTheme.mintAccent)
                        Text(banner)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("关闭") {
                            viewModel.compactionBannerByConversation.removeValue(forKey: conversation.id)
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    Divider().overlay(HarnessTheme.hairlineBorder)
                }

                if isEmptyThread {
                    let activeAgent = viewModel.agents.first { $0.id == conversation.agentID } ?? AgentProfile.builtInPresets[0]
                    GeometryReader { geo in
                        ScrollView {
                            VStack(spacing: 14) {
                                Spacer(minLength: 40)

                                AgentAvatarView(agent: activeAgent, size: 74)
                                    .id(activeAgent.resolvedAvatarRecipe.encodedID)

                                Text("今天想构建什么？")
                                    .font(.system(size: 24, weight: .medium))
                                    .foregroundStyle(.primary)

                                Button {
                                    viewModel.chooseWorkspaceFolder()
                                } label: {
                                    HStack(spacing: 5) {
                                        if viewModel.isActiveConversationStandalone {
                                            Image(systemName: "bubble.left.and.bubble.right")
                                                .font(.system(size: 11.5))
                                        } else {
                                            MaterialFolderIcon(isOpen: false, size: 13.5)
                                        }
                                        Text(viewModel.activeWorkspaceDisplayName)
                                            .font(.system(size: 12.5))
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .foregroundStyle(.secondary)
                                }
                                .buttonStyle(HarnessGhostButtonStyle())
                                .help("切换当前项目目录：\(viewModel.workspacePath)")

                                Spacer(minLength: 40)
                            }
                            .frame(minHeight: geo.size.height)
                            .frame(maxWidth: .infinity)
                        }
                        .scrollIndicators(.hidden)
                        .scrollEdgeEffectStyle(.none, for: .top)
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 22) {
                                if let summary = conversation.compactedSummary, !summary.isEmpty {
                                    CompactedSummaryRow(
                                        summary: summary,
                                        compactedCount: conversation.compactedMessageCount
                                    )
                                }

                                ForEach(visibleMessages) { message in
                                    MessageRowView(
                                        message: message,
                                        vendor: conversation.vendor,
                                        fallbackModelID: conversation.modelID,
                                        onFork: { messageID in
                                            Task { await viewModel.forkConversation(fromMessageID: messageID) }
                                        }
                                    )
                                }

                                if viewModel.isActiveConversationRunning {
                                    StreamingMessageView(
                                        vendor: conversation.vendor,
                                        reasoning: viewModel.activeStreamingReasoning,
                                        text: viewModel.activeStreamingText,
                                        toolCalls: viewModel.activeToolCalls
                                    )
                                }

                                if let err = viewModel.errorMessageByConversation[conversation.id] {
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(HarnessTheme.statusDanger)
                                            .padding(.top, 1)
                                        Text(err)
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(HarnessTheme.statusDanger)
                                            .textSelection(.enabled)
                                    }
                                    .padding(.vertical, 6)
                                }

                                Color.clear.frame(height: 8).id("chat-bottom")
                            }
                            .frame(maxWidth: HarnessTheme.chatMaxWidth, alignment: .leading)
                            .padding(.horizontal, 28)
                            .padding(.top, 22)
                            .padding(.bottom, 12)
                            .frame(maxWidth: .infinity)
                        }
                        .id(conversation.id)
                        .defaultScrollAnchor(.bottom, for: .initialOffset)
                        .defaultScrollAnchor(.top, for: .alignment)
                        .scrollEdgeEffectStyle(.none, for: .top)
                        .onAppear {
                            scrollToBottom(proxy, settle: true)
                        }
                        .onChange(of: conversation.id) { _, _ in
                            scrollToBottom(proxy, settle: true)
                        }
                        .onChange(of: visibleMessages.last?.id) { _, _ in
                            scrollToBottom(proxy, settle: true)
                        }
                        .onChange(of: viewModel.activeStreamingText) { _, _ in
                            scrollToBottom(proxy)
                        }
                        .onChange(of: viewModel.activeStreamingReasoning) { _, _ in
                            scrollToBottom(proxy)
                        }
                        .onChange(of: viewModel.activeToolCalls.count) { _, _ in
                            scrollToBottom(proxy)
                        }
                    }
                }

                // Centered Floating Composer
                ChatComposerView(viewModel: viewModel, conversation: conversation, onOpenSettings: onOpenSettings)
                    .frame(maxWidth: HarnessTheme.chatMaxWidth)
                    .padding(.horizontal, 24)
                    .padding(.top, 6)
                    .padding(.bottom, 18)
                    .frame(maxWidth: .infinity)
            }
            .offset(x: inertia.contentOffset)
            .clipped()
            .background(HarnessTheme.canvasBackground, ignoresSafeAreaEdges: [])
        } else {
            VStack(spacing: 14) {
                AppMascotView(size: 60)
                Text("暂无选中的对话")
                    .font(.system(size: 15, weight: .medium))
                Button("新建对话") {
                    Task { await viewModel.createNewConversation() }
                }
                .buttonStyle(HarnessPrimaryButtonStyle())
            }
            .offset(x: inertia.contentOffset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .background(HarnessTheme.canvasBackground, ignoresSafeAreaEdges: [])
        }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.frame(in: .named("workspace-root")).midX
        } action: { _, newMidX in
            inertia.handleMidXChange(newMidX)
        }
        .onDisappear { inertia.stop() }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, settle: Bool = false) {
        proxy.scrollTo("chat-bottom", anchor: .bottom)
        guard settle else { return }
        Task { @MainActor in
            await Task.yield()
            proxy.scrollTo("chat-bottom", anchor: .bottom)
        }
    }
}

// MARK: - Compacted Context Disclosure

private struct CompactedSummaryRow: View {
    let summary: String
    let compactedCount: Int
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) { isExpanded.value.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isExpanded.value ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HarnessTheme.mintAccent)
                    Text("已自动压缩 \(compactedCount) 条早期对话上下文")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.value {
                Text(summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
                    .padding(.leading, 18)
            }

            Divider().overlay(HarnessTheme.hairlineBorder)
        }
    }
}

// MARK: - Editorial Chat Messages

private struct MessageRowView: View {
    let message: ChatMessage
    let vendor: VendorID
    let fallbackModelID: String
    let onFork: (UUID) -> Void

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 96)
                VStack(alignment: .trailing, spacing: 5) {
                    Text(message.content)
                        .font(.system(size: 13.5))
                        .lineSpacing(4)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(HarnessTheme.userBubbleFill)
                        )

                    MessageFooterView(
                        message: message,
                        fallbackModelID: fallbackModelID,
                        onFork: { onFork(message.id) }
                    )
                }
            }

        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    VendorLogoView(vendor: vendor, size: 15)
                    Text(vendor.shortName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if message.isCompacted {
                        Text("已归档")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                }

                if let reasoning = message.reasoningContent, !reasoning.isEmpty {
                    ReasoningDisclosureView(text: reasoning, isLive: false)
                }

                if !message.toolCalls.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(message.toolCalls) { call in
                            ToolCallInlineRow(call: call, isRunning: false)
                        }
                    }
                }

                if !message.content.isEmpty {
                    MarkdownContentView(markdown: message.content)
                }

                MessageFooterView(
                    message: message,
                    fallbackModelID: fallbackModelID,
                    onFork: { onFork(message.id) }
                )
            }

        case .tool:
            ToolResultRow(toolName: message.toolName ?? "tool", content: message.content)

        case .system:
            Text(message.content)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }
}

private struct StreamingMessageView: View {
    let vendor: VendorID
    let reasoning: String
    let text: String
    let toolCalls: [ToolCallRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                VendorLogoView(vendor: vendor, size: 15)
                Text(vendor.shortName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                ProgressView()
                    .scaleEffect(0.45)
                    .frame(width: 14, height: 14)
            }

            if !reasoning.isEmpty {
                ReasoningDisclosureView(text: reasoning, isLive: true)
            }

            if !toolCalls.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(toolCalls) { call in
                        ToolCallInlineRow(call: call, isRunning: call.output == nil)
                    }
                }
            }

            if !text.isEmpty {
                MarkdownContentView(markdown: text)
            }
        }
    }
}

private struct ReasoningDisclosureView: View {
    let text: String
    let isLive: Bool
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) { isExpanded.value.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isExpanded.value ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                    Text(isLive ? "思考中…" : "已思考")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            if isExpanded.value {
                HStack(alignment: .top, spacing: 10) {
                    Rectangle()
                        .fill(HarnessTheme.hairlineBorder)
                        .frame(width: 1.5)
                    Text(text)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineSpacing(3.5)
                        .textSelection(.enabled)
                }
                .padding(.leading, 4)
            }
        }
    }
}

private struct ToolCallInlineRow: View {
    let call: ToolCallRecord
    let isRunning: Bool
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) { isExpanded.value.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isExpanded.value ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    if isRunning {
                        ProgressView().scaleEffect(0.42).frame(width: 12, height: 12)
                    } else {
                        Image(systemName: call.isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(call.isError ? HarnessTheme.statusDanger : HarnessTheme.statusSuccess)
                    }
                    Text(call.name)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if let ms = call.durationMs {
                        Text("\(ms)ms")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                }
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.value {
                VStack(alignment: .leading, spacing: 6) {
                    Text(call.argumentsJSON)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    if let output = call.output {
                        Divider().overlay(HarnessTheme.hairlineBorder)
                        Text(output)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(call.isError ? HarnessTheme.statusDanger : .primary)
                            .textSelection(.enabled)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HarnessTheme.codeBlockBackground)
                )
            }
        }
    }
}

private struct ToolResultRow: View {
    let toolName: String
    let content: String
    @StateObject private var isExpanded = LocalState(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) { isExpanded.value.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isExpanded.value ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    Text(toolName)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(String(content.prefix(72)).replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.value {
                Text(content)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(HarnessTheme.codeBlockBackground)
                    )
            }
        }
    }
}

// MARK: - Floating Composer Card (with conditional in-composer context usage)

private struct ChatComposerView: View {
    @Bindable var viewModel: AppViewModel
    let conversation: Conversation
    let onOpenSettings: (SettingsTab) -> Void

    @StateObject private var measuredHeight = LocalState<CGFloat>(24)

    private var draftText: String {
        viewModel.draftByConversation[conversation.id] ?? ""
    }

    private var canSend: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var draftBinding: Binding<String> {
        Binding(
            get: { viewModel.draftByConversation[conversation.id] ?? "" },
            set: { viewModel.draftByConversation[conversation.id] = $0 }
        )
    }

    private func submitCurrentDraft() {
        let text = draftText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task { await viewModel.sendMessage(text, conversationID: conversation.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ComposerTextView(
                text: draftBinding,
                placeholder: "向 Tietiezhi 提问、编辑文件或运行任务…",
                measuredHeight: $measuredHeight.value,
                minHeight: 24,
                maxHeight: 140,
                sendWithPlainEnter: viewModel.generalPreferences.sendKeyBehavior == .enter,
                onSubmit: submitCurrentDraft
            )
            .frame(height: measuredHeight.value)
            .padding(.horizontal, 15)
            .padding(.top, 12)
            .padding(.bottom, 8)

            HStack(spacing: 4) {
                AgentModeSelector(
                    viewModel: viewModel,
                    conversation: conversation,
                    onOpenSettings: onOpenSettings
                )

                Rectangle()
                    .fill(HarnessTheme.hairlineBorder)
                    .frame(width: 1, height: 13)
                    .padding(.horizontal, 2)

                ModelSelectorPopover(
                    viewModel: viewModel,
                    conversation: conversation,
                    onOpenSettings: onOpenSettings
                )

                Spacer()

                // Context usage ONLY shown once conversation has started
                if viewModel.isShowingActiveUsage {
                    TokenUsageMeterView(
                        metrics: viewModel.activeUsageMetrics,
                        totalLedger: viewModel.totalUsageSummary
                    )
                    .padding(.trailing, 4)
                }

                Text(viewModel.generalPreferences.sendKeyBehavior == .enter ? "↵" : "⌘↵")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, 4)

                if viewModel.isActiveConversationRunning {
                    Button {
                        Task { await viewModel.stopRun(conversationID: conversation.id) }
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(HarnessTheme.statusDanger))
                    }
                    .buttonStyle(.plain)
                    .help("停止生成")
                }

                Button(action: submitCurrentDraft) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(canSend ? HarnessTheme.primaryActionForeground : Color.secondary)
                        .frame(width: 28, height: 28)
                        .background(
                            Circle()
                                .fill(canSend ? HarnessTheme.primaryActionBackground : HarnessTheme.selectedRowFill)
                        )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSend)
                .help(
                    viewModel.generalPreferences.sendKeyBehavior == .enter
                        ? "发送消息 (Enter，Shift+Enter 换行)"
                        : "发送消息 (⌘Return)"
                )
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 9)
        }
        .background(
            RoundedRectangle(cornerRadius: HarnessTheme.composerCornerRadius, style: .continuous)
                .fill(HarnessTheme.subtleSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: HarnessTheme.composerCornerRadius, style: .continuous)
                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 1)
        )
    }
}
