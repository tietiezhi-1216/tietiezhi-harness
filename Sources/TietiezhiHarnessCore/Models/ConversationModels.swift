import Foundation

public enum MessageRole: String, Sendable, Codable, Equatable, Hashable, CaseIterable {
    case system
    case user
    case assistant
    case tool
}

public struct ToolCallRecord: Sendable, Codable, Equatable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var argumentsJSON: String
    public var output: String?
    public var isError: Bool
    public var durationMs: Int?

    public init(
        id: String,
        name: String,
        argumentsJSON: String,
        output: String? = nil,
        isError: Bool = false,
        durationMs: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.argumentsJSON = argumentsJSON
        self.output = output
        self.isError = isError
        self.durationMs = durationMs
    }
}

public struct TokenUsage: Sendable, Codable, Equatable, Hashable {
    public var inputTokens: Int
    public var outputTokens: Int
    public var reasoningTokens: Int
    public var cachedInputTokens: Int
    public var estimatedCostUSD: Double?

    public var totalTokens: Int {
        inputTokens + outputTokens
    }

    public static let zero = TokenUsage()

    public init(
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        reasoningTokens: Int = 0,
        cachedInputTokens: Int = 0,
        estimatedCostUSD: Double? = nil
    ) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.reasoningTokens = reasoningTokens
        self.cachedInputTokens = cachedInputTokens
        self.estimatedCostUSD = estimatedCostUSD
    }

    public static func + (lhs: TokenUsage, rhs: TokenUsage) -> TokenUsage {
        let combinedCost: Double?
        switch (lhs.estimatedCostUSD, rhs.estimatedCostUSD) {
        case (.some(let l), .some(let r)):
            combinedCost = l + r
        case (.some(let l), .none):
            combinedCost = l
        case (.none, .some(let r)):
            combinedCost = r
        case (.none, .none):
            combinedCost = nil
        }

        return TokenUsage(
            inputTokens: lhs.inputTokens + rhs.inputTokens,
            outputTokens: lhs.outputTokens + rhs.outputTokens,
            reasoningTokens: lhs.reasoningTokens + rhs.reasoningTokens,
            cachedInputTokens: lhs.cachedInputTokens + rhs.cachedInputTokens,
            estimatedCostUSD: combinedCost
        )
    }

    public static func += (lhs: inout TokenUsage, rhs: TokenUsage) {
        lhs = lhs + rhs
    }
}

public struct UsageQuotaMetrics: Sendable, Codable, Equatable, Hashable {
    public var contextWindowTokens: Int
    public var currentContextTokens: Int
    public var contextUtilization: Double
    public var sessionInputTokens: Int
    public var sessionOutputTokens: Int
    public var sessionReasoningTokens: Int
    public var sessionTotalTokens: Int
    public var estimatedCostUSD: Double
    public var modelRequestsCount: Int

    public init(
        contextWindowTokens: Int,
        currentContextTokens: Int,
        sessionInputTokens: Int,
        sessionOutputTokens: Int,
        sessionReasoningTokens: Int,
        estimatedCostUSD: Double,
        modelRequestsCount: Int
    ) {
        self.contextWindowTokens = max(1, contextWindowTokens)
        self.currentContextTokens = max(0, currentContextTokens)
        self.contextUtilization = min(1.0, Double(max(0, currentContextTokens)) / Double(max(1, contextWindowTokens)))
        self.sessionInputTokens = max(0, sessionInputTokens)
        self.sessionOutputTokens = max(0, sessionOutputTokens)
        self.sessionReasoningTokens = max(0, sessionReasoningTokens)
        self.sessionTotalTokens = max(0, sessionInputTokens) + max(0, sessionOutputTokens)
        self.estimatedCostUSD = max(0.0, estimatedCostUSD)
        self.modelRequestsCount = max(0, modelRequestsCount)
    }

