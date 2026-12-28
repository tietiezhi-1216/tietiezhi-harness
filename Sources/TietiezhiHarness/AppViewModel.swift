import AppKit
import Combine
import Foundation
import Observation
import SwiftUI
import TietiezhiHarnessCore

@MainActor
public final class LocalState<Value>: ObservableObject {
    @Published public var value: Value
    public init(_ initial: Value) { self.value = initial }
}

public enum SidebarMode: String, CaseIterable, Identifiable {
    case conversations = "对话", files = "文件"
    public var id: String { rawValue }
}

public enum DetailWorkspaceTab: String, CaseIterable, Identifiable {
    case chat = "对话", editor = "文件编辑器", browser = "内置浏览器", automations = "自动化"
    public var id: String { rawValue }
}

public enum RightInspectorMode: String, Equatable {
    case files
    case browser
}

public enum SettingsTab: Hashable {
    case general, notifications, providers, agents, skills, mcpTools, project(UUID)
}
public enum BrowserNavAction: Equatable { case load(String), back, forward, reload }

public struct OpenFileTab: Identifiable, Equatable {
    public let id: UUID, path: String
    public var title: String { URL(fileURLWithPath: path).lastPathComponent }
    public var content: String, savedContent: String, blockedReason: String?
    public var isDirty: Bool { blockedReason == nil && content != savedContent }
    public init(id: UUID = UUID(), path: String, content: String, blockedReason: String? = nil) {
        self.id = id; self.path = path; self.content = content; self.savedContent = content; self.blockedReason = blockedReason
    }
}

@MainActor
@Observable
public final class AppViewModel {
    private static let workspaceDefaultsKey = "TietiezhiHarness.ActiveWorkspacePath"
    private static let ollamaEnabledDefaultsKey = "TietiezhiHarness.OllamaExplicitlyEnabled"
    private static let addedVendorsDefaultsKey = "TietiezhiHarness.AddedVendors.v1"
    private static let maxEditableFileBytes = 1_048_576

    public private(set) var store: HarnessStore?
    public private(set) var agentRunner: AgentRunner?
    public private(set) var automationScheduler: AutomationScheduler?
    public private(set) var isBootstrapped = false
    public var bootstrapError: String?

    public let credentialService = CredentialDiscoveryService()
    public let calendarService = EventKitCalendarService()
    public let reminderService = EventKitReminderService()
    public let notificationService = UserNotificationService()

    public var workspacePath: String
    public var sidebarProjects: [SidebarProject] = []
    public var selectedProjectID: UUID?
    public var projectDisplayStyle: SidebarProjectDisplayStyle = .antigravityFolder
    public var projectSortOrder: SidebarProjectSortOrder = .manual
    public var projectFilter: SidebarProjectFilter = .all
    public var isProjectsSectionCollapsed = false
    public var isStandaloneSectionCollapsed = false
    public var showStandaloneConversationsSection = true
    public var pinnedConversationIDs: Set<UUID> = []
    public var archivedConversationIDs: Set<UUID> = []
    public var showArchivedConversations = false
    public var generalPreferences = GeneralPreferences()
    public var notificationPreferences = NotificationPreferences()
    public var mcpServers: [MCPServerConfig] = []
    public var conversations: [Conversation] = []
    public var selectedConversationID: UUID?
    /// Pure in-memory unsaved draft conversation — never persisted to SQLite or shown in the sidebar
    /// until the user actually sends the first message.
    public var draftConversation: Conversation?
    public var messagesByConversation: [UUID: [ChatMessage]] = [:]

    // Keyed by conversationID so concurrent streams remain isolated across sidebar switches.
    public var streamingTextByConversation: [UUID: String] = [:]
    public var streamingReasoningByConversation: [UUID: String] = [:]
    public var activeToolCallsByConversation: [UUID: [ToolCallRecord]] = [:]
    public var runningConversationIDs: Set<UUID> = []
    public var errorMessageByConversation: [UUID: String] = [:]
    public var compactionBannerByConversation: [UUID: String] = [:]
    public var draftByConversation: [UUID: String] = [:]

