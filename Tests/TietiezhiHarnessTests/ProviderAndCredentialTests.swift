import Foundation
import Testing
@testable import TietiezhiHarnessCore

@Suite("Provider & Credential Tests")
struct ProviderAndCredentialTests {
    @Test("ModelCatalog covers all 14 VendorID entries, custom models, and cost estimation")
    func testAll14VendorsCatalogAndPricing() {
        #expect(VendorID.allCases.count == 14)

        for vendor in VendorID.allCases {
            #expect(!vendor.displayName.isEmpty)
            #expect(!vendor.shortName.isEmpty)
            #expect(URL(string: vendor.defaultBaseURL) != nil)

            let defaultModel = ModelCatalog.defaultModel(for: vendor)
            #expect(defaultModel.vendor == vendor)
            #expect(defaultModel.contextWindow > 0)
            #expect(defaultModel.maxOutputTokens > 0)

            let customID = "custom-\(vendor.rawValue)-test"
            let models = ModelCatalog.models(for: vendor, customModelIDs: [customID, defaultModel.id, " "])
            #expect(models.contains { $0.id == defaultModel.id })
            #expect(models.filter { $0.id == defaultModel.id }.count == 1)
            #expect(models.contains { $0.id == customID })

            let resolvedCustom = ModelCatalog.model(id: customID, vendor: vendor, customModelIDs: [customID])
            #expect(resolvedCustom.id == customID)
            #expect(resolvedCustom.wireProtocol == vendor.defaultWireProtocol)
        }

        // Verify pricing with cached input discount (25% of input rate)
        let gpt54 = ModelCatalog.model(id: "gpt-5.4", vendor: .openai)
        let usage = TokenUsage(inputTokens: 1_000_000, outputTokens: 1_000_000, cachedInputTokens: 400_000)
        // Non-cached: 600k * 2.50 / 1M = 1.50; Cached: 400k * 0.625 / 1M = 0.25; Output: 1M * 15.00 / 1M = 15.00 -> 16.75
        let cost = gpt54.estimateCostUSD(for: usage)
        #expect(abs(cost - 16.75) < 0.0001)
    }

    @Test("ThinkingLevelMapper formats all 4 WireProtocols and respects non-thinking models")
    func testThinkingLevelMapperAllProtocols() {
        let thinkingModelOpenAI = ModelCatalog.model(id: "gpt-5.4", vendor: .openai)
        let nonThinkingModelOpenAI = ModelCatalog.model(id: "gpt-4.1", vendor: .openai)
        let deepseekReasoner = ModelCatalog.model(id: "deepseek-reasoner", vendor: .deepseek)
        let claudeSonnet = ModelCatalog.model(id: "claude-sonnet-4-6", vendor: .anthropic)
        let geminiPro = ModelCatalog.model(id: "gemini-2.5-pro", vendor: .googleGemini)

        // 1. OpenAI Responses
        for (level, expectedEffort) in [
            (ThinkingLevel.minimal, "minimal"),
            (ThinkingLevel.low, "low"),
            (ThinkingLevel.medium, "medium"),
            (ThinkingLevel.high, "high"),
            (ThinkingLevel.xhigh, "xhigh"),
        ] {
            var body: [String: Any] = [:]
            ThinkingLevelMapper.apply(level: level, wireProtocol: .openAIResponses, model: thinkingModelOpenAI, to: &body)
            #expect((body["reasoning"] as? [String: String])?["effort"] == expectedEffort)
        }
        var offResp: [String: Any] = ["reasoning": ["effort": "high"]]
        ThinkingLevelMapper.apply(level: .off, wireProtocol: .openAIResponses, model: thinkingModelOpenAI, to: &offResp)
        #expect(offResp["reasoning"] == nil)

        var nonThinkResp: [String: Any] = ["reasoning": ["effort": "high"]]
        ThinkingLevelMapper.apply(level: .high, wireProtocol: .openAIResponses, model: nonThinkingModelOpenAI, to: &nonThinkResp)
        #expect(nonThinkResp["reasoning"] == nil)

        // 2. OpenAI Chat Completions
        for (level, expectedEffort) in [
            (ThinkingLevel.minimal, "low"),
            (ThinkingLevel.low, "low"),
            (ThinkingLevel.medium, "medium"),
            (ThinkingLevel.high, "high"),
            (ThinkingLevel.xhigh, "high"),
        ] {
            var body: [String: Any] = [:]
            ThinkingLevelMapper.apply(level: level, wireProtocol: .openAIChatCompletions, model: deepseekReasoner, to: &body)
            #expect(body["reasoning_effort"] as? String == expectedEffort)
        }
        var offChat: [String: Any] = ["reasoning_effort": "high"]
        ThinkingLevelMapper.apply(level: .off, wireProtocol: .openAIChatCompletions, model: deepseekReasoner, to: &offChat)
        #expect(offChat["reasoning_effort"] == nil)

        // 3. Anthropic Messages
        for level in [ThinkingLevel.minimal, .low, .medium, .high, .xhigh] {
            var body: [String: Any] = ["max_tokens": 2048]
            ThinkingLevelMapper.apply(level: level, wireProtocol: .anthropicMessages, model: claudeSonnet, to: &body)
            let thinking = body["thinking"] as? [String: Any]
            let expectedBudget = ThinkingLevelMapper.anthropicBudgetTokens(for: level)
            #expect(thinking?["type"] as? String == "enabled")
            #expect(thinking?["budget_tokens"] as? Int == expectedBudget)
            #expect((body["max_tokens"] as? Int ?? 0) >= expectedBudget + 2048)
        }
        var offAnthropic: [String: Any] = ["thinking": ["type": "enabled"]]
        ThinkingLevelMapper.apply(level: .off, wireProtocol: .anthropicMessages, model: claudeSonnet, to: &offAnthropic)
        #expect(offAnthropic["thinking"] == nil)

        // 4. Gemini GenerateContent
        for level in ThinkingLevel.allCases {
            var body: [String: Any] = [:]
            ThinkingLevelMapper.apply(level: level, wireProtocol: .geminiGenerateContent, model: geminiPro, to: &body)
            let genConfig = body["generationConfig"] as? [String: Any]
            let thinkingConfig = genConfig?["thinkingConfig"] as? [String: Int]
            #expect(thinkingConfig?["thinkingBudget"] == ThinkingLevelMapper.geminiBudgetTokens(for: level))
        }
    }

