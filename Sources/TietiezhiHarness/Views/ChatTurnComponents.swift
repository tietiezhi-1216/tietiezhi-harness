import AppKit
import SwiftUI
import TietiezhiHarnessCore

// MARK: - Turn Grouping Model

enum ChatDisplayItem: Identifiable {
    case user(ChatMessage)
    case agentTurn(AgentTurnGroup)
    case system(ChatMessage)

    var id: String {
        switch self {
        case .user(let m): return "u-\(m.id.uuidString)"
        case .agentTurn(let g): return "t-\(g.id.uuidString)"
        case .system(let m): return "s-\(m.id.uuidString)"
        }
    }
}

struct AgentTurnGroup: Identifiable {
    let id: UUID
    let messages: [ChatMessage]
    let toolOutputsByCallID: [String: String]
    let pairedToolMessageIDs: Set<UUID>
    let isCompleted: Bool

    var assistantMessages: [ChatMessage] {
        messages.filter { $0.role == .assistant }
    }

    var finalAssistantMessage: ChatMessage? {
        if let lastWithText = assistantMessages.last(where: {
            !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) {
            return lastWithText
        }
        return assistantMessages.last
    }

    var totalToolCallCount: Int {
        assistantMessages.reduce(0) { $0 + $1.toolCalls.count }
            + messages.filter { $0.role == .tool && !pairedToolMessageIDs.contains($0.id) }.count
    }

    var hasAnyToolError: Bool {
        assistantMessages.contains { msg in msg.toolCalls.contains { $0.isError } }
    }

    var mergedReasoning: (text: String, segmentCount: Int)? {
        ToolCallDisplayFormatter.mergeTurnReasoning(
            assistantMessages.compactMap(\.reasoningContent)
        )
    }

    var hasIntermediateProcess: Bool {
        guard let finalMsg = finalAssistantMessage else { return !messages.isEmpty }
        let hasEarlierMessages = messages.contains { $0.id != finalMsg.id && !pairedToolMessageIDs.contains($0.id) }
        return hasEarlierMessages || totalToolCallCount > 0
    }

    var summaryLabel: String {
        let earlierSteps = max(0, assistantMessages.count - (finalAssistantMessage != nil ? 1 : 0))
        let hasReasoning = assistantMessages.contains { !($0.reasoningContent?.isEmpty ?? true) }
        var allCalls = assistantMessages.flatMap(\.toolCalls)
        for orphan in messages where orphan.role == .tool && !pairedToolMessageIDs.contains(orphan.id) {
            allCalls.append(ToolCallRecord(
                id: orphan.id.uuidString,
                name: orphan.toolName ?? "tool",
                argumentsJSON: "{}"
            ))
        }
        return ToolCallDisplayFormatter.summarizeTurn(
            toolCalls: allCalls,
            hasReasoning: hasReasoning,
            earlierSteps: earlierSteps
        )
    }
}

enum ChatTurnBuilder {
    static func group(_ messages: [ChatMessage], isConversationRunning: Bool) -> [ChatDisplayItem] {
        var result: [ChatDisplayItem] = []
        var pendingTurnMessages: [ChatMessage] = []

        func flushPending(isCompleted: Bool) {
            guard !pendingTurnMessages.isEmpty else { return }
            let knownCallIDs = Set(
                pendingTurnMessages
                    .filter { $0.role == .assistant }
                    .flatMap { $0.toolCalls.map(\.id) }
            )
            var outputsByID: [String: String] = [:]
            var pairedIDs: Set<UUID> = []
            for msg in pendingTurnMessages where msg.role == .tool {
                if let callID = msg.toolCallID, knownCallIDs.contains(callID) {
                    outputsByID[callID] = msg.content
                    pairedIDs.insert(msg.id)
                }
            }
            let group = AgentTurnGroup(
                id: pendingTurnMessages[0].id,
                messages: pendingTurnMessages,
                toolOutputsByCallID: outputsByID,
                pairedToolMessageIDs: pairedIDs,
                isCompleted: isCompleted
            )
            result.append(.agentTurn(group))
            pendingTurnMessages.removeAll(keepingCapacity: true)
        }

        for msg in messages {
            switch msg.role {
            case .user:
                flushPending(isCompleted: true)
                result.append(.user(msg))
            case .system:
                flushPending(isCompleted: true)
                result.append(.system(msg))
            case .assistant, .tool:
                pendingTurnMessages.append(msg)
            }
        }
        flushPending(isCompleted: !isConversationRunning)
        return result
    }
}

// MARK: - Compacted Context Disclosure

struct CompactedSummaryRow: View {
    let summary: String
    let compactedCount: Int
    @StateObject private var isExpanded = LocalState(false)
    @StateObject private var isHovered = LocalState(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) { isExpanded.value.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded.value ? 90 : 0))
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HarnessTheme.mintAccent)
                    Text("已自动压缩 \(compactedCount) 条早期对话上下文")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered.value ? HarnessTheme.hoverRowFill : Color.clear)
                )
                .padding(.horizontal, -6)
                .contentShape(Rectangle())
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())
            .onHover { isHovered.value = $0 }

            if isExpanded.value {
                Text(summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
                    .padding(.leading, 18)
            }
        }
    }
}

