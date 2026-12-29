import Foundation

public enum VendorID: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case openai
    case anthropic
    case googleGemini = "google_gemini"
    case deepseek
    case qwen
    case zhipu
    case moonshot
    case xai
    case groq
    case openrouter
    case magpie
    case mistral
    case ollama
    case customOpenAICompatible = "custom_openai_compatible"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openai: return "OpenAI"
        case .anthropic: return "Anthropic"
        case .googleGemini: return "Google Gemini"
        case .deepseek: return "DeepSeek"
        case .qwen: return "Qwen (通义千问)"
        case .zhipu: return "Zhipu GLM (智谱)"
        case .moonshot: return "Moonshot Kimi"
        case .xai: return "xAI Grok"
        case .groq: return "Groq"
        case .openrouter: return "OpenRouter"
        case .magpie: return "Magpie"
        case .mistral: return "Mistral"
        case .ollama: return "Ollama (本地)"
        case .customOpenAICompatible: return "自定义 OpenAI 兼容"
        }
    }

    public var shortName: String {
        switch self {
        case .openai: return "OpenAI"
        case .anthropic: return "Claude"
        case .googleGemini: return "Gemini"
        case .deepseek: return "DeepSeek"
        case .qwen: return "Qwen"
        case .zhipu: return "GLM"
        case .moonshot: return "Kimi"
        case .xai: return "Grok"
        case .groq: return "Groq"
        case .openrouter: return "OpenRouter"
        case .magpie: return "Magpie"
        case .mistral: return "Mistral"
        case .ollama: return "Ollama"
        case .customOpenAICompatible: return "Custom"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .openai: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .googleGemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .deepseek: return "https://api.deepseek.com/v1"
        case .qwen: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .zhipu: return "https://open.bigmodel.cn/api/paas/v4"
        case .moonshot: return "https://api.moonshot.cn/v1"
        case .xai: return "https://api.x.ai/v1"
        case .groq: return "https://api.groq.com/openai/v1"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .magpie: return "http://127.0.0.1:3425/v1"
        case .mistral: return "https://api.mistral.ai/v1"
        case .ollama: return "http://127.0.0.1:11434/v1"
        case .customOpenAICompatible: return "http://127.0.0.1:8000/v1"
        }
    }

    public var defaultWireProtocol: WireProtocol {
        switch self {
        case .openai: return .openAIResponses
        case .anthropic: return .anthropicMessages
        case .googleGemini: return .geminiGenerateContent
        case .deepseek, .qwen, .zhipu, .moonshot, .xai, .groq, .openrouter, .magpie, .mistral, .ollama, .customOpenAICompatible:
            return .openAIChatCompletions
        }
    }

    public var environmentVariableKeys: [String] {
        switch self {
        case .openai: return ["OPENAI_API_KEY"]
        case .anthropic: return ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN"]
        case .googleGemini: return ["GEMINI_API_KEY", "GOOGLE_API_KEY"]
        case .deepseek: return ["DEEPSEEK_API_KEY"]
        case .qwen: return ["DASHSCOPE_API_KEY", "QWEN_API_KEY"]
        case .zhipu: return ["ZHIPUAI_API_KEY", "ZHIPU_API_KEY"]
        case .moonshot: return ["MOONSHOT_API_KEY"]
        case .xai: return ["XAI_API_KEY"]
        case .groq: return ["GROQ_API_KEY"]
        case .openrouter: return ["OPENROUTER_API_KEY"]
        case .magpie: return ["MAGPIE_API_KEY"]
        case .mistral: return ["MISTRAL_API_KEY"]
        case .ollama: return []
        case .customOpenAICompatible: return ["CUSTOM_OPENAI_API_KEY"]
        }
    }

    public var requiresAuthByDefault: Bool {
        self != .ollama
    }
}

public enum WireProtocol: String, Sendable, Codable, Equatable, Hashable, CaseIterable {
    case openAIChatCompletions = "openai_chat_completions"
    case openAIResponses = "openai_responses"
    case anthropicMessages = "anthropic_messages"
    case geminiGenerateContent = "gemini_generate_content"
}

public enum ThinkingLevel: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case off
    case minimal
    case low
    case medium
    case high
    case xhigh

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "关闭"
        case .minimal: return "极简"
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        case .xhigh: return "极高"
        }
    }
}

public struct ModelDescriptor: Sendable, Codable, Equatable, Hashable, Identifiable {
    public var id: String
    public var displayName: String
    public var vendor: VendorID
    public var wireProtocol: WireProtocol
    public var contextWindow: Int
    public var maxOutputTokens: Int
    public var supportsThinking: Bool
    public var supportedThinkingLevels: [ThinkingLevel]
    public var supportsToolCalls: Bool
    public var inputPricePerMillionUSD: Double
    public var outputPricePerMillionUSD: Double

