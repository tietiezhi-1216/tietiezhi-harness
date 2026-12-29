import Foundation

public enum AgentRunEvent: Sendable, Equatable {
    case runStarted(conversationID: UUID)
    case textDelta(conversationID: UUID, delta: String)
    case reasoningDelta(conversationID: UUID, delta: String)
    case toolCallStarted(conversationID: UUID, call: ToolCallRecord)
    case toolCallCompleted(conversationID: UUID, call: ToolCallRecord)
    case compacted(conversationID: UUID, result: CompactionResult)
    case titleUpdated(conversationID: UUID, title: String)
    case messageFinalized(conversationID: UUID, message: ChatMessage, totalUsage: TokenUsage)
    case runCompleted(conversationID: UUID)
    case runCancelled(conversationID: UUID)
    case runFailed(conversationID: UUID, errorMessage: String)
}

public enum AgentRunStatus: String, Sendable, Equatable {
    case succeeded
    case cancelled
    case failed
}

public struct AgentRunOutcome: Sendable, Equatable {
    public var conversationID: UUID
    public var status: AgentRunStatus
    public var finalAssistantContent: String
    public var tokensUsed: Int
    public var errorMessage: String?

    public init(
        conversationID: UUID,
        status: AgentRunStatus,
        finalAssistantContent: String = "",
        tokensUsed: Int = 0,
        errorMessage: String? = nil
    ) {
        self.conversationID = conversationID
        self.status = status
        self.finalAssistantContent = finalAssistantContent
        self.tokensUsed = tokensUsed
        self.errorMessage = errorMessage
    }
}

