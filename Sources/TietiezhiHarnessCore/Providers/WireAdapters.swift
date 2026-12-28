import Foundation

public enum JSONValue: Sendable, Codable, Equatable, Hashable {
    case string(String)
    case number(Double)
    case integer(Int)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? container.decode(Int.self) {
            self = .integer(i)
        } else if let d = try? container.decode(Double.self) {
            self = .number(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSONValue")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let v): try container.encode(v)
        case .number(let v): try container.encode(v)
        case .integer(let v): try container.encode(v)
        case .bool(let v): try container.encode(v)
        case .array(let v): try container.encode(v)
        case .object(let v): try container.encode(v)
        case .null: try container.encodeNil()
        }
    }

    public var foundationObject: Any {
        switch self {
        case .string(let v): return v
        case .number(let v): return v
        case .integer(let v): return v
        case .bool(let v): return v
        case .array(let v): return v.map(\.foundationObject)
        case .object(let v): return v.mapValues(\.foundationObject)
        case .null: return NSNull()
        }
    }
}

public struct LLMToolSchema: Sendable, Codable, Equatable, Hashable {
    public var name: String
    public var description: String
    public var parameters: [String: JSONValue]

    public init(name: String, description: String, parameters: [String: JSONValue]) {
        self.name = name
        self.description = description
        self.parameters = parameters
    }
}

public struct LLMRequest: Sendable, Equatable {
    public var vendor: VendorID
    public var model: ModelDescriptor
    public var baseURL: String
    public var apiKey: String?
    public var authMode: String?
    public var systemPrompt: String?
    public var messages: [ChatMessage]
    public var tools: [LLMToolSchema]
    public var thinkingLevel: ThinkingLevel
    public var maxOutputTokens: Int?
    public var temperature: Double?

    public init(
        vendor: VendorID,
        model: ModelDescriptor,
        baseURL: String? = nil,
        apiKey: String? = nil,
        authMode: String? = nil,
        systemPrompt: String? = nil,
        messages: [ChatMessage],
        tools: [LLMToolSchema] = [],
        thinkingLevel: ThinkingLevel = .medium,
        maxOutputTokens: Int? = nil,
        temperature: Double? = nil
    ) {
        self.vendor = vendor
        self.model = model
        self.baseURL = baseURL ?? vendor.defaultBaseURL
        self.apiKey = apiKey
        self.authMode = authMode
        self.systemPrompt = systemPrompt
        self.messages = messages
        self.tools = tools
        self.thinkingLevel = thinkingLevel
        self.maxOutputTokens = maxOutputTokens
        self.temperature = temperature
    }
}

public enum LLMStreamEvent: Sendable, Equatable {
    case responseModel(String)
    case textDelta(String)
    case reasoningDelta(String)
    case toolCallDelta(index: Int, id: String?, name: String?, argumentsDelta: String)
    case usage(TokenUsage)
    case completed(finishReason: String?)
}

public enum LLMClientError: Error, LocalizedError, Sendable {
    case invalidURL(String)
    case missingCredential(VendorID)
    case httpError(statusCode: Int, body: String)
    case invalidResponse
    case streamDecodingError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "Invalid provider URL: \(url)"
        case .missingCredential(let vendor):
            return "Missing credential for \(vendor.displayName)"
        case .httpError(let statusCode, let body):
            let trimmed = body.prefix(400)
            return "Provider HTTP \(statusCode): \(trimmed)"
        case .invalidResponse:
            return "Invalid HTTP response from provider"
        case .streamDecodingError(let msg):
            return "Stream decoding error: \(msg)"
        }
    }
}

public enum WireAdapters {
    public static let codexResponsesEndpoint = "https://chatgpt.com/backend-api/codex/responses"

    public static func buildURLRequest(for request: LLMRequest) throws -> URLRequest {
        if request.vendor.requiresAuthByDefault && (request.apiKey?.isEmpty ?? true) && request.authMode != "none" {
            throw LLMClientError.missingCredential(request.vendor)
        }

        let endpointURL = try resolveEndpointURL(for: request)
        var urlRequest = URLRequest(url: endpointURL)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 180
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")

        applyAuthHeaders(for: request, to: &urlRequest)
        let body = buildRequestBody(for: request)
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        return urlRequest
    }

    public static func resolveEndpointURL(for request: LLMRequest) throws -> URL {
        let trimmedBase = request.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        let fullString: String
        switch request.model.wireProtocol {
        case .openAIChatCompletions:
            fullString = trimmedBase.hasSuffix("/chat/completions") ? trimmedBase : "\(trimmedBase)/chat/completions"
        case .openAIResponses:
            if request.authMode == "chatgpt_oauth", trimmedBase == VendorID.openai.defaultBaseURL {
                fullString = codexResponsesEndpoint
            } else {
                fullString = trimmedBase.hasSuffix("/responses") ? trimmedBase : "\(trimmedBase)/responses"
            }
        case .anthropicMessages:
            fullString = trimmedBase.hasSuffix("/messages") ? trimmedBase : "\(trimmedBase)/messages"
        case .geminiGenerateContent:
            if trimmedBase.contains(":streamGenerateContent") {
                fullString = trimmedBase
            } else {
                fullString = "\(trimmedBase)/models/\(request.model.id):streamGenerateContent?alt=sse"
            }
        }

        guard let url = URL(string: fullString) else {
            throw LLMClientError.invalidURL(fullString)
        }
        return url
    }

