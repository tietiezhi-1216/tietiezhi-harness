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

    var hasIntermediateProcess: Bool {
        guard let finalMsg = finalAssistantMessage else { return !messages.isEmpty }
        let hasEarlierMessages = messages.contains { $0.id != finalMsg.id && !pairedToolMessageIDs.contains($0.id) }
        let finalHasProcess = !(finalMsg.reasoningContent?.isEmpty ?? true) || !finalMsg.toolCalls.isEmpty
        return hasEarlierMessages || finalHasProcess
    }

    var summaryLabel: String {
        let tools = totalToolCallCount
        let earlierSteps = assistantMessages.count - (finalAssistantMessage != nil ? 1 : 0)
        let hasReasoning = assistantMessages.contains { !($0.reasoningContent?.isEmpty ?? true) }

        if tools > 0 && earlierSteps > 0 {
            return "已完成 \(earlierSteps + 1) 个步骤 · 调用 \(tools) 次工具"
        }
        if tools > 0 {
            return "已调用 \(tools) 次工具"
        }
        if earlierSteps > 0 {
            return "已收起 \(earlierSteps) 条中间过程"
        }
        if hasReasoning {
            return "已思考"
        }
        return "查看执行过程"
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
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())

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
    let onFork: (UUID) -> Void
    @StateObject private var isHovered = LocalState(false)

    private var isInFlightHidden: Bool {
        flightHiddenState.hiddenMessageID == message.id
    }

    private var didUseFlightMorph: Bool {
        usedFlightMorph || flightHiddenState.lastFlownMessageID == message.id
    }

    var body: some View {
        HStack {
            Spacer(minLength: 96)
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
                    onFork: { onFork(message.id) }
                )
                .opacity(isInFlightHidden ? 0 : 1)
                .animation(.easeOut(duration: 0.20), value: isInFlightHidden)
            }
            .contentShape(Rectangle())
            .onHover { isHovered.value = $0 }
        }
    }
}

// MARK: - Clean Vendor-Free Agent Turn (Supports 4 ToolDetailModes)

struct AgentTurnView: View {
    let turn: AgentTurnGroup
    let fallbackModelID: String
    let toolDetailMode: ToolDetailMode
    let isLatestTurn: Bool
    let lastFinalizedAssistantMessageID: UUID?
    let onFork: (UUID) -> Void

    @StateObject private var isMinimalProcessExpanded = LocalState(false)
    @StateObject private var isHovered = LocalState(false)

