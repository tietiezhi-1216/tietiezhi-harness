import Foundation

public struct CompactionResult: Sendable, Equatable {
    public var didCompact: Bool
    public var compactedCount: Int
    public var summary: String?
    public var estimatedTokensBefore: Int
    public var estimatedTokensAfter: Int

    public init(
        didCompact: Bool,
        compactedCount: Int,
        summary: String?,
        estimatedTokensBefore: Int,
        estimatedTokensAfter: Int
    ) {
        self.didCompact = didCompact
        self.compactedCount = compactedCount
        self.summary = summary
        self.estimatedTokensBefore = estimatedTokensBefore
        self.estimatedTokensAfter = estimatedTokensAfter
    }
}

public struct ConversationCompactor: Sendable {
    public init() {}

    /// Estimates context tokens using ONLY uncompacted messages (`!isCompacted`) plus `summary` and optional `systemPrompt`.
    public static func estimateTokens(
        messages: [ChatMessage],
        summary: String?,
        systemPrompt: String? = nil
    ) -> Int {
        var total = 0
        if let systemPrompt, !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            total += max(1, systemPrompt.utf8.count / 3)
        }
        if let summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            total += max(1, summary.utf8.count / 3)
        }
        for message in messages where !message.isCompacted {
            total += estimateMessageTokens(message)
        }
        return total
    }

    /// Computes real current context occupancy:
    /// - Anchors on the latest uncompacted message with API-reported `usage` (`inputTokens + outputTokens`),
    ///   which accurately includes system prompt, gateway-injected skills, tool schemas, and prior history,
    ///   then adds estimated tokens for any subsequent uncompacted messages and live streaming delta.
    /// - Falls back to character-based estimation (including `systemPrompt` and `summary`) when no API usage is recorded yet.
    public static func currentContextTokens(
        messages: [ChatMessage],
        summary: String?,
        systemPrompt: String? = nil,
        liveBytes: Int = 0
    ) -> Int {
        let uncompacted = messages.filter { !$0.isCompacted }
        let liveDelta = liveBytes > 0 ? max(1, liveBytes / 3) : 0

        if let lastIdx = uncompacted.lastIndex(where: { ($0.usage?.inputTokens ?? 0) > 0 }),
           let usage = uncompacted[lastIdx].usage {
            var total = usage.inputTokens + usage.outputTokens
            if lastIdx + 1 < uncompacted.count {
                for msg in uncompacted[(lastIdx + 1)...] {
                    total += estimateMessageTokens(msg)
                }
            }
            return total + liveDelta
        }

        return estimateTokens(messages: uncompacted, summary: summary, systemPrompt: systemPrompt) + liveDelta
    }

    public static func estimateMessageTokens(_ message: ChatMessage) -> Int {
        var bytes = message.content.utf8.count
        if let reasoning = message.reasoningContent {
            bytes += reasoning.utf8.count
        }
        for call in message.toolCalls {
            bytes += call.name.utf8.count + call.argumentsJSON.utf8.count + (call.output?.utf8.count ?? 0)
        }
        return max(1, bytes / 3) + 6
    }

    public func compactIfNeeded(
        conversation: Conversation,
        messages: [ChatMessage],
        agent: AgentProfile,
        model: ModelDescriptor,
        store: HarnessStore,
        llmClient: (any LLMClientProtocol)? = nil,
        resolvedCredential: ResolvedCredential? = nil,
        providerConfig: ProviderConfig? = nil,
        keepRecentCount: Int = 6
    ) async throws -> CompactionResult {
        let uncompacted = messages.filter { !$0.isCompacted }
        let estimatedBefore = Self.currentContextTokens(messages: uncompacted, summary: conversation.compactedSummary)
        let threshold = Int(Double(max(1, model.contextWindow)) * agent.compactionThresholdRatio)

        guard estimatedBefore >= threshold else {
            return CompactionResult(
                didCompact: false,
                compactedCount: 0,
                summary: conversation.compactedSummary,
                estimatedTokensBefore: estimatedBefore,
                estimatedTokensAfter: estimatedBefore
            )
        }

        guard uncompacted.count > 1 else {
            return CompactionResult(
                didCompact: false,
                compactedCount: 0,
                summary: conversation.compactedSummary,
                estimatedTokensBefore: estimatedBefore,
                estimatedTokensAfter: estimatedBefore
            )
        }

        let safeKeep = max(1, keepRecentCount)
        var splitIndex = max(0, uncompacted.count - safeKeep)
        // Never split a tool-result message from its preceding tool-call assistant message
        while splitIndex > 0 && uncompacted[splitIndex].role == .tool {
            splitIndex -= 1
        }

        // If keepRecentCount >= uncompacted.count or tool-pair walkback hit 0,
        // fall back to preserving the latest 1 complete turn (user + assistant/tool group)
        if splitIndex == 0 {
            if let lastUserIdx = uncompacted.lastIndex(where: { $0.role == .user }), lastUserIdx > 0 {
                splitIndex = lastUserIdx
            } else {
                var groupStart = uncompacted.count - 1
                while groupStart > 0 && uncompacted[groupStart].role == .tool {
                    groupStart -= 1
                }
                if groupStart > 0 {
                    splitIndex = groupStart
                }
            }
            while splitIndex > 0 && uncompacted[splitIndex].role == .tool {
                splitIndex -= 1
            }
        }

        guard splitIndex > 0 && splitIndex < uncompacted.count else {
            return CompactionResult(
                didCompact: false,
                compactedCount: 0,
                summary: conversation.compactedSummary,
                estimatedTokensBefore: estimatedBefore,
                estimatedTokensAfter: estimatedBefore
            )
        }

        let toCompact = Array(uncompacted[0..<splitIndex])
        let kept = Array(uncompacted[splitIndex..<uncompacted.count])

        let summary = await summarizeMessages(
            previousSummary: conversation.compactedSummary,
            messagesToCompact: toCompact,
            conversation: conversation,
            model: model,
            llmClient: llmClient,
            resolvedCredential: resolvedCredential,
            providerConfig: providerConfig
        )

        try await store.applyCompaction(
            conversationID: conversation.id,
            compactedMessageIDs: toCompact.map(\.id),
            summary: summary
        )

        let estimatedAfter = Self.estimateTokens(messages: kept, summary: summary)
        return CompactionResult(
            didCompact: true,
            compactedCount: toCompact.count,
            summary: summary,
            estimatedTokensBefore: estimatedBefore,
            estimatedTokensAfter: estimatedAfter
        )
    }

    private func summarizeMessages(
        previousSummary: String?,
        messagesToCompact: [ChatMessage],
        conversation: Conversation,
        model: ModelDescriptor,
        llmClient: (any LLMClientProtocol)?,
        resolvedCredential: ResolvedCredential?,
        providerConfig: ProviderConfig?
    ) async -> String {
        let canCallModel = llmClient != nil && (
            resolvedCredential != nil || !conversation.vendor.requiresAuthByDefault
        )
        if canCallModel, let llmClient {
            var transcriptLines: [String] = []
            if let previousSummary, !previousSummary.isEmpty {
                transcriptLines.append("[已有历史摘要]\n\(previousSummary)")
            }
            for msg in messagesToCompact {
                let snippet = msg.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !snippet.isEmpty {
                    transcriptLines.append("[\(msg.role.rawValue)] \(String(snippet.prefix(800)))")
                }
                if !msg.toolCalls.isEmpty {
                    let names = msg.toolCalls.map(\.name).joined(separator: ", ")
                    transcriptLines.append("[tool_calls] \(names)")
                }
            }
            let promptText = """
            请将以下对话历史压缩为简洁、结构化的中文上下文摘要（保留关键目标、已修改文件、工具结果、约束与结论，控制在 600 字以内）：

            \(transcriptLines.joined(separator: "\n"))
            """
            let request = LLMRequest(
                vendor: conversation.vendor,
                model: model,
                baseURL: resolvedCredential?.descriptor.baseURLHint ?? providerConfig?.baseURL ?? conversation.vendor.defaultBaseURL,
                apiKey: resolvedCredential?.secret,
                authMode: resolvedCredential?.descriptor.authMode,
                systemPrompt: "你是上下文压缩助手，只输出精炼准确的摘要内容。",
                messages: [ChatMessage(conversationID: conversation.id, role: .user, content: promptText)],
                tools: [],
                thinkingLevel: .off,
                maxOutputTokens: min(1024, model.maxOutputTokens)
            )
            do {
                var collected = ""
                for try await event in llmClient.streamChat(request) {
                    if case .textDelta(let delta) = event {
                        collected += delta
                    }
                }
                let trimmed = collected.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            } catch {
                // Fall back deterministically when offline or model call fails
            }
        }

        return Self.extractiveFallbackSummary(previousSummary: previousSummary, messages: messagesToCompact)
    }

    public static func extractiveFallbackSummary(
        previousSummary: String?,
        messages: [ChatMessage]
    ) -> String {
        var sections: [String] = []
        if let previousSummary, !previousSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append("历史摘要：\(previousSummary.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        var bullets: [String] = []
        for msg in messages {
            let clean = msg.content
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                bullets.append("- [\(msg.role.rawValue)] \(String(clean.prefix(160)))")
            } else if !msg.toolCalls.isEmpty {
                let calls = msg.toolCalls.map(\.name).joined(separator: ", ")
                bullets.append("- [assistant tool_calls] \(calls)")
            }
        }
        if !bullets.isEmpty {
            let capped = bullets.suffix(12).joined(separator: "\n")
            sections.append("已压缩 \(messages.count) 条早期消息要点：\n\(capped)")
        }
        return sections.joined(separator: "\n\n")
    }
}