public actor AgentRunner {
    public let store: HarnessStore
    public let llmClient: any LLMClientProtocol
    public let credentialService: CredentialDiscoveryService
    public let toolRegistry: ToolRegistry
    public let compactor: ConversationCompactor
    public let titleGenerator: TitleGenerator

    private var activeTasks: [UUID: (runID: UUID, task: Task<AgentRunOutcome, Never>)] = [:]
    private var subscribers: [UUID: AsyncStream<AgentRunEvent>.Continuation] = [:]
    private var titleConfig = TitleGenerationConfig()

    public func updateTitleGenerationConfig(_ config: TitleGenerationConfig) {
        self.titleConfig = config
    }

    public init(
        store: HarnessStore,
        llmClient: any LLMClientProtocol = URLSessionLLMClient(),
        credentialService: CredentialDiscoveryService = CredentialDiscoveryService(),
        toolRegistry: ToolRegistry = .defaultRegistry(),
        compactor: ConversationCompactor = ConversationCompactor(),
        titleGenerator: TitleGenerator = TitleGenerator()
    ) {
        self.store = store
        self.llmClient = llmClient
        self.credentialService = credentialService
        self.toolRegistry = toolRegistry
        self.compactor = compactor
        self.titleGenerator = titleGenerator
    }

    public var activeConversationIDs: Set<UUID> {
        Set(activeTasks.keys)
    }

    public func isRunning(conversationID: UUID) -> Bool {
        activeTasks[conversationID] != nil
    }

    public func events() -> AsyncStream<AgentRunEvent> {
        let id = UUID()
        return AsyncStream { continuation in
            subscribers[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeSubscriber(id: id) }
            }
        }
    }

    private func removeSubscriber(id: UUID) {
        subscribers.removeValue(forKey: id)
    }

    private func broadcast(_ event: AgentRunEvent) {
        for continuation in subscribers.values {
            continuation.yield(event)
        }
    }

    public func sendMessage(conversationID: UUID, userText: String) async {
        _ = await startTask(conversationID: conversationID, userText: userText)
    }

    @discardableResult
    public func runPromptAndAwait(conversationID: UUID, userText: String) async -> AgentRunOutcome {
        if Task.isCancelled {
            return AgentRunOutcome(conversationID: conversationID, status: .cancelled)
        }
        let task = await startTask(conversationID: conversationID, userText: userText)
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    public func cancelRun(conversationID: UUID) async {
        while let existing = activeTasks[conversationID] {
            existing.task.cancel()
            _ = await existing.task.value
            if activeTasks[conversationID]?.runID == existing.runID {
                activeTasks.removeValue(forKey: conversationID)
            }
        }
    }

    private func startTask(conversationID: UUID, userText: String) async -> Task<AgentRunOutcome, Never> {
        await cancelRun(conversationID: conversationID)

        let runID = UUID()
        let task = Task { [weak self] () -> AgentRunOutcome in
            guard let self else {
                return AgentRunOutcome(conversationID: conversationID, status: .cancelled)
            }
            let outcome = await self.executeTurn(conversationID: conversationID, userText: userText)
            await self.clearTask(conversationID: conversationID, runID: runID)
            return outcome
        }
        activeTasks[conversationID] = (runID, task)
        return task
    }

    private func clearTask(conversationID: UUID, runID: UUID) {
        if activeTasks[conversationID]?.runID == runID {
            activeTasks.removeValue(forKey: conversationID)
        }
    }

    // MARK: - Core Agent Loop

    private struct PartialToolCall {
        var id: String
        var name: String
        var arguments: String
    }

    private func executeTurn(conversationID: UUID, userText: String) async -> AgentRunOutcome {
        broadcast(.runStarted(conversationID: conversationID))
        var latestAssistantText = ""
        var accumulatedRunTokens = 0
        var pendingCalls: [ToolCallRecord] = []
        var completedCallIDs: Set<String> = []

        do {
            guard let initialConv = try await store.loadConversation(id: conversationID) else {
                throw HarnessStoreError.conversationNotFound(conversationID)
            }

            try await store.appendMessage(ChatMessage(
                conversationID: conversationID,
                role: .user,
                content: userText
            ))

            let loadedAgent = try await store.loadAgent(id: initialConv.agentID)
            let agent = loadedAgent ?? AgentProfile.builtInPresets[0]
            let providerConfigs = try await store.listProviderConfigs()
            let toolSettings = try await store.listToolSettings()

            for iteration in 0..<agent.maxToolIterations {
                if Task.isCancelled {
                    broadcast(.runCancelled(conversationID: conversationID))
                    return AgentRunOutcome(
                        conversationID: conversationID,
                        status: .cancelled,
                        finalAssistantContent: latestAssistantText,
                        tokensUsed: accumulatedRunTokens
                    )
                }

                guard var conversation = try await store.loadConversation(id: conversationID) else {
                    throw HarnessStoreError.conversationNotFound(conversationID)
                }
                let providerConfig = providerConfigs.first { $0.vendor == conversation.vendor }
                let model = ModelCatalog.model(
                    id: conversation.modelID,
                    vendor: conversation.vendor,
                    customModelIDs: providerConfig?.customModelIDs ?? []
                )
                let resolvedCredential = credentialService.resolveSecret(
                    for: conversation.vendor,
                    preference: providerConfig?.authPreference ?? .auto
                )

                var uncompacted = try await store.listMessages(conversationID: conversationID, includeCompacted: false)
                let compaction = try await compactor.compactIfNeeded(
                    conversation: conversation,
                    messages: uncompacted,
                    agent: agent,
                    model: model,
                    store: store,
                    llmClient: llmClient,
                    resolvedCredential: resolvedCredential,
                    providerConfig: providerConfig
                )
                if compaction.didCompact {
                    broadcast(.compacted(conversationID: conversationID, result: compaction))
                    if let reloaded = try await store.loadConversation(id: conversationID) {
                        conversation = reloaded
                    }
                    uncompacted = try await store.listMessages(conversationID: conversationID, includeCompacted: false)
                }

                var requestMessages: [ChatMessage] = []
                if let summary = conversation.compactedSummary,
                   !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    requestMessages.append(ChatMessage(
                        conversationID: conversationID,
                        role: .system,
                        content: "以下是之前对话的压缩摘要，请结合其上下文继续作答：\n\(summary)"
                    ))
                }
                requestMessages.append(contentsOf: uncompacted)

                let baseURL = providerConfig?.baseURL == conversation.vendor.defaultBaseURL
                    ? (resolvedCredential?.descriptor.baseURLHint ?? providerConfig?.baseURL ?? conversation.vendor.defaultBaseURL)
                    : (providerConfig?.baseURL ?? conversation.vendor.defaultBaseURL)

                let toolSchemas = toolRegistry.enabledToolSchemas(for: agent, settings: toolSettings)
                let request = LLMRequest(
                    vendor: conversation.vendor,
                    model: model,
                    baseURL: baseURL,
                    apiKey: resolvedCredential?.secret,
                    authMode: resolvedCredential?.descriptor.authMode,
                    systemPrompt: agent.systemPrompt,
                    messages: requestMessages,
                    tools: toolSchemas,
                    thinkingLevel: conversation.thinkingLevel,
                    maxOutputTokens: model.maxOutputTokens
                )

                var assistantText = ""
                var reasoningText = ""
                var partialCalls: [Int: PartialToolCall] = [:]
                var streamedUsage: TokenUsage?
                var streamedResponseModel: String?
                let turnStart = ContinuousClock.now
                var firstTokenMs: Int?
                func markFirstTokenIfNeeded() {
                    guard firstTokenMs == nil else { return }
                    let ttft = turnStart.duration(to: .now)
                    firstTokenMs = max(
                        1,
                        Int(ttft.components.seconds * 1000 + ttft.components.attoseconds / 1_000_000_000_000_000)
                    )
                }

                for try await event in llmClient.streamChat(request) {
                    if Task.isCancelled {
                        broadcast(.runCancelled(conversationID: conversationID))
                        return AgentRunOutcome(
                            conversationID: conversationID,
                            status: .cancelled,
                            finalAssistantContent: latestAssistantText,
                            tokensUsed: accumulatedRunTokens
                        )
                    }
                    switch event {
                    case .responseModel(let actualModel):
                        streamedResponseModel = actualModel
                    case .textDelta(let delta):
                        if !delta.isEmpty { markFirstTokenIfNeeded() }
                        assistantText += delta
                        broadcast(.textDelta(conversationID: conversationID, delta: delta))
                    case .reasoningDelta(let delta):
                        if !delta.isEmpty { markFirstTokenIfNeeded() }
                        reasoningText += delta
                        broadcast(.reasoningDelta(conversationID: conversationID, delta: delta))
                    case .toolCallDelta(let index, let id, let name, let argumentsDelta):
                        if !(name ?? "").isEmpty || !argumentsDelta.isEmpty {
                            markFirstTokenIfNeeded()
                        }
                        var current = partialCalls[index] ?? PartialToolCall(
                            id: id ?? "call_\(index)_\(UUID().uuidString.prefix(8))",
                            name: name ?? "",
                            arguments: ""
                        )
                        if let id, !id.isEmpty { current.id = id }
                        if let name, !name.isEmpty { current.name = name }
                        current.arguments += argumentsDelta
                        partialCalls[index] = current
                    case .usage(let usage):
                        streamedUsage = usage
                    case .completed:
                        break
                    }
                }

                if Task.isCancelled {
                    broadcast(.runCancelled(conversationID: conversationID))
                    return AgentRunOutcome(
                        conversationID: conversationID,
                        status: .cancelled,
                        finalAssistantContent: latestAssistantText,
                        tokensUsed: accumulatedRunTokens
                    )
                }

                let finalCalls: [ToolCallRecord] = partialCalls
                    .sorted { $0.key < $1.key }
                    .map { _, value in
                        ToolCallRecord(
                            id: value.id,
                            name: value.name,
                            argumentsJSON: value.arguments.isEmpty ? "{}" : value.arguments
                        )
                    }

                let effectiveUsage = resolveEffectiveUsage(
                    streamedUsage: streamedUsage,
                    systemPrompt: agent.systemPrompt,
                    requestMessages: requestMessages,
                    assistantText: assistantText,
                    reasoningText: reasoningText,
                    toolCalls: finalCalls,
                    model: model
                )
                accumulatedRunTokens += effectiveUsage.totalTokens

                let elapsed = turnStart.duration(to: .now)
                let rawDurationMs = max(
                    1,
                    Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
                )
                let durationMs = max(firstTokenMs ?? 1, rawDurationMs)

                let assistantMessage = ChatMessage(
                    conversationID: conversationID,
                    role: .assistant,
                    content: assistantText,
                    reasoningContent: reasoningText.isEmpty ? nil : reasoningText,
                    toolCalls: finalCalls,
                    usage: effectiveUsage,
                    responseModelID: streamedResponseModel ?? model.id,
                    durationMs: durationMs,
                    firstTokenMs: firstTokenMs
                )
                let persistedAssistant = try await store.appendMessage(assistantMessage)
                try await store.recordUsage(
                    conversationID: conversationID,
                    vendor: conversation.vendor,
                    modelID: conversation.modelID,
                    usage: effectiveUsage
                )
                let updatedConv = try await store.loadConversation(id: conversationID)
                broadcast(.messageFinalized(
                    conversationID: conversationID,
                    message: persistedAssistant,
                    totalUsage: updatedConv?.totalUsage ?? (conversation.totalUsage + effectiveUsage)
                ))
                if !assistantText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    latestAssistantText = assistantText
                }

                if finalCalls.isEmpty {
                    break
                }

                pendingCalls = finalCalls
                completedCallIDs.removeAll()
                let toolContext = ToolExecutionContext(
                    conversationID: conversationID,
                    workspacePath: conversation.workspacePath,
                    settingsList: toolSettings
                )
                for call in finalCalls {
                    if Task.isCancelled {
                        await persistCancelledToolResults(
                            conversationID: conversationID,
                            pendingCalls: pendingCalls,
                            completedCallIDs: completedCallIDs
                        )
                        broadcast(.runCancelled(conversationID: conversationID))
                        return AgentRunOutcome(
                            conversationID: conversationID,
                            status: .cancelled,
                            finalAssistantContent: latestAssistantText,
                            tokensUsed: accumulatedRunTokens
                        )
                    }
                    broadcast(.toolCallStarted(conversationID: conversationID, call: call))
                    let result = await toolRegistry.execute(
                        toolName: call.name,
                        argumentsJSON: call.argumentsJSON,
                        agent: agent,
                        settings: toolSettings,
                        context: toolContext
                    )
                    let completedCall = ToolCallRecord(
                        id: call.id,
                        name: call.name,
                        argumentsJSON: call.argumentsJSON,
                        output: result.output,
                        isError: result.isError,
                        durationMs: result.durationMs
                    )
                    broadcast(.toolCallCompleted(conversationID: conversationID, call: completedCall))

                    try await store.appendMessage(ChatMessage(
                        conversationID: conversationID,
                        role: .tool,
                        content: result.output,
                        toolCallID: call.id,
                        toolName: call.name
                    ))
                    completedCallIDs.insert(call.id)
                }
                pendingCalls.removeAll()
                completedCallIDs.removeAll()

                if iteration == agent.maxToolIterations - 1 {
                    break
                }
            }

            if Task.isCancelled {
                broadcast(.runCancelled(conversationID: conversationID))
                return AgentRunOutcome(
                    conversationID: conversationID,
                    status: .cancelled,
                    finalAssistantContent: latestAssistantText,
                    tokensUsed: accumulatedRunTokens
                )
            }

            if titleConfig.autoGenerate,
               let latestConv = try await store.loadConversation(id: conversationID),
               !latestConv.isTitleAutoGenerated,
               TitleGenerator.isDefaultPlaceholderTitle(latestConv.title) {
                let allMessages = try await store.listMessages(conversationID: conversationID, includeCompacted: true)
                if TitleGenerator.shouldGenerateTitle(for: latestConv, messages: allMessages) {
                    let providerConfigs = try await store.listProviderConfigs()
                    let titleVendor = titleConfig.vendor ?? latestConv.vendor
                    let providerConfig = providerConfigs.first { $0.vendor == titleVendor }
                    let cred = credentialService.resolveSecret(
                        for: titleVendor,
                        preference: providerConfig?.authPreference ?? .auto
                    )
                    if let newTitle = try await titleGenerator.generateTitleIfNeeded(
                        conversation: latestConv,
                        messages: allMessages,
                        store: store,
                        llmClient: llmClient,
                        resolvedCredential: cred,
                        providerConfig: providerConfig,
                        overrideVendor: titleConfig.vendor,
                        overrideModelID: titleConfig.modelID
                    ) {
                        broadcast(.titleUpdated(conversationID: conversationID, title: newTitle))
                    }
                }
            }

            broadcast(.runCompleted(conversationID: conversationID))
            return AgentRunOutcome(
                conversationID: conversationID,
                status: .succeeded,
                finalAssistantContent: latestAssistantText,
                tokensUsed: accumulatedRunTokens
            )
        } catch is CancellationError {
            await persistCancelledToolResults(
                conversationID: conversationID,
                pendingCalls: pendingCalls,
                completedCallIDs: completedCallIDs
            )
            broadcast(.runCancelled(conversationID: conversationID))
            return AgentRunOutcome(
                conversationID: conversationID,
                status: .cancelled,
                finalAssistantContent: latestAssistantText,
                tokensUsed: accumulatedRunTokens
            )
        } catch let urlError as URLError where urlError.code == .cancelled {
            await persistCancelledToolResults(
                conversationID: conversationID,
                pendingCalls: pendingCalls,
                completedCallIDs: completedCallIDs
            )
            broadcast(.runCancelled(conversationID: conversationID))
            return AgentRunOutcome(
                conversationID: conversationID,
                status: .cancelled,
                finalAssistantContent: latestAssistantText,
                tokensUsed: accumulatedRunTokens
            )
        } catch {
            await persistCancelledToolResults(
                conversationID: conversationID,
                pendingCalls: pendingCalls,
                completedCallIDs: completedCallIDs
            )
            if Task.isCancelled {
                broadcast(.runCancelled(conversationID: conversationID))
                return AgentRunOutcome(
                    conversationID: conversationID,
                    status: .cancelled,
                    finalAssistantContent: latestAssistantText,
                    tokensUsed: accumulatedRunTokens
                )
            }
            broadcast(.runFailed(conversationID: conversationID, errorMessage: error.localizedDescription))
            return AgentRunOutcome(
                conversationID: conversationID,
                status: .failed,
                finalAssistantContent: latestAssistantText,
                tokensUsed: accumulatedRunTokens,
                errorMessage: error.localizedDescription
            )
        }
    }

    private func persistCancelledToolResults(
        conversationID: UUID,
        pendingCalls: [ToolCallRecord],
        completedCallIDs: Set<String>
    ) async {
        for call in pendingCalls where !completedCallIDs.contains(call.id) {
            let synthetic = ToolCallRecord(
                id: call.id,
                name: call.name,
                argumentsJSON: call.argumentsJSON,
                output: "[Cancelled by user]",
                isError: true,
                durationMs: 0
            )
            broadcast(.toolCallCompleted(conversationID: conversationID, call: synthetic))
            _ = try? await store.appendMessage(ChatMessage(
                conversationID: conversationID,
                role: .tool,
                content: "[Cancelled by user]",
                toolCallID: call.id,
                toolName: call.name
            ))
        }
    }

    private func resolveEffectiveUsage(
        streamedUsage: TokenUsage?,
        systemPrompt: String,
        requestMessages: [ChatMessage],
        assistantText: String,
        reasoningText: String,
        toolCalls: [ToolCallRecord],
        model: ModelDescriptor
    ) -> TokenUsage {
        if var usage = streamedUsage, (usage.inputTokens > 0 || usage.outputTokens > 0) {
            if usage.estimatedCostUSD == nil {
                usage.estimatedCostUSD = model.estimateCostUSD(for: usage)
            }
            return usage
        }
        let inputBytes = systemPrompt.utf8.count + requestMessages.reduce(0) { $0 + $1.content.utf8.count }
        let outputBytes = assistantText.utf8.count + reasoningText.utf8.count
            + toolCalls.reduce(0) { $0 + $1.name.utf8.count + $1.argumentsJSON.utf8.count }
        var fallback = TokenUsage(
            inputTokens: max(1, inputBytes / 3),
            outputTokens: max(1, outputBytes / 3),
            reasoningTokens: reasoningText.isEmpty ? 0 : max(1, reasoningText.utf8.count / 3),
            cachedInputTokens: 0
        )
        fallback.estimatedCostUSD = model.estimateCostUSD(for: fallback)
        return fallback
    }
}