    public var agents: [AgentProfile] = AgentProfile.builtInPresets
    public var providerConfigs: [ProviderConfig] = VendorID.allCases.map { ProviderConfig(vendor: $0) }
    public var toolSettings: [ToolSettingItem] = ToolSettingItem.builtInDefaults
    public var discoveredCredentials: [VendorID: DiscoveredCredential] = [:]
    public var addedVendors: Set<VendorID> = []
    public var syncingModelsVendors: Set<VendorID> = []
    public var isOllamaExplicitlyEnabled: Bool
    public var totalUsageSummary = UsageLedgerSummary()
    public var automationJobs: [AutomationJob] = []
    public var automationRuns: [AutomationRunLog] = []

    public var openFileTabs: [OpenFileTab] = []
    public var selectedFileTabID: UUID?
    public var sidebarMode: SidebarMode = .conversations
    public var activeDetailTab: DetailWorkspaceTab = .chat
    public var selectedSettingsTab: SettingsTab = .providers
    public var isSettingsPresented = false
    public var isSidebarVisible = true
    public var rightInspectorMode: RightInspectorMode?
    public var isShowingAutomations = false
    public var isTerminalDrawerVisible = false
    public var isSearchPopoverPresented = false
    public var terminalRestartToken = UUID()
    public var conversationSearchQuery = ""
    public var statusNotice: String?

    public var browserURLString = ""
    public var browserAddressDraft = ""
    public var browserTitle = "内置浏览器"
    public var browserIsLoading = false
    public var browserProgress = 0.0
    public var browserCanGoBack = false
    public var browserCanGoForward = false
    public var browserCommandToken: (id: UUID, action: BrowserNavAction)?
    public var browserCaptureRequestID: UUID?

    public var terminalSnapshot = PTYSnapshot(
        plainText: "", plainLines: [], attributedText: AttributedString(), isRunning: false, exitCode: nil
    )
    private var ptySession: PTYSession?
    private var ptyTask: Task<Void, Never>?

    public var credentialTestResults: [VendorID: String] = [:]
    private var runnerEventsTask: Task<Void, Never>?
    private var automationPollTask: Task<Void, Never>?
    private var pendingRunStartsByConversation: [UUID: Int] = [:]

    public init(initialWorkspacePath: String? = nil) {
        let saved = UserDefaults.standard.string(forKey: Self.workspaceDefaultsKey)
        let candidate = initialWorkspacePath ?? saved ?? FileManager.default.homeDirectoryForCurrentUser.path
        var isDir: ObjCBool = false
        let valid = FileManager.default.fileExists(atPath: candidate, isDirectory: &isDir) && isDir.boolValue
        self.workspacePath = valid ? candidate : FileManager.default.homeDirectoryForCurrentUser.path
        self.isOllamaExplicitlyEnabled = UserDefaults.standard.bool(forKey: Self.ollamaEnabledDefaultsKey)
        if let rawList = UserDefaults.standard.stringArray(forKey: Self.addedVendorsDefaultsKey) {
            self.addedVendors = Set(rawList.compactMap(VendorID.init(rawValue:)))
        }
        loadSidebarPreferences()
        loadSettingsPreferences()
    }