    @Test("CredentialDiscoveryService parses Codex/Claude/Gemini fixtures without passive Keychain reads")
    func testCredentialDiscoveryFixturesAndPreferences() throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-creds")
        defer { fixture.cleanup() }

        // Codex CLI OAuth + config.toml base_url
        try fixture.writeFile(
            ".codex/auth.json",
            content: #"{"tokens":{"access_token":"codex_oauth_tok_12345678"}}"#
        )
        try fixture.writeFile(
            ".codex/config.toml",
            content: """
            # comment
            base_url = "https://codex-proxy.example/v1"
            """
        )

        // Claude Code file + settings.json
        try fixture.writeFile(
            ".claude/.credentials.json",
            content: #"{"claudeAiOauth":{"accessToken":"claude_file_tok_abcdef"}}"#
        )
        try fixture.writeFile(
            ".claude/settings.json",
            content: #"{"env":{"ANTHROPIC_AUTH_TOKEN":"claude_settings_bearer_9999","ANTHROPIC_BASE_URL":"https://claude-proxy.example/v1"}}"#
        )

        // Gemini CLI OAuth
        try fixture.writeFile(
            ".gemini/oauth_creds.json",
            content: #"{"access_token":"ya29.gemini_oauth_secret_8888"}"#
        )

        let externalKC = MockExternalKeychainReader(items: [
            "Claude Code-credentials": #"{"claudeAiOauth":{"accessToken":"claude_kc_secret_7777"}}"#,
        ])
        let appKC = MockKeychainStorage(initial: [
            .deepseek: "sk-deepseek-keychain-5555",
            .anthropic: "sk-ant-app-keychain-1111",
        ])

        let service = CredentialDiscoveryService(
            homeDirectory: fixture.url,
            environment: [
                "OPENAI_API_KEY": "sk-openai-env-0000",
                "GROQ_API_KEY": "gsk_groq_env_1234",
            ],
            keychain: appKC,
            externalKeychainReader: externalKC
        )

        let discovered = service.discoverCredentials()
        // Passive discovery must NEVER call readSecret on external Keychain!
        #expect(externalKC.readSecretCalls.isEmpty)
        #expect(externalKC.hasItemCalls.contains("Claude Code-credentials"))

        // Check redacted previews never leak full secret or sensitive middle segments
        for cred in discovered {
            #expect(!cred.maskedPreview.contains("codex_oauth_tok"))
            #expect(!cred.maskedPreview.contains("gemini_oauth_secret"))
            #expect(!cred.maskedPreview.contains("deepseek-keychain"))
            #expect(!cred.maskedPreview.contains("sk-ant-app-keychain-1111"))
        }

