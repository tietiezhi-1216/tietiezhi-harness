import Foundation
@testable import TietiezhiHarnessCore

struct MockLLMResponse: Sendable {
    var events: [LLMStreamEvent]
    var delayNanoseconds: UInt64
    var errorDescription: String?
    var httpErrorStatus: Int?

    init(
        events: [LLMStreamEvent],
        delayNanoseconds: UInt64 = 0,
        errorDescription: String? = nil,
        httpErrorStatus: Int? = nil
    ) {
        self.events = events
        self.delayNanoseconds = delayNanoseconds
        self.errorDescription = errorDescription
        self.httpErrorStatus = httpErrorStatus
    }

    static func text(
        _ content: String,
        reasoning: String? = nil,
        usage: TokenUsage? = TokenUsage(inputTokens: 40, outputTokens: 16),
        delayNanoseconds: UInt64 = 0
    ) -> MockLLMResponse {
        var events: [LLMStreamEvent] = []
        if let reasoning, !reasoning.isEmpty {
            events.append(.reasoningDelta(reasoning))
        }
        if !content.isEmpty {
            let mid = content.index(content.startIndex, offsetBy: content.count / 2)
            let part1 = String(content[..<mid])
            let part2 = String(content[mid...])
            if !part1.isEmpty { events.append(.textDelta(part1)) }
            if !part2.isEmpty { events.append(.textDelta(part2)) }
        }
        if let usage {
            events.append(.usage(usage))
        }
        events.append(.completed(finishReason: "stop"))
        return MockLLMResponse(events: events, delayNanoseconds: delayNanoseconds)
    }

    static func toolCalls(
        _ calls: [(id: String, name: String, argumentsJSON: String)],
        prefaceText: String = "",
        usage: TokenUsage? = TokenUsage(inputTokens: 60, outputTokens: 24),
        delayNanoseconds: UInt64 = 0
    ) -> MockLLMResponse {
        var events: [LLMStreamEvent] = []
        if !prefaceText.isEmpty {
            events.append(.textDelta(prefaceText))
        }
        for (idx, call) in calls.enumerated() {
            let split = call.argumentsJSON.index(
                call.argumentsJSON.startIndex,
                offsetBy: call.argumentsJSON.count / 2
            )
            let arg1 = String(call.argumentsJSON[..<split])
            let arg2 = String(call.argumentsJSON[split...])
            events.append(.toolCallDelta(index: idx, id: call.id, name: call.name, argumentsDelta: arg1))
            if !arg2.isEmpty {
                events.append(.toolCallDelta(index: idx, id: nil, name: nil, argumentsDelta: arg2))
            }
        }
        if let usage {
            events.append(.usage(usage))
        }
        events.append(.completed(finishReason: "tool_calls"))
        return MockLLMResponse(events: events, delayNanoseconds: delayNanoseconds)
    }

    static func failure(statusCode: Int = 500, body: String = "Mock error") -> MockLLMResponse {
        MockLLMResponse(events: [], errorDescription: body, httpErrorStatus: statusCode)
    }
}