    public init(
        id: String,
        displayName: String,
        vendor: VendorID,
        wireProtocol: WireProtocol,
        contextWindow: Int,
        maxOutputTokens: Int,
        supportsThinking: Bool,
        supportedThinkingLevels: [ThinkingLevel],
        supportsToolCalls: Bool = true,
        inputPricePerMillionUSD: Double = 0.0,
        outputPricePerMillionUSD: Double = 0.0
    ) {
        self.id = id
        self.displayName = displayName
        self.vendor = vendor
        self.wireProtocol = wireProtocol
        self.contextWindow = contextWindow
        self.maxOutputTokens = maxOutputTokens
        self.supportsThinking = supportsThinking
        self.supportedThinkingLevels = supportedThinkingLevels
        self.supportsToolCalls = supportsToolCalls
        self.inputPricePerMillionUSD = inputPricePerMillionUSD
        self.outputPricePerMillionUSD = outputPricePerMillionUSD
    }

    public func estimateCostUSD(for usage: TokenUsage) -> Double {
        let nonCachedInput = max(0, usage.inputTokens - usage.cachedInputTokens)
        let cachedInput = max(0, usage.cachedInputTokens)
        let inputCost = (Double(nonCachedInput) / 1_000_000.0) * inputPricePerMillionUSD
            + (Double(cachedInput) / 1_000_000.0) * (inputPricePerMillionUSD * 0.25)
        let outputCost = (Double(max(0, usage.outputTokens)) / 1_000_000.0) * outputPricePerMillionUSD
        return inputCost + outputCost
    }
}

public enum AuthSourcePreference: String, Sendable, Codable, Equatable, Hashable, CaseIterable {
    case auto
    case keychain
    case cliCredential = "cli_credential"
    case environment
    case none
}

public enum CredentialSourceKind: String, Sendable, Codable, Equatable, Hashable, CaseIterable {
    case keychain
    case codexCLI = "codex_cli"
    case claudeCodeKeychain = "claude_code_keychain"
    case claudeCodeFile = "claude_code_file"
    case claudeSettingsEnv = "claude_settings_env"
    case geminiCLI = "gemini_cli"
    case magpieLocal = "magpie_local"
    case environment
    case localNoAuth = "local_no_auth"

    public var displayName: String {
        switch self {
        case .keychain: return "应用 Keychain"
        case .codexCLI: return "Codex CLI"
        case .claudeCodeKeychain: return "Claude Code Keychain"
        case .claudeCodeFile: return "Claude Code 凭据文件"
        case .claudeSettingsEnv: return "Claude Settings"
        case .geminiCLI: return "Gemini CLI"
        case .magpieLocal: return "Magpie 本地网关"
        case .environment: return "环境变量"
        case .localNoAuth: return "本地免鉴权"
        }
    }
}

public struct DiscoveredCredential: Sendable, Codable, Equatable, Hashable, Identifiable {
    public var id: String { "\(vendor.rawValue):\(sourceKind.rawValue)" }
    public var vendor: VendorID
    public var sourceKind: CredentialSourceKind
    public var sourceDetail: String
    public var maskedPreview: String
    public var authMode: String?
    public var baseURLHint: String?
    public var isAvailable: Bool

    public init(
        vendor: VendorID,
        sourceKind: CredentialSourceKind,
        sourceDetail: String,
        maskedPreview: String,
        authMode: String? = nil,
        baseURLHint: String? = nil,
        isAvailable: Bool = true
    ) {
        self.vendor = vendor
        self.sourceKind = sourceKind
        self.sourceDetail = sourceDetail
        self.maskedPreview = maskedPreview
        self.authMode = authMode
        self.baseURLHint = baseURLHint
        self.isAvailable = isAvailable
    }
}

public struct ProviderConfig: Sendable, Codable, Equatable, Hashable, Identifiable {
    public var id: VendorID { vendor }
    public var vendor: VendorID
    public var baseURL: String
    public var authPreference: AuthSourcePreference
    public var customModelIDs: [String]
    public var isEnabled: Bool

    public init(
        vendor: VendorID,
        baseURL: String? = nil,
        authPreference: AuthSourcePreference = .auto,
        customModelIDs: [String] = [],
        isEnabled: Bool = true
    ) {
        self.vendor = vendor
        self.baseURL = baseURL ?? vendor.defaultBaseURL
        self.authPreference = authPreference
        self.customModelIDs = customModelIDs
        self.isEnabled = isEnabled
    }
}