// MARK: - User Message Bubble

struct UserMessageRow: View {
    let message: ChatMessage
    let fallbackModelID: String
    let isNewlyArrivedUserMessage: Bool
    @ObservedObject var flightHiddenState: SentBubbleHiddenState
    var usedFlightMorph: Bool = false
    var onReportUserBubbleFrame: (CGRect) -> Void = { _ in }
    let onEdit: (UUID, String) -> Void
    let onRecall: (UUID) -> Void
    @StateObject private var isHovered = LocalState(false)
    @StateObject private var isEditing = LocalState(false)
    @StateObject private var editDraft = LocalState("")

    private var isInFlightHidden: Bool {
        flightHiddenState.hiddenMessageID == message.id
    }

    private var didUseFlightMorph: Bool {
        usedFlightMorph || flightHiddenState.lastFlownMessageID == message.id
    }

    var body: some View {
        HStack {
            Spacer(minLength: 96)
            if isEditing.value {
                UserMessageInlineEditor(
                    text: $editDraft.value,
                    onCancel: {
                        isEditing.value = false
                    },
                    onSubmit: {
                        let updated = editDraft.value.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !updated.isEmpty else { return }
                        isEditing.value = false
                        onEdit(message.id, updated)
                    }
                )
            } else {
                VStack(alignment: .trailing, spacing: 5) {
                    Text(message.content)
                        .font(.system(size: 13.5))
                        .lineSpacing(4)
                        .foregroundStyle(HarnessTheme.primaryText)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(HarnessTheme.userBubbleFill)
                        )
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .named("chat-canvas"))
                        } action: { _, rect in
                            if isNewlyArrivedUserMessage {
                                onReportUserBubbleFrame(rect)
                            }
                        }
                        .modifier(
                            UserMessageArrivalModifier(
                                isNewlyArrived: isNewlyArrivedUserMessage && !isInFlightHidden,
                                onlySurfaceGlow: didUseFlightMorph,
                                cornerRadius: 14
                            )
                        )
                        .opacity(isInFlightHidden ? 0 : 1)

                    MessageFooterView(
                        message: message,
                        fallbackModelID: fallbackModelID,
                        isParentHovered: isHovered.value,
                        onEdit: {
                            editDraft.value = message.content
                            isEditing.value = true
                        },
                        onRecall: {
                            onRecall(message.id)
                        }
                    )
                    .opacity(isInFlightHidden ? 0 : 1)
                    .animation(.easeOut(duration: 0.20), value: isInFlightHidden)
                }
                .contentShape(Rectangle())
                .onHover { isHovered.value = $0 }
            }
        }
    }
}

// MARK: - Clean Vendor-Free Agent Turn (Supports 4 ToolDetailModes)

struct AgentTurnView: View {
    let turn: AgentTurnGroup
    let fallbackModelID: String
    let toolDetailMode: ToolDetailMode
    var tpsCalculationMode: TPSCalculationMode = .excludeFirstToken
    let isLatestTurn: Bool
    let lastFinalizedAssistantMessageID: UUID?
    var liveToolCallsByID: [String: ToolCallRecord] = [:]
    let onFork: (UUID) -> Void

    @StateObject private var isMinimalProcessExpanded = LocalState(false)
    @StateObject private var isHovered = LocalState(false)
    @StateObject private var isSummaryHovered = LocalState(false)