    public static func applyAuthHeaders(for request: LLMRequest, to urlRequest: inout URLRequest) {
        guard let secret = request.apiKey, !secret.isEmpty else { return }

        switch request.model.wireProtocol {
        case .openAIChatCompletions, .openAIResponses:
            urlRequest.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        case .anthropicMessages:
            urlRequest.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            if request.authMode == "claude_oauth" {
                urlRequest.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
                urlRequest.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
            } else if request.authMode == "bearer_token" {
                urlRequest.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
            } else {
                urlRequest.setValue(secret, forHTTPHeaderField: "x-api-key")
            }
        case .geminiGenerateContent:
            if request.authMode == "google_oauth" {
                urlRequest.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
            } else {
                urlRequest.setValue(secret, forHTTPHeaderField: "x-goog-api-key")
            }
        }
    }

    public static func buildRequestBody(for request: LLMRequest) -> [String: Any] {
        switch request.model.wireProtocol {
        case .openAIChatCompletions:
            return buildOpenAIChatBody(request)
        case .openAIResponses:
            return buildOpenAIResponsesBody(request)
        case .anthropicMessages:
            return buildAnthropicBody(request)
        case .geminiGenerateContent:
            return buildGeminiBody(request)
        }
    }

    // MARK: - Protocol Body Builders

    private static func buildOpenAIChatBody(_ request: LLMRequest) -> [String: Any] {
        var wireMessages: [[String: Any]] = []
        if let system = request.systemPrompt, !system.isEmpty {
            wireMessages.append(["role": "system", "content": system])
        }
        for msg in request.messages {
            switch msg.role {
            case .system, .user:
                wireMessages.append(["role": msg.role.rawValue, "content": msg.content])
            case .assistant:
                var item: [String: Any] = ["role": "assistant", "content": msg.content]
                if !msg.toolCalls.isEmpty {
                    item["tool_calls"] = msg.toolCalls.map { call in
                        [
                            "id": call.id,
                            "type": "function",
                            "function": [
                                "name": call.name,
                                "arguments": call.argumentsJSON,
                            ],
                        ]
                    }
                }
                wireMessages.append(item)
            case .tool:
                var item: [String: Any] = [
                    "role": "tool",
                    "content": msg.content,
                    "tool_call_id": msg.toolCallID ?? "",
                ]
                if let name = msg.toolName {
                    item["name"] = name
                }
                wireMessages.append(item)
            }
        }

        var body: [String: Any] = [
            "model": request.model.id,
            "messages": wireMessages,
            "stream": true,
            "stream_options": ["include_usage": true],
            "max_tokens": request.maxOutputTokens ?? request.model.maxOutputTokens,
        ]
        if let temperature = request.temperature {
            body["temperature"] = temperature
        }
        if request.model.supportsToolCalls && !request.tools.isEmpty {
            body["tools"] = request.tools.map { schema in
                [
                    "type": "function",
                    "function": [
                        "name": schema.name,
                        "description": schema.description,
                        "parameters": schema.parameters.mapValues(\.foundationObject),
                    ],
                ]
            }
        }
        ThinkingLevelMapper.apply(
            level: request.thinkingLevel,
            wireProtocol: .openAIChatCompletions,
            model: request.model,
            to: &body
        )
        return body
    }

    private static func buildOpenAIResponsesBody(_ request: LLMRequest) -> [String: Any] {
        var inputItems: [[String: Any]] = []
        for msg in request.messages {
            switch msg.role {
            case .system, .user:
                inputItems.append(["role": msg.role.rawValue, "content": msg.content])
            case .assistant:
                if !msg.content.isEmpty {
                    inputItems.append(["role": "assistant", "content": msg.content])
                }
                for call in msg.toolCalls {
                    inputItems.append([
                        "type": "function_call",
                        "call_id": call.id,
                        "name": call.name,
                        "arguments": call.argumentsJSON,
                    ])
                }
            case .tool:
                inputItems.append([
                    "type": "function_call_output",
                    "call_id": msg.toolCallID ?? "",
                    "output": msg.content,
                ])
            }
        }

        var body: [String: Any] = [
            "model": request.model.id,
            "input": inputItems,
            "stream": true,
            "max_output_tokens": request.maxOutputTokens ?? request.model.maxOutputTokens,
        ]
        if let system = request.systemPrompt, !system.isEmpty {
            body["instructions"] = system
        }
        if request.model.supportsToolCalls && !request.tools.isEmpty {
            body["tools"] = request.tools.map { schema in
                [
                    "type": "function",
                    "name": schema.name,
                    "description": schema.description,
                    "parameters": schema.parameters.mapValues(\.foundationObject),
                ]
            }
        }
        ThinkingLevelMapper.apply(
            level: request.thinkingLevel,
            wireProtocol: .openAIResponses,
            model: request.model,
            to: &body
        )
        return body
    }