    public func bootstrap(isSmokeMode: Bool = false) async {
        guard !isBootstrapped else { return }
        do {
            let dbURL: URL
            if isSmokeMode {
                dbURL = FileManager.default.temporaryDirectory.appendingPathComponent("tietiezhi-smoke-\(UUID().uuidString).sqlite")
            } else {
                let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
                let dir = appSupport.appendingPathComponent("TietiezhiHarness", isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                dbURL = dir.appendingPathComponent("harness.sqlite")
            }
            let openedStore = try await HarnessStore.open(url: dbURL)
            let registry = ToolRegistry.defaultRegistry(calendarService: calendarService, reminderService: reminderService, notificationService: notificationService)
            let runner = AgentRunner(store: openedStore, llmClient: URLSessionLLMClient(), credentialService: credentialService, toolRegistry: registry)
            let scheduler = AutomationScheduler(store: openedStore, agentRunner: runner, pollIntervalSeconds: 15.0)
            self.store = openedStore; self.agentRunner = runner; self.automationScheduler = scheduler
            await syncTitleGenerationConfigToRunner()
            if !isSmokeMode { _ = try? await openedStore.pruneEmptyConversations() }
            try await reloadAllFromStore(); refreshDiscoveredCredentials()
            syncProjectsWithConversations()
            if selectedConversationID == nil && draftConversation == nil {
                openDraftConversation(inProjectID: selectedProjectID, switchToChat: false)
            }
            subscribeToRunnerEvents(runner)
            if !isSmokeMode { await scheduler.start(); startAutomationRefreshLoop() }
            isBootstrapped = true
        } catch { bootstrapError = error.localizedDescription }
    }

    public func shutdown() { runnerEventsTask?.cancel(); automationPollTask?.cancel(); ptyTask?.cancel(); ptySession?.terminate() }

    public var activeConversation: Conversation? {
        if let id = selectedConversationID, let persisted = conversations.first(where: { $0.id == id }) {
            return persisted
        }
        return draftConversation
    }
    public var filteredConversations: [Conversation] {
        let q = conversationSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? conversations : conversations.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }
    public var activeMessages: [ChatMessage] {
        guard let id = activeConversation?.id else { return [] }
        return messagesByConversation[id] ?? []
    }
    public var activeStreamingText: String {
        guard let id = activeConversation?.id else { return "" }
        return streamingTextByConversation[id] ?? ""
    }
    public var activeStreamingReasoning: String {
        guard let id = activeConversation?.id else { return "" }
        return streamingReasoningByConversation[id] ?? ""
    }
    public var activeToolCalls: [ToolCallRecord] {
        guard let id = activeConversation?.id else { return [] }
        return activeToolCallsByConversation[id] ?? []
    }
    public var isActiveConversationRunning: Bool {
        guard let id = activeConversation?.id else { return false }
        return runningConversationIDs.contains(id)
    }
    public var isShowingActiveUsage: Bool { !activeMessages.isEmpty || isActiveConversationRunning }

    public func isVendorEnabledInModelPicker(_ vendor: VendorID) -> Bool {
        guard addedVendors.contains(vendor) else { return false }
        let cfg = providerConfigs.first { $0.vendor == vendor }
        guard cfg?.isEnabled ?? true else { return false }
        if vendor == .ollama { return true }
        return discoveredCredentials[vendor] != nil
    }

    public var enabledModelVendors: [VendorID] {
        VendorID.allCases.filter { isVendorEnabledInModelPicker($0) }
    }

    public var sortedAddedVendors: [VendorID] {
        VendorID.allCases.filter { addedVendors.contains($0) }
    }

    public func addVendor(_ vendor: VendorID) {
        addedVendors.insert(vendor)
        persistAddedVendors()
        if vendor == .ollama {
            isOllamaExplicitlyEnabled = true
            UserDefaults.standard.set(true, forKey: Self.ollamaEnabledDefaultsKey)
        }
        var cfg = providerConfigs.first { $0.vendor == vendor } ?? ProviderConfig(vendor: vendor)
        cfg.isEnabled = true
        Task {
            await saveProviderConfig(cfg)
            if vendor == .magpie && cfg.customModelIDs.isEmpty { await syncLiveModels(for: .magpie) }
        }
    }

    public func removeVendor(_ vendor: VendorID) {
        addedVendors.remove(vendor)
        persistAddedVendors()
        if vendor == .ollama {
            isOllamaExplicitlyEnabled = false
            UserDefaults.standard.set(false, forKey: Self.ollamaEnabledDefaultsKey)
        }
    }

    private func persistAddedVendors() {
        let raw = VendorID.allCases.filter { addedVendors.contains($0) }.map(\.rawValue)
        UserDefaults.standard.set(raw, forKey: Self.addedVendorsDefaultsKey)
    }

    public func syncLiveModels(for vendor: VendorID) async {
        guard !syncingModelsVendors.contains(vendor) else { return }
        syncingModelsVendors.insert(vendor)
        defer { syncingModelsVendors.remove(vendor) }

        let cfg = providerConfigs.first { $0.vendor == vendor } ?? ProviderConfig(vendor: vendor)
        let resolved = credentialService.resolveSecret(for: vendor, preference: cfg.authPreference)
        let trimmedCfgURL = cfg.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveCfgURL = trimmedCfgURL.isEmpty ? vendor.defaultBaseURL : trimmedCfgURL
        let baseURL = (effectiveCfgURL == vendor.defaultBaseURL)
            ? (resolved?.descriptor.baseURLHint ?? effectiveCfgURL)
            : effectiveCfgURL

        do {
            let result = try await LiveModelFetcher.fetchModels(
                vendor: vendor,
                baseURL: baseURL,
                secret: resolved?.secret,
                authMode: resolved?.descriptor.authMode
            )
            credentialTestResults[vendor] = result.message
            if !result.modelIDs.isEmpty {
                var updated = cfg
                updated.customModelIDs = Array(result.modelIDs.prefix(200))
                await saveProviderConfig(updated)
            }
        } catch {
            credentialTestResults[vendor] = "同步模型失败：\(error.localizedDescription)"
        }
    }

    public func setOllamaEnabled(_ enabled: Bool) {
        isOllamaExplicitlyEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.ollamaEnabledDefaultsKey)
        if enabled { addedVendors.insert(.ollama) } else { addedVendors.remove(.ollama) }
        persistAddedVendors()
        var cfg = providerConfigs.first { $0.vendor == .ollama } ?? ProviderConfig(vendor: .ollama)
        cfg.isEnabled = enabled
        Task { await saveProviderConfig(cfg) }
    }

