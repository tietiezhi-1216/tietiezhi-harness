import Foundation

public enum ThinkingLevelMapper {
    public static func apply(
        level: ThinkingLevel,
        wireProtocol: WireProtocol,
        model: ModelDescriptor,
        to body: inout [String: Any]
    ) {
        switch wireProtocol {
        case .openAIResponses:
            guard model.supportsThinking, level != .off else {
                body.removeValue(forKey: "reasoning")
                return
            }
            let effort: String
            switch level {
            case .off: return
            case .minimal: effort = "minimal"
            case .low: effort = "low"
            case .medium: effort = "medium"
            case .high: effort = "high"
            case .xhigh: effort = "xhigh"
            }
            body["reasoning"] = ["effort": effort]

        case .openAIChatCompletions:
            guard model.supportsThinking, level != .off else {
                body.removeValue(forKey: "reasoning_effort")
                return
            }
            let effort: String
            switch level {
            case .off: return
            case .minimal, .low: effort = "low"
            case .medium: effort = "medium"
            case .high, .xhigh: effort = "high"
            }
            body["reasoning_effort"] = effort

        case .anthropicMessages:
            guard model.supportsThinking, level != .off else {
                body.removeValue(forKey: "thinking")
                return
            }
            let budget = anthropicBudgetTokens(for: level)
            body["thinking"] = [
                "type": "enabled",
                "budget_tokens": budget,
            ]
            let existingMax = (body["max_tokens"] as? Int) ?? model.maxOutputTokens
            body["max_tokens"] = max(existingMax, budget + 2048)

        case .geminiGenerateContent:
            guard model.supportsThinking else { return }
            let budget = geminiBudgetTokens(for: level)
            var generationConfig = (body["generationConfig"] as? [String: Any]) ?? [:]
            generationConfig["thinkingConfig"] = ["thinkingBudget": budget]
            body["generationConfig"] = generationConfig
        }
    }

    public static func anthropicBudgetTokens(for level: ThinkingLevel) -> Int {
        switch level {
        case .off: return 0
        case .minimal: return 1024
        case .low: return 2048
        case .medium: return 4096
        case .high: return 10240
        case .xhigh: return 24576
        }
    }

    public static func geminiBudgetTokens(for level: ThinkingLevel) -> Int {
        switch level {
        case .off: return 0
        case .minimal: return 1024
        case .low: return 2048
        case .medium: return 8192
        case .high: return 16384
        case .xhigh: return 24576
        }
    }
}
