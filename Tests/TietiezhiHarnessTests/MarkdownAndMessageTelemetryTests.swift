import Foundation
import SQLite3
import Testing
@testable import TietiezhiHarnessCore

@Suite("Markdown, Message Telemetry & Fork Tests")
struct MarkdownAndMessageTelemetryTests {
    @Test("MarkdownBlockParser parses GFM pipe tables, alignments, escaped pipes, and incomplete streaming tables")
    func testMarkdownGFMTableParsing() {
        let md = """
        这些是我能直接调用的工具：

        | 工具 | 用途 | 耗时 |
        | :--- | :---: | ---: |
        | `read_file` | 读取文件，支持 `start_line` \\| `end_line` | 12ms |
        | `write_file` | 写入或覆盖文件 |
        | `run_shell` | 执行 zsh 命令 | 45ms | extra |

        要跑哪个，直接说。
        """

        let blocks = MarkdownBlockParser.parse(md)
        #expect(blocks.count == 3)
        guard case .paragraph(let intro) = blocks[0] else {
            Issue.record("Expected leading paragraph")
            return
        }
        #expect(intro == "这些是我能直接调用的工具：")

        guard case .table(let headers, let alignments, let rows) = blocks[1] else {
            Issue.record("Expected GFM table block, got \(blocks[1])")
            return
        }
        #expect(headers == ["工具", "用途", "耗时"])
        #expect(alignments == [.leading, .center, .trailing])
        #expect(rows.count == 3)
        #expect(rows[0] == ["`read_file`", "读取文件，支持 `start_line` | `end_line`", "12ms"])
        #expect(rows[1] == ["`write_file`", "写入或覆盖文件", ""])
        #expect(rows[2] == ["`run_shell`", "执行 zsh 命令", "45ms"])

        guard case .paragraph(let outro) = blocks[2] else {
            Issue.record("Expected trailing paragraph")
            return
        }
        #expect(outro == "要跑哪个，直接说。")

        // Streaming partial table without delimiter row stays paragraph without crashing
        let partial = "| 工具 | 用途 |\n| read_file |"
        let partialBlocks = MarkdownBlockParser.parse(partial)
        #expect(partialBlocks == [.paragraph("| 工具 | 用途 |\n| read_file |")])
    }

    @Test("MarkdownBlockParser parses headings, fenced code blocks, nested/ordered/task lists, blockquotes, and dividers")
    func testMarkdownCodeBlocksHeadingsListsQuotesAndDividers() {
        let md = """
        # Title H1
        #### Subtitle H4

        > First quote line
        > Second quote line

        - [x] Done task
        - [ ] Pending task
          - Nested bullet

        1. First step
        2. Second step

        ---

        ```js
        const x = 42;
        ```

        ~~~swift
        let streamingUnclosed = true
        """

        let blocks = MarkdownBlockParser.parse(md)
        #expect(blocks.count == 8)
        #expect(blocks[0] == .heading(level: 1, text: "Title H1"))
        #expect(blocks[1] == .heading(level: 4, text: "Subtitle H4"))
        #expect(blocks[2] == .blockquote("First quote line\nSecond quote line"))

        guard case .list(let unorderedFlag, let uItems) = blocks[3] else {
            Issue.record("Expected unordered/task list at index 3")
            return
        }
        #expect(unorderedFlag == false)
        #expect(uItems.count == 3)
        #expect(uItems[0].isChecked == true)
        #expect(uItems[0].text == "Done task")
        #expect(uItems[1].isChecked == false)
        #expect(uItems[2].indentLevel == 1)
        #expect(uItems[2].text == "Nested bullet")

        guard case .list(let orderedFlag, let oItems) = blocks[4] else {
            Issue.record("Expected ordered list at index 4")
            return
        }
        #expect(orderedFlag == true)
        #expect(oItems.map(\.marker) == ["1.", "2."])
        #expect(blocks[5] == .divider)
        #expect(blocks[6] == .code(language: "js", code: "const x = 42;"))
        #expect(blocks[7] == .code(language: "swift", code: "let streamingUnclosed = true"))
    }

