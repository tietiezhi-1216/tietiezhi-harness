import Foundation
import SQLite3

/// Atomic rollback result returned when recalling or editing a user message.
public struct TruncatedConversationResult: Sendable, Equatable {
    public let conversation: Conversation
    public let remainingMessages: [ChatMessage]
    public let removedMessage: ChatMessage

    public init(
        conversation: Conversation,
        remainingMessages: [ChatMessage],
        removedMessage: ChatMessage
    ) {
        self.conversation = conversation
        self.remainingMessages = remainingMessages
        self.removedMessage = removedMessage
    }
}

extension HarnessStore {
    /// Atomically removes `fromMessageID` and all subsequent messages in `conversationID`,
    /// recalculating `totalUsage` and `compactedSummary` / `compactedMessageCount` in one WAL transaction.
    public func truncateMessages(
        conversationID: UUID,
        fromMessageID: UUID
    ) async throws -> TruncatedConversationResult {
        try await database.inTransaction { db in
            guard let existing = try SQLiteDatabase.queryRows(
                "SELECT * FROM conversations WHERE id = ? LIMIT 1;",
                params: [.text(conversationID.uuidString)],
                on: db,
                decode: Self.decodeConversationRow
            ).first else {
                throw HarnessStoreError.conversationNotFound(conversationID)
            }

            guard let removedMessage = try SQLiteDatabase.queryRows(
                "SELECT \(Self.messageSelectColumns) FROM messages WHERE conversation_id = ? AND id = ? LIMIT 1;",
                params: [.text(conversationID.uuidString), .text(fromMessageID.uuidString)],
                on: db,
                decode: Self.decodeMessageRow
            ).first else {
                throw HarnessStoreError.messageNotFound(fromMessageID)
            }

            try SQLiteDatabase.execute(
                "DELETE FROM messages WHERE conversation_id = ? AND sequence >= ?;",
                params: [.text(conversationID.uuidString), .int(removedMessage.sequence)],
                on: db
            )

            let remaining = try SQLiteDatabase.queryRows(
                "SELECT \(Self.messageSelectColumns) FROM messages WHERE conversation_id = ? ORDER BY sequence ASC;",
                params: [.text(conversationID.uuidString)],
                on: db,
                decode: Self.decodeMessageRow
            )

            let summedUsage = remaining.reduce(TokenUsage.zero) { acc, msg in
                acc + (msg.usage ?? .zero)
            }
            let compactedCount = remaining.filter(\.isCompacted).count
            let compactedSummary = compactedCount > 0 ? existing.compactedSummary : nil
            let now = Date()

            let updateConvSQL = """
            UPDATE conversations
            SET compacted_summary = ?,
                compacted_message_count = ?,
                total_input_tokens = ?,
                total_output_tokens = ?,
                total_reasoning_tokens = ?,
                total_cached_input_tokens = ?,
                total_estimated_cost_usd = ?,
                updated_at = ?
            WHERE id = ?;
            """
            try SQLiteDatabase.execute(updateConvSQL, params: [
                .optionalText(compactedSummary),
                .int(compactedCount),
                .int(summedUsage.inputTokens),
                .int(summedUsage.outputTokens),
                .int(summedUsage.reasoningTokens),
                .int(summedUsage.cachedInputTokens),
                .optionalDouble(summedUsage.estimatedCostUSD),
                .date(now),
                .text(conversationID.uuidString),
            ], on: db)

            var updated = existing
            updated.compactedSummary = compactedSummary
            updated.compactedMessageCount = compactedCount
            updated.totalUsage = summedUsage
            updated.updatedAt = now

            return TruncatedConversationResult(
                conversation: updated,
                remainingMessages: remaining,
                removedMessage: removedMessage
            )
        }
    }