final class MockLLMClient: LLMClientProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (LLMRequest) -> MockLLMResponse

    private let lock = NSLock()
    private var queuedResponses: [MockLLMResponse]
    private var handler: Handler?
    private var _recordedRequests: [LLMRequest] = []

    init(responses: [MockLLMResponse] = [], handler: Handler? = nil) {
        self.queuedResponses = responses
        self.handler = handler
    }

    var recordedRequests: [LLMRequest] {
        lock.withLock { _recordedRequests }
    }

    func enqueue(_ response: MockLLMResponse) {
        lock.withLock { queuedResponses.append(response) }
    }

    func streamChat(_ request: LLMRequest) -> AsyncThrowingStream<LLMStreamEvent, Error> {
        let selectedResponse: MockLLMResponse = lock.withLock {
            _recordedRequests.append(request)
            if !queuedResponses.isEmpty {
                return queuedResponses.removeFirst()
            }
            if let handler {
                return handler(request)
            }
            return MockLLMResponse.text("Mock response for: \(request.messages.last?.content ?? "")")
        }

        return AsyncThrowingStream { continuation in
            let task = Task {
                if selectedResponse.delayNanoseconds > 0 {
                    do {
                        try await Task.sleep(nanoseconds: selectedResponse.delayNanoseconds)
                    } catch {
                        continuation.finish(throwing: CancellationError())
                        return
                    }
                }
                if let status = selectedResponse.httpErrorStatus {
                    continuation.finish(throwing: LLMClientError.httpError(
                        statusCode: status,
                        body: selectedResponse.errorDescription ?? "Mock error"
                    ))
                    return
                }
                for event in selectedResponse.events {
                    if Task.isCancelled {
                        continuation.finish(throwing: CancellationError())
                        return
                    }
                    continuation.yield(event)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias RequestHandler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private final class HandlerRegistry: @unchecked Sendable {
        private let lock = NSLock()
        private var handlersByID: [String: RequestHandler] = [:]

        func register(token: String, handler: @escaping RequestHandler) {
            lock.withLock { handlersByID[token] = handler }
        }

        func unregister(token: String) {
            lock.withLock { _ = handlersByID.removeValue(forKey: token) }
        }

        func handler(for token: String) -> RequestHandler? {
            lock.withLock { handlersByID[token] }
        }
    }

    private static let registry = HandlerRegistry()
    static let sessionHeader = "X-Tietiezhi-Mock-ID"

    static func makeIsolatedSession(handler: @escaping RequestHandler) -> (session: URLSession, token: String) {
        let token = UUID().uuidString
        registry.register(token: token, handler: handler)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        config.httpAdditionalHeaders = [sessionHeader: token]
        return (URLSession(configuration: config), token)
    }

    static func unregister(token: String) {
        registry.unregister(token: token)
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.value(forHTTPHeaderField: sessionHeader) != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let token = request.value(forHTTPHeaderField: Self.sessionHeader),
              let handler = Self.registry.handler(for: token) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class MockKeychainStorage: KeychainStorageProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [VendorID: String]

    init(initial: [VendorID: String] = [:]) {
        self.storage = initial
    }

    func saveSecret(_ secret: String, for vendor: VendorID) throws {
        lock.withLock { storage[vendor] = secret }
    }

    func readSecret(for vendor: VendorID) throws -> String? {
        lock.withLock {
            guard let value = storage[vendor], !value.isEmpty else { return nil }
            return value
        }
    }

    func hasSecret(for vendor: VendorID) throws -> Bool {
        lock.withLock {
            guard let value = storage[vendor] else { return false }
            return !value.isEmpty
        }
    }

    func deleteSecret(for vendor: VendorID) throws {
        lock.withLock { _ = storage.removeValue(forKey: vendor) }
    }
}

final class MockExternalKeychainReader: ExternalKeychainReaderProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private let items: [String: String]
    private(set) var hasItemCalls: [String] = []
    private(set) var readSecretCalls: [String] = []

    init(items: [String: String] = [:]) {
        self.items = items
    }

    func hasItem(service: String, account: String?) -> Bool {
        lock.withLock {
            hasItemCalls.append(service)
            return items[service] != nil
        }
    }

    func readSecret(service: String, account: String?) -> String? {
        lock.withLock {
            readSecretCalls.append(service)
            return items[service]
        }
    }
}

struct TempDirectoryFixture: Sendable {
    let url: URL

    init(prefix: String = "tietiezhi-test") throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.url = dir
    }

    var path: String { url.path }

    func fileURL(_ relativePath: String) -> URL {
        url.appendingPathComponent(relativePath)
    }

    func writeFile(_ relativePath: String, content: String) throws {
        let target = fileURL(relativePath)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: target, atomically: true, encoding: .utf8)
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: url)
    }
}
