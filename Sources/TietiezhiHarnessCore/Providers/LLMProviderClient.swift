import Foundation

public protocol LLMClientProtocol: Sendable {
    func streamChat(_ request: LLMRequest) -> AsyncThrowingStream<LLMStreamEvent, Error>
}

public final class URLSessionLLMClient: LLMClientProtocol, Sendable {
    public let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func streamChat(_ request: LLMRequest) -> AsyncThrowingStream<LLMStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try WireAdapters.buildURLRequest(for: request)
                    let (bytes, response) = try await session.bytes(for: urlRequest)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw LLMClientError.invalidResponse
                    }

                    if !(200...299).contains(httpResponse.statusCode) {
                        var errorData = Data()
                        for try await byte in bytes {
                            if Task.isCancelled { throw CancellationError() }
                            errorData.append(byte)
                            if errorData.count >= 16_384 { break }
                        }
                        let body = String(decoding: errorData, as: UTF8.self)
                        throw LLMClientError.httpError(statusCode: httpResponse.statusCode, body: body)
                    }

                    var parser = SSEEventParser(wireProtocol: request.model.wireProtocol, model: request.model)
                    var lineBuffer = Data()
                    var currentEventName: String?
                    var dataLines: [String] = []

                    func flushFrame() throws {
                        guard !dataLines.isEmpty else {
                            currentEventName = nil
                            return
                        }
                        let payload = dataLines.joined(separator: "\n")
                        let events = try parser.parseFrame(eventName: currentEventName, dataPayload: payload)
                        for event in events {
                            continuation.yield(event)
                        }
                        currentEventName = nil
                        dataLines.removeAll(keepingCapacity: true)
                    }

                    for try await byte in bytes {
                        if Task.isCancelled { throw CancellationError() }
                        if byte == 0x0A { // '\n'
                            if lineBuffer.last == 0x0D { // strip '\r'
                                lineBuffer.removeLast()
                            }
                            let line = String(decoding: lineBuffer, as: UTF8.self)
                            lineBuffer.removeAll(keepingCapacity: true)

                            if line.isEmpty {
                                try flushFrame()
                            } else if line.hasPrefix(":") {
                                continue
                            } else if line.hasPrefix("event:") {
                                currentEventName = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                            } else if line.hasPrefix("data:") {
                                let value = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                                dataLines.append(value)
                            }
                        } else {
                            lineBuffer.append(byte)
                        }
                    }

                    if Task.isCancelled { throw CancellationError() }
                    if !lineBuffer.isEmpty {
                        if lineBuffer.last == 0x0D {
                            lineBuffer.removeLast()
                        }
                        let line = String(decoding: lineBuffer, as: UTF8.self)
                        if line.hasPrefix("event:") {
                            currentEventName = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            dataLines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                        }
                    }
                    try flushFrame()

                    if !parser.didEmitCompleted {
                        continuation.yield(.completed(finishReason: parser.lastFinishReason))
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let urlError as URLError where urlError.code == .cancelled {
                    if Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: CancellationError())
                    }
                } catch let nsError as NSError where nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                    if Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: CancellationError())
                    }
                } catch {
                    if Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

public struct SSEEventParser: Sendable {
    public let wireProtocol: WireProtocol
    public let model: ModelDescriptor
    public private(set) var didEmitCompleted: Bool = false
    public private(set) var lastFinishReason: String?

    private var anthropicInputTokens: Int = 0
    private var anthropicCachedInputTokens: Int = 0
    private var responsesItemIndexByID: [String: Int] = [:]
    private var nextResponsesToolIndex: Int = 0
    private var geminiToolCounter: Int = 0
    private var lastEmittedResponseModel: String?

    public init(wireProtocol: WireProtocol, model: ModelDescriptor) {
        self.wireProtocol = wireProtocol
        self.model = model
    }

    private mutating func appendResponseModelIfChanged(_ raw: String?, to events: inout [LLMStreamEvent]) {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed != lastEmittedResponseModel else {
            return
        }
        lastEmittedResponseModel = trimmed
        events.append(.responseModel(trimmed))
    }

    public mutating func parseFrame(eventName: String?, dataPayload: String) throws -> [LLMStreamEvent] {
        let trimmed = dataPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed == "[DONE]" {
            didEmitCompleted = true
            return [.completed(finishReason: lastFinishReason ?? "stop")]
        }

        guard let data = trimmed.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        switch wireProtocol {
        case .openAIChatCompletions:
            return parseOpenAIChat(json)
        case .openAIResponses:
            return parseOpenAIResponses(eventName: eventName, json: json)
        case .anthropicMessages:
            return parseAnthropic(eventName: eventName, json: json)
        case .geminiGenerateContent:
            return parseGemini(json)
        }
    }

    private mutating func parseOpenAIChat(_ json: [String: Any]) -> [LLMStreamEvent] {
        var events: [LLMStreamEvent] = []
        appendResponseModelIfChanged(json["model"] as? String, to: &events)

        if let choices = json["choices"] as? [[String: Any]], let first = choices.first {
            if let delta = first["delta"] as? [String: Any] {
                if let reasoning = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String),
                   !reasoning.isEmpty {
                    events.append(.reasoningDelta(reasoning))
                }
                if let text = delta["content"] as? String, !text.isEmpty {
                    events.append(.textDelta(text))
                }
                if let toolCalls = delta["tool_calls"] as? [[String: Any]] {
                    for tc in toolCalls {
                        let index = (tc["index"] as? Int) ?? 0
                        let id = tc["id"] as? String
                        let fn = tc["function"] as? [String: Any]
                        let name = fn?["name"] as? String
                        let args = (fn?["arguments"] as? String) ?? ""
                        events.append(.toolCallDelta(index: index, id: id, name: name, argumentsDelta: args))
                    }
                }
            }
            if let finish = first["finish_reason"] as? String {
                lastFinishReason = finish
            }
        }

        if let usageDict = json["usage"] as? [String: Any] {
            let input = (usageDict["prompt_tokens"] as? Int) ?? 0
            let output = (usageDict["completion_tokens"] as? Int) ?? 0
            let completionDetails = usageDict["completion_tokens_details"] as? [String: Any]
            let promptDetails = usageDict["prompt_tokens_details"] as? [String: Any]
            let reasoning = (completionDetails?["reasoning_tokens"] as? Int) ?? 0
            let cached = (promptDetails?["cached_tokens"] as? Int) ?? 0
            var usage = TokenUsage(
                inputTokens: input,
                outputTokens: output,
                reasoningTokens: reasoning,
                cachedInputTokens: cached
            )
            usage.estimatedCostUSD = model.estimateCostUSD(for: usage)
            events.append(.usage(usage))
        }

        return events
    }

    private mutating func parseOpenAIResponses(eventName: String?, json: [String: Any]) -> [LLMStreamEvent] {
        let type = (json["type"] as? String) ?? eventName ?? ""
        var events: [LLMStreamEvent] = []
        let responseModel = ((json["response"] as? [String: Any])?["model"] as? String) ?? (json["model"] as? String)
        appendResponseModelIfChanged(responseModel, to: &events)

        switch type {
        case "response.output_text.delta":
            if let delta = json["delta"] as? String, !delta.isEmpty {
                events.append(.textDelta(delta))
            }
        case "response.reasoning_summary_text.delta", "response.reasoning_text.delta":
            if let delta = json["delta"] as? String, !delta.isEmpty {
                events.append(.reasoningDelta(delta))
            }
        case "response.output_item.added":
            if let item = json["item"] as? [String: Any], (item["type"] as? String) == "function_call" {
                let itemID = (item["id"] as? String) ?? (item["call_id"] as? String) ?? UUID().uuidString
                let index = (json["output_index"] as? Int) ?? nextResponsesToolIndex
                responsesItemIndexByID[itemID] = index
                nextResponsesToolIndex = max(nextResponsesToolIndex, index + 1)
                let callID = (item["call_id"] as? String) ?? itemID
                let name = item["name"] as? String
                let args = (item["arguments"] as? String) ?? ""
                events.append(.toolCallDelta(index: index, id: callID, name: name, argumentsDelta: args))
            }
        case "response.function_call_arguments.delta":
            let itemID = json["item_id"] as? String
            let index = (itemID.flatMap { responsesItemIndexByID[$0] }) ?? (json["output_index"] as? Int) ?? 0
            let delta = (json["delta"] as? String) ?? ""
            events.append(.toolCallDelta(index: index, id: nil, name: nil, argumentsDelta: delta))
        case "response.completed":
            if let response = json["response"] as? [String: Any],
               let usageDict = response["usage"] as? [String: Any] {
                let input = (usageDict["input_tokens"] as? Int) ?? 0
                let output = (usageDict["output_tokens"] as? Int) ?? 0
                let outDetails = usageDict["output_tokens_details"] as? [String: Any]
                let inDetails = usageDict["input_tokens_details"] as? [String: Any]
                let reasoning = (outDetails?["reasoning_tokens"] as? Int) ?? 0
                let cached = (inDetails?["cached_tokens"] as? Int) ?? 0
                var usage = TokenUsage(
                    inputTokens: input,
                    outputTokens: output,
                    reasoningTokens: reasoning,
                    cachedInputTokens: cached
                )
                usage.estimatedCostUSD = model.estimateCostUSD(for: usage)
                events.append(.usage(usage))
            }
            didEmitCompleted = true
            lastFinishReason = "completed"
            events.append(.completed(finishReason: "completed"))
        default:
            break
        }

        return events
    }

    private mutating func parseAnthropic(eventName: String?, json: [String: Any]) -> [LLMStreamEvent] {
        let type = (json["type"] as? String) ?? eventName ?? ""
        var events: [LLMStreamEvent] = []

        switch type {
        case "message_start":
            if let message = json["message"] as? [String: Any] {
                appendResponseModelIfChanged(message["model"] as? String, to: &events)
                if let usageDict = message["usage"] as? [String: Any] {
                    anthropicInputTokens = (usageDict["input_tokens"] as? Int) ?? 0
                    anthropicCachedInputTokens = (usageDict["cache_read_input_tokens"] as? Int) ?? 0
                }
            }
        case "content_block_start":
            if let index = json["index"] as? Int,
               let block = json["content_block"] as? [String: Any],
               (block["type"] as? String) == "tool_use" {
                let id = block["id"] as? String
                let name = block["name"] as? String
                events.append(.toolCallDelta(index: index, id: id, name: name, argumentsDelta: ""))
            }
        case "content_block_delta":
            let index = (json["index"] as? Int) ?? 0
            if let delta = json["delta"] as? [String: Any] {
                switch delta["type"] as? String {
                case "text_delta":
                    if let text = delta["text"] as? String, !text.isEmpty {
                        events.append(.textDelta(text))
                    }
                case "thinking_delta":
                    if let thinking = delta["thinking"] as? String, !thinking.isEmpty {
                        events.append(.reasoningDelta(thinking))
                    }
                case "input_json_delta":
                    if let partial = delta["partial_json"] as? String {
                        events.append(.toolCallDelta(index: index, id: nil, name: nil, argumentsDelta: partial))
                    }
                default:
                    break
                }
            }
        case "message_delta":
            if let delta = json["delta"] as? [String: Any],
               let stopReason = delta["stop_reason"] as? String {
                lastFinishReason = stopReason
            }
            if let usageDict = json["usage"] as? [String: Any] {
                let output = (usageDict["output_tokens"] as? Int) ?? 0
                var usage = TokenUsage(
                    inputTokens: anthropicInputTokens,
                    outputTokens: output,
                    reasoningTokens: 0,
                    cachedInputTokens: anthropicCachedInputTokens
                )
                usage.estimatedCostUSD = model.estimateCostUSD(for: usage)
                events.append(.usage(usage))
            }
        case "message_stop":
            didEmitCompleted = true
            events.append(.completed(finishReason: lastFinishReason ?? "end_turn"))
        default:
            break
        }

        return events
    }

    private mutating func parseGemini(_ json: [String: Any]) -> [LLMStreamEvent] {
        var events: [LLMStreamEvent] = []
        appendResponseModelIfChanged(json["modelVersion"] as? String, to: &events)

        if let candidates = json["candidates"] as? [[String: Any]], let first = candidates.first {
            if let content = first["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                for part in parts {
                    if let isThought = part["thought"] as? Bool, isThought,
                       let text = part["text"] as? String, !text.isEmpty {
                        events.append(.reasoningDelta(text))
                    } else if let text = part["text"] as? String, !text.isEmpty {
                        events.append(.textDelta(text))
                    } else if let fnCall = part["functionCall"] as? [String: Any] {
                        let name = fnCall["name"] as? String
                        let argsObj = fnCall["args"] ?? [:]
                        let argsData = (try? JSONSerialization.data(withJSONObject: argsObj)) ?? Data("{}".utf8)
                        let argsJSON = String(decoding: argsData, as: UTF8.self)
                        let idx = geminiToolCounter
                        geminiToolCounter += 1
                        events.append(.toolCallDelta(
                            index: idx,
                            id: "gemini-call-\(idx)",
                            name: name,
                            argumentsDelta: argsJSON
                        ))
                    }
                }
            }
            if let finish = first["finishReason"] as? String {
                lastFinishReason = finish
            }
        }

        if let usageMeta = json["usageMetadata"] as? [String: Any] {
            let input = (usageMeta["promptTokenCount"] as? Int) ?? 0
            let output = (usageMeta["candidatesTokenCount"] as? Int) ?? 0
            let reasoning = (usageMeta["thoughtsTokenCount"] as? Int) ?? 0
            let cached = (usageMeta["cachedContentTokenCount"] as? Int) ?? 0
            var usage = TokenUsage(
                inputTokens: input,
                outputTokens: output,
                reasoningTokens: reasoning,
                cachedInputTokens: cached
            )
            usage.estimatedCostUSD = model.estimateCostUSD(for: usage)
            events.append(.usage(usage))
        }

        return events
    }
}