    public func forkConversation(
        sourceConversationID: UUID,
        upToMessageID: UUID,
        title: String? = nil
    ) async throws -> Conversation {
        try await database.inTransaction { db in
            guard let source = try SQLiteDatabase.queryRows(
                "SELECT * FROM conversations WHERE id = ? LIMIT 1;",
                params: [.text(sourceConversationID.uuidString)],
                on: db,
                decode: Self.decodeConversationRow
            ).first else {
                throw HarnessStoreError.conversationNotFound(sourceConversationID)
            }

            guard let targetSequence = try SQLiteDatabase.queryRows(
                "SELECT sequence FROM messages WHERE conversation_id = ? AND id = ? LIMIT 1;",
                params: [.text(sourceConversationID.uuidString), .text(upToMessageID.uuidString)],
                on: db,
                decode: { SQLiteDatabase.columnInt($0, index: 0) }
            ).first else {
                throw HarnessStoreError.messageNotFound(upToMessageID)
            }

            let sourceMessages = try SQLiteDatabase.queryRows(
                "SELECT \(Self.messageSelectColumns) FROM messages WHERE conversation_id = ? AND sequence <= ? ORDER BY sequence ASC;",
                params: [.text(sourceConversationID.uuidString), .int(targetSequence)],
                on: db,
                decode: Self.decodeMessageRow
            )

            let summedUsage = sourceMessages.reduce(TokenUsage.zero) { acc, msg in
                acc + (msg.usage ?? .zero)
            }
            let compactedCount = sourceMessages.filter(\.isCompacted).count
            let now = Date()
            let forkedTitle: String
            if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                forkedTitle = title
            } else {
                forkedTitle = "\(source.title) (Fork)"
            }

            let forked = Conversation(
                id: UUID(),
                title: forkedTitle,
                isTitleAutoGenerated: true,
                workspacePath: source.workspacePath,
                agentID: source.agentID,
                vendor: source.vendor,
                modelID: source.modelID,
                thinkingLevel: source.thinkingLevel,
                compactedSummary: compactedCount > 0 ? source.compactedSummary : nil,
                compactedMessageCount: compactedCount,
                totalUsage: summedUsage,
                createdAt: now,
                updatedAt: now
            )

            let insertConvSQL = """
            INSERT INTO conversations (
                id, title, is_title_auto_generated, workspace_path, agent_id,
                vendor, model_id, thinking_level, compacted_summary, compacted_message_count,
                total_input_tokens, total_output_tokens, total_reasoning_tokens,
                total_cached_input_tokens, total_estimated_cost_usd, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            try SQLiteDatabase.execute(insertConvSQL, params: [
                .text(forked.id.uuidString), .text(forked.title), .bool(forked.isTitleAutoGenerated),
                .text(forked.workspacePath), .text(forked.agentID.uuidString), .text(forked.vendor.rawValue),
                .text(forked.modelID), .text(forked.thinkingLevel.rawValue), .optionalText(forked.compactedSummary),
                .int(forked.compactedMessageCount), .int(forked.totalUsage.inputTokens),
                .int(forked.totalUsage.outputTokens), .int(forked.totalUsage.reasoningTokens),
                .int(forked.totalUsage.cachedInputTokens), .optionalDouble(forked.totalUsage.estimatedCostUSD),
                .date(forked.createdAt), .date(forked.updatedAt),
            ], on: db)

            let insertMsgSQL = """
            INSERT INTO messages (
                id, conversation_id, sequence, role, content, reasoning_content,
                tool_calls_json, tool_call_id, tool_name, usage_json, is_compacted,
                created_at, response_model_id, duration_ms, first_token_ms
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            for msg in sourceMessages {
                let toolCallsJSON = try SQLiteDatabase.encodeJSON(msg.toolCalls)
                let usageJSON = try msg.usage.map { try SQLiteDatabase.encodeJSON($0) }
                try SQLiteDatabase.execute(insertMsgSQL, params: [
                    .text(UUID().uuidString), .text(forked.id.uuidString), .int(msg.sequence),
                    .text(msg.role.rawValue), .text(msg.content), .optionalText(msg.reasoningContent),
                    .text(toolCallsJSON), .optionalText(msg.toolCallID), .optionalText(msg.toolName),
                    .optionalText(usageJSON), .bool(msg.isCompacted), .date(msg.createdAt),
                    .optionalText(msg.responseModelID), .optionalInt(msg.durationMs),
                    .optionalInt(msg.firstTokenMs),
                ], on: db)
            }
            return forked
        }
    }
}
