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
    @StateObject private var scrollController = ChatScrollController()
    @StateObject private var lineGlide = StreamLineGlideController()
    @StateObject private var bubbleFlight = SentBubbleFlightController()
    @StateObject private var composerFrame = MutableBox<CGRect>(.zero)
    @StateObject private var hadFlightMessageID = MutableBox<UUID?>(nil)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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

            ZStack(alignment: .topLeading) {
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

                ZStack {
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
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    } else {
                        ChatMessageTimelineView(
                            viewModel: viewModel,
                            conversation: conversation,
                            visibleMessages: visibleMessages,
                            scrollController: scrollController,
                            lineGlide: lineGlide,
                            bubbleFlight: bubbleFlight,
                            hadFlightMessageID: hadFlightMessageID.value
                        )
                        .id(conversation.id)
                        .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: isEmptyThread)

                // Codex-style Ephemeral Bottom Thinking Shimmer Bar (fades out on tool/answer/finish)
                let hasRunningTool = viewModel.activeToolCalls.contains { $0.output == nil }
                let isLiveThinkingVisible = viewModel.isActiveConversationRunning
                    && !hasRunningTool
                    && viewModel.activeStreamingText.isEmpty
                LiveThinkingStatusBar(
                    isVisible: isLiveThinkingVisible,
                    reasoning: viewModel.activeStreamingReasoning
                )
                .id(conversation.id)

                // Centered Floating Composer
                ChatComposerView(viewModel: viewModel, conversation: conversation, onOpenSettings: onOpenSettings)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named("chat-canvas"))
                    } action: { _, newFrame in
                        composerFrame.value = newFrame
                    }
                    .frame(maxWidth: HarnessTheme.chatMaxWidth)
                    .padding(.horizontal, 24)
                    .padding(.top, 6)
                    .padding(.bottom, 18)
                    .frame(maxWidth: .infinity)
                }

                SentBubbleMorphOverlay(state: bubbleFlight.overlayState)
            }
            .coordinateSpace(name: "chat-canvas")
            .onChange(of: viewModel.scrollToBottomTrigger) { _, _ in
                if let sentID = viewModel.lastSentUserMessageID,
                   let sentMessage = viewModel.activeMessages.first(where: { $0.id == sentID }) {
                    if !reduceMotion && composerFrame.value.width >= 40 && composerFrame.value.height >= 20 {
                        hadFlightMessageID.value = sentID
                        bubbleFlight.startFlight(
                            messageID: sentID,
                            text: sentMessage.content,
                            sourceRect: composerFrame.value,
                            reduceMotion: reduceMotion
                        )
                    } else {
                        hadFlightMessageID.value = nil
                    }
                }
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
        .onDisappear {
            inertia.stop()
            scrollController.stop()
            lineGlide.stop()
            bubbleFlight.cancel()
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