    public init(
        contextWindowTokens: Int,
        currentContextTokens: Int,
        totalUsage: TokenUsage,
        modelRequestsCount: Int
    ) {
        self.init(
            contextWindowTokens: contextWindowTokens,
            currentContextTokens: currentContextTokens,
            sessionInputTokens: totalUsage.inputTokens,
            sessionOutputTokens: totalUsage.outputTokens,
            sessionReasoningTokens: totalUsage.reasoningTokens,
            estimatedCostUSD: totalUsage.estimatedCostUSD ?? 0.0,
            modelRequestsCount: modelRequestsCount
        )
    }
}

public struct ChatMessage: Sendable, Codable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var conversationID: UUID
    public var sequence: Int
    public var role: MessageRole
    public var content: String
    public var reasoningContent: String?
    public var toolCalls: [ToolCallRecord]
    public var toolCallID: String?
    public var toolName: String?
    public var usage: TokenUsage?
    public var isCompacted: Bool
    public var createdAt: Date
    public var responseModelID: String?
    public var durationMs: Int?
    public var firstTokenMs: Int?

    /// Time spent generating tokens from first token (TTFT) to completion.
    /// Falls back to total `durationMs` for legacy rows or single-chunk instant responses.
    public var generationDurationMs: Int? {
        guard let durationMs, durationMs > 0 else { return nil }
        if let firstTokenMs, firstTokenMs > 0, durationMs > firstTokenMs {
            return durationMs - firstTokenMs
        }
        return durationMs
    }

    public var tokensPerSecond: Double? {
        guard let decodeMs = generationDurationMs, decodeMs > 0, let usage else { return nil }
        let generated = usage.outputTokens > 0 ? usage.outputTokens : usage.reasoningTokens
        guard generated > 0 else { return nil }
        return Double(generated) / (Double(decodeMs) / 1000.0)
    }

    public init(
        id: UUID = UUID(),
        conversationID: UUID,
        sequence: Int = 0,
        role: MessageRole,
        content: String,
        reasoningContent: String? = nil,
        toolCalls: [ToolCallRecord] = [],
        toolCallID: String? = nil,
        toolName: String? = nil,
        usage: TokenUsage? = nil,
        isCompacted: Bool = false,
        createdAt: Date = Date(),
        responseModelID: String? = nil,
        durationMs: Int? = nil,
        firstTokenMs: Int? = nil
    ) {
        self.id = id
        self.conversationID = conversationID
        self.sequence = sequence
        self.role = role
        self.content = content
        self.reasoningContent = reasoningContent
        self.toolCalls = toolCalls
        self.toolCallID = toolCallID
        self.toolName = toolName
        self.usage = usage
        self.isCompacted = isCompacted
        self.createdAt = createdAt
        self.responseModelID = responseModelID
        self.durationMs = durationMs
        self.firstTokenMs = firstTokenMs
    }
}

public struct Conversation: Sendable, Codable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var title: String
    public var isTitleAutoGenerated: Bool
    public var workspacePath: String
    public var agentID: UUID
    public var vendor: VendorID
    public var modelID: String
    public var thinkingLevel: ThinkingLevel
    public var compactedSummary: String?
    public var compactedMessageCount: Int
    public var totalUsage: TokenUsage
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String = "新对话",
        isTitleAutoGenerated: Bool = false,
        workspacePath: String,
        agentID: UUID = AgentProfile.tietiezhiID,
        vendor: VendorID = .openai,
        modelID: String = "gpt-5.4",
        thinkingLevel: ThinkingLevel = .medium,
        compactedSummary: String? = nil,
        compactedMessageCount: Int = 0,
        totalUsage: TokenUsage = .zero,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.isTitleAutoGenerated = isTitleAutoGenerated
        self.workspacePath = workspacePath
        self.agentID = agentID
        self.vendor = vendor
        self.modelID = modelID
        self.thinkingLevel = thinkingLevel
        self.compactedSummary = compactedSummary
        self.compactedMessageCount = compactedMessageCount
        self.totalUsage = totalUsage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