        let openaiAuto = try #require(discovered.first { $0.vendor == .openai })
        #expect(openaiAuto.sourceKind == .codexCLI)
        #expect(openaiAuto.authMode == "chatgpt_oauth")
        #expect(openaiAuto.baseURLHint == "https://codex-proxy.example/v1")

        let openaiEnv = try #require(service.resolveSecret(for: .openai, preference: .environment))
        #expect(openaiEnv.descriptor.sourceKind == .environment)
        #expect(openaiEnv.secret == "sk-openai-env-0000")

        // Anthropic: auto prefers app Keychain; cliCredential prefers Claude Code Keychain (reading secret only on resolveSecret)
        let anthropicAuto = try #require(discovered.first { $0.vendor == .anthropic })
        #expect(anthropicAuto.sourceKind == .keychain)
        #expect(externalKC.readSecretCalls.isEmpty)

        let anthropicAll = service.discoverAllCandidates(for: .anthropic)
        #expect(anthropicAll.map(\.sourceKind).contains(.claudeCodeKeychain))
        #expect(anthropicAll.map(\.sourceKind).contains(.claudeCodeFile))
        #expect(anthropicAll.map(\.sourceKind).contains(.claudeSettingsEnv))

        let resolvedClaudeCLI = try #require(service.resolveSecret(for: .anthropic, preference: .cliCredential))
        #expect(resolvedClaudeCLI.descriptor.sourceKind == .claudeCodeKeychain)
        #expect(resolvedClaudeCLI.secret == "claude_kc_secret_7777")
        #expect(externalKC.readSecretCalls == ["Claude Code-credentials"])

        let geminiAuto = try #require(discovered.first { $0.vendor == .googleGemini })
        #expect(geminiAuto.sourceKind == .geminiCLI)
        #expect(geminiAuto.authMode == "google_oauth")
        #expect(service.resolveSecret(for: .googleGemini)?.secret == "ya29.gemini_oauth_secret_8888")

        let deepseekAuto = try #require(discovered.first { $0.vendor == .deepseek })
        #expect(deepseekAuto.sourceKind == .keychain)
        #expect(service.resolveSecret(for: .deepseek)?.secret == "sk-deepseek-keychain-5555")

        let groqAuto = try #require(discovered.first { $0.vendor == .groq })
        #expect(groqAuto.sourceKind == .environment)