    private var shouldCollapseToMinimalSummary: Bool {
        toolDetailMode == .minimal && turn.isCompleted && turn.hasIntermediateProcess
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if shouldCollapseToMinimalSummary, let finalMsg = turn.finalAssistantMessage {
                minimalCollapsedProcessRow

                if isMinimalProcessExpanded.value {
                    VStack(alignment: .leading, spacing: 8) {
                        intermediateProcessContent(finalMsg: finalMsg)
                    }
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(HarnessTheme.hairlineBorder)
                            .frame(width: 1.5)
                    }
                }

                if !finalMsg.content.isEmpty {
                    MarkdownContentView(markdown: finalMsg.content)
                }

                MessageFooterView(
                    message: finalMsg,
                    fallbackModelID: fallbackModelID,
                    tpsCalculationMode: tpsCalculationMode,
                    isParentHovered: isHovered.value,
                    isLatestTurn: isLatestTurn,
                    onFork: { onFork(finalMsg.id) }
                )
                .modifier(
                    SubtleRiseAppearModifier(
                        enabled: finalMsg.id == lastFinalizedAssistantMessageID,
                        yOffset: 3,
                        duration: 0.24
                    )
                )
            } else {
                fullTurnContent
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered.value = $0 }
        .onChange(of: toolDetailMode) { _, _ in
            isMinimalProcessExpanded.value = false
        }
    }

    private var minimalCollapsedProcessRow: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                isMinimalProcessExpanded.value.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isMinimalProcessExpanded.value ? 90 : 0))
                if turn.hasAnyToolError {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(HarnessTheme.statusDanger)
                } else {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
                Text(turn.summaryLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSummaryHovered.value ? HarnessTheme.hoverRowFill : Color.clear)
            )
            .padding(.horizontal, -6)
            .contentShape(Rectangle())
        }
        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
        .onHover { isSummaryHovered.value = $0 }
    }

    @ViewBuilder
    private func intermediateProcessContent(finalMsg: ChatMessage) -> some View {
        ForEach(turn.messages) { msg in
            if msg.id == finalMsg.id {
                if !msg.toolCalls.isEmpty {
                    ToolCallGroupContainer(count: msg.toolCalls.count) {
                        ForEach(msg.toolCalls) { call in
                            let resolved = ActiveToolCallReconciler.resolvePersistedCall(
                                call,
                                liveCallsByID: liveToolCallsByID,
                                persistedOutputsByCallID: turn.toolOutputsByCallID,
                                isTurnCompleted: turn.isCompleted
                            )
                            ToolCallInlineRow(
                                call: resolved.call,
                                mergedOutput: resolved.mergedOutput,
                                isRunning: resolved.isRunning,
                                mode: .compact
                            )
                        }
                    }
                }
            } else if msg.role == .assistant {
                assistantStepBlock(msg, showFooter: false, effectiveMode: .compact)
            } else if msg.role == .tool && !turn.pairedToolMessageIDs.contains(msg.id) {
                ToolResultRow(
                    toolName: msg.toolName ?? "tool",
                    content: msg.content,
                    mode: .compact
                )
            }
        }
    }

    @ViewBuilder
    private var fullTurnContent: some View {
        let finalID = turn.finalAssistantMessage?.id
        if toolDetailMode == .detailed, let merged = turn.mergedReasoning {
            ReasoningDisclosureView(text: merged.text, segmentCount: merged.segmentCount)
        }
        ForEach(turn.messages) { msg in
            if msg.role == .assistant {
                assistantStepBlock(
                    msg,
                    showFooter: turn.isCompleted && msg.id == finalID,
                    effectiveMode: toolDetailMode
                )
            } else if msg.role == .tool && !turn.pairedToolMessageIDs.contains(msg.id) {
                ToolResultRow(
                    toolName: msg.toolName ?? "tool",
                    content: msg.content,
                    mode: toolDetailMode
                )
            }
        }
    }

    @ViewBuilder
    private func assistantStepBlock(
        _ message: ChatMessage,
        showFooter: Bool,
        effectiveMode: ToolDetailMode
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !message.toolCalls.isEmpty {
                ToolCallGroupContainer(count: message.toolCalls.count) {
                    ForEach(message.toolCalls) { call in
                        let resolved = ActiveToolCallReconciler.resolvePersistedCall(
                            call,
                            liveCallsByID: liveToolCallsByID,
                            persistedOutputsByCallID: turn.toolOutputsByCallID,
                            isTurnCompleted: turn.isCompleted
                        )
                        ToolCallInlineRow(
                            call: resolved.call,
                            mergedOutput: resolved.mergedOutput,
                            isRunning: resolved.isRunning,
                            mode: effectiveMode
                        )
                    }
                }
            }

            if !message.content.isEmpty {
                MarkdownContentView(markdown: message.content)
            }

            if showFooter {
                MessageFooterView(
                    message: message,
                    fallbackModelID: fallbackModelID,
                    tpsCalculationMode: tpsCalculationMode,
                    isParentHovered: isHovered.value,
                    isLatestTurn: isLatestTurn,
                    onFork: { onFork(message.id) }
                )
                .modifier(
                    SubtleRiseAppearModifier(
                        enabled: message.id == lastFinalizedAssistantMessageID,
                        yOffset: 3,
                        duration: 0.24
                    )
                )
            }
        }
    }
}

// MARK: - Live Streaming Turn (Tool Rows + Inline Ephemeral Thinking Shimmer + Streaming Answer)

struct StreamingTurnView: View {
    let reasoning: String
    let text: String
    let toolCalls: [ToolCallRecord]
    let toolDetailMode: ToolDetailMode

    @StateObject private var revealController = StreamingTextRevealController()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var hasAppeared = LocalState(false)

    private var hasRunningToolCall: Bool {
        toolCalls.contains { $0.output == nil }
    }

