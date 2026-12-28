import Foundation
import Testing
@testable import TietiezhiHarnessCore

private final class SpyExternalKeychainReader: ExternalKeychainReaderProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private let items: [String: String]
    private(set) var hasItemCalls: [String] = []
    private(set) var readSecretCalls: [String] = []

    init(items: [String: String]) {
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

@Suite("M1 Core Smoke Tests")
struct SmokeTests {
    @Test("Conversation and usage models compute rollups accurately")
    func testUsageModels() {
        let u1 = TokenUsage(inputTokens: 100, outputTokens: 50, reasoningTokens: 20, cachedInputTokens: 10, estimatedCostUSD: 0.002)
        let u2 = TokenUsage(inputTokens: 200, outputTokens: 100, reasoningTokens: 0, cachedInputTokens: 50, estimatedCostUSD: 0.004)
        let sum = u1 + u2
        #expect(sum.inputTokens == 300)
        #expect(sum.outputTokens == 150)
        #expect(sum.totalTokens == 450)
        #expect(sum.reasoningTokens == 20)
        #expect(sum.cachedInputTokens == 60)
        #expect(abs((sum.estimatedCostUSD ?? 0) - 0.006) < 0.00001)

        let metrics = UsageQuotaMetrics(
            contextWindowTokens: 1000,
            currentContextTokens: 1200,
            totalUsage: sum,
            modelRequestsCount: 2
        )
        #expect(metrics.contextUtilization == 1.0)
        #expect(metrics.sessionTotalTokens == 450)
        #expect(AgentProfile.builtInPresets.count == 6)
        #expect(AgentProfile.builtInPresets.map(\.name) == ["Tietiezhi", "Builder", "Planner", "Scout", "Keeper", "Courier"])
        #expect(AgentProfile.builtInPresets.map(\.id).contains(AgentProfile.tietiezhiID))
        #expect(AgentProfile.builtInPresets.map(\.id).contains(AgentProfile.defaultDeveloperID))
    }

    @Test("SQLite WAL init, idempotent seeding, and atomic message sequence + usage rollup")
    func testSQLiteStoreBasics() async throws {
        // Verify WAL mode on file-backed DB
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tietiezhi-m1-wal-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dbURL = tempDir.appendingPathComponent("harness.sqlite")
        let fileDB = try SQLiteDatabase(url: dbURL)
        let journalMode = try await fileDB.currentJournalMode()
        #expect(journalMode.lowercased() == "wal")

        // Verify seeding & message operations in :memory:
        let store = try await HarnessStore.open(url: nil)
        try await store.seedDefaults() // idempotent second call

        let agents = try await store.listAgents()
        #expect(agents.count == AgentProfile.builtInPresets.count)
        let providers = try await store.listProviderConfigs()
        #expect(providers.count == VendorID.allCases.count)
        let tools = try await store.listToolSettings()
        #expect(tools.count == ToolSettingItem.builtInDefaults.count)

        let conv = try await store.createConversation(
            title: "Smoke Conv",
            workspacePath: "/tmp/workspace"
        )
        let m1 = try await store.appendMessage(ChatMessage(
            conversationID: conv.id,
            role: .user,
            content: "Hello"
        ))
        let m2 = try await store.appendMessage(ChatMessage(
            conversationID: conv.id,
            role: .assistant,
            content: "Hi there!",
            usage: TokenUsage(inputTokens: 120, outputTokens: 30, estimatedCostUSD: 0.001)
        ))
        #expect(m1.sequence == 1)
        #expect(m2.sequence == 2)

        let loaded = try await store.loadConversation(id: conv.id)
        #expect(loaded?.totalUsage.inputTokens == 120)
        #expect(loaded?.totalUsage.outputTokens == 30)

        try await store.applyCompaction(
            conversationID: conv.id,
            compactedMessageIDs: [m1.id],
            summary: "User greeted assistant"
        )
        let uncompacted = try await store.listMessages(conversationID: conv.id, includeCompacted: false)
        #expect(uncompacted.count == 1)
        #expect(uncompacted.first?.id == m2.id)
    }

    @Test("Credential discovery is isolated and never reads external Keychain secrets passively")
    func testCredentialDiscoveryIsolation() throws {
        let tempHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("tietiezhi-m1-home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempHome) }

        try FileManager.default.createDirectory(at: tempHome.appendingPathComponent(".codex"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tempHome.appendingPathComponent(".gemini"), withIntermediateDirectories: true)

        let codexAuth = #"{"tokens":{"access_token":"tok_codex_12345678"}}"#
        try codexAuth.write(to: tempHome.appendingPathComponent(".codex/auth.json"), atomically: true, encoding: .utf8)
        let codexToml = #"base_url = "https://custom.codex.example/v1""#
        try codexToml.write(to: tempHome.appendingPathComponent(".codex/config.toml"), atomically: true, encoding: .utf8)

        let geminiAuth = #"{"access_token":"ya29.gemini_secret_9999"}"#
        try geminiAuth.write(to: tempHome.appendingPathComponent(".gemini/oauth_creds.json"), atomically: true, encoding: .utf8)

        let spyKeychain = SpyExternalKeychainReader(items: [
            "Claude Code-credentials": #"{"claudeAiOauth":{"accessToken":"sk-ant-oat01-secret"}}"#,
        ])
        let appKeychain = InMemoryKeychainStorage(initial: [.deepseek: "sk-ds-12345678"])

        let service = CredentialDiscoveryService(
            homeDirectory: tempHome,
            environment: ["GROQ_API_KEY": "gsk_12345678"],
            keychain: appKeychain,
            externalKeychainReader: spyKeychain
        )

        let discovered = service.discoverCredentials()
        // Passive discovery must NEVER call readSecret on external Keychain!
        #expect(spyKeychain.readSecretCalls.isEmpty)
        #expect(spyKeychain.hasItemCalls.contains("Claude Code-credentials"))

        let openai = discovered.first { $0.vendor == .openai }
        #expect(openai?.sourceKind == .codexCLI)
        #expect(openai?.authMode == "chatgpt_oauth")
        #expect(openai?.baseURLHint == "https://custom.codex.example/v1")

        let anthropic = discovered.first { $0.vendor == .anthropic }
        #expect(anthropic?.sourceKind == .claudeCodeKeychain)
        #expect(anthropic?.maskedPreview == "Keychain item present")

        let resolvedClaude = service.resolveSecret(for: .anthropic)
        #expect(resolvedClaude?.secret == "sk-ant-oat01-secret")
        #expect(spyKeychain.readSecretCalls == ["Claude Code-credentials"])

        let ollama = discovered.first { $0.vendor == .ollama }
        #expect(ollama?.sourceKind == .localNoAuth)
    }

    @Test("ModelCatalog covers all 13 vendors and ThinkingLevelMapper formats all protocols")
    func testModelCatalogAndThinkingMapper() throws {
        for vendor in VendorID.allCases {
            let models = ModelCatalog.models(for: vendor, customModelIDs: ["my-custom-\(vendor.rawValue)"])
            #expect(!models.isEmpty)
            #expect(models.contains { $0.id == "my-custom-\(vendor.rawValue)" })
        }

        var respBody: [String: Any] = [:]
        ThinkingLevelMapper.apply(
            level: .high,
            wireProtocol: .openAIResponses,
            model: ModelCatalog.defaultModel(for: .openai),
            to: &respBody
        )
        #expect((respBody["reasoning"] as? [String: String])?["effort"] == "high")

        var chatBody: [String: Any] = [:]
        ThinkingLevelMapper.apply(
            level: .xhigh,
            wireProtocol: .openAIChatCompletions,
            model: ModelCatalog.model(id: "deepseek-reasoner", vendor: .deepseek),
            to: &chatBody
        )
        #expect(chatBody["reasoning_effort"] as? String == "high")

        var claudeBody: [String: Any] = ["max_tokens": 4096]
        ThinkingLevelMapper.apply(
            level: .medium,
            wireProtocol: .anthropicMessages,
            model: ModelCatalog.defaultModel(for: .anthropic),
            to: &claudeBody
        )
        #expect((claudeBody["thinking"] as? [String: Any])?["budget_tokens"] as? Int == 4096)
        #expect((claudeBody["max_tokens"] as? Int ?? 0) >= 4096 + 2048)

        var geminiBody: [String: Any] = [:]
        ThinkingLevelMapper.apply(
            level: .off,
            wireProtocol: .geminiGenerateContent,
            model: ModelCatalog.defaultModel(for: .googleGemini),
            to: &geminiBody
        )
        let genConfig = geminiBody["generationConfig"] as? [String: Any]
        #expect((genConfig?["thinkingConfig"] as? [String: Int])?["thinkingBudget"] == 0)
    }

    @Test("WireAdapters authMode headers/endpoints and SSE parser work across protocols")
    func testWireAdaptersAndSSE() throws {
        let claudeReq = LLMRequest(
            vendor: .anthropic,
            model: ModelCatalog.defaultModel(for: .anthropic),
            apiKey: "oauth-token",
            authMode: "claude_oauth",
            messages: [ChatMessage(conversationID: UUID(), role: .user, content: "Hi")]
        )
        let claudeURLReq = try WireAdapters.buildURLRequest(for: claudeReq)
        #expect(claudeURLReq.value(forHTTPHeaderField: "Authorization") == "Bearer oauth-token")
        #expect(claudeURLReq.value(forHTTPHeaderField: "anthropic-beta") == "oauth-2025-04-20")

        let codexReq = LLMRequest(
            vendor: .openai,
            model: ModelCatalog.defaultModel(for: .openai),
            apiKey: "codex-oauth",
            authMode: "chatgpt_oauth",
            messages: [ChatMessage(conversationID: UUID(), role: .user, content: "Hi")]
        )
        let codexURLReq = try WireAdapters.buildURLRequest(for: codexReq)
        #expect(codexURLReq.url?.absoluteString == WireAdapters.codexResponsesEndpoint)

        var parser = SSEEventParser(wireProtocol: .openAIChatCompletions, model: ModelCatalog.model(id: "deepseek-chat", vendor: .deepseek))
        let events = try parser.parseFrame(
            eventName: nil,
            dataPayload: #"{"choices":[{"delta":{"content":"Hello"},"finish_reason":null}],"usage":{"prompt_tokens":10,"completion_tokens":5}}"#
        )
        #expect(events.contains(.textDelta("Hello")))
        #expect(events.contains { if case .usage(let u) = $0 { return u.totalTokens == 15 }; return false })
    }
}
