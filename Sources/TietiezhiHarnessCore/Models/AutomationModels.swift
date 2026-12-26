import Foundation

public enum AutomationSchedule: Sendable, Codable, Equatable, Hashable {
    case interval(seconds: Int)
    case daily(hour: Int, minute: Int)
    case weekly(weekday: Int, hour: Int, minute: Int)
    case cron(expression: String)

    public var displayDescription: String {
        switch self {
        case .interval(let seconds):
            if seconds >= 3600, seconds % 3600 == 0 {
                return "每 \(seconds / 3600) 小时"
            }
            if seconds >= 60, seconds % 60 == 0 {
                return "每 \(seconds / 60) 分钟"
            }
            return "每 \(seconds) 秒"
        case .daily(let hour, let minute):
            return String(format: "每天 %02d:%02d", hour, minute)
        case .weekly(let weekday, let hour, let minute):
            let weekdayNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            let label = (1...7).contains(weekday) ? weekdayNames[weekday - 1] : "周\(weekday)"
            return String(format: "每%@ %02d:%02d", label, hour, minute)
        case .cron(let expression):
            return "Cron: \(expression)"
        }
    }
}

public enum AutomationRunStatus: String, Sendable, Codable, Equatable, Hashable, CaseIterable {
    case running
    case succeeded
    case failed
}

public struct AutomationJob: Sendable, Codable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var prompt: String
    public var agentID: UUID
    public var vendor: VendorID
    public var modelID: String
    public var thinkingLevel: ThinkingLevel
    public var workspacePath: String
    public var schedule: AutomationSchedule
    public var isEnabled: Bool
    public var lastRunAt: Date?
    public var nextRunAt: Date?
    public var lastStatus: AutomationRunStatus?
    public var lastConversationID: UUID?
    public var lastError: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        prompt: String,
        agentID: UUID = AgentProfile.defaultDeveloperID,
        vendor: VendorID = .openai,
        modelID: String = "gpt-5.4",
        thinkingLevel: ThinkingLevel = .medium,
        workspacePath: String,
        schedule: AutomationSchedule,
        isEnabled: Bool = true,
        lastRunAt: Date? = nil,
        nextRunAt: Date? = nil,
        lastStatus: AutomationRunStatus? = nil,
        lastConversationID: UUID? = nil,
        lastError: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.prompt = prompt
        self.agentID = agentID
        self.vendor = vendor
        self.modelID = modelID
        self.thinkingLevel = thinkingLevel
        self.workspacePath = workspacePath
        self.schedule = schedule
        self.isEnabled = isEnabled
        self.lastRunAt = lastRunAt
        self.nextRunAt = nextRunAt
        self.lastStatus = lastStatus
        self.lastConversationID = lastConversationID
        self.lastError = lastError
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct AutomationRunLog: Sendable, Codable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var jobID: UUID
    public var conversationID: UUID?
    public var startedAt: Date
    public var finishedAt: Date?
    public var status: AutomationRunStatus
    public var summary: String
    public var tokensUsed: Int

    public init(
        id: UUID = UUID(),
        jobID: UUID,
        conversationID: UUID? = nil,
        startedAt: Date = Date(),
        finishedAt: Date? = nil,
        status: AutomationRunStatus = .running,
        summary: String = "",
        tokensUsed: Int = 0
    ) {
        self.id = id
        self.jobID = jobID
        self.conversationID = conversationID
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.status = status
        self.summary = summary
        self.tokensUsed = tokensUsed
    }
}
