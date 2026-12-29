import SwiftUI
import TietiezhiHarnessCore

/// Conversation message scroll timeline with:
/// - Non-lazy `VStack` so `contentSize.height` is exact on pass 1 (eliminating LazyVStack drift
///   and leftover scrollable space below the bottom).
/// - Pure `ScrollPosition` bottom pinning (`scrollTo(edge: .bottom)`) with zero `padding(.bottom)` offset gap.
/// - Per-conversation scroll offset restoration via `ChatScrollMemory` + `ChatScrollController`.
struct ChatMessageTimelineView: View {
    @Bindable var viewModel: AppViewModel
    let conversation: Conversation
    let visibleMessages: [ChatMessage]
    @ObservedObject var scrollController: ChatScrollController
    let lineGlide: StreamLineGlideController
    let bubbleFlight: SentBubbleFlightController
    let hadFlightMessageID: UUID?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let initialOffsetAnchor: UnitPoint
    @StateObject private var scrollPosition: ScrollPositionStorage
    @StateObject private var visibleWindowLimit = LocalState<Int>(40)

    init(
        viewModel: AppViewModel,
        conversation: Conversation,
        visibleMessages: [ChatMessage],
        scrollController: ChatScrollController,
        lineGlide: StreamLineGlideController,
        bubbleFlight: SentBubbleFlightController,
        hadFlightMessageID: UUID?
    ) {
        self.viewModel = viewModel
        self.conversation = conversation
        self.visibleMessages = visibleMessages
        self.scrollController = scrollController
        self.lineGlide = lineGlide
        self.bubbleFlight = bubbleFlight
        self.hadFlightMessageID = hadFlightMessageID

        if let saved = ChatScrollMemory.shared.snapshot(for: conversation.id),
           !saved.isPinnedToBottom {
            self.initialOffsetAnchor = .top
            self._scrollPosition = StateObject(wrappedValue: ScrollPositionStorage(ScrollPosition(y: saved.offsetY)))
        } else {
            self.initialOffsetAnchor = .bottom
            self._scrollPosition = StateObject(wrappedValue: ScrollPositionStorage(ScrollPosition(edge: .bottom)))
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let summary = conversation.compactedSummary, !summary.isEmpty {
                        CompactedSummaryRow(
                            summary: summary,
                            compactedCount: conversation.compactedMessageCount
                        )
                    }

                    let window = ChatMessageWindow.slice(
                        visibleMessages,
                        limit: visibleWindowLimit.value
                    )

                    if window.hiddenCount > 0 {
                        HStack(spacing: 12) {
                            Spacer()
                            Button {
                                visibleWindowLimit.value += 40
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.system(size: 10.5))
                                    Text("显示更早的 \(min(40, window.hiddenCount)) 条消息（共隐藏 \(window.hiddenCount) 条）")
                                        .font(.system(size: 11.5))
                                }
                                .foregroundStyle(.secondary)
                            }
                            .buttonStyle(HarnessGhostButtonStyle())

                            if window.hiddenCount > 40 {
                                Button("全部展开") {
                                    visibleWindowLimit.value = visibleMessages.count
                                }
                                .font(.system(size: 11.5))
                                .foregroundStyle(.tertiary)
                                .buttonStyle(.plain)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 2)
                    }

                    let displayItems = ChatTurnBuilder.group(
                        window.visible,
                        isConversationRunning: viewModel.isActiveConversationRunning
                    )
                    let toolMode = viewModel.generalPreferences.toolDetailMode
                    let tpsMode = viewModel.generalPreferences.tpsCalculationMode
                    let lastAgentTurnID: UUID? = viewModel.isActiveConversationRunning
                        ? nil
                        : displayItems.last(where: {
                            if case .agentTurn = $0 { return true }
                            return false
                        }).flatMap {
                            if case .agentTurn(let t) = $0 { return t.id }
                            return nil
                        }

                    let liveToolCallsByID = viewModel.isActiveConversationRunning
                        ? ActiveToolCallReconciler.liveCallsByID(viewModel.activeToolCalls)
                        : [:]
                    let unpersistedActiveToolCalls = ActiveToolCallReconciler.unpersistedActiveCalls(
                        viewModel.activeToolCalls,
                        persistedMessages: window.visible
                    )

                    ForEach(displayItems) { item in
                        switch item {
                        case .user(let message):
                            UserMessageRow(
                                message: message,
                                fallbackModelID: conversation.modelID,
                                isNewlyArrivedUserMessage: message.id == viewModel.lastSentUserMessageID,
                                flightHiddenState: bubbleFlight.hiddenState,
                                usedFlightMorph: message.id == hadFlightMessageID,
                                onReportUserBubbleFrame: { rect in
                                    bubbleFlight.updateTargetRect(rect, for: message.id)
                                },
                                onEdit: { messageID, updatedText in
                                    Task { await viewModel.editAndResendUserMessage(messageID: messageID, newContent: updatedText) }
                                },
                                onRecall: { messageID in
                                    Task { await viewModel.recallUserMessage(messageID: messageID) }
                                }
                            )

                        case .agentTurn(let turn):
                            AgentTurnView(
                                turn: turn,
                                fallbackModelID: conversation.modelID,
                                toolDetailMode: toolMode,
                                tpsCalculationMode: tpsMode,
                                isLatestTurn: turn.id == lastAgentTurnID,
                                lastFinalizedAssistantMessageID: viewModel.lastFinalizedAssistantMessageID,
                                liveToolCallsByID: turn.isCompleted ? [:] : liveToolCallsByID,
                                onFork: { messageID in
                                    Task { await viewModel.forkConversation(fromMessageID: messageID) }
                                }
                            )

                        case .system(let message):
                            Text(message.content)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if viewModel.isActiveConversationRunning {
                        StreamingTurnView(
                            reasoning: viewModel.activeStreamingReasoning,
                            text: viewModel.activeStreamingText,
                            toolCalls: unpersistedActiveToolCalls,
                            toolDetailMode: toolMode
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
                }
                .frame(maxWidth: HarnessTheme.chatMaxWidth, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.top, 22)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity)
                .modifier(StreamLineGlideOffsetModifier(state: lineGlide.state))
            }
            .scrollPosition(scrollPosition.binding)
            .defaultScrollAnchor(initialOffsetAnchor, for: .initialOffset)
            .defaultScrollAnchor(.top, for: .alignment)
            .defaultScrollAnchor(
                scrollController.isFollowing ? .bottom : .top,
                for: .sizeChanges
            )
            .scrollEdgeEffectStyle(.none, for: .top)
            .onScrollPhaseChange { _, newPhase in
                scrollController.handleScrollPhaseChange(newPhase)
            }
            .onScrollGeometryChange(for: ChatScrollMetrics.self) { geo in
                ChatScrollMetrics(
                    contentHeight: Double(geo.contentSize.height),
                    containerHeight: Double(geo.containerSize.height),
                    visibleMinY: Double(geo.visibleRect.minY),
                    visibleMaxY: Double(geo.visibleRect.maxY)
                )
            } action: { oldGeo, newGeo in
                scrollController.handleGeometryChange(old: oldGeo, new: newGeo) { animated in
                    performPinToBottom(animated: animated)
                }
                lineGlide.handleContentHeightChange(
                    newGeo.contentHeight,
                    isOverflowing: newGeo.isOverflowing,
                    isFollowing: scrollController.isFollowing,
                    reduceMotion: reduceMotion
                )
            }
            .onChange(of: scrollController.isFollowing) { _, following in
                if !following {
                    lineGlide.snapToZero()
                }
            }
            .onAppear {
                lineGlide.suppressBriefly()
                lineGlide.snapToZero()
                if bubbleFlight.activeMessageID != viewModel.lastSentUserMessageID {
                    bubbleFlight.cancel()
                }
                scrollController.activateConversation(
                    conversation.id,
                    restoreOffset: { offsetY in
                        performScrollToOffset(offsetY)
                    },
                    pinBottom: {
                        performPinToBottom(animated: false)
                    }
                )
            }
            .onChange(of: viewModel.scrollToBottomTrigger) { _, _ in
                scrollController.forceFollow(animated: !reduceMotion) { animated in
                    performPinToBottom(animated: animated)
                }
            }
            .onChange(of: viewModel.isActiveConversationRunning) { _, newRunning in
                scrollController.handleWorkingChanged(newRunning) { animated in
                    performPinToBottom(animated: animated)
                }
            }

            // Soft bottom edge fade above floating composer (OpenCode COMPOSER_FADE = 20pt)
            LinearGradient(
                colors: [
                    HarnessTheme.canvasBackground.opacity(0),
                    HarnessTheme.canvasBackground,
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 20)
            .allowsHitTesting(false)

            JumpToLatestButton(isVisible: scrollController.showJumpToLatest) {
                scrollController.forceFollow(animated: !reduceMotion) { animated in
                    performPinToBottom(animated: animated)
                }
            }
            .padding(.bottom, 10)
        }
    }

    private func performPinToBottom(animated: Bool) {
        if animated && !reduceMotion {
            withAnimation(.easeOut(duration: 0.24)) {
                scrollPosition.scrollTo(edge: .bottom)
            }
        } else {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                scrollPosition.scrollTo(edge: .bottom)
            }
        }
    }

    private func performScrollToOffset(_ y: CGFloat) {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            scrollPosition.scrollTo(y: y)
        }
    }
}