        let ollamaAuto = try #require(discovered.first { $0.vendor == .ollama })
        #expect(ollamaAuto.sourceKind == .localNoAuth)
        #expect(service.bestCredential(for: .deepseek, preference: .none) == nil)
        #expect(service.bestCredential(for: .ollama, preference: .none)?.sourceKind == .localNoAuth)
    }

    @Test("Codex auth.json with OPENAI_API_KEY resolves as api_key mode")
    func testCodexAPIKeyAuthMode() throws {
        let fixture = try TempDirectoryFixture(prefix: "tietiezhi-codex-apikey")
        defer { fixture.cleanup() }
        try fixture.writeFile(".codex/auth.json", content: #"{"OPENAI_API_KEY":"sk-codex-direct-9999"}"#)

        let service = CredentialDiscoveryService(
            homeDirectory: fixture.url,
            environment: [:],
            keychain: MockKeychainStorage(),
            externalKeychainReader: MockExternalKeychainReader()
        )
        let resolved = try #require(service.resolveSecret(for: .openai))
        #expect(resolved.descriptor.sourceKind == .codexCLI)
        #expect(resolved.descriptor.authMode == "api_key")
        #expect(resolved.secret == "sk-codex-direct-9999")
    }

    @Test("WireAdapters sets authMode-aware headers and endpoints across all 4 protocols")
    func testWireAdaptersHeadersAndEndpoints() throws {
        let msg = [ChatMessage(conversationID: UUID(), role: .user, content: "Hello")]

        // 1. OpenAI Responses API Key -> /v1/responses
        let openAIKeyReq = try WireAdapters.buildURLRequest(for: LLMRequest(
            vendor: .openai,
            model: ModelCatalog.model(id: "gpt-5.4", vendor: .openai),
            apiKey: "sk-openai-1",
            authMode: "api_key",
            messages: msg
        ))
        #expect(openAIKeyReq.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(openAIKeyReq.value(forHTTPHeaderField: "Authorization") == "Bearer sk-openai-1")

        // 2. OpenAI Codex OAuth -> chatgpt.com codex endpoint when using defaultBaseURL
        let codexOAuthReq = try WireAdapters.buildURLRequest(for: LLMRequest(
            vendor: .openai,
            model: ModelCatalog.model(id: "gpt-5.3-codex", vendor: .openai),
            apiKey: "codex-oauth-tok",
            authMode: "chatgpt_oauth",
            messages: msg
        ))
        #expect(codexOAuthReq.url?.absoluteString == WireAdapters.codexResponsesEndpoint)
        #expect(codexOAuthReq.value(forHTTPHeaderField: "Authorization") == "Bearer codex-oauth-tok")

        // 3. Codex OAuth with custom proxy baseURL respects custom baseURL
        let codexCustomReq = try WireAdapters.buildURLRequest(for: LLMRequest(
            vendor: .openai,
            model: ModelCatalog.model(id: "gpt-5.4", vendor: .openai),
            baseURL: "https://custom.proxy/v1",
            apiKey: "codex-oauth-tok",
            authMode: "chatgpt_oauth",
            messages: msg
        ))
        #expect(codexCustomReq.url?.absoluteString == "https://custom.proxy/v1/responses")

        // 4. Anthropic API key vs Bearer token vs Claude OAuth
        let anthropicAPI = try WireAdapters.buildURLRequest(for: LLMRequest(
            vendor: .anthropic,
            model: ModelCatalog.defaultModel(for: .anthropic),
            apiKey: "sk-ant-1",
            authMode: "api_key",
            messages: msg
        ))
        #expect(anthropicAPI.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(anthropicAPI.value(forHTTPHeaderField: "x-api-key") == "sk-ant-1")
        #expect(anthropicAPI.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        #expect(anthropicAPI.value(forHTTPHeaderField: "Authorization") == nil)

        let anthropicBearer = try WireAdapters.buildURLRequest(for: LLMRequest(
            vendor: .anthropic,
            model: ModelCatalog.defaultModel(for: .anthropic),
            apiKey: "bearer-tok",
            authMode: "bearer_token",
            messages: msg
        ))
        #expect(anthropicBearer.value(forHTTPHeaderField: "Authorization") == "Bearer bearer-tok")
        #expect(anthropicBearer.value(forHTTPHeaderField: "anthropic-beta") == nil)

        let anthropicOAuth = try WireAdapters.buildURLRequest(for: LLMRequest(
            vendor: .anthropic,
            model: ModelCatalog.defaultModel(for: .anthropic),
            apiKey: "oauth-tok",
            authMode: "claude_oauth",
            messages: msg
        ))
        #expect(anthropicOAuth.value(forHTTPHeaderField: "Authorization") == "Bearer oauth-tok")
        #expect(anthropicOAuth.value(forHTTPHeaderField: "anthropic-beta") == "oauth-2025-04-20")

        // 5. Gemini API Key vs Google OAuth
        let geminiAPI = try WireAdapters.buildURLRequest(for: LLMRequest(
            vendor: .googleGemini,
            model: ModelCatalog.defaultModel(for: .googleGemini),
            apiKey: "gem-key",
            authMode: "api_key",
            messages: msg
        ))
        #expect(geminiAPI.url?.absoluteString.contains(":streamGenerateContent?alt=sse") == true)
        #expect(geminiAPI.value(forHTTPHeaderField: "x-goog-api-key") == "gem-key")

        let geminiOAuth = try WireAdapters.buildURLRequest(for: LLMRequest(
            vendor: .googleGemini,
            model: ModelCatalog.defaultModel(for: .googleGemini),
            apiKey: "ya29.tok",
            authMode: "google_oauth",
            messages: msg
        ))
        #expect(geminiOAuth.value(forHTTPHeaderField: "Authorization") == "Bearer ya29.tok")
        #expect(geminiOAuth.value(forHTTPHeaderField: "x-goog-api-key") == nil)

        // 6. Ollama local no-auth succeeds without apiKey
        let ollamaReq = try WireAdapters.buildURLRequest(for: LLMRequest(
            vendor: .ollama,
            model: ModelCatalog.defaultModel(for: .ollama),
            apiKey: nil,
            authMode: "none",
            messages: msg
        ))
        #expect(ollamaReq.url?.absoluteString == "http://127.0.0.1:11434/v1/chat/completions")

        // 7. Missing credential for required vendor throws
        #expect(throws: LLMClientError.self) {
            _ = try WireAdapters.buildURLRequest(for: LLMRequest(
                vendor: .deepseek,
                model: ModelCatalog.defaultModel(for: .deepseek),
                apiKey: nil,
                messages: msg
            ))
        }
    }

    @Test("URLSessionLLMClient streams SSE frames via MockURLProtocol across protocols and handles HTTP errors")
    func testURLSessionLLMClientSSEStreaming() async throws {
        let ssePayload = """
        event: message_start
        data: {"type":"message_start","message":{"usage":{"input_tokens":12,"cache_read_input_tokens":4}}}

        event: content_block_delta
        data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"Thinking..."}}

        event: content_block_delta
        data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Answer!"}}

        event: content_block_start
        data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"toolu_1","name":"read_file"}}

        event: content_block_delta
        data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\\"path\\":\\"README.md\\"}"}}

        event: message_delta
        data: {"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"output_tokens":9}}

        event: message_stop
        data: {"type":"message_stop"}

        """

        let (session, token) = MockURLProtocol.makeIsolatedSession { req in
            let response = HTTPURLResponse(
                url: req.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/event-stream"]
            )!
            return (response, Data(ssePayload.utf8))
        }
        defer { MockURLProtocol.unregister(token: token) }

        let client = URLSessionLLMClient(session: session)
        let request = LLMRequest(
            vendor: .anthropic,
            model: ModelCatalog.defaultModel(for: .anthropic),
            apiKey: "sk-ant-test",
            authMode: "api_key",
            messages: [ChatMessage(conversationID: UUID(), role: .user, content: "Test")]
        )

        var events: [LLMStreamEvent] = []
        for try await event in client.streamChat(request) {
            events.append(event)
        }

        #expect(events.contains(.reasoningDelta("Thinking...")))
        #expect(events.contains(.textDelta("Answer!")))
        #expect(events.contains(.toolCallDelta(index: 1, id: "toolu_1", name: "read_file", argumentsDelta: "")))
        #expect(events.contains(.toolCallDelta(index: 1, id: nil, name: nil, argumentsDelta: #"{"path":"README.md"}"#)))
        #expect(events.contains { if case .usage(let u) = $0 { return u.inputTokens == 12 && u.outputTokens == 9 && u.cachedInputTokens == 4 }; return false })
        #expect(events.contains(.completed(finishReason: "tool_use")))

        // Error response path
        let (errSession, errToken) = MockURLProtocol.makeIsolatedSession { req in
            let response = HTTPURLResponse(
                url: req.url!,
                statusCode: 429,
                httpVersion: "HTTP/1.1",
                headerFields: nil
            )!
            return (response, Data("Rate limited".utf8))
        }
        defer { MockURLProtocol.unregister(token: errToken) }

        let errClient = URLSessionLLMClient(session: errSession)
        await #expect(throws: LLMClientError.self) {
            for try await _ in errClient.streamChat(request) {}
        }
    }

    @Test("CredentialDiscoveryService discovers local Magpie gateway and resolves unrestricted caller key")
    func testMagpieLocalGatewayDiscoveryAndSecretResolution() throws {
        let tempHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("magpie-cred-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempHome) }

        let magpieDir = tempHome.appendingPathComponent(".config/magpie", isDirectory: true)
        try FileManager.default.createDirectory(at: magpieDir, withIntermediateDirectories: true)

        let gatewayJSON = #"{"addr":"[::]:3425","pid":1234,"serves":"app"}"#
        try gatewayJSON.write(to: magpieDir.appendingPathComponent("gateway.json"), atomically: true, encoding: .utf8)

        let callerKeysJSON = """
        [
          {"id": "scoped", "name": "Scoped", "secret": "fake-scoped-key-1111", "models": ["group/only-one"]},
          {"id": "main", "name": "Magpie", "secret": "fake-unrestricted-9999"}
        ]
        """
        try callerKeysJSON.write(to: magpieDir.appendingPathComponent("caller-keys.json"), atomically: true, encoding: .utf8)

        let service = CredentialDiscoveryService(
            homeDirectory: tempHome,
            environment: [:],
            keychain: InMemoryKeychainStorage(),
            externalKeychainReader: MockExternalKeychainReader()
        )

        let discovered = service.bestCredential(for: .magpie, preference: .auto)
        #expect(discovered != nil)
        #expect(discovered?.sourceKind == .magpieLocal)
        #expect(discovered?.baseURLHint == "http://127.0.0.1:3425/v1")
        #expect(discovered?.maskedPreview == "fake••••9999")

        let resolved = service.resolveSecret(for: .magpie, preference: .cliCredential)
        #expect(resolved?.secret == "fake-unrestricted-9999")
        #expect(resolved?.descriptor.baseURLHint == "http://127.0.0.1:3425/v1")

        // Verify ModelCatalog prefers synced Magpie live models over the offline placeholder
        let syncedModels = ModelCatalog.models(for: .magpie, customModelIDs: ["group/hy4", "codex/gpt-5.6"])
        #expect(syncedModels.map(\.id) == ["group/hy4", "codex/gpt-5.6"])
    }
}
