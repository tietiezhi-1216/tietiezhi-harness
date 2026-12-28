import Foundation

public enum ModelCatalog {
    public static let builtInModels: [ModelDescriptor] = [
        // OpenAI
        ModelDescriptor(
            id: "gpt-5.4",
            displayName: "GPT-5.4",
            vendor: .openai,
            wireProtocol: .openAIResponses,
            contextWindow: 400_000,
            maxOutputTokens: 32_768,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .minimal, .low, .medium, .high, .xhigh],
            inputPricePerMillionUSD: 2.50,
            outputPricePerMillionUSD: 15.00
        ),
        ModelDescriptor(
            id: "gpt-5.3-codex",
            displayName: "GPT-5.3 Codex",
            vendor: .openai,
            wireProtocol: .openAIResponses,
            contextWindow: 400_000,
            maxOutputTokens: 32_768,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .low, .medium, .high, .xhigh],
            inputPricePerMillionUSD: 1.75,
            outputPricePerMillionUSD: 14.00
        ),
        ModelDescriptor(
            id: "gpt-4.1",
            displayName: "GPT-4.1",
            vendor: .openai,
            wireProtocol: .openAIResponses,
            contextWindow: 1_047_576,
            maxOutputTokens: 32_768,
            supportsThinking: false,
            supportedThinkingLevels: [.off],
            inputPricePerMillionUSD: 2.00,
            outputPricePerMillionUSD: 8.00
        ),
        ModelDescriptor(
            id: "o4-mini",
            displayName: "o4-mini",
            vendor: .openai,
            wireProtocol: .openAIResponses,
            contextWindow: 200_000,
            maxOutputTokens: 100_000,
            supportsThinking: true,
            supportedThinkingLevels: [.low, .medium, .high],
            inputPricePerMillionUSD: 1.10,
            outputPricePerMillionUSD: 4.40
        ),

        // Anthropic
        ModelDescriptor(
            id: "claude-sonnet-4-6",
            displayName: "Claude Sonnet 4.6",
            vendor: .anthropic,
            wireProtocol: .anthropicMessages,
            contextWindow: 200_000,
            maxOutputTokens: 16_384,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .minimal, .low, .medium, .high, .xhigh],
            inputPricePerMillionUSD: 3.00,
            outputPricePerMillionUSD: 15.00
        ),
        ModelDescriptor(
            id: "claude-opus-4-6",
            displayName: "Claude Opus 4.6",
            vendor: .anthropic,
            wireProtocol: .anthropicMessages,
            contextWindow: 200_000,
            maxOutputTokens: 32_768,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .minimal, .low, .medium, .high, .xhigh],
            inputPricePerMillionUSD: 15.00,
            outputPricePerMillionUSD: 75.00
        ),
        ModelDescriptor(
            id: "claude-haiku-4-5",
            displayName: "Claude Haiku 4.5",
            vendor: .anthropic,
            wireProtocol: .anthropicMessages,
            contextWindow: 200_000,
            maxOutputTokens: 8_192,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .low, .medium, .high],
            inputPricePerMillionUSD: 1.00,
            outputPricePerMillionUSD: 5.00
        ),

        // Google Gemini
        ModelDescriptor(
            id: "gemini-2.5-pro",
            displayName: "Gemini 2.5 Pro",
            vendor: .googleGemini,
            wireProtocol: .geminiGenerateContent,
            contextWindow: 1_048_576,
            maxOutputTokens: 65_536,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .minimal, .low, .medium, .high, .xhigh],
            inputPricePerMillionUSD: 1.25,
            outputPricePerMillionUSD: 10.00
        ),
        ModelDescriptor(
            id: "gemini-2.5-flash",
            displayName: "Gemini 2.5 Flash",
            vendor: .googleGemini,
            wireProtocol: .geminiGenerateContent,
            contextWindow: 1_048_576,
            maxOutputTokens: 65_536,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .minimal, .low, .medium, .high],
            inputPricePerMillionUSD: 0.30,
            outputPricePerMillionUSD: 2.50
        ),

        // DeepSeek
        ModelDescriptor(
            id: "deepseek-chat",
            displayName: "DeepSeek V3",
            vendor: .deepseek,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 128_000,
            maxOutputTokens: 8_192,
            supportsThinking: false,
            supportedThinkingLevels: [.off],
            inputPricePerMillionUSD: 0.27,
            outputPricePerMillionUSD: 1.10
        ),
        ModelDescriptor(
            id: "deepseek-reasoner",
            displayName: "DeepSeek R1",
            vendor: .deepseek,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 128_000,
            maxOutputTokens: 16_384,
            supportsThinking: true,
            supportedThinkingLevels: [.low, .medium, .high],
            inputPricePerMillionUSD: 0.55,
            outputPricePerMillionUSD: 2.19
        ),

        // Qwen
        ModelDescriptor(
            id: "qwen3-coder-plus",
            displayName: "Qwen3 Coder Plus",
            vendor: .qwen,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 1_000_000,
            maxOutputTokens: 16_384,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .low, .medium, .high],
            inputPricePerMillionUSD: 0.60,
            outputPricePerMillionUSD: 2.40
        ),
        ModelDescriptor(
            id: "qwen-max",
            displayName: "Qwen Max",
            vendor: .qwen,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 128_000,
            maxOutputTokens: 8_192,
            supportsThinking: false,
            supportedThinkingLevels: [.off],
            inputPricePerMillionUSD: 0.80,
            outputPricePerMillionUSD: 3.20
        ),

        // Zhipu GLM
        ModelDescriptor(
            id: "glm-4.6",
            displayName: "GLM-4.6",
            vendor: .zhipu,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 128_000,
            maxOutputTokens: 16_384,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .low, .medium, .high],
            inputPricePerMillionUSD: 0.70,
            outputPricePerMillionUSD: 2.20
        ),
        ModelDescriptor(
            id: "glm-4-air",
            displayName: "GLM-4 Air",
            vendor: .zhipu,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 128_000,
            maxOutputTokens: 4_096,
            supportsThinking: false,
            supportedThinkingLevels: [.off],
            inputPricePerMillionUSD: 0.14,
            outputPricePerMillionUSD: 0.14
        ),

        // Moonshot Kimi
        ModelDescriptor(
            id: "kimi-k2-0905-preview",
            displayName: "Kimi K2",
            vendor: .moonshot,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 256_000,
            maxOutputTokens: 16_384,
            supportsThinking: false,
            supportedThinkingLevels: [.off],
            inputPricePerMillionUSD: 0.60,
            outputPricePerMillionUSD: 2.50
        ),
        ModelDescriptor(
            id: "kimi-k2-thinking",
            displayName: "Kimi K2 Thinking",
            vendor: .moonshot,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 256_000,
            maxOutputTokens: 32_768,
            supportsThinking: true,
            supportedThinkingLevels: [.low, .medium, .high],
            inputPricePerMillionUSD: 0.80,
            outputPricePerMillionUSD: 3.20
        ),

        // xAI Grok
        ModelDescriptor(
            id: "grok-4",
            displayName: "Grok 4",
            vendor: .xai,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 256_000,
            maxOutputTokens: 32_768,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .low, .medium, .high],
            inputPricePerMillionUSD: 3.00,
            outputPricePerMillionUSD: 15.00
        ),
        ModelDescriptor(
            id: "grok-3-mini",
            displayName: "Grok 3 Mini",
            vendor: .xai,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 131_072,
            maxOutputTokens: 16_384,
            supportsThinking: true,
            supportedThinkingLevels: [.low, .medium, .high],
            inputPricePerMillionUSD: 0.30,
            outputPricePerMillionUSD: 0.50
        ),

        // Groq
        ModelDescriptor(
            id: "llama-3.3-70b-versatile",
            displayName: "Llama 3.3 70B (Groq)",
            vendor: .groq,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 128_000,
            maxOutputTokens: 8_192,
            supportsThinking: false,
            supportedThinkingLevels: [.off],
            inputPricePerMillionUSD: 0.59,
            outputPricePerMillionUSD: 0.79
        ),
        ModelDescriptor(
            id: "qwen/qwen3-32b",
            displayName: "Qwen3 32B (Groq)",
            vendor: .groq,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 131_072,
            maxOutputTokens: 16_384,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .low, .medium, .high],
            inputPricePerMillionUSD: 0.29,
            outputPricePerMillionUSD: 0.59
        ),

        // OpenRouter
        ModelDescriptor(
            id: "anthropic/claude-sonnet-4.6",
            displayName: "Claude Sonnet 4.6 (OpenRouter)",
            vendor: .openrouter,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 200_000,
            maxOutputTokens: 16_384,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .low, .medium, .high],
            inputPricePerMillionUSD: 3.00,
            outputPricePerMillionUSD: 15.00
        ),
        ModelDescriptor(
            id: "openai/gpt-5.4",
            displayName: "GPT-5.4 (OpenRouter)",
            vendor: .openrouter,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 400_000,
            maxOutputTokens: 32_768,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .low, .medium, .high],
            inputPricePerMillionUSD: 2.50,
            outputPricePerMillionUSD: 15.00
        ),

        // Mistral
        ModelDescriptor(
            id: "mistral-large-latest",
            displayName: "Mistral Large",
            vendor: .mistral,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 128_000,
            maxOutputTokens: 16_384,
            supportsThinking: false,
            supportedThinkingLevels: [.off],
            inputPricePerMillionUSD: 2.00,
            outputPricePerMillionUSD: 6.00
        ),
        ModelDescriptor(
            id: "codestral-latest",
            displayName: "Codestral",
            vendor: .mistral,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 256_000,
            maxOutputTokens: 16_384,
            supportsThinking: false,
            supportedThinkingLevels: [.off],
            inputPricePerMillionUSD: 0.30,
            outputPricePerMillionUSD: 0.90
        ),

        // Ollama (Local)
        ModelDescriptor(
            id: "qwen3:14b",
            displayName: "Qwen3 14B (本地)",
            vendor: .ollama,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 65_536,
            maxOutputTokens: 8_192,
            supportsThinking: true,
            supportedThinkingLevels: [.off, .low, .medium, .high],
            inputPricePerMillionUSD: 0.0,
            outputPricePerMillionUSD: 0.0
        ),
        ModelDescriptor(
            id: "llama3.2:latest",
            displayName: "Llama 3.2 (本地)",
            vendor: .ollama,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 128_000,
            maxOutputTokens: 8_192,
            supportsThinking: false,
            supportedThinkingLevels: [.off],
            inputPricePerMillionUSD: 0.0,
            outputPricePerMillionUSD: 0.0
        ),

        // Magpie Local Gateway (fallback when live /v1/models not yet synced)
        ModelDescriptor(
            id: "magpie-auto",
            displayName: "Magpie 自动路由",
            vendor: .magpie,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 128_000,
            maxOutputTokens: 16_384,
            supportsThinking: true,
            supportedThinkingLevels: ThinkingLevel.allCases,
            inputPricePerMillionUSD: 0.0,
            outputPricePerMillionUSD: 0.0
        ),

        // Custom OpenAI-Compatible
        ModelDescriptor(
            id: "custom-model",
            displayName: "自定义模型",
            vendor: .customOpenAICompatible,
            wireProtocol: .openAIChatCompletions,
            contextWindow: 128_000,
            maxOutputTokens: 8_192,
            supportsThinking: false,
            supportedThinkingLevels: [.off, .low, .medium, .high],
            inputPricePerMillionUSD: 0.0,
            outputPricePerMillionUSD: 0.0
        ),
    ]

    public static func models(
        for vendor: VendorID,
        customModelIDs: [String] = []
    ) -> [ModelDescriptor] {
        let base = builtInModels.filter { $0.vendor == vendor }
        let cleanedCustoms: [String] = {
            var seen: Set<String> = []
            return customModelIDs
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && seen.insert($0).inserted }
        }()
        if vendor == .magpie && !cleanedCustoms.isEmpty {
            return cleanedCustoms.map { customID in
                ModelDescriptor(
                    id: customID,
                    displayName: customID,
                    vendor: vendor,
                    wireProtocol: vendor.defaultWireProtocol,
                    contextWindow: 128_000,
                    maxOutputTokens: 16_384,
                    supportsThinking: true,
                    supportedThinkingLevels: ThinkingLevel.allCases,
                    supportsToolCalls: true,
                    inputPricePerMillionUSD: 0.0,
                    outputPricePerMillionUSD: 0.0
                )
            }
        }
        let existingIDs = Set(base.map(\.id))
        let extras = cleanedCustoms
            .filter { !existingIDs.contains($0) }
            .map { customID in
                ModelDescriptor(
                    id: customID,
                    displayName: customID,
                    vendor: vendor,
                    wireProtocol: vendor.defaultWireProtocol,
                    contextWindow: 128_000,
                    maxOutputTokens: 16_384,
                    supportsThinking: true,
                    supportedThinkingLevels: ThinkingLevel.allCases,
                    supportsToolCalls: true,
                    inputPricePerMillionUSD: 0.0,
                    outputPricePerMillionUSD: 0.0
                )
            }
        return base + extras
    }

    public static func defaultModel(for vendor: VendorID) -> ModelDescriptor {
        if let first = builtInModels.first(where: { $0.vendor == vendor }) {
            return first
        }
        return ModelDescriptor(
            id: "custom-model",
            displayName: "Custom Model",
            vendor: vendor,
            wireProtocol: vendor.defaultWireProtocol,
            contextWindow: 128_000,
            maxOutputTokens: 8_192,
            supportsThinking: false,
            supportedThinkingLevels: [.off]
        )
    }

    public static func model(
        id: String,
        vendor: VendorID,
        customModelIDs: [String] = []
    ) -> ModelDescriptor {
        if let matched = models(for: vendor, customModelIDs: customModelIDs).first(where: { $0.id == id }) {
            return matched
        }
        let fallback = defaultModel(for: vendor)
        return ModelDescriptor(
            id: id,
            displayName: id,
            vendor: vendor,
            wireProtocol: fallback.wireProtocol,
            contextWindow: fallback.contextWindow,
            maxOutputTokens: fallback.maxOutputTokens,
            supportsThinking: fallback.supportsThinking,
            supportedThinkingLevels: fallback.supportedThinkingLevels,
            supportsToolCalls: fallback.supportsToolCalls,
            inputPricePerMillionUSD: fallback.inputPricePerMillionUSD,
            outputPricePerMillionUSD: fallback.outputPricePerMillionUSD
        )
    }
}