    @Test("SQLite v1 -> v2 migration preserves existing rows and persists responseModelID, durationMs, and TPS")
    func testSQLiteV1ToV2MigrationAndTelemetryRoundTrip() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tietiezhi-v1-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("legacy.sqlite")
        let convID = UUID()
        let legacyMsgID = UUID()

        // Create a raw v1 SQLite database WITHOUT response_model_id / duration_ms columns.
        var rawDB: OpaquePointer?
        #expect(sqlite3_open_v2(dbURL.path, &rawDB, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK)
        let v1BootstrapSQL = """
        CREATE TABLE conversations (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            is_title_auto_generated INTEGER NOT NULL DEFAULT 0,
            workspace_path TEXT NOT NULL,
            agent_id TEXT NOT NULL,
            vendor TEXT NOT NULL,
            model_id TEXT NOT NULL,
            thinking_level TEXT NOT NULL,
            compacted_summary TEXT,
            compacted_message_count INTEGER NOT NULL DEFAULT 0,
            total_input_tokens INTEGER NOT NULL DEFAULT 0,
            total_output_tokens INTEGER NOT NULL DEFAULT 0,
            total_reasoning_tokens INTEGER NOT NULL DEFAULT 0,
            total_cached_input_tokens INTEGER NOT NULL DEFAULT 0,
            total_estimated_cost_usd REAL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE TABLE messages (
            id TEXT PRIMARY KEY,
            conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
            sequence INTEGER NOT NULL,
            role TEXT NOT NULL,
            content TEXT NOT NULL,
            reasoning_content TEXT,
            tool_calls_json TEXT NOT NULL,
            tool_call_id TEXT,
            tool_name TEXT,
            usage_json TEXT,
            is_compacted INTEGER NOT NULL DEFAULT 0,
            created_at REAL NOT NULL,
            UNIQUE(conversation_id, sequence)
        );
        CREATE TABLE agents (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, summary TEXT NOT NULL, system_prompt TEXT NOT NULL,
            default_vendor TEXT NOT NULL, default_model_id TEXT NOT NULL, default_thinking_level TEXT NOT NULL,
            enabled_tool_ids_json TEXT NOT NULL, max_tool_iterations INTEGER NOT NULL,
            compaction_threshold_ratio REAL NOT NULL, is_built_in INTEGER NOT NULL DEFAULT 0,
            created_at REAL NOT NULL, updated_at REAL NOT NULL
        );
        CREATE TABLE provider_configs (
            vendor TEXT PRIMARY KEY, base_url TEXT NOT NULL, auth_preference TEXT NOT NULL,
            custom_model_ids_json TEXT NOT NULL, is_enabled INTEGER NOT NULL DEFAULT 1
        );
        CREATE TABLE tool_settings (
            tool_id TEXT PRIMARY KEY, display_name TEXT NOT NULL, description TEXT NOT NULL,
            category TEXT NOT NULL, is_enabled INTEGER NOT NULL DEFAULT 1, parameters_json TEXT NOT NULL
        );
        CREATE TABLE automation_jobs (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, prompt TEXT NOT NULL, agent_id TEXT NOT NULL,
            vendor TEXT NOT NULL, model_id TEXT NOT NULL, thinking_level TEXT NOT NULL,
            workspace_path TEXT NOT NULL, schedule_json TEXT NOT NULL, is_enabled INTEGER NOT NULL DEFAULT 1,
            last_run_at REAL, next_run_at REAL, last_status TEXT, last_conversation_id TEXT,
            last_error TEXT, created_at REAL NOT NULL, updated_at REAL NOT NULL
        );
        CREATE TABLE automation_runs (
            id TEXT PRIMARY KEY, job_id TEXT NOT NULL REFERENCES automation_jobs(id) ON DELETE CASCADE,
            conversation_id TEXT, status TEXT NOT NULL, summary TEXT NOT NULL,
            started_at REAL NOT NULL, finished_at REAL
        );
        CREATE TABLE usage_ledger (
            id TEXT PRIMARY KEY, conversation_id TEXT, vendor TEXT NOT NULL, model_id TEXT NOT NULL,
            input_tokens INTEGER NOT NULL, output_tokens INTEGER NOT NULL,
            reasoning_tokens INTEGER NOT NULL, cached_input_tokens INTEGER NOT NULL,
            estimated_cost_usd REAL, created_at REAL NOT NULL
        );
        INSERT INTO conversations VALUES (
            '\(convID.uuidString)', 'Legacy Thread', 0, '/tmp/ws', '\(AgentProfile.defaultDeveloperID.uuidString)',
            'magpie', 'group/deepseek-v4.1-flash', 'medium', NULL, 0, 0, 0, 0, 0, NULL, 1700000000, 1700000000
        );
        INSERT INTO messages VALUES (
            '\(legacyMsgID.uuidString)', '\(convID.uuidString)', 1, 'user', 'hello from v1',
            NULL, '[]', NULL, NULL, NULL, 0, 1700000001
        );
        PRAGMA user_version = 1;
        """
        if let db = rawDB {
            try SQLiteDatabase.executeRaw(v1BootstrapSQL, on: db)
            sqlite3_close_v2(db)
        }