    private var shouldCollapseToMinimalSummary: Bool {
        toolDetailMode == .minimal && turn.isCompleted && turn.hasIntermediateProcess
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if shouldCollapseToMinimalSummary, let finalMsg = turn.finalAssistantMessage {
                minimalCollapsedProcessRow

                if isMinimalProcessExpanded.value {
                    VStack(alignment: .leading, spacing: 10) {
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
                Image(systemName: isMinimalProcessExpanded.value ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                if turn.hasAnyToolError {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(HarnessTheme.statusDanger)
                } else {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                Text(turn.summaryLabel)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(HarnessNoPressFeedbackButtonStyle())
    }

    @ViewBuilder
    private func intermediateProcessContent(finalMsg: ChatMessage) -> some View {
        ForEach(turn.messages) { msg in
            if msg.id == finalMsg.id {
                if let reasoning = msg.reasoningContent, !reasoning.isEmpty {
                    ReasoningDisclosureView(text: reasoning, isLive: false, mode: .compact)
                }
                if !msg.toolCalls.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(msg.toolCalls) { call in
                            ToolCallInlineRow(
                                call: call,
                                mergedOutput: turn.toolOutputsByCallID[call.id],
                                isRunning: false,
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
            if let reasoning = message.reasoningContent, !reasoning.isEmpty {
                ReasoningDisclosureView(text: reasoning, isLive: false, mode: effectiveMode)
            }

            if !message.toolCalls.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(message.toolCalls) { call in
                        ToolCallInlineRow(
                            call: call,
                            mergedOutput: turn.toolOutputsByCallID[call.id],
                            isRunning: false,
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

// MARK: - Live Streaming Turn (Vendor-Free)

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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if hasRunningToolCall {
                ShimmerLabel(text: "执行工具…", font: .system(size: 11.5, weight: .medium))
            } else if text.isEmpty && reasoning.isEmpty {
                ShimmerLabel(text: "思考中…", font: .system(size: 11.5, weight: .medium))
            } else if !text.isEmpty {
                StreamingPulseDot()
            }

            if !reasoning.isEmpty {
                ReasoningDisclosureView(text: reasoning, isLive: text.isEmpty && !hasRunningToolCall, mode: toolDetailMode)
            }

            if !toolCalls.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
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

// MARK: - Reasoning & Tool Disclosures

struct ReasoningDisclosureView: View {
    let text: String
    let isLive: Bool
    let mode: ToolDetailMode
    @StateObject private var userOverride = LocalState<Bool?>(nil)

    private var autoExpanded: Bool {
        switch mode {
        case .detailed: return true
        case .standard: return isLive
        case .compact, .minimal: return false
        }
    }

    private var isExpanded: Bool {
        userOverride.value ?? autoExpanded
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    userOverride.value = !isExpanded
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                    if isLive {
                        ShimmerLabel(text: "思考中…", font: .system(size: 11.5, weight: .medium))
                    } else {
                        Text("已思考")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())

            if isExpanded {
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
        .onChange(of: mode) { _, _ in
            userOverride.value = nil
        }
    }
}

struct ToolCallInlineRow: View {
    let call: ToolCallRecord
    let mergedOutput: String?
    let isRunning: Bool
    let mode: ToolDetailMode
    @StateObject private var userOverride = LocalState<Bool?>(nil)

    private var resolvedOutput: String? {
        if let direct = call.output, !direct.isEmpty { return direct }
        return mergedOutput
    }

    private var autoExpanded: Bool {
        switch mode {
        case .detailed: return true
        case .standard: return isRunning || call.isError
        case .compact, .minimal: return false
        }
    }

    private var isExpanded: Bool {
        userOverride.value ?? autoExpanded
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    userOverride.value = !isExpanded
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    if isRunning {
                        ProgressView().scaleEffect(0.42).frame(width: 12, height: 12)
                    } else {
                        Image(systemName: call.isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(call.isError ? HarnessTheme.statusDanger : HarnessTheme.statusSuccess)
                    }
                    if isRunning {
                        ShimmerLabel(
                            text: call.name,
                            font: .system(size: 11.5, weight: .medium, design: .monospaced)
                        )
                    } else {
                        Text(call.name)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(call.isError ? HarnessTheme.statusDanger : .secondary)
                    }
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
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    if !call.argumentsJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("参数")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.tertiary)
                            Text(call.argumentsJSON)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }

                    if let output = resolvedOutput, !output.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(call.isError ? "错误输出" : "输出")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(call.isError ? HarnessTheme.statusDanger.opacity(0.85) : Color.secondary.opacity(0.65))
                            Text(output)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(call.isError ? HarnessTheme.statusDanger : .primary)
                                .textSelection(.enabled)
                        }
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
        .onChange(of: mode) { _, _ in
            userOverride.value = nil
        }
    }
}

struct ToolResultRow: View {
    let toolName: String
    let content: String
    let mode: ToolDetailMode
    @StateObject private var userOverride = LocalState<Bool?>(nil)

    private var isExpanded: Bool {
        userOverride.value ?? (mode == .detailed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    userOverride.value = !isExpanded
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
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
            .buttonStyle(HarnessNoPressFeedbackButtonStyle())

            if isExpanded {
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
        .onChange(of: mode) { _, _ in
            userOverride.value = nil
        }
    }
}
