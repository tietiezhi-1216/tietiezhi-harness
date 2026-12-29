import Foundation

public enum AutomationSchedulerError: Error, LocalizedError, Sendable {
    case jobNotFound(UUID)
    case jobAlreadyRunning(UUID)

    public var errorDescription: String? {
        switch self {
        case .jobNotFound(let id): return "Automation job not found: \(id.uuidString)"
        case .jobAlreadyRunning(let id): return "Automation job is already running: \(id.uuidString)"
        }
    }
}

public actor AutomationScheduler {
    public let store: HarnessStore
    public let agentRunner: AgentRunner
    public let pollIntervalSeconds: Double

    private var loopTask: Task<Void, Never>?
    private var activeJobTasks: [UUID: Task<AutomationRunLog, Never>] = [:]
    public private(set) var activeJobIDs: Set<UUID> = []

    public init(
        store: HarnessStore,
        agentRunner: AgentRunner,
        pollIntervalSeconds: Double = 15.0
    ) {
        self.store = store
        self.agentRunner = agentRunner
        self.pollIntervalSeconds = max(0.5, pollIntervalSeconds)
    }

    public var isRunning: Bool {
        loopTask != nil
    }

    public func start() {
        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                await self.tick(now: Date())
                let nanos = UInt64(self.pollIntervalSeconds * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
            }
        }
    }

    public func stop() async {
        loopTask?.cancel()
        if let task = loopTask {
            _ = await task.value
        }
        loopTask = nil

        let runningTasks = Array(activeJobTasks.values)
        for task in runningTasks {
            task.cancel()
        }
        for task in runningTasks {
            _ = await task.value
        }
        activeJobTasks.removeAll()
        activeJobIDs.removeAll()
    }

    public func awaitAllActiveJobs() async {
        let tasks = Array(activeJobTasks.values)
        for task in tasks {
            _ = await task.value
        }
    }

    public func tick(now: Date = Date()) async {
        guard let jobs = try? await store.listAutomationJobs() else { return }

        for var job in jobs where job.isEnabled {
            if activeJobIDs.contains(job.id) {
                continue
            }

            if job.nextRunAt == nil {
                activeJobIDs.insert(job.id)
                if let computedNext = try? CronParser.nextDate(after: now, schedule: job.schedule) {
                    job.nextRunAt = computedNext
                    job.updatedAt = now
                    try? await store.saveAutomationJob(job)
                }
                activeJobIDs.remove(job.id)
                continue
            }

            guard let dueDate = job.nextRunAt, dueDate <= now else {
                continue
            }

            // Reserve synchronously before any await so concurrent tick/triggerNow calls cannot overlap
            activeJobIDs.insert(job.id)
            // Advance nextRunAt strictly > now before launching to prevent catch-up bursts after sleep
            let advancedNext = (try? CronParser.nextDate(after: now, schedule: job.schedule))
                ?? now.addingTimeInterval(60)
            job.nextRunAt = advancedNext
            job.updatedAt = now
            try? await store.saveAutomationJob(job)

            let capturedJob = job
            _ = launchExecutionTask(for: capturedJob, nextRunAt: advancedNext, startedAt: now)
        }
    }

    @discardableResult
    public func triggerNow(jobID: UUID) async throws -> AutomationRunLog {
        if activeJobIDs.contains(jobID) {
            throw AutomationSchedulerError.jobAlreadyRunning(jobID)
        }
        activeJobIDs.insert(jobID)

        let job: AutomationJob
        do {
            let jobs = try await store.listAutomationJobs()
            guard let matched = jobs.first(where: { $0.id == jobID }) else {
                activeJobIDs.remove(jobID)
                throw AutomationSchedulerError.jobNotFound(jobID)
            }
            job = matched
        } catch {
            activeJobIDs.remove(jobID)
            throw error
        }

        let now = Date()
        let nextRun = (try? CronParser.nextDate(after: now, schedule: job.schedule)) ?? job.nextRunAt
        let task = launchExecutionTask(for: job, nextRunAt: nextRun, startedAt: now)
        return await task.value
    }

    private func launchExecutionTask(
        for job: AutomationJob,
        nextRunAt: Date?,
        startedAt: Date
    ) -> Task<AutomationRunLog, Never> {
        activeJobIDs.insert(job.id)
        let task = Task { [weak self] () -> AutomationRunLog in
            guard let self else {
                return AutomationRunLog(
                    jobID: job.id,
                    startedAt: startedAt,
                    finishedAt: Date(),
                    status: .failed,
                    summary: "Scheduler deallocated"
                )
            }
            let log = await self.executeJob(job, nextRunAt: nextRunAt, startedAt: startedAt)
            await self.clearActiveJob(job.id)
            return log
        }
        activeJobTasks[job.id] = task
        return task
    }

    private func clearActiveJob(_ jobID: UUID) {
        activeJobIDs.remove(jobID)
        activeJobTasks.removeValue(forKey: jobID)
    }

    private func executeJob(
        _ job: AutomationJob,
        nextRunAt: Date?,
        startedAt: Date
    ) async -> AutomationRunLog {
        do {
            let conversation = try await store.createConversation(
                title: "定时任务：\(job.name)",
                workspacePath: job.workspacePath,
                agentID: job.agentID,
                vendor: job.vendor,
                modelID: job.modelID,
                thinkingLevel: job.thinkingLevel
            )
            // Keep explicit automation title without overwriting by TitleGenerator if desired,
            // or allow TitleGenerator; mark auto-generated so automation name remains clear.
            try await store.updateConversationTitle(
                id: conversation.id,
                title: "定时：\(job.name)",
                isAutoGenerated: true
            )

            var runLog = AutomationRunLog(
                jobID: job.id,
                conversationID: conversation.id,
                startedAt: startedAt,
                status: .running,
                summary: "执行中..."
            )
            try await store.recordAutomationRun(runLog, nextRunAt: nextRunAt, errorMessage: nil)

            let outcome = await agentRunner.runPromptAndAwait(
                conversationID: conversation.id,
                userText: job.prompt
            )

            runLog.finishedAt = Date()
            runLog.tokensUsed = outcome.tokensUsed

            switch outcome.status {
            case .succeeded:
                runLog.status = .succeeded
                let preview = outcome.finalAssistantContent
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .prefix(240)
                runLog.summary = preview.isEmpty ? "执行成功" : String(preview)
                try await store.recordAutomationRun(runLog, nextRunAt: nextRunAt, errorMessage: nil)
            case .cancelled:
                runLog.status = .failed
                runLog.summary = "任务已取消"
                try await store.recordAutomationRun(runLog, nextRunAt: nextRunAt, errorMessage: "Cancelled")
            case .failed:
                runLog.status = .failed
                let errMsg = outcome.errorMessage ?? "执行失败"
                runLog.summary = String(errMsg.prefix(240))
                try await store.recordAutomationRun(runLog, nextRunAt: nextRunAt, errorMessage: errMsg)
            }
            return runLog
        } catch {
            let failedLog = AutomationRunLog(
                jobID: job.id,
                conversationID: nil,
                startedAt: startedAt,
                finishedAt: Date(),
                status: .failed,
                summary: error.localizedDescription,
                tokensUsed: 0
            )
            try? await store.recordAutomationRun(failedLog, nextRunAt: nextRunAt, errorMessage: error.localizedDescription)
            return failedLog
        }
    }
}
