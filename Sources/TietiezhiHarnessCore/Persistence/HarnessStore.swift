import Foundation
import OSLog
import SQLite3

public struct UsageLedgerSummary: Sendable, Codable, Equatable {
    public var totalUsage: TokenUsage
    public var requestCount: Int
    public var byVendor: [VendorID: TokenUsage]

    public init(totalUsage: TokenUsage = .zero, requestCount: Int = 0, byVendor: [VendorID: TokenUsage] = [:]) {
        self.totalUsage = totalUsage
        self.requestCount = requestCount
        self.byVendor = byVendor
    }
}

public enum HarnessStoreError: Error, LocalizedError, Sendable {
    case conversationNotFound(UUID)
    case messageNotFound(UUID)
    case corruptRowData(table: String, column: String, detail: String)

    public var errorDescription: String? {
        switch self {
        case .conversationNotFound(let id): return "Conversation not found: \(id.uuidString)"
        case .messageNotFound(let id): return "Message not found: \(id.uuidString)"
        case .corruptRowData(let table, let column, let detail):
            return "Corrupt persisted data in \(table).\(column): \(detail)"
        }
    }
}

public actor HarnessStore {
    private nonisolated static let logger = Logger(subsystem: "com.tietiezhi.harness", category: "HarnessStore")
    public let database: SQLiteDatabase

    public init(database: SQLiteDatabase) {
        self.database = database
    }

    public static func open(url: URL?) async throws -> HarnessStore {
        let db = try SQLiteDatabase(url: url)
        let store = HarnessStore(database: db)
        try await store.seedDefaults()
        return store
    }

    public func seedDefaults() async throws {
        try await database.inTransaction { db in
            for agent in AgentProfile.builtInPresets { try Self.insertAgent(agent, conflictAction: "IGNORE", on: db) }
            // Migrate legacy Chinese or short (Build/Plan) built-in agent presets to Osaurus names on existing databases.
            if let builderPreset = AgentProfile.builtInPresets.first(where: { $0.id == AgentProfile.defaultDeveloperID }) {
                try SQLiteDatabase.execute(
                    "UPDATE agents SET name = ?, summary = ?, system_prompt = ? WHERE id = ? AND is_built_in = 1 AND name IN (?, ?);",
                    params: [
                        .text(builderPreset.name),
                        .text(builderPreset.summary),
                        .text(builderPreset.systemPrompt),
                        .text(builderPreset.id.uuidString),
                        .text("默认开发助手"),
                        .text("Build"),
                    ],
                    on: db
                )
            }
            if let plannerPreset = AgentProfile.builtInPresets.first(where: { $0.id == AgentProfile.plannerID }) {
                try SQLiteDatabase.execute(
                    "UPDATE agents SET name = ?, summary = ?, system_prompt = ? WHERE id = ? AND is_built_in = 1 AND name IN (?, ?);",
                    params: [
                        .text(plannerPreset.name),
                        .text(plannerPreset.summary),
                        .text(plannerPreset.systemPrompt),
                        .text(plannerPreset.id.uuidString),
                        .text("日程与规划专家"),
                        .text("Plan"),
                    ],
                    on: db
                )
            }
            try SQLiteDatabase.execute(
                "UPDATE conversations SET agent_id = ? WHERE agent_id = ?;",
                params: [
                    .text(AgentProfile.defaultDeveloperID.uuidString),
                    .text(AgentProfile.codeReviewerID.uuidString),
                ],
                on: db
            )
            try SQLiteDatabase.execute(
                "DELETE FROM agents WHERE id = ? AND is_built_in = 1 AND name = ?;",
                params: [
                    .text(AgentProfile.codeReviewerID.uuidString),
                    .text("代码审查专家"),
                ],
                on: db
            )

            // Migrate legacy tool_settings IDs to unified domain_action IDs while preserving user overrides.
            let existingTools = try SQLiteDatabase.queryRows("SELECT * FROM tool_settings;", on: db, decode: Self.decodeToolRow)
            let existingToolsByID = Dictionary(uniqueKeysWithValues: existingTools.map { ($0.toolID, $0) })
            let defaultsByID = Dictionary(uniqueKeysWithValues: ToolSettingItem.builtInDefaults.map { ($0.toolID, $0) })
            var migratedToolOverrides: [String: ToolSettingItem] = [:]
            for (legacyID, canonicalID) in ToolSettingItem.legacyToolIDMap where legacyID != "list_directory" {
                guard let legacy = existingToolsByID[legacyID],
                      existingToolsByID[canonicalID] == nil,
                      var target = defaultsByID[canonicalID] else {
                    continue
                }
                target.isEnabled = legacy.isEnabled
                for (key, value) in legacy.parameters {
                    target.parameters[key] = value
                }
                migratedToolOverrides[canonicalID] = target
            }
            try SQLiteDatabase.execute(
                """
                DELETE FROM tool_settings WHERE tool_id IN (
                    'read_file', 'write_file', 'edit_file', 'list_directory', 'search_text',
                    'run_shell', 'calendar_list_events', 'calendar_create_event', 'schedule_notification'
                );
                """,
                on: db
            )
            for tool in ToolSettingItem.builtInDefaults {
                try Self.insertTool(migratedToolOverrides[tool.toolID] ?? tool, conflictAction: "IGNORE", on: db)
            }

            // Migrate legacy tool IDs inside agents.enabled_tool_ids_json for both built-in and custom agents.
            let existingAgents = try SQLiteDatabase.queryRows("SELECT * FROM agents;", on: db, decode: Self.decodeAgentRow)
            for agent in existingAgents {
                let hasLegacyID = agent.enabledToolIDs.contains { ToolSettingItem.legacyToolIDMap[$0] != nil }
                guard hasLegacyID else { continue }
                var remapped = Set(agent.enabledToolIDs.map(ToolSettingItem.canonicalToolID))
                if agent.id == AgentProfile.keeperID && agent.isBuiltIn && remapped.contains("notes_list") {
                    remapped.insert("notes_search")
                }
                try SQLiteDatabase.execute(
                    "UPDATE agents SET enabled_tool_ids_json = ? WHERE id = ?;",
                    params: [
                        .text(try SQLiteDatabase.encodeJSON(Array(remapped).sorted())),
                        .text(agent.id.uuidString),
                    ],
                    on: db
                )
            }

            for vendor in VendorID.allCases { try Self.insertProvider(ProviderConfig(vendor: vendor), conflictAction: "IGNORE", on: db) }
        }
    }

    // MARK: - Conversations

    @discardableResult
    public func createConversation(_ conversation: Conversation) async throws -> Conversation {
        try await database.inTransaction { db in
            let sql = """
            INSERT INTO conversations (
                id, title, is_title_auto_generated, workspace_path, agent_id,
                vendor, model_id, thinking_level, compacted_summary, compacted_message_count,
                total_input_tokens, total_output_tokens, total_reasoning_tokens,
                total_cached_input_tokens, total_estimated_cost_usd, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            try SQLiteDatabase.execute(sql, params: [
                .text(conversation.id.uuidString), .text(conversation.title), .bool(conversation.isTitleAutoGenerated),
                .text(conversation.workspacePath), .text(conversation.agentID.uuidString), .text(conversation.vendor.rawValue),
                .text(conversation.modelID), .text(conversation.thinkingLevel.rawValue), .optionalText(conversation.compactedSummary),
                .int(conversation.compactedMessageCount), .int(conversation.totalUsage.inputTokens),
                .int(conversation.totalUsage.outputTokens), .int(conversation.totalUsage.reasoningTokens),
                .int(conversation.totalUsage.cachedInputTokens), .optionalDouble(conversation.totalUsage.estimatedCostUSD),
                .date(conversation.createdAt), .date(conversation.updatedAt),
            ], on: db)
            return conversation
        }
    }

    public func createConversation(
        title: String = "新对话",
        workspacePath: String,
        agentID: UUID = AgentProfile.defaultDeveloperID,
        vendor: VendorID = .openai,
        modelID: String = "gpt-5.4",
        thinkingLevel: ThinkingLevel = .medium
    ) async throws -> Conversation {
        try await createConversation(Conversation(
            title: title, workspacePath: workspacePath, agentID: agentID,
            vendor: vendor, modelID: modelID, thinkingLevel: thinkingLevel
        ))
    }

    public func listConversations(workspacePath: String? = nil) async throws -> [Conversation] {
        try await database.read { db in
            if let workspacePath {
                return try SQLiteDatabase.queryRows("SELECT * FROM conversations WHERE workspace_path = ? ORDER BY updated_at DESC;", params: [.text(workspacePath)], on: db, decode: Self.decodeConversationRow)
            }
            return try SQLiteDatabase.queryRows("SELECT * FROM conversations ORDER BY updated_at DESC;", on: db, decode: Self.decodeConversationRow)
        }
    }

    public func loadConversation(id: UUID) async throws -> Conversation? {
        try await database.read { db in
            try SQLiteDatabase.queryRows("SELECT * FROM conversations WHERE id = ? LIMIT 1;", params: [.text(id.uuidString)], on: db, decode: Self.decodeConversationRow).first
        }
    }

    public func updateConversationTitle(id: UUID, title: String, isAutoGenerated: Bool) async throws {
        try await database.inTransaction { db in
            try SQLiteDatabase.execute(
                "UPDATE conversations SET title = ?, is_title_auto_generated = ?, updated_at = ? WHERE id = ?;",
                params: [.text(title), .bool(isAutoGenerated), .date(Date()), .text(id.uuidString)], on: db
            )
        }
    }

    public func updateConversationSelection(
        id: UUID, agentID: UUID, vendor: VendorID, modelID: String, thinkingLevel: ThinkingLevel
    ) async throws {
        try await database.inTransaction { db in
            try SQLiteDatabase.execute(
                "UPDATE conversations SET agent_id = ?, vendor = ?, model_id = ?, thinking_level = ?, updated_at = ? WHERE id = ?;",
                params: [
                    .text(agentID.uuidString), .text(vendor.rawValue), .text(modelID),
                    .text(thinkingLevel.rawValue), .date(Date()), .text(id.uuidString),
                ], on: db
            )
        }
    }

    public func deleteConversation(id: UUID) async throws {
        try await database.inTransaction { db in
            try SQLiteDatabase.execute("DELETE FROM conversations WHERE id = ?;", params: [.text(id.uuidString)], on: db)
        }
    }

    /// Updates the workspace folder attached to an existing conversation (e.g. via sidebar drag-and-drop).
    public func updateConversationWorkspace(id: UUID, workspacePath: String) async throws {
        try await database.inTransaction { db in
            try SQLiteDatabase.execute(
                "UPDATE conversations SET workspace_path = ?, updated_at = ? WHERE id = ?;",
                params: [.text(workspacePath), .date(Date()), .text(id.uuidString)],
                on: db
            )
        }
    }

    /// Removes legacy conversations that contain zero persisted messages and returns the number pruned.
    @discardableResult
    public func pruneEmptyConversations() async throws -> Int {
        try await database.inTransaction { db in
            try SQLiteDatabase.execute(
                "DELETE FROM conversations WHERE id NOT IN (SELECT DISTINCT conversation_id FROM messages);",
                on: db
            )
            return Int(sqlite3_changes(db))
        }
    }

    // MARK: - Messages & Compaction

    private static let messageSelectColumns = """
        id, conversation_id, sequence, role, content, reasoning_content,
        tool_calls_json, tool_call_id, tool_name, usage_json, is_compacted,
        created_at, response_model_id, duration_ms
        """

    @discardableResult
    public func appendMessage(_ message: ChatMessage) async throws -> ChatMessage {
        try await database.inTransaction { db in
            let existsRows = try SQLiteDatabase.queryRows(
                "SELECT 1 FROM conversations WHERE id = ? LIMIT 1;",
                params: [.text(message.conversationID.uuidString)], on: db
            ) { _ in 1 }
            guard !existsRows.isEmpty else { throw HarnessStoreError.conversationNotFound(message.conversationID) }

            let maxSeq = try SQLiteDatabase.queryRows(
                "SELECT COALESCE(MAX(sequence), 0) FROM messages WHERE conversation_id = ?;",
                params: [.text(message.conversationID.uuidString)], on: db
            ) { SQLiteDatabase.columnInt($0, index: 0) }.first ?? 0

            var persisted = message
            persisted.sequence = maxSeq + 1
            let toolCallsJSON = try SQLiteDatabase.encodeJSON(persisted.toolCalls)
            let usageJSON = try persisted.usage.map { try SQLiteDatabase.encodeJSON($0) }

            let insertSQL = """
            INSERT INTO messages (
                id, conversation_id, sequence, role, content, reasoning_content,
                tool_calls_json, tool_call_id, tool_name, usage_json, is_compacted,
                created_at, response_model_id, duration_ms
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            try SQLiteDatabase.execute(insertSQL, params: [
                .text(persisted.id.uuidString), .text(persisted.conversationID.uuidString), .int(persisted.sequence),
                .text(persisted.role.rawValue), .text(persisted.content), .optionalText(persisted.reasoningContent),
                .text(toolCallsJSON), .optionalText(persisted.toolCallID), .optionalText(persisted.toolName),
                .optionalText(usageJSON), .bool(persisted.isCompacted), .date(persisted.createdAt),
                .optionalText(persisted.responseModelID), .optionalInt(persisted.durationMs),
            ], on: db)

            let usage = persisted.usage ?? .zero
            let updateSQL = """
            UPDATE conversations
            SET total_input_tokens = total_input_tokens + ?, total_output_tokens = total_output_tokens + ?,
                total_reasoning_tokens = total_reasoning_tokens + ?, total_cached_input_tokens = total_cached_input_tokens + ?,
                total_estimated_cost_usd = CASE WHEN ? IS NULL THEN total_estimated_cost_usd
                    ELSE COALESCE(total_estimated_cost_usd, 0.0) + ? END,
                updated_at = ? WHERE id = ?;
            """
            try SQLiteDatabase.execute(updateSQL, params: [
                .int(usage.inputTokens), .int(usage.outputTokens), .int(usage.reasoningTokens), .int(usage.cachedInputTokens),
                .optionalDouble(usage.estimatedCostUSD), .optionalDouble(usage.estimatedCostUSD),
                .date(Date()), .text(persisted.conversationID.uuidString),
            ], on: db)
            return persisted
        }
    }

    public func listMessages(conversationID: UUID, includeCompacted: Bool = true) async throws -> [ChatMessage] {
        try await database.read { db in
            let sql = includeCompacted
                ? "SELECT \(Self.messageSelectColumns) FROM messages WHERE conversation_id = ? ORDER BY sequence ASC;"
                : "SELECT \(Self.messageSelectColumns) FROM messages WHERE conversation_id = ? AND is_compacted = 0 ORDER BY sequence ASC;"
            return try SQLiteDatabase.queryRows(sql, params: [.text(conversationID.uuidString)], on: db, decode: Self.decodeMessageRow)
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
                created_at, response_model_id, duration_ms
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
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
                ], on: db)
            }
            return forked
        }
    }

    public func applyCompaction(conversationID: UUID, compactedMessageIDs: [UUID], summary: String) async throws {
        try await database.inTransaction { db in
            for msgID in compactedMessageIDs {
                try SQLiteDatabase.execute(
                    "UPDATE messages SET is_compacted = 1 WHERE conversation_id = ? AND id = ?;",
                    params: [.text(conversationID.uuidString), .text(msgID.uuidString)], on: db
                )
            }
            let compactedTotal = try SQLiteDatabase.queryRows(
                "SELECT COUNT(*) FROM messages WHERE conversation_id = ? AND is_compacted = 1;",
                params: [.text(conversationID.uuidString)], on: db
            ) { SQLiteDatabase.columnInt($0, index: 0) }.first ?? 0

            try SQLiteDatabase.execute(
                "UPDATE conversations SET compacted_summary = ?, compacted_message_count = ?, updated_at = ? WHERE id = ?;",
                params: [.text(summary), .int(compactedTotal), .date(Date()), .text(conversationID.uuidString)], on: db
            )
        }
    }

    // MARK: - Usage Ledger

    public func recordUsage(conversationID: UUID?, vendor: VendorID, modelID: String, usage: TokenUsage) async throws {
        try await database.inTransaction { db in
            let sql = """
            INSERT INTO usage_ledger (
                id, conversation_id, vendor, model_id, input_tokens, output_tokens,
                reasoning_tokens, cached_input_tokens, estimated_cost_usd, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            try SQLiteDatabase.execute(sql, params: [
                .text(UUID().uuidString), .optionalText(conversationID?.uuidString), .text(vendor.rawValue),
                .text(modelID), .int(usage.inputTokens), .int(usage.outputTokens), .int(usage.reasoningTokens),
                .int(usage.cachedInputTokens), .optionalDouble(usage.estimatedCostUSD), .date(Date()),
            ], on: db)
        }
    }

    public func totalUsageSummary() async throws -> UsageLedgerSummary {
        try await database.read { db in
            let sql = """
            SELECT vendor, COUNT(*), COALESCE(SUM(input_tokens), 0), COALESCE(SUM(output_tokens), 0),
                   COALESCE(SUM(reasoning_tokens), 0), COALESCE(SUM(cached_input_tokens), 0), SUM(estimated_cost_usd)
            FROM usage_ledger GROUP BY vendor;
            """
            let rows = try SQLiteDatabase.queryRows(sql, on: db) { stmt -> (VendorID, Int, TokenUsage)? in
                let r = SQLiteDatabase.Row(stmt)
                guard let vendor = Self.decodeEnum(VendorID.self, raw: r.text(0), table: "usage_ledger", column: "vendor") else {
                    return nil
                }
                let usage = TokenUsage(
                    inputTokens: r.int(2), outputTokens: r.int(3), reasoningTokens: r.int(4),
                    cachedInputTokens: r.int(5), estimatedCostUSD: r.optDouble(6)
                )
                return (vendor, r.int(1), usage)
            }
            var total = TokenUsage.zero
            var requests = 0
            var byVendor: [VendorID: TokenUsage] = [:]
            for (vendor, count, usage) in rows {
                byVendor[vendor] = usage
                total += usage
                requests += count
            }
            return UsageLedgerSummary(totalUsage: total, requestCount: requests, byVendor: byVendor)
        }
    }

    // MARK: - Agents, Providers, Tools

    public func saveAgent(_ agent: AgentProfile) async throws {
        try await database.inTransaction { db in try Self.insertAgent(agent, conflictAction: "REPLACE", on: db) }
    }
    public func listAgents() async throws -> [AgentProfile] {
        try await database.read { db in try SQLiteDatabase.queryRows("SELECT * FROM agents ORDER BY is_built_in DESC, created_at ASC;", on: db, decode: Self.decodeAgentRow) }
    }
    public func loadAgent(id: UUID) async throws -> AgentProfile? {
        try await database.read { db in try SQLiteDatabase.queryRows("SELECT * FROM agents WHERE id = ? LIMIT 1;", params: [.text(id.uuidString)], on: db, decode: Self.decodeAgentRow).first }
    }
    public func deleteAgent(id: UUID) async throws {
        try await database.inTransaction { db in try SQLiteDatabase.execute("DELETE FROM agents WHERE id = ? AND is_built_in = 0;", params: [.text(id.uuidString)], on: db) }
    }
    public func saveProviderConfig(_ config: ProviderConfig) async throws {
        try await database.inTransaction { db in try Self.insertProvider(config, conflictAction: "REPLACE", on: db) }
    }

    public func listProviderConfigs() async throws -> [ProviderConfig] {
        try await database.read { db in
            let rows = try SQLiteDatabase.queryRows("SELECT * FROM provider_configs;", on: db, decode: Self.decodeProviderRow)
            let map = Dictionary(uniqueKeysWithValues: rows.map { ($0.vendor, $0) })
            return VendorID.allCases.map { map[$0] ?? ProviderConfig(vendor: $0) }
        }
    }

    public func saveToolSetting(_ item: ToolSettingItem) async throws {
        try await database.inTransaction { db in try Self.insertTool(item, conflictAction: "REPLACE", on: db) }
    }

    public func listToolSettings() async throws -> [ToolSettingItem] {
        try await database.read { db in
            try SQLiteDatabase.queryRows("SELECT * FROM tool_settings ORDER BY category ASC, tool_id ASC;", on: db, decode: Self.decodeToolRow)
        }
    }

    // MARK: - Automations

    public func saveAutomationJob(_ job: AutomationJob) async throws {
        try await database.inTransaction { db in
            let sql = """
            INSERT OR REPLACE INTO automation_jobs (
                id, name, prompt, agent_id, vendor, model_id, thinking_level,
                workspace_path, schedule_json, is_enabled, last_run_at, next_run_at,
                last_status, last_conversation_id, last_error, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            try SQLiteDatabase.execute(sql, params: [
                .text(job.id.uuidString), .text(job.name), .text(job.prompt), .text(job.agentID.uuidString),
                .text(job.vendor.rawValue), .text(job.modelID), .text(job.thinkingLevel.rawValue),
                .text(job.workspacePath), .text(try SQLiteDatabase.encodeJSON(job.schedule)), .bool(job.isEnabled),
                .optionalDate(job.lastRunAt), .optionalDate(job.nextRunAt), .optionalText(job.lastStatus?.rawValue),
                .optionalText(job.lastConversationID?.uuidString), .optionalText(job.lastError),
                .date(job.createdAt), .date(job.updatedAt),
            ], on: db)
        }
    }

    public func listAutomationJobs() async throws -> [AutomationJob] {
        try await database.read { db in
            try SQLiteDatabase.queryRows("SELECT * FROM automation_jobs ORDER BY created_at DESC;", on: db, decode: Self.decodeAutomationJobRow)
        }
    }

    public func deleteAutomationJob(id: UUID) async throws {
        try await database.inTransaction { db in
            try SQLiteDatabase.execute("DELETE FROM automation_jobs WHERE id = ?;", params: [.text(id.uuidString)], on: db)
        }
    }

    public func recordAutomationRun(_ run: AutomationRunLog, nextRunAt: Date? = nil, errorMessage: String? = nil) async throws {
        try await database.inTransaction { db in
            let runSQL = """
            INSERT OR REPLACE INTO automation_runs (
                id, job_id, conversation_id, started_at, finished_at, status, summary, tokens_used
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
            """
            try SQLiteDatabase.execute(runSQL, params: [
                .text(run.id.uuidString), .text(run.jobID.uuidString), .optionalText(run.conversationID?.uuidString),
                .date(run.startedAt), .optionalDate(run.finishedAt), .text(run.status.rawValue),
                .text(run.summary), .int(run.tokensUsed),
            ], on: db)

            let jobSQL = """
            UPDATE automation_jobs
            SET last_run_at = ?, next_run_at = COALESCE(?, next_run_at), last_status = ?,
                last_conversation_id = COALESCE(?, last_conversation_id), last_error = ?, updated_at = ?
            WHERE id = ?;
            """
            try SQLiteDatabase.execute(jobSQL, params: [
                .date(run.startedAt), .optionalDate(nextRunAt), .text(run.status.rawValue),
                .optionalText(run.conversationID?.uuidString), .optionalText(errorMessage),
                .date(Date()), .text(run.jobID.uuidString),
            ], on: db)
        }
    }

    public func listAutomationRuns(jobID: UUID? = nil, limit: Int = 50) async throws -> [AutomationRunLog] {
        try await database.read { db in
            if let jobID {
                return try SQLiteDatabase.queryRows("SELECT * FROM automation_runs WHERE job_id = ? ORDER BY started_at DESC LIMIT ?;", params: [.text(jobID.uuidString), .int(max(1, limit))], on: db, decode: Self.decodeAutomationRunRow)
            }
            return try SQLiteDatabase.queryRows("SELECT * FROM automation_runs ORDER BY started_at DESC LIMIT ?;", params: [.int(max(1, limit))], on: db, decode: Self.decodeAutomationRunRow)
        }
    }

    // MARK: - Private Row Helpers

    private nonisolated static func insertAgent(_ agent: AgentProfile, conflictAction: String, on db: OpaquePointer) throws {
        let sql = """
        INSERT OR \(conflictAction) INTO agents (
            id, name, summary, system_prompt, default_vendor, default_model_id,
            default_thinking_level, enabled_tool_ids_json, max_tool_iterations,
            compaction_threshold_ratio, is_built_in, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        try SQLiteDatabase.execute(sql, params: [
            .text(agent.id.uuidString), .text(agent.name), .text(agent.summary), .text(agent.systemPrompt),
            .text(agent.defaultVendor.rawValue), .text(agent.defaultModelID), .text(agent.defaultThinkingLevel.rawValue),
            .text(try SQLiteDatabase.encodeJSON(Array(agent.enabledToolIDs).sorted())), .int(agent.maxToolIterations),
            .double(agent.compactionThresholdRatio), .bool(agent.isBuiltIn), .date(agent.createdAt), .date(agent.updatedAt),
        ], on: db)
    }

    private nonisolated static func insertProvider(_ config: ProviderConfig, conflictAction: String, on db: OpaquePointer) throws {
        let sql = "INSERT OR \(conflictAction) INTO provider_configs (vendor, base_url, auth_preference, custom_model_ids_json, is_enabled) VALUES (?, ?, ?, ?, ?);"
        try SQLiteDatabase.execute(sql, params: [
            .text(config.vendor.rawValue), .text(config.baseURL), .text(config.authPreference.rawValue),
            .text(try SQLiteDatabase.encodeJSON(config.customModelIDs)), .bool(config.isEnabled),
        ], on: db)
    }

    private nonisolated static func insertTool(_ item: ToolSettingItem, conflictAction: String, on db: OpaquePointer) throws {
        let sql = "INSERT OR \(conflictAction) INTO tool_settings (tool_id, display_name, description, category, is_enabled, parameters_json) VALUES (?, ?, ?, ?, ?, ?);"
        try SQLiteDatabase.execute(sql, params: [
            .text(item.toolID), .text(item.displayName), .text(item.description), .text(item.category.rawValue),
            .bool(item.isEnabled), .text(try SQLiteDatabase.encodeJSON(item.parameters)),
        ], on: db)
    }

    private nonisolated static func decodeStrictJSON<T: Decodable>(_ type: T.Type, from text: String?, table: String, column: String) throws -> T {
        guard let text else {
            logger.error("Missing required JSON in \(table, privacy: .public).\(column, privacy: .public)")
            throw HarnessStoreError.corruptRowData(table: table, column: column, detail: "missing JSON value")
        }
        do {
            return try SQLiteDatabase.decodeJSONThrowing(type, from: text)
        } catch {
            logger.error("Corrupt JSON in \(table, privacy: .public).\(column, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw HarnessStoreError.corruptRowData(table: table, column: column, detail: error.localizedDescription)
        }
    }

    private nonisolated static func decodeLenientJSON<T: Decodable>(_ type: T.Type, from text: String?, table: String, column: String) -> T? {
        guard let text else { return nil }
        do {
            return try SQLiteDatabase.decodeJSONThrowing(type, from: text)
        } catch {
            logger.warning("Corrupt JSON in \(table, privacy: .public).\(column, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private nonisolated static func decodeEnum<E: RawRepresentable>(_ type: E.Type, raw: String?, table: String, column: String, fallback: E? = nil) -> E? where E.RawValue == String {
        guard let raw else {
            if fallback == nil { logger.warning("Missing enum value in \(table, privacy: .public).\(column, privacy: .public)") }
            return fallback
        }
        if let value = E(rawValue: raw) { return value }
        logger.warning("Unknown enum '\(raw, privacy: .public)' in \(table, privacy: .public).\(column, privacy: .public)")
        return fallback
    }

    private nonisolated static func decodeConversationRow(_ stmt: OpaquePointer) -> Conversation? {
        let r = SQLiteDatabase.Row(stmt)
        guard let id = r.uuid(0), let title = r.text(1), let workspace = r.text(3),
              let agentID = r.uuid(4), let modelID = r.text(6) else {
            logger.error("Skipping corrupt conversation row with missing required columns"); return nil
        }
        guard let vendor = decodeEnum(VendorID.self, raw: r.text(5), table: "conversations", column: "vendor"),
              let thinking = decodeEnum(ThinkingLevel.self, raw: r.text(7), table: "conversations", column: "thinking_level", fallback: .medium) else { return nil }
        let usage = TokenUsage(inputTokens: r.int(10), outputTokens: r.int(11), reasoningTokens: r.int(12), cachedInputTokens: r.int(13), estimatedCostUSD: r.optDouble(14))
        return Conversation(
            id: id, title: title, isTitleAutoGenerated: r.bool(2), workspacePath: workspace, agentID: agentID,
            vendor: vendor, modelID: modelID, thinkingLevel: thinking, compactedSummary: r.text(8),
            compactedMessageCount: r.int(9), totalUsage: usage, createdAt: r.date(15), updatedAt: r.date(16)
        )
    }

    private nonisolated static func decodeMessageRow(_ stmt: OpaquePointer) throws -> ChatMessage? {
        let r = SQLiteDatabase.Row(stmt)
        guard let id = r.uuid(0), let convID = r.uuid(1), let content = r.text(4) else {
            logger.error("Skipping corrupt message row with missing required columns"); return nil
        }
        guard let role = decodeEnum(MessageRole.self, raw: r.text(3), table: "messages", column: "role") else { return nil }
        let toolCalls = try decodeStrictJSON([ToolCallRecord].self, from: r.text(6), table: "messages", column: "tool_calls_json")
        let usage = decodeLenientJSON(TokenUsage.self, from: r.text(9), table: "messages", column: "usage_json")
        return ChatMessage(
            id: id, conversationID: convID, sequence: r.int(2), role: role, content: content,
            reasoningContent: r.text(5), toolCalls: toolCalls, toolCallID: r.text(7), toolName: r.text(8),
            usage: usage, isCompacted: r.bool(10), createdAt: r.date(11),
            responseModelID: r.text(12), durationMs: r.optInt(13)
        )
    }

    private nonisolated static func decodeAgentRow(_ stmt: OpaquePointer) -> AgentProfile? {
        let r = SQLiteDatabase.Row(stmt)
        guard let id = r.uuid(0), let name = r.text(1), let summary = r.text(2),
              let prompt = r.text(3), let modelID = r.text(5) else {
            logger.error("Skipping corrupt agent row with missing required columns"); return nil
        }
        guard let vendor = decodeEnum(VendorID.self, raw: r.text(4), table: "agents", column: "default_vendor"),
              let thinking = decodeEnum(ThinkingLevel.self, raw: r.text(6), table: "agents", column: "default_thinking_level", fallback: .medium) else { return nil }
        let toolIDs = decodeLenientJSON([String].self, from: r.text(7), table: "agents", column: "enabled_tool_ids_json") ?? []
        return AgentProfile(
            id: id, name: name, summary: summary, systemPrompt: prompt, defaultVendor: vendor,
            defaultModelID: modelID, defaultThinkingLevel: thinking, enabledToolIDs: Set(toolIDs),
            maxToolIterations: r.int(8), compactionThresholdRatio: r.double(9),
            isBuiltIn: r.bool(10), createdAt: r.date(11), updatedAt: r.date(12)
        )
    }

    private nonisolated static func decodeProviderRow(_ stmt: OpaquePointer) -> ProviderConfig? {
        let r = SQLiteDatabase.Row(stmt)
        guard let baseURL = r.text(1) else {
            logger.error("Skipping corrupt provider_configs row with missing base_url"); return nil
        }
        guard let vendor = decodeEnum(VendorID.self, raw: r.text(0), table: "provider_configs", column: "vendor"),
              let pref = decodeEnum(AuthSourcePreference.self, raw: r.text(2), table: "provider_configs", column: "auth_preference", fallback: .auto) else { return nil }
        let customModels = decodeLenientJSON([String].self, from: r.text(3), table: "provider_configs", column: "custom_model_ids_json") ?? []
        return ProviderConfig(vendor: vendor, baseURL: baseURL, authPreference: pref, customModelIDs: customModels, isEnabled: r.bool(4))
    }

    private nonisolated static func decodeToolRow(_ stmt: OpaquePointer) -> ToolSettingItem? {
        let r = SQLiteDatabase.Row(stmt)
        guard let toolID = r.text(0), let displayName = r.text(1), let desc = r.text(2) else {
            logger.error("Skipping corrupt tool_settings row with missing required columns"); return nil
        }
        guard let category = decodeEnum(ToolCategory.self, raw: r.text(3), table: "tool_settings", column: "category") else { return nil }
        let params = decodeLenientJSON([String: String].self, from: r.text(5), table: "tool_settings", column: "parameters_json") ?? [:]
        return ToolSettingItem(toolID: toolID, displayName: displayName, description: desc, category: category, isEnabled: r.bool(4), parameters: params)
    }

    private nonisolated static func decodeAutomationJobRow(_ stmt: OpaquePointer) throws -> AutomationJob? {
        let r = SQLiteDatabase.Row(stmt)
        guard let id = r.uuid(0), let name = r.text(1), let prompt = r.text(2),
              let agentID = r.uuid(3), let modelID = r.text(5), let workspace = r.text(7) else {
            logger.error("Skipping corrupt automation_jobs row with missing required columns"); return nil
        }
        guard let vendor = decodeEnum(VendorID.self, raw: r.text(4), table: "automation_jobs", column: "vendor"),
              let thinking = decodeEnum(ThinkingLevel.self, raw: r.text(6), table: "automation_jobs", column: "thinking_level", fallback: .medium) else { return nil }
        let schedule = try decodeStrictJSON(AutomationSchedule.self, from: r.text(8), table: "automation_jobs", column: "schedule_json")
        let lastStatus = r.text(12).flatMap { decodeEnum(AutomationRunStatus.self, raw: $0, table: "automation_jobs", column: "last_status") }
        return AutomationJob(
            id: id, name: name, prompt: prompt, agentID: agentID, vendor: vendor, modelID: modelID,
            thinkingLevel: thinking, workspacePath: workspace, schedule: schedule, isEnabled: r.bool(9),
            lastRunAt: r.optDate(10), nextRunAt: r.optDate(11), lastStatus: lastStatus,
            lastConversationID: r.uuid(13), lastError: r.text(14), createdAt: r.date(15), updatedAt: r.date(16)
        )
    }

    private nonisolated static func decodeAutomationRunRow(_ stmt: OpaquePointer) -> AutomationRunLog? {
        let r = SQLiteDatabase.Row(stmt)
        guard let id = r.uuid(0), let jobID = r.uuid(1), let summary = r.text(6) else {
            logger.error("Skipping corrupt automation_runs row with missing required columns"); return nil
        }
        guard let status = decodeEnum(AutomationRunStatus.self, raw: r.text(5), table: "automation_runs", column: "status") else { return nil }
        return AutomationRunLog(
            id: id, jobID: jobID, conversationID: r.uuid(2), startedAt: r.date(3),
            finishedAt: r.optDate(4), status: status, summary: summary, tokensUsed: r.int(7)
        )
    }
}
