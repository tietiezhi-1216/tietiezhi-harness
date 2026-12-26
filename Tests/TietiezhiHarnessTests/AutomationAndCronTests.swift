import Foundation
import Testing
@testable import TietiezhiHarnessCore

@Suite("Automation & Cron Tests")
struct AutomationAndCronTests {
    private func makeIsolatedCredentialService() -> CredentialDiscoveryService {
        CredentialDiscoveryService(
            homeDirectory: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)"),
            environment: [:],
            keychain: MockKeychainStorage(initial: [.openai: "sk-auto-test", .anthropic: "sk-ant-test"]),
            externalKeychainReader: MockExternalKeychainReader()
        )
    }

    @Test("CronParser validates 5-field expressions, schedule types, and computes nextDate strictly > now")
    func testCronParserValidAndInvalidExpressions() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!

        // 2026-06-15 10:12:30 UTC (Monday)
        let baseDate = try #require(utc.date(from: DateComponents(
            year: 2026, month: 6, day: 15, hour: 10, minute: 12, second: 30
        )))

        // Step expression */15 -> 10:15:00
        let nextStep = try CronParser.nextDate(after: baseDate, schedule: .cron(expression: "*/15 * * * *"), calendar: utc)
        #expect(nextStep > baseDate)
        #expect(utc.component(.hour, from: nextStep) == 10)
        #expect(utc.component(.minute, from: nextStep) == 15)

        // Exact weekday + time (09:30 Mon-Fri) -> next day Tuesday 2026-06-16 09:30
        let nextWeekday = try CronParser.nextDate(after: baseDate, schedule: .cron(expression: "30 9 * * 1-5"), calendar: utc)
        #expect(nextWeekday > baseDate)
        #expect(utc.component(.day, from: nextWeekday) == 16)
        #expect(utc.component(.hour, from: nextWeekday) == 9)
        #expect(utc.component(.minute, from: nextWeekday) == 30)

        // Sunday represented as 7 is normalized to 0
        let specSun = try CronParser.parse("0 8 * * 7")
        #expect(specSun.daysOfWeek == [0])

        // .interval, .daily, .weekly
        let nextInterval = try CronParser.nextDate(after: baseDate, schedule: .interval(seconds: 90), calendar: utc)
        #expect(nextInterval.timeIntervalSince(baseDate) == 90)

        let nextDaily = try CronParser.nextDate(after: baseDate, schedule: .daily(hour: 10, minute: 0), calendar: utc)
        #expect(nextDaily > baseDate)
        #expect(utc.component(.day, from: nextDaily) == 16)

        let nextWeekly = try CronParser.nextDate(after: baseDate, schedule: .weekly(weekday: 4, hour: 14, minute: 0), calendar: utc)
        #expect(nextWeekly > baseDate)
        #expect(utc.component(.weekday, from: nextWeekly) == 4)

        // Invalid cron & schedule parameters throw typed CronParseError
        #expect(throws: CronParseError.invalidFieldCount(4)) {
            _ = try CronParser.parse("* * * *")
        }
        #expect(throws: CronParseError.outOfRange(field: "minute", value: 75, allowed: 0...59)) {
            _ = try CronParser.parse("75 * * * *")
        }
        #expect(throws: CronParseError.invalidStep(field: "hour", step: "0")) {
            _ = try CronParser.parse("0 */0 * * *")
        }
        #expect(throws: CronParseError.invalidField(field: "dayOfMonth", value: "abc")) {
            _ = try CronParser.parse("0 0 abc * *")
        }
        #expect(throws: CronParseError.self) {
            try CronParser.validate(schedule: .interval(seconds: 0))
        }
        #expect(throws: CronParseError.self) {
            try CronParser.validate(schedule: .daily(hour: 25, minute: 0))
        }
    }

    @Test("AutomationScheduler persists jobs, executes triggerNow, and links Conversation + RunLog")
    func testAutomationSchedulerPersistenceAndTriggerNow() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-auto-trigger")
        defer { fixture.cleanup() }
        let store = try await HarnessStore.open(url: fixture.fileURL("automation.sqlite"))

        let llmClient = MockLLMClient { request in
            if request.systemPrompt?.contains("只输出最终标题文本") == true {
                return .text("Ignored Title")
            }
            return .text(
                "Daily repo digest completed",
                usage: TokenUsage(inputTokens: 55, outputTokens: 20)
            )
        }
        let runner = AgentRunner(
            store: store,
            llmClient: llmClient,
            credentialService: makeIsolatedCredentialService(),
            toolRegistry: ToolRegistry(tools: [])
        )
        let scheduler = AutomationScheduler(store: store, agentRunner: runner, pollIntervalSeconds: 60)

        let job = AutomationJob(
            name: "Daily Digest",
            prompt: "Summarize workspace status",
            agentID: AgentProfile.plannerID,
            vendor: .anthropic,
            modelID: "claude-sonnet-4-6",
            thinkingLevel: .high,
            workspacePath: fixture.path,
            schedule: .daily(hour: 9, minute: 0),
            isEnabled: true
        )
        try await store.saveAutomationJob(job)

        let listedJobs = try await store.listAutomationJobs()
        #expect(listedJobs.count == 1)
        #expect(listedJobs.first?.name == "Daily Digest")

        let log = try await scheduler.triggerNow(jobID: job.id)
        #expect(log.status == .succeeded)
        #expect(log.tokensUsed == 75)
        #expect(log.summary.contains("Daily repo digest completed"))

        let linkedConvID = try #require(log.conversationID)
        let linkedConv = try #require(try await store.loadConversation(id: linkedConvID))
        #expect(linkedConv.agentID == AgentProfile.plannerID)
        #expect(linkedConv.vendor == .anthropic)
        #expect(linkedConv.modelID == "claude-sonnet-4-6")
        #expect(linkedConv.thinkingLevel == .high)
        #expect(linkedConv.workspacePath == fixture.path)

        let convMessages = try await store.listMessages(conversationID: linkedConvID)
        #expect(convMessages.first(where: { $0.role == .user })?.content == "Summarize workspace status")
        #expect(convMessages.first(where: { $0.role == .assistant })?.content == "Daily repo digest completed")

        let savedJob = try #require(try await store.listAutomationJobs().first { $0.id == job.id })
        #expect(savedJob.lastStatus == .succeeded)
        #expect(savedJob.lastConversationID == linkedConvID)

        let runs = try await store.listAutomationRuns(jobID: job.id)
        #expect(runs.count == 1)
        #expect(runs.first?.conversationID == linkedConvID)

        // Request sent to LLM used the job's configured model & thinking level
        let llmReq = try #require(llmClient.recordedRequests.first)
        #expect(llmReq.vendor == .anthropic)
        #expect(llmReq.model.id == "claude-sonnet-4-6")
        #expect(llmReq.thinkingLevel == .high)
    }

    @Test("AutomationScheduler tick prevents catch-up bursts and enforces overlap guard")
    func testAutomationTickNoCatchUpBurstAndOverlapGuard() async throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-auto-tick")
        defer { fixture.cleanup() }
        let store = try await HarnessStore.open(url: nil)

        let llmClient = MockLLMClient { _ in
            .text("Slow automation output", delayNanoseconds: 350_000_000)
        }
        let runner = AgentRunner(
            store: store,
            llmClient: llmClient,
            credentialService: makeIsolatedCredentialService(),
            toolRegistry: ToolRegistry(tools: [])
        )
        let scheduler = AutomationScheduler(store: store, agentRunner: runner, pollIntervalSeconds: 60)

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        // Job with nil nextRunAt: first tick should initialize nextRunAt > t0 without executing
        var job = AutomationJob(
            name: "Interval Check",
            prompt: "Run check",
            workspacePath: fixture.path,
            schedule: .interval(seconds: 60),
            isEnabled: true,
            nextRunAt: nil
        )
        try await store.saveAutomationJob(job)

        await scheduler.tick(now: t0)
        #expect(try await store.listAutomationRuns(jobID: job.id).isEmpty)
        job = try #require(try await store.listAutomationJobs().first { $0.id == job.id })
        let initializedNext = try #require(job.nextRunAt)
        #expect(initializedNext > t0)

        // Simulate Mac sleep: jump 1 hour forward (60 missed intervals!) -> must run ONLY ONCE and advance nextRunAt > tSleep
        let tAfterSleep = t0.addingTimeInterval(3600)
        await scheduler.tick(now: tAfterSleep)

        // Immediately check activeJobIDs & overlap guard while slow job is running
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(await scheduler.activeJobIDs.contains(job.id))

        // Second tick right after must NOT start another run (both overlap guard & advanced nextRunAt > tAfterSleep)
        await scheduler.tick(now: tAfterSleep.addingTimeInterval(1))

        await #expect(throws: AutomationSchedulerError.self) {
            _ = try await scheduler.triggerNow(jobID: job.id)
        }

        await scheduler.awaitAllActiveJobs()
        #expect(await scheduler.activeJobIDs.isEmpty)

        let runs = try await store.listAutomationRuns(jobID: job.id)
        #expect(runs.count == 1)
        #expect(runs.first?.status == .succeeded)

        let reloadedJob = try #require(try await store.listAutomationJobs().first { $0.id == job.id })
        #expect((reloadedJob.nextRunAt ?? .distantPast) > tAfterSleep)
    }
}