    public func modelDescriptor(for conversation: Conversation) -> ModelDescriptor {
        let customIDs = providerConfigs.first { $0.vendor == conversation.vendor }?.customModelIDs ?? []
        return ModelCatalog.model(id: conversation.modelID, vendor: conversation.vendor, customModelIDs: customIDs)
    }

    public var activeUsageMetrics: UsageQuotaMetrics {
        guard let conv = activeConversation else {
            return UsageQuotaMetrics(contextWindowTokens: 128_000, currentContextTokens: 0, totalUsage: .zero, modelRequestsCount: 0)
        }
        let model = modelDescriptor(for: conv)
        let msgs = messagesByConversation[conv.id] ?? []
        let liveBytes = (streamingTextByConversation[conv.id]?.utf8.count ?? 0) + (streamingReasoningByConversation[conv.id]?.utf8.count ?? 0)
        let contextTokens = ConversationCompactor.estimateTokens(messages: msgs.filter { !$0.isCompacted }, summary: conv.compactedSummary)
            + (liveBytes > 0 ? max(1, liveBytes / 3) : 0)
        return UsageQuotaMetrics(
            contextWindowTokens: model.contextWindow, currentContextTokens: contextTokens,
            totalUsage: conv.totalUsage, modelRequestsCount: msgs.filter { $0.role == .assistant }.count
        )
    }

    // MARK: - Workspace & Conversations