    private var isLiveThinkingVisible: Bool {
        !hasRunningToolCall && text.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !toolCalls.isEmpty {
                ToolCallGroupContainer(count: toolCalls.count) {
                    ForEach(toolCalls) { call in
                        ToolCallInlineRow(
                            call: call,
                            mergedOutput: nil,
                            isRunning: call.output == nil,
                            mode: toolDetailMode
                        )
                        .modifier(SubtleRiseAppearModifier(enabled: true, yOffset: 4, duration: 0.18))
                    }
                }
            }

            LiveThinkingStatusBar(
                isVisible: isLiveThinkingVisible,
                reasoning: reasoning
            )

            if !revealController.displayedText.isEmpty {
                MarkdownContentView(
                    markdown: revealController.displayedText,
                    isStreaming: true,
                    inkFrontier: revealController.inkFrontier
                )
            }
        }
        .opacity(reduceMotion ? 1.0 : (hasAppeared.value ? 1.0 : 0.0))
        .offset(y: reduceMotion ? 0 : (hasAppeared.value ? 0 : 8))
        .onAppear {
            revealController.update(fullText: text, isLive: true, reduceMotion: reduceMotion)
            guard !hasAppeared.value else { return }
            if reduceMotion {
                hasAppeared.value = true
            } else {
                withAnimation(.easeOut(duration: 0.22).delay(0.04)) {
                    hasAppeared.value = true
                }
            }
        }
        .onChange(of: text) { _, newText in
            revealController.update(fullText: newText, isLive: true, reduceMotion: reduceMotion)
        }
        .onChange(of: reduceMotion) { _, newReduce in
            revealController.update(fullText: text, isLive: true, reduceMotion: newReduce)
        }
        .onDisappear {
            revealController.stop()
        }
    }
}

// MARK: - Inline Ephemeral Thinking Shimmer Row (Lives at Reply Tail, Fades Out on Completion)

struct LiveThinkingStatusBar: View {
    let isVisible: Bool
    let reasoning: String

    @StateObject private var startDate = LocalState<Date?>(nil)
    @StateObject private var isPeeking = LocalState(false)
    @StateObject private var isHovered = LocalState(false)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hasReasoningBody: Bool {
        !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var needsPeekScrollCap: Bool {
        reasoning.count > 260 || reasoning.filter({ $0 == "\n" }).count > 5
    }

    var body: some View {
        Group {
            if isVisible {
                VStack(alignment: .leading, spacing: 6) {
                    shimmerStrip

                    if isPeeking.value && hasReasoningBody {
                        peekDrawer
                            .transition(.opacity)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isVisible)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isPeeking.value)
        .onAppear {
            if isVisible && startDate.value == nil {
                startDate.value = Date()
            }
        }
        .onChange(of: isVisible) { _, visible in
            if visible {
                startDate.value = Date()
            } else {
                startDate.value = nil
                isPeeking.value = false
                isHovered.value = false
            }
        }
    }

    private var shimmerStrip: some View {
        let headline = ToolCallDisplayFormatter.extractReasoningHeadline(reasoning)
        return Button {
            guard hasReasoningBody else { return }
            isPeeking.value.toggle()
        } label: {
            HStack(spacing: 6) {
                if hasReasoningBody {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isPeeking.value ? 90 : 0))
                        .frame(width: 10)
                }

                StreamingPulseDot()

                if let headline, !headline.isEmpty {
                    ShimmerActionText(
                        verb: "正在思考",
                        target: headline,
                        detailBadge: nil,
                        targetMonospace: false
                    )
                } else {
                    ShimmerLabel(text: "正在思考…", font: .system(size: 12, weight: .medium))
                }

                Spacer(minLength: 8)

                if let started = startDate.value {
                    TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                        let sec = ctx.date.timeIntervalSince(started)
                        if sec >= 1.0 {
                            Text(String(format: "%.1fs", sec))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .fixedSize()
                        }
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered.value && hasReasoningBody ? HarnessTheme.hoverRowFill : Color.clear)
            )
            .padding(.horizontal, -6)
            .contentShape(Rectangle())
        }
        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
        .onHover { isHovered.value = $0 }
        .help(hasReasoningBody ? (isPeeking.value ? "收起实时思考过程" : "点击窥视实时思考过程") : "")
    }

    private var peekDrawer: some View {
        let prose = Text(reasoning)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .lineSpacing(4)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)

        return HStack(alignment: .top, spacing: 10) {
            Rectangle()
                .fill(HarnessTheme.mintAccent.opacity(0.45))
                .frame(width: 1.5)
            if needsPeekScrollCap {
                ScrollView(.vertical, showsIndicators: true) {
                    prose
                }
                .defaultScrollAnchor(.bottom)
                .frame(height: 150)
            } else {
                prose
            }
        }
        .padding(.leading, 4)
    }
}
