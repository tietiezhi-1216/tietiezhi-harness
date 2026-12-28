import Foundation
import SQLite3
import Testing
@testable import TietiezhiHarnessCore

private actor ConcurrentStreamTracker: LLMClientProtocol {
    private var activeCountByConv: [UUID: Int] = [:]
    private var maxObservedConcurrent = 0
    private var callCount = 0

    nonisolated func streamChat(_ request: LLMRequest) -> AsyncThrowingStream<LLMStreamEvent, Error> {
        let convID = request.messages.last?.conversationID ?? UUID()
        let isTitleRequest = request.systemPrompt?.contains("只输出最终标题文本") == true
        let prompt = request.messages.last?.content ?? ""

        return AsyncThrowingStream { continuation in
            let task = Task {
                if !isTitleRequest {
                    await self.enterStream(conversationID: convID)
                }
                defer {
                    if !isTitleRequest {
                        Task { await self.exitStream(conversationID: convID) }
                    }
                }
                do {
                    try await Task.sleep(nanoseconds: isTitleRequest ? 5_000_000 : 80_000_000)
                } catch {
                    continuation.finish(throwing: CancellationError())
                    return
                }
                if Task.isCancelled {
                    continuation.finish(throwing: CancellationError())
                    return
                }
                let text = isTitleRequest ? "并发标题" : "Winner: \(prompt)"
                continuation.yield(.textDelta(text))
                continuation.yield(.usage(TokenUsage(inputTokens: 10, outputTokens: 5)))
                continuation.yield(.completed(finishReason: "stop"))
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func enterStream(conversationID: UUID) {
        callCount += 1
        let next = (activeCountByConv[conversationID] ?? 0) + 1
        activeCountByConv[conversationID] = next
        if next > maxObservedConcurrent {
            maxObservedConcurrent = next
        }
    }

    private func exitStream(conversationID: UUID) {
        let current = activeCountByConv[conversationID] ?? 0
        activeCountByConv[conversationID] = max(0, current - 1)
    }

    func stats() -> (maxConcurrent: Int, totalCalls: Int) {
        (maxObservedConcurrent, callCount)
    }
}

@Suite("Gate 2 Challenger Regression Tests")
struct ChallengerRegressionTests {
    private func makeIsolatedCredentials(openAIKey: String = "sk-challenger-12345") -> CredentialDiscoveryService {
        CredentialDiscoveryService(
            homeDirectory: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)"),
            environment: [:],
            keychain: MockKeychainStorage(initial: [.openai: openAIKey]),
            externalKeychainReader: MockExternalKeychainReader()
        )
    }

    // MARK: - 1. AgentRunner Rapid Cancel+Resend & Mid-Tool Cancel

    @Test("AgentRunner rapid concurrent sendMessage/cancelRun bursts never leave orphaned runs")
    func testAgentRunnerRapidBurstNoOrphanedRuns() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-burst")
        defer { fixture.cleanup() }
        let store = try await HarnessStore.open(url: fixture.fileURL("burst.sqlite"))
        let tracker = ConcurrentStreamTracker()
        let runner = AgentRunner(
            store: store,
            llmClient: tracker,
            credentialService: makeIsolatedCredentials(),
            toolRegistry: ToolRegistry(tools: [])
        )

        let conv = try await store.createConversation(
            title: "Burst",
            workspacePath: fixture.path,
            vendor: .openai,
            modelID: "gpt-5.4"
        )

        await withTaskGroup(of: Void.self) { group in
            for idx in 0..<4 {
                group.addTask {
                    try? await Task.sleep(nanoseconds: UInt64(idx) * 8_000_000)
                    await runner.sendMessage(conversationID: conv.id, userText: "Burst-\(idx)")
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 12_000_000)
                await runner.cancelRun(conversationID: conv.id)
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 25_000_000)
                await runner.cancelRun(conversationID: conv.id)
            }
            await group.waitForAll()
        }

        let finalOutcome = await runner.runPromptAndAwait(conversationID: conv.id, userText: "Final winner")
        #expect(finalOutcome.status == .succeeded)
        #expect(finalOutcome.finalAssistantContent == "Winner: Final winner")
        #expect(await runner.isRunning(conversationID: conv.id) == false)

        let stats = await tracker.stats()
        #expect(stats.maxConcurrent == 1)

        let messages = try await store.listMessages(conversationID: conv.id)
        #expect(messages.map(\.sequence) == Array(1...messages.count))
    }

    @Test("AgentRunner mid-tool-loop cancel persists synthetic cancelled tool messages with zero dangling tool_calls")
    func testAgentRunnerMidToolCancelNoDanglingToolCalls() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-midtool-cancel")
        defer { fixture.cleanup() }
        let store = try await HarnessStore.open(url: nil)

        let llmClient = MockLLMClient(responses: [
            MockLLMResponse.toolCalls([
                (id: "call_fast_write", name: "file_write", argumentsJSON: #"{"path":"fast.txt","content":"ok"}"#),
                (id: "call_slow_shell", name: "shell_run", argumentsJSON: #"{"command":"sleep 5"}"#),
                (id: "call_skipped_after", name: "file_write", argumentsJSON: #"{"path":"never.txt","content":"no"}"#),
            ]),
        ])
        let runner = AgentRunner(
            store: store,
            llmClient: llmClient,
            credentialService: makeIsolatedCredentials(),
            toolRegistry: ToolRegistry.defaultRegistry(
                calendarService: MockCalendarService(),
                reminderService: MockReminderService(),
                notificationService: MockNotificationService()
            )
        )

        let conv = try await store.createConversation(workspacePath: fixture.path)
        let stream = await runner.events()

        let slowStarted = Task<Void, Never> {
            for await event in stream {
                if case .toolCallStarted(let cid, let call) = event,
                   cid == conv.id, call.id == "call_slow_shell" {
                    return
                }
            }
        }

        await runner.sendMessage(conversationID: conv.id, userText: "Run fast then slow tool")
        await slowStarted.value
        try await Task.sleep(nanoseconds: 30_000_000)
        await runner.cancelRun(conversationID: conv.id)

        #expect(await runner.isRunning(conversationID: conv.id) == false)

        let messages = try await store.listMessages(conversationID: conv.id)
        let assistantMsg = try #require(messages.first { $0.role == .assistant })
        #expect(assistantMsg.toolCalls.map(\.id) == ["call_fast_write", "call_slow_shell", "call_skipped_after"])

        let toolMessages = messages.filter { $0.role == .tool }
        #expect(toolMessages.count == 3)

        let fastResult = try #require(toolMessages.first { $0.toolCallID == "call_fast_write" })
        #expect(fastResult.content.contains("Wrote"))

        let slowResult = try #require(toolMessages.first { $0.toolCallID == "call_slow_shell" })
        #expect(slowResult.content == "[Command cancelled]" || slowResult.content == "[Cancelled by user]")

        let skippedResult = try #require(toolMessages.first { $0.toolCallID == "call_skipped_after" })
        #expect(skippedResult.content == "[Cancelled by user]")
        #expect(!FileManager.default.fileExists(atPath: fixture.fileURL("never.txt").path))
    }

    // MARK: - 2. Compaction <= keepRecentCount & TitleGenerator Punctuation

    @Test("ConversationCompactor compacts when uncompacted.count <= keepRecentCount without splitting tool pairs")
    func testCompactorWithFewerMessagesThanKeepRecent() async throws {
        let store = try await HarnessStore.open(url: nil)
        let conv = try await store.createConversation(workspacePath: "/tmp/ws", vendor: .ollama, modelID: "tight-comp")
        let tightModel = ModelDescriptor(
            id: "tight-comp",
            displayName: "Tight Comp",
            vendor: .ollama,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 400,
            maxOutputTokens: 128,
            supportsThinking: false,
            supportedThinkingLevels: [.off]
        )

        let hugeText = String(repeating: "Oversized context message block. ", count: 60)
        let m1 = try await store.appendMessage(ChatMessage(conversationID: conv.id, role: .user, content: "Turn1 \(hugeText)"))
        _ = try await store.appendMessage(ChatMessage(conversationID: conv.id, role: .assistant, content: "Turn2 short"))

        let compactor = ConversationCompactor()
        let msgs1 = try await store.listMessages(conversationID: conv.id, includeCompacted: false)
        #expect(msgs1.count == 2)

        let res = try await compactor.compactIfNeeded(
            conversation: conv,
            messages: msgs1,
            agent: AgentProfile.builtInPresets[0],
            model: tightModel,
            store: store,
            llmClient: nil,
            keepRecentCount: 6
        )
        #expect(res.didCompact == true)
        #expect(res.compactedCount == 1)
        #expect(res.estimatedTokensAfter < res.estimatedTokensBefore)

        let remaining = try await store.listMessages(conversationID: conv.id, includeCompacted: false)
        #expect(remaining.count == 1)
        #expect(remaining[0].id != m1.id)

        // Also test 3 messages where [1] is assistant(toolCalls) and [2] is tool result with keepRecentCount=6
        let conv2 = try await store.createConversation(workspacePath: "/tmp/ws", vendor: .ollama, modelID: "tight-comp")
        let u1 = try await store.appendMessage(ChatMessage(conversationID: conv2.id, role: .user, content: "Huge \(hugeText)"))
        let a1 = try await store.appendMessage(ChatMessage(
            conversationID: conv2.id,
            role: .assistant,
            content: "",
            toolCalls: [ToolCallRecord(id: "tc_1", name: "file_read", argumentsJSON: #"{"path":"x"}"#)]
        ))
        let t1 = try await store.appendMessage(ChatMessage(
            conversationID: conv2.id,
            role: .tool,
            content: "Tool output",
            toolCallID: "tc_1",
            toolName: "file_read"
        ))

        let msgs2 = try await store.listMessages(conversationID: conv2.id, includeCompacted: false)
        let res2 = try await compactor.compactIfNeeded(
            conversation: conv2,
            messages: msgs2,
            agent: AgentProfile.builtInPresets[0],
            model: tightModel,
            store: store,
            llmClient: nil,
            keepRecentCount: 6
        )
        #expect(res2.didCompact == true)
        #expect(res2.compactedCount == 1)
        let rem2 = try await store.listMessages(conversationID: conv2.id, includeCompacted: false)
        #expect(rem2.map(\.id) == [a1.id, t1.id])
        #expect(!rem2.contains { $0.id == u1.id })
    }

    @Test("TitleGenerator preserves closing punctuation such as ), ?, !, and 。")
    func testTitleGeneratorPreservesClosingPunctuation() {
        #expect(TitleGenerator.sanitizeTitle("Fix bug (WIP)") == "Fix bug (WIP)")
        #expect(TitleGenerator.sanitizeTitle("\"**Why does WAL lock?**\"") == "Why does WAL lock?")
        #expect(TitleGenerator.sanitizeTitle("「标题测试！」") == "标题测试！")
        #expect(TitleGenerator.sanitizeTitle("## 处理 UTF-8 截断。") == "处理 UTF-8 截断。")
    }

    // MARK: - 3. ReadFileTool UTF-8 Truncation & SearchTextTool Scope

    @Test("ReadFileTool truncates cleanly when multi-byte UTF-8 straddles maxReadBytes")
    func testReadFileMultiByteUTF8BoundaryTruncation() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-read-utf8")
        defer { fixture.cleanup() }

        // 1023 ASCII bytes + 3-byte CJK '中' (bytes 1023..1025) + trailing text -> 1024-byte slice splits '中'
        let cjkBoundaryContent = String(repeating: "a", count: 1023) + "中文边界测试" + String(repeating: "b", count: 100)
        try fixture.writeFile("cjk.txt", content: cjkBoundaryContent)

        // 1022 ASCII bytes + 4-byte emoji '🚀' (bytes 1022..1025) + trailing text
        let emojiBoundaryContent = String(repeating: "x", count: 1022) + "🚀火箭" + String(repeating: "y", count: 100)
        try fixture.writeFile("emoji.txt", content: emojiBoundaryContent)

        var settings = ToolSettingItem.builtInDefaults
        if let idx = settings.firstIndex(where: { $0.toolID == "file_read" }) {
            settings[idx].parameters["maxReadBytes"] = "1024"
        }
        let canonicalWorkspace = URL(fileURLWithPath: fixture.path).resolvingSymlinksInPath().path
        let context = ToolExecutionContext(workspacePath: canonicalWorkspace, settingsList: settings)
        let tool = ReadFileTool()

        let cjkRes = await tool.execute(argumentsJSON: #"{"path":"cjk.txt"}"#, context: context)
        #expect(!cjkRes.isError)
        #expect(cjkRes.output.contains("[Truncated at maxReadBytes=1024]"))
        #expect(cjkRes.output.contains(String(repeating: "a", count: 1023)))

        let emojiRes = await tool.execute(argumentsJSON: #"{"path":"emoji.txt"}"#, context: context)
        #expect(!emojiRes.isError)
        #expect(emojiRes.output.contains("[Truncated at maxReadBytes=1024]"))
        #expect(emojiRes.output.contains(String(repeating: "x", count: 1022)))
    }

    @Test("SearchTextTool searches .agents/.github, skips .git/.build/other hidden dirs, and caps single-file size")
    func testSearchTextHiddenAllowlistAndSingleFileSizeGuard() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-search-scope")
        defer { fixture.cleanup() }

        try fixture.writeFile(".agents/skills/arch/SKILL.md", content: "FIND_ME_TARGET in agents")
        try fixture.writeFile(".github/workflows/ci.yml", content: "FIND_ME_TARGET in github")
        try fixture.writeFile(".git/config", content: "FIND_ME_TARGET in git")
        try fixture.writeFile(".build/output.txt", content: "FIND_ME_TARGET in build")
        try fixture.writeFile(".secret_dir/notes.txt", content: "FIND_ME_TARGET in hidden")
        try fixture.writeFile("huge.txt", content: String(repeating: "Z", count: 5_000))

        var settings = ToolSettingItem.builtInDefaults
        if let idx = settings.firstIndex(where: { $0.toolID == "file_search" }) {
            settings[idx].parameters["maxReadBytes"] = "1024" // maxFileBytes = 4096
        }
        let canonicalWorkspace = URL(fileURLWithPath: fixture.path).resolvingSymlinksInPath().path
        let context = ToolExecutionContext(workspacePath: canonicalWorkspace, settingsList: settings)
        let tool = SearchTextTool()

        let dirRes = await tool.execute(argumentsJSON: #"{"query":"FIND_ME_TARGET"}"#, context: context)
        #expect(!dirRes.isError)
        #expect(dirRes.output.contains(".agents/skills/arch/SKILL.md"))
        #expect(dirRes.output.contains(".github/workflows/ci.yml"))
        #expect(!dirRes.output.contains(".git/config"))
        #expect(!dirRes.output.contains(".build/output.txt"))
        #expect(!dirRes.output.contains(".secret_dir/notes.txt"))

        let hugeRes = await tool.execute(argumentsJSON: #"{"query":"ZZZ","path":"huge.txt"}"#, context: context)
        #expect(hugeRes.isError)
        #expect(hugeRes.output.contains("exceeds maximum searchable size"))
    }

    // MARK: - 4. PTYSession Split UTF-8 & ANSITextParser Single-Line Bound

    @Test("PTYSession decodes split multi-byte UTF-8 sequences without U+FFFD corruption")
    func testPTYSessionSplitUTF8Chunks() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-pty-utf8")
        defer { fixture.cleanup() }

        let session = PTYSession(workspacePath: fixture.path, shellPath: "/bin/zsh", shellArguments: ["-f"])
        let stream = session.events()

        try session.start(cols: 120, rows: 24)
        defer { session.terminate() }

        // Python writes a multi-byte UTF-8 string across tiny 1-2 byte chunks with micro-sleeps
        // so Darwin.read observes incomplete trailing UTF-8 bytes across chunk boundaries.
        let pyCmd = """
        python3 -c 'import os, time
        payload = "中文分段🚀🎉测试结束\\n".encode("utf-8")
        for b in [payload[i:i+2] for i in range(0, len(payload), 2)]:
            os.write(1, b)
            time.sleep(0.002)
        ' ; exit 0
        """
        session.sendInput(pyCmd + "\n")

        var exited = false
        let deadline = Date().addingTimeInterval(6.0)
        while Date() < deadline {
            if !session.isRunning && session.snapshot().plainText.contains("中文分段🚀🎉测试结束") {
                exited = true
                break
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        if !exited {
            for await event in stream {
                if case .exited = event { break }
            }
        }

        let snap = session.snapshot()
        #expect(snap.plainText.contains("中文分段🚀🎉测试结束"))
        #expect(!snap.plainText.contains("\u{FFFD}"))
    }

    @Test("ANSITextParser bounds a single huge line without newlines to maxCharacters")
    func testANSITextParserSingleLongLineCap() {
        var parser = ANSITextParser(maxLines: 100, maxCharacters: 2_000)
        parser.append(String(repeating: "Q", count: 5_500))

        #expect(parser.plainLines.count == 1)
        #expect(parser.plainText.count == 2_000)
        #expect(parser.plainText == String(repeating: "Q", count: 2_000))

        // Large CSI cursor-forward cannot allocate unbounded spaces
        var parser2 = ANSITextParser(maxLines: 100, maxCharacters: 2_000)
        parser2.append("\u{1B}[999999CEND")
        #expect(parser2.plainText.count <= 2_000)
        #expect(parser2.plainText.hasSuffix("END"))
    }

    // MARK: - 5. CronParser Impossible Dates, Leap Day 2096->2104, Scheduler Overlap

    @Test("CronParser rejects impossible month/day immediately and spans 2096->2104 across non-leap 2100")
    func testCronParserImpossibleDatesAndCenturyLeapDay() throws {
        #expect(throws: CronParseError.self) { _ = try CronParser.parse("* * 31 2 *") }
        #expect(throws: CronParseError.self) { _ = try CronParser.parse("0 0 30 2 *") }
        #expect(throws: CronParseError.self) { _ = try CronParser.parse("0 0 31 4 *") }

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = try #require(utc.date(from: DateComponents(year: 2096, month: 3, day: 1, hour: 0, minute: 0)))
        let nextLeap = try CronParser.nextDate(after: start, schedule: .cron(expression: "0 0 29 2 *"), calendar: utc)
        let comps = utc.dateComponents([.year, .month, .day, .hour, .minute], from: nextLeap)
        #expect(comps.year == 2104)
        #expect(comps.month == 2)
        #expect(comps.day == 29)
        #expect(comps.hour == 0)
        #expect(comps.minute == 0)
    }

    @Test("AutomationScheduler prevents concurrent tick + triggerNow overlap and stop cancels running jobs")
    func testAutomationSchedulerConcurrentTickTriggerAndStop() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-auto-overlap")
        defer { fixture.cleanup() }
        let store = try await HarnessStore.open(url: nil)

        let llmClient = MockLLMClient { _ in
            .text("Slow result", delayNanoseconds: 300_000_000)
        }
        let runner = AgentRunner(
            store: store,
            llmClient: llmClient,
            credentialService: makeIsolatedCredentials(),
            toolRegistry: ToolRegistry(tools: [])
        )
        let scheduler = AutomationScheduler(store: store, agentRunner: runner, pollIntervalSeconds: 60)

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let job = AutomationJob(
            name: "Overlap Job",
            prompt: "Run once",
            workspacePath: fixture.path,
            schedule: .interval(seconds: 60),
            isEnabled: true,
            nextRunAt: t0.addingTimeInterval(-5)
        )
        try await store.saveAutomationJob(job)

        var triggerThrewAlreadyRunning = false
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await scheduler.tick(now: t0)
                return false
            }
            group.addTask {
                do {
                    _ = try await scheduler.triggerNow(jobID: job.id)
                    return false
                } catch is AutomationSchedulerError {
                    return true
                } catch {
                    return false
                }
            }
            for await threw in group {
                if threw { triggerThrewAlreadyRunning = true }
            }
        }

        await scheduler.awaitAllActiveJobs()
        let runs = try await store.listAutomationRuns(jobID: job.id)
        #expect(runs.count == 1)
        #expect(triggerThrewAlreadyRunning == true || runs.count == 1)

        // Verify stop() cancels active slow jobs cleanly
        let slowJob = AutomationJob(
            name: "Stop Job",
            prompt: "Cancel me",
            workspacePath: fixture.path,
            schedule: .interval(seconds: 60),
            isEnabled: true,
            nextRunAt: t0.addingTimeInterval(-5)
        )
        let verySlowClient = MockLLMClient { _ in .text("Never", delayNanoseconds: 5_000_000_000) }
        let slowRunner = AgentRunner(
            store: store,
            llmClient: verySlowClient,
            credentialService: makeIsolatedCredentials(),
            toolRegistry: ToolRegistry(tools: [])
        )
        let stopScheduler = AutomationScheduler(store: store, agentRunner: slowRunner, pollIntervalSeconds: 60)
        try await store.saveAutomationJob(slowJob)

        await stopScheduler.tick(now: t0)
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(await stopScheduler.activeJobIDs.contains(slowJob.id))
        await stopScheduler.stop()
        #expect(await stopScheduler.activeJobIDs.isEmpty)
    }

    // MARK: - 6. CredentialDiscoveryService TOML & Short Secret Preview

    @Test("CredentialDiscoveryService parses Codex config.toml sections/comments safely and redacts short secrets")
    func testCredentialDiscoveryTOMLAndShortRedaction() throws {
        // Short secrets <= 8 chars must NEVER leak trailing characters
        #expect(CredentialDiscoveryService.redactedPreview("") == "")
        #expect(CredentialDiscoveryService.redactedPreview("a") == "***")
        #expect(CredentialDiscoveryService.redactedPreview("ab") == "***")
        #expect(CredentialDiscoveryService.redactedPreview("sk-12345") == "***")
        #expect(CredentialDiscoveryService.redactedPreview("sk-1234567890") == "sk-1••••7890")

        // TOML edge cases
        let toml = """
        # Top-level decoy prefix
        base_url_backup = "https://decoy.example/v1"
        model_provider = "custom"

        [model_providers.other]
        base_url = "https://wrong-section.example/v1"

        [model_providers.custom]
        base_url = "https://proxy.example/v1" # inline comment
        """
        let parsed = CredentialDiscoveryService.parseCodexConfigBaseURL(from: toml)
        #expect(parsed == "https://proxy.example/v1")

        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-toml-creds")
        defer { fixture.cleanup() }
        try fixture.writeFile(".codex/auth.json", content: #"{"OPENAI_API_KEY":"shortkey"}"#)
        try fixture.writeFile(".codex/config.toml", content: toml)

        let service = CredentialDiscoveryService(
            homeDirectory: fixture.url,
            environment: [:],
            keychain: MockKeychainStorage(),
            externalKeychainReader: MockExternalKeychainReader()
        )
        let creds = service.discoverCredentials()
        let openAI = try #require(creds.first { $0.vendor == .openai })
        #expect(openAI.baseURLHint == "https://proxy.example/v1")
        #expect(openAI.maskedPreview == "***")
    }

    // MARK: - 7. HarnessStore corruptRowData & SQLiteDatabase.queryRows Error Propagation

    @Test("HarnessStore throws corruptRowData on malformed JSON and SQLiteDatabase.queryRows throws on step error")
    func testCorruptRowDataAndQueryRowsErrorPropagation() async throws {
        let store = try await HarnessStore.open(url: nil)
        let conv = try await store.createConversation(workspacePath: "/tmp/ws")
        let msg = try await store.appendMessage(ChatMessage(conversationID: conv.id, role: .user, content: "ok"))

        // Corrupt tool_calls_json directly in SQLite
        try await store.database.inTransaction { db in
            try SQLiteDatabase.execute(
                "UPDATE messages SET tool_calls_json = ? WHERE id = ?;",
                params: [.text("{not-valid-json"), .text(msg.id.uuidString)],
                on: db
            )
        }

        await #expect(throws: HarnessStoreError.self) {
            _ = try await store.listMessages(conversationID: conv.id)
        }

        // Corrupt schedule_json directly in SQLite
        let job = AutomationJob(name: "Corrupt Job", prompt: "hi", workspacePath: "/tmp/ws", schedule: .interval(seconds: 60))
        try await store.saveAutomationJob(job)
        try await store.database.inTransaction { db in
            try SQLiteDatabase.execute(
                "UPDATE automation_jobs SET schedule_json = ? WHERE id = ?;",
                params: [.text("{bad-schedule"), .text(job.id.uuidString)],
                on: db
            )
        }

        await #expect(throws: HarnessStoreError.self) {
            _ = try await store.listAutomationJobs()
        }

        // SQLiteDatabase.queryRows must throw SQLiteError.stepFailed when sqlite3_step fails (e.g. malformed json() at step time)
        await #expect(throws: SQLiteError.self) {
            _ = try await store.database.read { db in
                try SQLiteDatabase.queryRows("SELECT json('{malformed');", on: db) { stmt in
                    SQLiteDatabase.columnText(stmt, index: 0)
                }
            }
        }
    }
}