        // Open with HarnessStore — triggers v1 -> v2 migration
        let store = try await HarnessStore.open(url: dbURL)
        let afterMigration = try await store.listMessages(conversationID: convID)
        #expect(afterMigration.count == 1)
        #expect(afterMigration[0].content == "hello from v1")
        #expect(afterMigration[0].responseModelID == nil)
        #expect(afterMigration[0].durationMs == nil)

        // Append v2 assistant message with full telemetry
        let assistantMsg = ChatMessage(
            conversationID: convID,
            role: .assistant,
            content: "Migrated reply",
            usage: TokenUsage(inputTokens: 800, outputTokens: 200, reasoningTokens: 40, cachedInputTokens: 100),
            responseModelID: "deepseek-v4.1-flash",
            durationMs: 2500
        )
        _ = try await store.appendMessage(assistantMsg)

        let reloaded = try await store.listMessages(conversationID: convID)
        #expect(reloaded.count == 2)
        #expect(reloaded[1].responseModelID == "deepseek-v4.1-flash")
        #expect(reloaded[1].durationMs == 2500)
        #expect(reloaded[1].tokensPerSecond == 80.0)
    }

    @Test("HarnessStore.forkConversation clones message prefix, telemetry, and summed usage without mutating source")
    func testForkConversationClonesPrefixAndPreservesTelemetry() async throws {
        let store = try await HarnessStore.open(url: nil)
        let source = try await store.createConversation(
            title: "Original Chat",
            workspacePath: "/tmp/fork-ws",
            vendor: .magpie,
            modelID: "group/deepseek-v4.1-flash",
            thinkingLevel: .high
        )

        let m1 = try await store.appendMessage(ChatMessage(conversationID: source.id, role: .user, content: "Q1"))
        let m2 = try await store.appendMessage(ChatMessage(
            conversationID: source.id,
            role: .assistant,
            content: "A1",
            usage: TokenUsage(inputTokens: 100, outputTokens: 50),
            responseModelID: "deepseek-v4.1-flash",
            durationMs: 1000
        ))
        let m3 = try await store.appendMessage(ChatMessage(conversationID: source.id, role: .user, content: "Q2"))
        _ = try await store.appendMessage(ChatMessage(
            conversationID: source.id,
            role: .assistant,
            content: "A2",
            usage: TokenUsage(inputTokens: 300, outputTokens: 120),
            responseModelID: "deepseek-v4.1-flash",
            durationMs: 2000
        ))

        // Fork at Assistant 1 (m2) -> should clone [Q1, A1]
        let forkedAtAssistant = try await store.forkConversation(
            sourceConversationID: source.id,
            upToMessageID: m2.id
        )
        #expect(forkedAtAssistant.id != source.id)
        #expect(forkedAtAssistant.title == "Original Chat (Fork)")
        #expect(forkedAtAssistant.vendor == .magpie)
        #expect(forkedAtAssistant.totalUsage.inputTokens == 100)
        #expect(forkedAtAssistant.totalUsage.outputTokens == 50)

        let forkedMessages = try await store.listMessages(conversationID: forkedAtAssistant.id)
        #expect(forkedMessages.count == 2)
        #expect(forkedMessages.map(\.content) == ["Q1", "A1"])
        #expect(forkedMessages[0].id != m1.id)
        #expect(forkedMessages[1].id != m2.id)
        #expect(forkedMessages[1].responseModelID == "deepseek-v4.1-flash")
        #expect(forkedMessages[1].durationMs == 1000)

        // Fork at User 2 (m3) -> should clone [Q1, A1, Q2]
        let forkedAtUser = try await store.forkConversation(
            sourceConversationID: source.id,
            upToMessageID: m3.id
        )
        let userForkMsgs = try await store.listMessages(conversationID: forkedAtUser.id)
        #expect(userForkMsgs.map(\.content) == ["Q1", "A1", "Q2"])

        // Source conversation remains completely intact
        let sourceMessages = try await store.listMessages(conversationID: source.id)
        #expect(sourceMessages.count == 4)
    }

    @Test("SSEEventParser emits responseModel across OpenAI Chat, OpenAI Responses, Anthropic, and Gemini")
    func testSSEParserEmitsResponseModelAcrossAllProtocols() throws {
        let model = ModelCatalog.defaultModel(for: .openai)

        // 1. OpenAI Chat Completions (deduplicated across chunks)
        var openAIChat = SSEEventParser(wireProtocol: .openAIChatCompletions, model: model)
        let chatEvents1 = try openAIChat.parseFrame(
            eventName: nil,
            dataPayload: #"{"id":"c1","model":"deepseek-v4.1-flash","choices":[{"delta":{"content":"Hi"}}]}"#
        )
        let chatEvents2 = try openAIChat.parseFrame(
            eventName: nil,
            dataPayload: #"{"id":"c1","model":"deepseek-v4.1-flash","choices":[{"delta":{"content":"!"}}]}"#
        )
        #expect(chatEvents1.contains(.responseModel("deepseek-v4.1-flash")))
        #expect(!chatEvents2.contains(.responseModel("deepseek-v4.1-flash")))

        // 2. OpenAI Responses API
        var openAIResp = SSEEventParser(wireProtocol: .openAIResponses, model: model)
        let respEvents = try openAIResp.parseFrame(
            eventName: "response.created",
            dataPayload: #"{"type":"response.created","response":{"id":"r1","model":"gpt-5.4-2026-03-01"}}"#
        )
        #expect(respEvents.contains(.responseModel("gpt-5.4-2026-03-01")))

        // 3. Anthropic Messages API
        var anthropic = SSEEventParser(wireProtocol: .anthropicMessages, model: ModelCatalog.defaultModel(for: .anthropic))
        let antEvents = try anthropic.parseFrame(
            eventName: "message_start",
            dataPayload: #"{"type":"message_start","message":{"id":"m1","model":"claude-sonnet-4-6-20260201","usage":{"input_tokens":10}}}"#
        )
        #expect(antEvents.contains(.responseModel("claude-sonnet-4-6-20260201")))

        // 4. Gemini GenerateContent API
        var gemini = SSEEventParser(wireProtocol: .geminiGenerateContent, model: ModelCatalog.defaultModel(for: .googleGemini))
        let gemEvents = try gemini.parseFrame(
            eventName: nil,
            dataPayload: #"{"modelVersion":"gemini-2.5-pro-preview","candidates":[{"content":{"parts":[{"text":"ok"}]}}]}"#
        )
        #expect(gemEvents.contains(.responseModel("gemini-2.5-pro-preview")))
    }

    @Test("ChatMessage computes tokensPerSecond from first token (TTFT) to completion with legacy fallbacks")
    func testTTFTAndFirstTokenToEndTokensPerSecond() {
        let convID = UUID()

        // 1. Standard streaming: TTFT = 1000ms, total = 3000ms
        //    - excludeFirstToken: decode = 2000ms, 100 tok / 2s = 50.0 t/s
        //    - totalDuration: total = 3000ms, 100 tok / 3s = 33.333... t/s
        let streamed = ChatMessage(
            conversationID: convID,
            role: .assistant,
            content: "Hello",
            usage: TokenUsage(inputTokens: 500, outputTokens: 100),
            durationMs: 3000,
            firstTokenMs: 1000
        )
        #expect(streamed.generationDurationMs == 2000)
        #expect(streamed.tokensPerSecond == 50.0)
        #expect(streamed.tokensPerSecond(mode: .excludeFirstToken) == 50.0)
        #expect(abs((streamed.tokensPerSecond(mode: .totalDuration) ?? 0) - (100.0 / 3.0)) < 0.001)

        // 2. Legacy row without firstTokenMs: both modes fall back to full durationMs
        let legacy = ChatMessage(
            conversationID: convID,
            role: .assistant,
            content: "Legacy",
            usage: TokenUsage(inputTokens: 500, outputTokens: 200),
            durationMs: 2500,
            firstTokenMs: nil
        )
        #expect(legacy.generationDurationMs == 2500)
        #expect(legacy.tokensPerSecond == 80.0)
        #expect(legacy.tokensPerSecond(mode: .totalDuration) == 80.0)

        // 3. Single-chunk instant finish (firstTokenMs == durationMs): falls back safely without div-by-zero
        let singleChunk = ChatMessage(
            conversationID: convID,
            role: .assistant,
            content: "OK",
            usage: TokenUsage(inputTokens: 100, outputTokens: 50),
            durationMs: 500,
            firstTokenMs: 500
        )
        #expect(singleChunk.generationDurationMs == 500)
        #expect(singleChunk.tokensPerSecond == 100.0)
    }

    @Test("SQLite v4 migration persists firstTokenMs, preserves it across fork, and migrates legacy brand typo to 铁铁汁")
    func testSQLiteV4FirstTokenMsForkAndBrandMigration() async throws {
        // Verify built-in presets use 铁铁汁 and never 贴贴纸
        for preset in AgentProfile.builtInPresets {
            #expect(!preset.summary.contains("贴贴纸"))
            #expect(!preset.systemPrompt.contains("贴贴纸"))
            #expect(preset.systemPrompt.contains("铁铁汁"))
        }
        #expect(AgentAvatarPreset.tietiezhi.displayName == "铁铁汁章鱼")

        // Create a temporary DB, inject legacy 贴贴纸 text on built-in agent & custom agent, then reopen
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tietiezhi-v4-ttft-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dbURL = tempDir.appendingPathComponent("v4.sqlite")

        let initialStore = try await HarnessStore.open(url: dbURL)
        let customAgent = AgentProfile(
            name: "CustomNote",
            summary: "自定义贴贴纸备注",
            systemPrompt: "保留用户自定义贴贴纸提示词",
            enabledToolIDs: ["file_read"],
            isBuiltIn: false
        )
        try await initialStore.saveAgent(customAgent)
        try await initialStore.database.inTransaction { db in
            try SQLiteDatabase.execute(
                "UPDATE agents SET summary = '贴贴纸默认全能助手', system_prompt = '你是 Tietiezhi（贴贴纸），Tietiezhi Harness 的默认全能智能体。' WHERE id = ?;",
                params: [.text(AgentProfile.tietiezhiID.uuidString)],
                on: db
            )
            try SQLiteDatabase.execute(
                "UPDATE agents SET system_prompt = '你是 Tietiezhi Harness 的 Builder（工程构建）智能体。' WHERE id = ?;",
                params: [.text(AgentProfile.defaultDeveloperID.uuidString)],
                on: db
            )
        }

        // Re-open to trigger seedDefaults() brand migration
        let migratedStore = try await HarnessStore.open(url: dbURL)
        let tietiezhi = try await migratedStore.loadAgent(id: AgentProfile.tietiezhiID)
        #expect(tietiezhi?.summary.contains("铁铁汁") == true)
        #expect(tietiezhi?.systemPrompt.contains("铁铁汁") == true)
        #expect(tietiezhi?.systemPrompt.contains("贴贴纸") == false)

        let builder = try await migratedStore.loadAgent(id: AgentProfile.defaultDeveloperID)
        #expect(builder?.systemPrompt.contains("Tietiezhi Harness（铁铁汁）的 Builder") == true)

        // Custom user agent remains untouched
        let loadedCustom = try await migratedStore.loadAgent(id: customAgent.id)
        #expect(loadedCustom?.systemPrompt == "保留用户自定义贴贴纸提示词")

        // Round-trip firstTokenMs through appendMessage, listMessages, and forkConversation
        let conv = try await migratedStore.createConversation(
            title: "TTFT Thread",
            workspacePath: tempDir.path,
            vendor: .openai,
            modelID: "gpt-5.4"
        )
        let msg = try await migratedStore.appendMessage(ChatMessage(
            conversationID: conv.id,
            role: .assistant,
            content: "Streamed answer",
            usage: TokenUsage(inputTokens: 400, outputTokens: 120),
            responseModelID: "gpt-5.4",
            durationMs: 3200,
            firstTokenMs: 1200
        ))
        let listed = try await migratedStore.listMessages(conversationID: conv.id)
        #expect(listed.count == 1)
        #expect(listed[0].firstTokenMs == 1200)
        #expect(listed[0].generationDurationMs == 2000)
        #expect(listed[0].tokensPerSecond == 60.0)

        let forked = try await migratedStore.forkConversation(sourceConversationID: conv.id, upToMessageID: msg.id)
        let forkedMsgs = try await migratedStore.listMessages(conversationID: forked.id)
        #expect(forkedMsgs.count == 1)
        #expect(forkedMsgs[0].firstTokenMs == 1200)
        #expect(forkedMsgs[0].tokensPerSecond == 60.0)
    }

    @Test("AgentRunner captures firstTokenMs during delayed streaming")
    func testAgentRunnerRecordsFirstTokenMsDuringStreaming() async throws {
        let store = try await HarnessStore.open(url: nil)
        let conv = try await store.createConversation(
            title: "TTFT Runner Test",
            workspacePath: FileManager.default.temporaryDirectory.path,
            vendor: .openai,
            modelID: "gpt-5.4"
        )
        let mockClient = MockLLMClient(responses: [
            MockLLMResponse.text(
                "Streaming reply from Tietiezhi",
                usage: TokenUsage(inputTokens: 120, outputTokens: 40),
                delayNanoseconds: 25_000_000
            )
        ])
        let isolatedCreds = CredentialDiscoveryService(
            homeDirectory: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)"),
            environment: [:],
            keychain: MockKeychainStorage(initial: [.openai: "sk-test-1234"]),
            externalKeychainReader: MockExternalKeychainReader()
        )
        let runner = AgentRunner(
            store: store,
            llmClient: mockClient,
            credentialService: isolatedCreds,
            toolRegistry: ToolRegistry(tools: [])
        )

        let outcome = await runner.runPromptAndAwait(conversationID: conv.id, userText: "你好")
        #expect(outcome.status == .succeeded)

        let messages = try await store.listMessages(conversationID: conv.id)
        let assistant = messages.last(where: { $0.role == .assistant })
        #expect(assistant != nil)
        #expect((assistant?.firstTokenMs ?? 0) >= 1)
        #expect((assistant?.durationMs ?? 0) >= (assistant?.firstTokenMs ?? 0))
        #expect(assistant?.tokensPerSecond != nil)
    }
}