    public func chooseWorkspaceFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false
        panel.prompt = "选择工作区目录"; panel.directoryURL = URL(fileURLWithPath: workspacePath)
        if panel.runModal() == .OK, let url = panel.url { setWorkspacePath(url.path) }
    }

    public func setWorkspacePath(_ newPath: String) {
        let normalized = SidebarProject.standardize(newPath)
        workspacePath = normalized
        if normalized != Self.scratchWorkspacePath {
            UserDefaults.standard.set(normalized, forKey: Self.workspaceDefaultsKey)
            if let existing = sidebarProjects.first(where: { $0.owns(workspacePath: normalized) }) {
                selectedProjectID = existing.id
            } else {
                addOrAttachFolder(path: normalized, toProjectID: nil)
            }
        } else {
            selectedProjectID = nil
        }
        if isTerminalDrawerVisible { restartTerminal() }
    }

    public func createNewConversation(switchToChat: Bool = true) async {
        await createNewConversation(inProjectID: selectedProjectID, switchToChat: switchToChat)
    }

    public func selectConversation(_ id: UUID) async {
        selectedConversationID = id
        draftConversation = nil
        isShowingAutomations = false
        activeDetailTab = .chat
        guard let store else { return }
        if !conversations.contains(where: { $0.id == id }),
           let loadedConv = try? await store.loadConversation(id: id) {
            conversations.insert(loadedConv, at: 0)
        }
        if let conv = conversations.first(where: { $0.id == id }) {
            let convPath = SidebarProject.standardize(conv.workspacePath)
            if convPath == Self.scratchWorkspacePath {
                selectedProjectID = nil
                workspacePath = Self.scratchWorkspacePath
            } else {
                workspacePath = convPath
                if let match = sidebarProjects.first(where: { $0.owns(workspacePath: convPath) }) {
                    selectedProjectID = match.id
                }
            }
        }
        if messagesByConversation[id] == nil,
           let loadedMsgs = try? await store.listMessages(conversationID: id, includeCompacted: true) {
            messagesByConversation[id] = loadedMsgs
        }
    }

    public func renameConversation(id: UUID, title: String) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let store else { return }
        try? await store.updateConversationTitle(id: id, title: trimmed, isAutoGenerated: false)
        if let idx = conversations.firstIndex(where: { $0.id == id }) {
            conversations[idx].title = trimmed; conversations[idx].isTitleAutoGenerated = false
        }
    }

    public func deleteConversation(id: UUID) async {
        await agentRunner?.cancelRun(conversationID: id)
        try? await store?.deleteConversation(id: id)
        clearTransientState(for: id)
        messagesByConversation.removeValue(forKey: id); draftByConversation.removeValue(forKey: id)
        errorMessageByConversation.removeValue(forKey: id); compactionBannerByConversation.removeValue(forKey: id)
        conversations.removeAll { $0.id == id }
        if pinnedConversationIDs.remove(id) != nil || archivedConversationIDs.remove(id) != nil { saveSidebarPreferences() }
        if selectedConversationID == id {
            selectedConversationID = conversations.first?.id
            if let nextID = selectedConversationID {
                await selectConversation(nextID)
            } else {
                openDraftConversation(inProjectID: selectedProjectID, switchToChat: true)
            }
        }
    }

    public func updateActiveSelection(
        agentID: UUID? = nil, vendor: VendorID? = nil, modelID: String? = nil, thinkingLevel: ThinkingLevel? = nil
    ) async {
        if let id = selectedConversationID, let idx = conversations.firstIndex(where: { $0.id == id }), let store {
            var conv = conversations[idx]
            if let agentID { conv.agentID = agentID }
            if let vendor { conv.vendor = vendor }
            if let modelID { conv.modelID = modelID }
            if let thinkingLevel { conv.thinkingLevel = thinkingLevel }
            conversations[idx] = conv
            try? await store.updateConversationSelection(id: id, agentID: conv.agentID, vendor: conv.vendor, modelID: conv.modelID, thinkingLevel: conv.thinkingLevel)
            return
        }
        if var draft = draftConversation {
            if let agentID { draft.agentID = agentID }
            if let vendor { draft.vendor = vendor }
            if let modelID { draft.modelID = modelID }
            if let thinkingLevel { draft.thinkingLevel = thinkingLevel }
            draftConversation = draft
        }
    }

    public func sendMessage(_ rawText: String, conversationID explicitID: UUID? = nil) async {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let agentRunner, let store else { return }

        let targetID: UUID
        if let explicitID, conversations.contains(where: { $0.id == explicitID }) {
            targetID = explicitID
        } else if let selectedID = selectedConversationID, conversations.contains(where: { $0.id == selectedID }) {
            targetID = selectedID
        } else {
            // Materialize the draft conversation in SQLite ONLY at the moment the first message is actually sent!
            let draft = draftConversation ?? makeDraftConversation(workspacePath: workspacePath)
            let draftKey = draft.id
            do {
                let created = try await store.createConversation(
                    title: "新对话",
                    workspacePath: draft.workspacePath,
                    agentID: draft.agentID,
                    vendor: draft.vendor,
                    modelID: draft.modelID,
                    thinkingLevel: draft.thinkingLevel
                )
                conversations.insert(created, at: 0)
                messagesByConversation[created.id] = []
                draftByConversation.removeValue(forKey: draftKey)
                selectedConversationID = created.id
                draftConversation = nil
                targetID = created.id
            } catch {
                statusNotice = "创建对话失败：\(error.localizedDescription)"
                return
            }
        }

        draftByConversation[targetID] = ""
        errorMessageByConversation.removeValue(forKey: targetID)
        compactionBannerByConversation.removeValue(forKey: targetID)
        let seq = (messagesByConversation[targetID]?.last?.sequence ?? 0) + 1
        messagesByConversation[targetID, default: []].append(ChatMessage(conversationID: targetID, sequence: seq, role: .user, content: text))
        runningConversationIDs.insert(targetID)
        pendingRunStartsByConversation[targetID, default: 0] += 1
        Task { await agentRunner.sendMessage(conversationID: targetID, userText: text) }
    }

    public func stopRun(conversationID: UUID) async {
        pendingRunStartsByConversation.removeValue(forKey: conversationID)
        await agentRunner?.cancelRun(conversationID: conversationID)
        clearTransientState(for: conversationID)
        if let store, let msgs = try? await store.listMessages(conversationID: conversationID, includeCompacted: true) {
            messagesByConversation[conversationID] = msgs
        }
    }

    // MARK: - Files, Terminal & Browser

    public func openFile(at path: String) {
        if let existing = openFileTabs.first(where: { $0.path == path }) {
            selectedFileTabID = existing.id
            rightInspectorMode = .files
            activeDetailTab = .editor
            return
        }
        let fileSize = ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.intValue ?? 0
        let tab: OpenFileTab
        if fileSize > Self.maxEditableFileBytes {
            let sizeStr = ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file)
            tab = OpenFileTab(path: path, content: "", blockedReason: "文件大小为 \(sizeStr)，超过内置编辑器 1 MB 安全上限。")
        } else if let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
            if data.contains(0) { tab = OpenFileTab(path: path, content: "", blockedReason: "检测到二进制文件内容，已禁用文本编辑以防损坏文件。") }
            else if let text = String(data: data, encoding: .utf8) { tab = OpenFileTab(path: path, content: text) }
            else { tab = OpenFileTab(path: path, content: "", blockedReason: "文件不是有效的 UTF-8 文本编码。") }
        } else { tab = OpenFileTab(path: path, content: "", blockedReason: "无法读取文件：\(path)") }
        openFileTabs.append(tab)
        selectedFileTabID = tab.id
        rightInspectorMode = .files
        activeDetailTab = .editor
    }

    public func toggleRightInspector(_ mode: RightInspectorMode) {
        if rightInspectorMode == mode {
            rightInspectorMode = nil
            activeDetailTab = isShowingAutomations ? .automations : .chat
        } else {
            rightInspectorMode = mode
            activeDetailTab = (mode == .files) ? .editor : .browser
        }
    }

    public func closeRightInspector() {
        rightInspectorMode = nil
        activeDetailTab = isShowingAutomations ? .automations : .chat
    }

    public func showAutomationsView() {
        isShowingAutomations = true
        activeDetailTab = .automations
    }

    public func showChatView() {
        isShowingAutomations = false
        activeDetailTab = .chat
    }

    public func openSettings(_ tab: SettingsTab = .providers) {
        selectedSettingsTab = tab
        isSettingsPresented = true
    }

    public func saveSelectedFileTab() {
        guard let tabID = selectedFileTabID, let idx = openFileTabs.firstIndex(where: { $0.id == tabID }), openFileTabs[idx].blockedReason == nil else { return }
        do {
            try openFileTabs[idx].content.write(toFile: openFileTabs[idx].path, atomically: true, encoding: .utf8)
            openFileTabs[idx].savedContent = openFileTabs[idx].content; statusNotice = "已保存 \(openFileTabs[idx].title)"
        } catch { statusNotice = "保存失败：\(error.localizedDescription)" }
    }

    public func closeFileTab(id: UUID) {
        openFileTabs.removeAll { $0.id == id }
        if selectedFileTabID == id { selectedFileTabID = openFileTabs.last?.id }
    }

    public func toggleTerminalDrawer() {
        isTerminalDrawerVisible.toggle()
    }

    public func restartTerminal() {
        terminalRestartToken = UUID()
    }

    public func sendBrowserSummaryToChat(url: String, title: String, selectedText: String) async {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSel = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        var summary = "请参考我在内置浏览器中查看的网页：\n- 标题：\(cleanTitle.isEmpty ? "(无标题)" : cleanTitle)\n- URL：\(url)"
        if !cleanSel.isEmpty { summary += "\n- 选中文本：\n```\n\(String(cleanSel.prefix(1500)))\n```" }
        if selectedConversationID == nil { await createNewConversation() }
        if let convID = selectedConversationID {
            let existing = draftByConversation[convID, default: ""]
            draftByConversation[convID] = existing.isEmpty ? summary : "\(existing)\n\n\(summary)"
            isShowingAutomations = false
            activeDetailTab = .chat
        }
    }

    // MARK: - Settings, Credentials, Agents, Tools, Automations, Benchmarks

    public func refreshDiscoveredCredentials() {
        let prefs = Dictionary(uniqueKeysWithValues: providerConfigs.map { ($0.vendor, $0.authPreference) })
        discoveredCredentials = Dictionary(uniqueKeysWithValues: credentialService.discoverCredentials(preferences: prefs).map { ($0.vendor, $0) })
    }

    public func saveProviderConfig(_ config: ProviderConfig) async {
        if let idx = providerConfigs.firstIndex(where: { $0.vendor == config.vendor }) {
            providerConfigs[idx] = config
        } else {
            providerConfigs.append(config)
        }
        refreshDiscoveredCredentials()
        try? await store?.saveProviderConfig(config)
    }

    public func saveAPIKey(_ secret: String, for vendor: VendorID) {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try credentialService.keychain.saveSecret(trimmed, for: vendor)
            addedVendors.insert(vendor)
            persistAddedVendors()
            refreshDiscoveredCredentials()
            credentialTestResults[vendor] = "已保存到应用 Keychain"
        }
        catch { credentialTestResults[vendor] = "保存失败：\(error.localizedDescription)" }
    }

    public func clearAPIKey(for vendor: VendorID) {
        do { try credentialService.keychain.deleteSecret(for: vendor); refreshDiscoveredCredentials(); credentialTestResults[vendor] = "已清除应用 Keychain 凭据" }
        catch { credentialTestResults[vendor] = "清除失败：\(error.localizedDescription)" }
    }

    public func testCredential(for vendor: VendorID) {
        let pref = providerConfigs.first { $0.vendor == vendor }?.authPreference ?? .auto
        if let resolved = credentialService.resolveSecret(for: vendor, preference: pref) {
            credentialTestResults[vendor] = "凭据可用：\(resolved.descriptor.sourceKind.displayName) (\(resolved.descriptor.authMode ?? "default"))"
        } else { credentialTestResults[vendor] = "未解析到可用凭据（请检查 Keychain、CLI 登录态或环境变量）" }
    }

    public func saveAgent(_ agent: AgentProfile) async {
        var updated = agent; updated.updatedAt = Date()
        try? await store?.saveAgent(updated)
        if let idx = agents.firstIndex(where: { $0.id == updated.id }) { agents[idx] = updated } else { agents.append(updated) }
    }

    public func deleteAgent(id: UUID) async {
        try? await store?.deleteAgent(id: id)
        agents.removeAll { $0.id == id && !$0.isBuiltIn }
    }

    public func duplicateAgent(_ agent: AgentProfile) async -> AgentProfile {
        let copy = AgentProfile(
            name: "\(agent.name) 副本", summary: agent.summary, systemPrompt: agent.systemPrompt,
            defaultVendor: agent.defaultVendor, defaultModelID: agent.defaultModelID,
            defaultThinkingLevel: agent.defaultThinkingLevel, enabledToolIDs: agent.enabledToolIDs,
            maxToolIterations: agent.maxToolIterations, compactionThresholdRatio: agent.compactionThresholdRatio, isBuiltIn: false
        )
        await saveAgent(copy); return copy
    }

    public func saveToolSetting(_ item: ToolSettingItem) async {
        if let idx = toolSettings.firstIndex(where: { $0.toolID == item.toolID }) { toolSettings[idx] = item }
        try? await store?.saveToolSetting(item)
    }

    public func saveAutomationJob(_ job: AutomationJob) async {
        var updated = job; updated.updatedAt = Date()
        if updated.isEnabled, updated.nextRunAt == nil { updated.nextRunAt = try? CronParser.nextDate(after: Date(), schedule: updated.schedule) }
        try? await store?.saveAutomationJob(updated)
        await refreshAutomations()
    }

    public func deleteAutomationJob(id: UUID) async { try? await store?.deleteAutomationJob(id: id); await refreshAutomations() }

    public func triggerAutomationNow(jobID: UUID) async {
        guard let scheduler = automationScheduler else { return }
        _ = try? await scheduler.triggerNow(jobID: jobID)
        await refreshAutomations()
        if let store, let convs = try? await store.listConversations() { conversations = convs }
    }

    public func refreshAutomations() async {
        guard let store else { return }
        automationJobs = (try? await store.listAutomationJobs()) ?? []
        automationRuns = (try? await store.listAutomationRuns(limit: 100)) ?? []
    }

    // MARK: - Private Sync & Event Stream

    private func clearTransientState(for convID: UUID) {
        runningConversationIDs.remove(convID)
        streamingTextByConversation.removeValue(forKey: convID)
        streamingReasoningByConversation.removeValue(forKey: convID)
        activeToolCallsByConversation.removeValue(forKey: convID)
    }

    private func reloadAllFromStore() async throws {
        guard let store else { return }
        conversations = try await store.listConversations(); agents = try await store.listAgents()
        providerConfigs = try await store.listProviderConfigs(); toolSettings = try await store.listToolSettings()
        totalUsageSummary = try await store.totalUsageSummary(); automationJobs = try await store.listAutomationJobs()
        automationRuns = try await store.listAutomationRuns(limit: 100)
    }
    private func subscribeToRunnerEvents(_ runner: AgentRunner) {
        runnerEventsTask?.cancel()
        runnerEventsTask = Task { [weak self] in
            let stream = await runner.events()
            for await event in stream { guard let self else { break }; await self.handleRunnerEvent(event) }
        }
    }
    private func startAutomationRefreshLoop() {
        automationPollTask?.cancel()
        automationPollTask = Task { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(nanoseconds: 10_000_000_000); guard let self, !Task.isCancelled else { break }; await self.refreshAutomations() }
        }
    }

    private func handleRunnerEvent(_ event: AgentRunEvent) async {
        switch event {
        case .runStarted(let convID):
            guard conversations.contains(where: { $0.id == convID }) else { return }
            if let pending = pendingRunStartsByConversation[convID], pending > 0 {
                pendingRunStartsByConversation[convID] = pending - 1
            }
            runningConversationIDs.insert(convID); streamingTextByConversation[convID] = ""
            streamingReasoningByConversation[convID] = ""; activeToolCallsByConversation[convID] = []
            errorMessageByConversation.removeValue(forKey: convID)
        case .textDelta(let convID, let delta):
            guard conversations.contains(where: { $0.id == convID }) else { return }
            streamingTextByConversation[convID, default: ""] += delta
        case .reasoningDelta(let convID, let delta):
            guard conversations.contains(where: { $0.id == convID }) else { return }
            streamingReasoningByConversation[convID, default: ""] += delta
        case .toolCallStarted(let convID, let call), .toolCallCompleted(let convID, let call):
            guard conversations.contains(where: { $0.id == convID }) else { return }
            var list = activeToolCallsByConversation[convID] ?? []
            if let idx = list.firstIndex(where: { $0.id == call.id }) { list[idx] = call } else { list.append(call) }
            activeToolCallsByConversation[convID] = list
        case .compacted(let convID, let res):
            guard conversations.contains(where: { $0.id == convID }) else { return }
            compactionBannerByConversation[convID] = "上下文已自动压缩 \(res.compactedCount) 条早期消息（\(res.estimatedTokensBefore) → \(res.estimatedTokensAfter) tokens）"
            await refreshConversationAndMessages(convID: convID)
        case .titleUpdated(let convID, let title):
            if let idx = conversations.firstIndex(where: { $0.id == convID }) { conversations[idx].title = title; conversations[idx].isTitleAutoGenerated = true }
        case .messageFinalized(let convID, _, let totalUsage):
            guard conversations.contains(where: { $0.id == convID }) else { return }
            streamingTextByConversation[convID] = ""; streamingReasoningByConversation[convID] = ""; activeToolCallsByConversation[convID] = []
            if let idx = conversations.firstIndex(where: { $0.id == convID }) { conversations[idx].totalUsage = totalUsage }
            await refreshConversationAndMessages(convID: convID)
        case .runCompleted(let convID):
            guard conversations.contains(where: { $0.id == convID }) else { return }
            clearTransientState(for: convID); await refreshConversationAndMessages(convID: convID)
            notifyAgentRunFinished(conversationID: convID, succeeded: true)
        case .runCancelled(let convID):
            guard conversations.contains(where: { $0.id == convID }) else { return }
            if (pendingRunStartsByConversation[convID] ?? 0) > 0 {
                streamingTextByConversation[convID] = ""; streamingReasoningByConversation[convID] = ""; activeToolCallsByConversation[convID] = []
            } else { clearTransientState(for: convID) }
        case .runFailed(let convID, let errorMessage):
            guard conversations.contains(where: { $0.id == convID }) else { return }
            if (pendingRunStartsByConversation[convID] ?? 0) == 0 { clearTransientState(for: convID) }
            errorMessageByConversation[convID] = errorMessage
            notifyAgentRunFinished(conversationID: convID, succeeded: false)
        }
    }

    private func refreshConversationAndMessages(convID: UUID) async {
        guard let store else { return }
        if let updated = try? await store.loadConversation(id: convID) {
            if let idx = conversations.firstIndex(where: { $0.id == convID }) { conversations[idx] = updated }
            else { conversations.insert(updated, at: 0) }
        }
        if let msgs = try? await store.listMessages(conversationID: convID, includeCompacted: true) { messagesByConversation[convID] = msgs }
        if let summary = try? await store.totalUsageSummary() { totalUsageSummary = summary }
    }
}