    private static func buildAnthropicBody(_ request: LLMRequest) -> [String: Any] {
        var wireMessages: [[String: Any]] = []
        var systemParts: [String] = []
        if let system = request.systemPrompt, !system.isEmpty {
            systemParts.append(system)
        }

        for msg in request.messages {
            switch msg.role {
            case .system:
                if !msg.content.isEmpty {
                    systemParts.append(msg.content)
                }
            case .user:
                wireMessages.append(["role": "user", "content": msg.content])
            case .assistant:
                var blocks: [[String: Any]] = []
                if !msg.content.isEmpty {
                    blocks.append(["type": "text", "text": msg.content])
                }
                for call in msg.toolCalls {
                    let inputDict = (try? JSONSerialization.jsonObject(with: Data(call.argumentsJSON.utf8)) as? [String: Any]) ?? [:]
                    blocks.append([
                        "type": "tool_use",
                        "id": call.id,
                        "name": call.name,
                        "input": inputDict,
                    ])
                }
                if blocks.isEmpty {
                    blocks.append(["type": "text", "text": ""])
                }
                wireMessages.append(["role": "assistant", "content": blocks])
            case .tool:
                let block: [String: Any] = [
                    "type": "tool_result",
                    "tool_use_id": msg.toolCallID ?? "",
                    "content": msg.content,
                ]
                if var last = wireMessages.last,
                   (last["role"] as? String) == "user",
                   var existingBlocks = last["content"] as? [[String: Any]] {
                    existingBlocks.append(block)
                    last["content"] = existingBlocks
                    wireMessages[wireMessages.count - 1] = last
                } else {
                    wireMessages.append(["role": "user", "content": [block]])
                }
            }
        }

        var body: [String: Any] = [
            "model": request.model.id,
            "messages": wireMessages,
            "stream": true,
            "max_tokens": request.maxOutputTokens ?? request.model.maxOutputTokens,
        ]
        if !systemParts.isEmpty {
            body["system"] = systemParts.joined(separator: "\n\n")
        }
        if let temperature = request.temperature, request.thinkingLevel == .off {
            body["temperature"] = temperature
        }
        if request.model.supportsToolCalls && !request.tools.isEmpty {
            body["tools"] = request.tools.map { schema in
                [
                    "name": schema.name,
                    "description": schema.description,
                    "input_schema": schema.parameters.mapValues(\.foundationObject),
                ]
            }
        }
        ThinkingLevelMapper.apply(
            level: request.thinkingLevel,
            wireProtocol: .anthropicMessages,
            model: request.model,
            to: &body
        )
        return body
    }

    private static func buildGeminiBody(_ request: LLMRequest) -> [String: Any] {
        var contents: [[String: Any]] = []
        var systemParts: [String] = []
        if let system = request.systemPrompt, !system.isEmpty {
            systemParts.append(system)
        }

        for msg in request.messages {
            switch msg.role {
            case .system:
                if !msg.content.isEmpty { systemParts.append(msg.content) }
            case .user:
                contents.append(["role": "user", "parts": [["text": msg.content]]])
            case .assistant:
                var parts: [[String: Any]] = []
                if !msg.content.isEmpty {
                    parts.append(["text": msg.content])
                }
                for call in msg.toolCalls {
                    let argsDict = (try? JSONSerialization.jsonObject(with: Data(call.argumentsJSON.utf8)) as? [String: Any]) ?? [:]
                    parts.append([
                        "functionCall": [
                            "name": call.name,
                            "args": argsDict,
                        ],
                    ])
                }
                if !parts.isEmpty {
                    contents.append(["role": "model", "parts": parts])
                }
            case .tool:
                let part: [String: Any] = [
                    "functionResponse": [
                        "name": msg.toolName ?? "tool",
                        "response": ["result": msg.content],
                    ],
                ]
                contents.append(["role": "user", "parts": [part]])
            }
        }

        var generationConfig: [String: Any] = [
            "maxOutputTokens": request.maxOutputTokens ?? request.model.maxOutputTokens,
        ]
        if let temperature = request.temperature {
            generationConfig["temperature"] = temperature
        }

        var body: [String: Any] = [
            "contents": contents,
            "generationConfig": generationConfig,
        ]
        if !systemParts.isEmpty {
            body["systemInstruction"] = ["parts": [["text": systemParts.joined(separator: "\n\n")]]]
        }
        if request.model.supportsToolCalls && !request.tools.isEmpty {
            body["tools"] = [[
                "functionDeclarations": request.tools.map { schema in
                    [
                        "name": schema.name,
                        "description": schema.description,
                        "parameters": schema.parameters.mapValues(\.foundationObject),
                    ]
                },
            ]]
        }
        ThinkingLevelMapper.apply(
            level: request.thinkingLevel,
            wireProtocol: .geminiGenerateContent,
            model: request.model,
            to: &body
        )
        return body
    }
}
