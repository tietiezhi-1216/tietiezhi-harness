import AppKit
import Foundation
import TietiezhiHarnessCore

/// Multi-project workspace, Antigravity/OpenCode display mode, drag-and-drop ordering,
/// and virtual-scratch standalone conversation management for `AppViewModel`.
extension AppViewModel {
    private static let sidebarPreferencesKey = "TietiezhiHarness.SidebarPreferences.v1"

    /// Dedicated virtual workspace folder for Antigravity-style standalone conversations
    /// not attached to any specific project folder.
    public static var scratchWorkspacePath: String {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = appSupport
            .appendingPathComponent("TietiezhiHarness", isDirectory: true)
            .appendingPathComponent("ScratchWorkspace", isDirectory: true)
        return SidebarProject.standardize(dir.path)
    }

    private static func ensureScratchWorkspaceDirectory() {
        try? FileManager.default.createDirectory(
            at: URL(fileURLWithPath: scratchWorkspacePath, isDirectory: true),
            withIntermediateDirectories: true
        )
    }

    // MARK: - Persistence & Sync

    public func loadSidebarPreferences() {
        guard let data = UserDefaults.standard.data(forKey: Self.sidebarPreferencesKey),
              let snap = try? JSONDecoder().decode(SidebarPreferencesSnapshot.self, from: data) else {
            return
        }
        sidebarProjects = snap.projects
        projectDisplayStyle = snap.displayStyle
        projectSortOrder = snap.sortOrder
        projectFilter = snap.filter
        isProjectsSectionCollapsed = snap.isProjectsSectionCollapsed
        isStandaloneSectionCollapsed = snap.isStandaloneSectionCollapsed
        showStandaloneConversationsSection = snap.showStandaloneSection
        pinnedConversationIDs = snap.pinnedConversationIDs
        archivedConversationIDs = snap.archivedConversationIDs
        showArchivedConversations = snap.showArchivedConversations
    }

    public func saveSidebarPreferences() {
        let snap = SidebarPreferencesSnapshot(
            projects: sidebarProjects,
            displayStyle: projectDisplayStyle,
            sortOrder: projectSortOrder,
            filter: projectFilter,
            isProjectsSectionCollapsed: isProjectsSectionCollapsed,
            isStandaloneSectionCollapsed: isStandaloneSectionCollapsed,
            showStandaloneSection: showStandaloneConversationsSection,
            pinnedConversationIDs: pinnedConversationIDs,
            archivedConversationIDs: archivedConversationIDs,
            showArchivedConversations: showArchivedConversations
        )
        if let data = try? JSONEncoder().encode(snap) {
            UserDefaults.standard.set(data, forKey: Self.sidebarPreferencesKey)
        }
    }

    /// Ensures the active workspace and every non-scratch historical conversation belongs to a `SidebarProject`.
    public func syncProjectsWithConversations() {
        let scratch = Self.scratchWorkspacePath
        var mutated = false

        let normalizedActive = SidebarProject.standardize(workspacePath)
        if normalizedActive != scratch && !sidebarProjects.contains(where: { $0.owns(workspacePath: normalizedActive) }) {
            sidebarProjects.append(SidebarProject(rootPaths: [normalizedActive], sortOrder: sidebarProjects.count))
            mutated = true
        }

        for conv in conversations {
            let path = SidebarProject.standardize(conv.workspacePath)
            guard path != scratch else { continue }
            if !sidebarProjects.contains(where: { $0.owns(workspacePath: path) }) {
                sidebarProjects.append(SidebarProject(rootPaths: [path], sortOrder: sidebarProjects.count))
                mutated = true
            }
        }

        if selectedProjectID == nil, normalizedActive != scratch {
            selectedProjectID = sidebarProjects.first(where: { $0.owns(workspacePath: normalizedActive) })?.id
        }
        if mutated {
            reindexProjectSortOrders()
            saveSidebarPreferences()
        }
    }

    // MARK: - Queries & Grouping

    public var activeProject: SidebarProject? {
        if let id = selectedProjectID, let match = sidebarProjects.first(where: { $0.id == id }) {
            return match
        }
        let normalized = SidebarProject.standardize(workspacePath)
        guard normalized != Self.scratchWorkspacePath else { return nil }
        return sidebarProjects.first(where: { $0.owns(workspacePath: normalized) })
    }

    public var isActiveConversationStandalone: Bool {
        guard let conv = activeConversation else {
            return SidebarProject.standardize(workspacePath) == Self.scratchWorkspacePath
        }
        let path = SidebarProject.standardize(conv.workspacePath)
        return path == Self.scratchWorkspacePath || !sidebarProjects.contains(where: { $0.owns(workspacePath: path) })
    }

    public var activeWorkspaceDisplayName: String {
        if isActiveConversationStandalone {
            return "独立对话"
        }
        if let project = activeProject {
            return project.isMultiFolderWorkspace ? "\(project.name) (\(project.rootPaths.count))" : project.name
        }
        return URL(fileURLWithPath: workspacePath).lastPathComponent
    }

    public func conversations(for project: SidebarProject) -> [Conversation] {
        let matching = conversations.filter { conv in
            project.owns(workspacePath: conv.workspacePath)
                && (showArchivedConversations || !archivedConversationIDs.contains(conv.id))
        }
        return sortConversationsWithPins(matching)
    }

    public var standaloneConversations: [Conversation] {
        let scratch = Self.scratchWorkspacePath
        let matching = conversations.filter { conv in
            guard showArchivedConversations || !archivedConversationIDs.contains(conv.id) else { return false }
            let path = SidebarProject.standardize(conv.workspacePath)
            if path == scratch { return true }
            return !sidebarProjects.contains(where: { $0.owns(workspacePath: path) })
        }
        return sortConversationsWithPins(matching)
    }

    private func sortConversationsWithPins(_ list: [Conversation]) -> [Conversation] {
        list.sorted { lhs, rhs in
            let lPinned = pinnedConversationIDs.contains(lhs.id)
            let rPinned = pinnedConversationIDs.contains(rhs.id)
            if lPinned != rPinned { return lPinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    public var displayedSidebarProjects: [SidebarProject] {
        let filtered: [SidebarProject]
        switch projectFilter {
        case .all:
            filtered = sidebarProjects
        case .withConversations:
            filtered = sidebarProjects.filter { !conversations(for: $0).isEmpty }
        }

        switch projectSortOrder {
        case .manual:
            return filtered.sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        case .recentActivity:
            return filtered.sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                let lDate = conversations(for: lhs).first?.updatedAt ?? .distantPast
                let rDate = conversations(for: rhs).first?.updatedAt ?? .distantPast
                if lDate != rDate { return lDate > rDate }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        case .nameAscending:
            return filtered.sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        }
    }

    // MARK: - Project & Section Actions

    public func setProjectDisplayStyle(_ style: SidebarProjectDisplayStyle) {
        projectDisplayStyle = style
        saveSidebarPreferences()
    }

    public func setProjectSortOrder(_ order: SidebarProjectSortOrder) {
        projectSortOrder = order
        saveSidebarPreferences()
    }

    public func setProjectFilter(_ filter: SidebarProjectFilter) {
        projectFilter = filter
        saveSidebarPreferences()
    }

    public func toggleProjectsSectionCollapsed() {
        isProjectsSectionCollapsed.toggle()
        saveSidebarPreferences()
    }

    public func toggleStandaloneSectionCollapsed() {
        isStandaloneSectionCollapsed.toggle()
        saveSidebarPreferences()
    }

    public func toggleShowStandaloneSection() {
        showStandaloneConversationsSection.toggle()
        saveSidebarPreferences()
    }

    public func toggleShowArchivedConversations() {
        showArchivedConversations.toggle()
        saveSidebarPreferences()
    }

    public func toggleProjectPinned(_ projectID: UUID) {
        guard let idx = sidebarProjects.firstIndex(where: { $0.id == projectID }) else { return }
        sidebarProjects[idx].isPinned.toggle()
        let pinned = sidebarProjects[idx].isPinned
        saveSidebarPreferences()
        statusNotice = pinned ? "已固定项目「\(sidebarProjects[idx].name)」" : "已取消固定项目"
    }

    public func toggleConversationPinned(_ conversationID: UUID) {
        if pinnedConversationIDs.contains(conversationID) {
            pinnedConversationIDs.remove(conversationID)
            statusNotice = "已取消固定对话"
        } else {
            pinnedConversationIDs.insert(conversationID)
            statusNotice = "已固定此对话"
        }
        saveSidebarPreferences()
    }

    public func toggleConversationArchived(_ conversationID: UUID) {
        if archivedConversationIDs.contains(conversationID) {
            archivedConversationIDs.remove(conversationID)
            statusNotice = "已取消归档对话"
        } else {
            archivedConversationIDs.insert(conversationID)
            statusNotice = "已归档对话"
            if selectedConversationID == conversationID && !showArchivedConversations {
                if let next = conversations.first(where: { !archivedConversationIDs.contains($0.id) }) {
                    Task { await selectConversation(next.id) }
                } else {
                    openDraftConversation(inProjectID: selectedProjectID, switchToChat: true)
                }
            }
        }
        saveSidebarPreferences()
    }

    public func moveConversation(_ conversationID: UUID, toWorkspacePath rawTargetPath: String) async {
        let targetPath = SidebarProject.standardize(rawTargetPath)
        guard let idx = conversations.firstIndex(where: { $0.id == conversationID }) else { return }
        guard SidebarProject.standardize(conversations[idx].workspacePath) != targetPath else { return }

        if targetPath == Self.scratchWorkspacePath {
            Self.ensureScratchWorkspaceDirectory()
            isStandaloneSectionCollapsed = false
        } else if let pIdx = sidebarProjects.firstIndex(where: { $0.owns(workspacePath: targetPath) }) {
            sidebarProjects[pIdx].isCollapsed = false
            isProjectsSectionCollapsed = false
        }

        conversations[idx].workspacePath = targetPath
        conversations[idx].updatedAt = Date()
        try? await store?.updateConversationWorkspace(id: conversationID, workspacePath: targetPath)

        if selectedConversationID == conversationID {
            workspacePath = targetPath
            selectedProjectID = (targetPath == Self.scratchWorkspacePath)
                ? nil
                : sidebarProjects.first(where: { $0.owns(workspacePath: targetPath) })?.id
        }
        saveSidebarPreferences()
        let destName: String
        if targetPath == Self.scratchWorkspacePath {
            destName = "独立对话"
        } else {
            destName = sidebarProjects.first(where: { $0.owns(workspacePath: targetPath) })?.name
                ?? URL(fileURLWithPath: targetPath).lastPathComponent
        }
        statusNotice = "已将对话移动至「\(destName)」"
    }

    public func toggleProjectCollapsed(_ projectID: UUID) {
        guard let idx = sidebarProjects.firstIndex(where: { $0.id == projectID }) else { return }
        sidebarProjects[idx].isCollapsed.toggle()
        saveSidebarPreferences()
    }

    public func setAllProjectsCollapsed(_ collapsed: Bool) {
        for idx in sidebarProjects.indices {
            sidebarProjects[idx].isCollapsed = collapsed
        }
        isProjectsSectionCollapsed = false
        saveSidebarPreferences()
    }

    public func createProject(name: String?, rootPaths: [String]) {
        let normalized = SidebarProject.normalizePaths(rootPaths)
        guard let first = normalized.first else { return }

        if normalized.count == 1,
           name == nil,
           let existingIdx = sidebarProjects.firstIndex(where: { $0.rootPaths == normalized }) {
            sidebarProjects[existingIdx].isCollapsed = false
            selectedProjectID = sidebarProjects[existingIdx].id
            workspacePath = first
            isProjectsSectionCollapsed = false
            saveSidebarPreferences()
            return
        }

        let created = SidebarProject(
            name: name,
            rootPaths: normalized,
            isCollapsed: false,
            sortOrder: sidebarProjects.count
        )
        sidebarProjects.append(created)
        reindexProjectSortOrders()
        selectedProjectID = created.id
        workspacePath = created.primaryPath
        isProjectsSectionCollapsed = false
        saveSidebarPreferences()
        statusNotice = "已创建项目「\(created.name)」"
    }

    public func addProjectFromFolderPanel() {
        let panel = NSOpenPanel()
        panel.title = "添加项目文件夹"
        panel.prompt = "添加项目"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: workspacePath)
        if panel.runModal() == .OK, let url = panel.url {
            addOrAttachFolder(path: url.path, toProjectID: nil)
        }
    }

    public func createMultiFolderWorkspaceFromPanel() {
        let panel = NSOpenPanel()
        panel.title = "新建多文件夹工作区（可按住 ⌘ 多选文件夹）"
        panel.prompt = "创建工作区"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: workspacePath)
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }

        let paths = SidebarProject.normalizePaths(panel.urls.map(\.path))
        guard let first = paths.first else { return }
        let name: String
        if paths.count == 1 {
            name = URL(fileURLWithPath: first).lastPathComponent
        } else {
            let base = URL(fileURLWithPath: first).lastPathComponent
            name = "\(base) 工作区"
        }
        let project = SidebarProject(name: name, rootPaths: paths, isCollapsed: false, sortOrder: sidebarProjects.count)
        sidebarProjects.append(project)
        reindexProjectSortOrders()
        selectedProjectID = project.id
        workspacePath = project.primaryPath
        isProjectsSectionCollapsed = false
        saveSidebarPreferences()
        statusNotice = "已创建工作区「\(project.name)」（\(paths.count) 个目录）"
    }

    public func addFolderToProject(_ projectID: UUID) {
        guard let project = sidebarProjects.first(where: { $0.id == projectID }) else { return }
        let panel = NSOpenPanel()
        panel.title = "向「\(project.name)」添加文件夹"
        panel.prompt = "添加到工作区"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: project.primaryPath.isEmpty ? workspacePath : project.primaryPath)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            addOrAttachFolder(path: url.path, toProjectID: projectID)
        }
    }

    public func addOrAttachFolder(path: String, toProjectID targetProjectID: UUID? = nil) {
        let clean = SidebarProject.standardize(path)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: clean, isDirectory: &isDir), isDir.boolValue else { return }

        if let targetProjectID, let idx = sidebarProjects.firstIndex(where: { $0.id == targetProjectID }) {
            if !sidebarProjects[idx].owns(workspacePath: clean) {
                sidebarProjects[idx].rootPaths.append(clean)
                sidebarProjects[idx].isCollapsed = false
                saveSidebarPreferences()
                statusNotice = "已将「\(URL(fileURLWithPath: clean).lastPathComponent)」加入「\(sidebarProjects[idx].name)」"
            }
            selectedProjectID = targetProjectID
            workspacePath = clean
            return
        }

        if let existingIdx = sidebarProjects.firstIndex(where: { $0.owns(workspacePath: clean) }) {
            sidebarProjects[existingIdx].isCollapsed = false
            selectedProjectID = sidebarProjects[existingIdx].id
            workspacePath = clean
            isProjectsSectionCollapsed = false
            saveSidebarPreferences()
            return
        }

        let created = SidebarProject(rootPaths: [clean], isCollapsed: false, sortOrder: sidebarProjects.count)
        sidebarProjects.append(created)
        reindexProjectSortOrders()
        selectedProjectID = created.id
        workspacePath = clean
        isProjectsSectionCollapsed = false
        saveSidebarPreferences()
        statusNotice = "已添加项目「\(created.name)」"
    }

    public func renameProject(_ projectID: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = sidebarProjects.firstIndex(where: { $0.id == projectID }) else { return }
        sidebarProjects[idx].name = trimmed
        saveSidebarPreferences()
    }

    public func removeProject(_ projectID: UUID) {
        sidebarProjects.removeAll { $0.id == projectID }
        reindexProjectSortOrders()
        if selectedProjectID == projectID {
            selectedProjectID = sidebarProjects.first?.id
            if let next = sidebarProjects.first {
                workspacePath = next.primaryPath
            }
        }
        if selectedSettingsTab == .project(projectID) {
            selectedSettingsTab = .providers
        }
        saveSidebarPreferences()
    }

    public func setProjectToolEnabled(_ enabled: Bool, toolID: String, projectID: UUID) {
        guard let idx = sidebarProjects.firstIndex(where: { $0.id == projectID }) else { return }
        if enabled {
            sidebarProjects[idx].disabledToolIDs.remove(toolID)
        } else {
            sidebarProjects[idx].disabledToolIDs.insert(toolID)
        }
        saveSidebarPreferences()
    }

    public func removeFolder(_ path: String, fromProjectID projectID: UUID) {
        guard let idx = sidebarProjects.firstIndex(where: { $0.id == projectID }),
              sidebarProjects[idx].rootPaths.count > 1 else {
            return
        }
        let target = SidebarProject.standardize(path)
        sidebarProjects[idx].rootPaths.removeAll { SidebarProject.standardize($0) == target }
        if SidebarProject.standardize(workspacePath) == target,
           let next = sidebarProjects[idx].rootPaths.first {
            workspacePath = next
        }
        saveSidebarPreferences()
    }

    public func moveProject(draggedID: UUID, targetID: UUID) {
        guard draggedID != targetID,
              let fromIdx = sidebarProjects.firstIndex(where: { $0.id == draggedID }),
              let toIdx = sidebarProjects.firstIndex(where: { $0.id == targetID }) else {
            return
        }
        let item = sidebarProjects.remove(at: fromIdx)
        sidebarProjects.insert(item, at: toIdx)
        projectSortOrder = .manual
        reindexProjectSortOrders()
        saveSidebarPreferences()
    }

    private func reindexProjectSortOrders() {
        for idx in sidebarProjects.indices {
            sidebarProjects[idx].sortOrder = idx
        }
    }

    // MARK: - Lazy Draft Conversations (Persisted to SQLite ONLY on First Sent Message)

    public func makeDraftConversation(workspacePath targetPath: String) -> Conversation {
        let agent = agents.first { $0.id == AgentProfile.tietiezhiID } ?? agents.first
        let vendor = enabledModelVendors.first ?? (agent?.defaultVendor ?? .openai)
        let customIDs = providerConfigs.first { $0.vendor == vendor }?.customModelIDs ?? []
        let models = ModelCatalog.models(for: vendor, customModelIDs: customIDs)
        let modelID = models.first?.id ?? ModelCatalog.defaultModel(for: vendor).id
        let thinking = (models.first?.supportsThinking ?? false) ? (agent?.defaultThinkingLevel ?? .medium) : .off

        return Conversation(
            title: "新对话",
            workspacePath: targetPath,
            agentID: agent?.id ?? AgentProfile.tietiezhiID,
            vendor: vendor,
            modelID: modelID,
            thinkingLevel: thinking
        )
    }

    public func openDraftConversation(inProjectID projectID: UUID?, switchToChat: Bool = true) {
        let targetPath: String
        if let projectID, let project = sidebarProjects.first(where: { $0.id == projectID }), !project.primaryPath.isEmpty {
            targetPath = project.primaryPath
            selectedProjectID = project.id
            workspacePath = project.primaryPath
            if let idx = sidebarProjects.firstIndex(where: { $0.id == project.id }), sidebarProjects[idx].isCollapsed {
                sidebarProjects[idx].isCollapsed = false
                saveSidebarPreferences()
            }
            if isProjectsSectionCollapsed {
                isProjectsSectionCollapsed = false
                saveSidebarPreferences()
            }
        } else {
            Self.ensureScratchWorkspaceDirectory()
            targetPath = Self.scratchWorkspacePath
            selectedProjectID = nil
            workspacePath = targetPath
            if isStandaloneSectionCollapsed {
                isStandaloneSectionCollapsed = false
                saveSidebarPreferences()
            }
        }

        // Prevent infinite creation of empty "新对话" drafts for the same workspace!
        if let existingDraft = draftConversation,
           selectedConversationID == nil,
           SidebarProject.standardize(existingDraft.workspacePath) == SidebarProject.standardize(targetPath) {
            if switchToChat {
                isShowingAutomations = false
                activeDetailTab = .chat
            }
            return
        }

        selectedConversationID = nil
        draftConversation = makeDraftConversation(workspacePath: targetPath)
        if switchToChat {
            isShowingAutomations = false
            activeDetailTab = .chat
        }
    }

    public func createNewConversation(inProjectID projectID: UUID?, switchToChat: Bool = true) async {
        openDraftConversation(inProjectID: projectID, switchToChat: switchToChat)
    }

    public func createStandaloneConversation() async {
        openDraftConversation(inProjectID: nil, switchToChat: true)
    }

    // MARK: - Synchronous Optimistic Rename & Conversation Fork

    public func commitConversationRename(id: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let previous = conversations.first(where: { $0.id == id }).map { ($0.title, $0.isTitleAutoGenerated) }
        if let idx = conversations.firstIndex(where: { $0.id == id }) {
            conversations[idx].title = trimmed
            conversations[idx].isTitleAutoGenerated = false
        }
        guard let store else { return }
        Task {
            do {
                try await store.updateConversationTitle(id: id, title: trimmed, isAutoGenerated: false)
            } catch {
                if let previous, let idx = conversations.firstIndex(where: { $0.id == id }) {
                    conversations[idx].title = previous.0
                    conversations[idx].isTitleAutoGenerated = previous.1
                }
            }
        }
    }

    public func forkConversation(fromMessageID messageID: UUID) async {
        guard let store,
              let activeConv = activeConversation,
              conversations.contains(where: { $0.id == activeConv.id }) else {
            return
        }
        do {
            let forked = try await store.forkConversation(
                sourceConversationID: activeConv.id,
                upToMessageID: messageID
            )
            let clonedMessages = try await store.listMessages(
                conversationID: forked.id,
                includeCompacted: true
            )
            conversations.insert(forked, at: 0)
            messagesByConversation[forked.id] = clonedMessages
            draftConversation = nil
            selectedConversationID = forked.id
            touchMessageCache(for: forked.id)
            isShowingAutomations = false
            activeDetailTab = .chat
            statusNotice = "已从该消息 Fork 新对话"
        } catch {
            errorMessageByConversation[activeConv.id] = "Fork 对话失败：\(error.localizedDescription)"
        }
    }

    func refreshConversationAndMessages(
        convID: UUID,
        totalUsageOverride: TokenUsage? = nil,
        onApply: (() -> Void)? = nil
    ) async {
        guard let store else { return }
        let updated = try? await store.loadConversation(id: convID)
        let msgs = try? await store.listMessages(conversationID: convID, includeCompacted: true)
        let summary = try? await store.totalUsageSummary()

        if var updated {
            if let totalUsageOverride {
                updated.totalUsage = totalUsageOverride
            }
            if let idx = conversations.firstIndex(where: { $0.id == convID }) {
                conversations[idx] = updated
            } else {
                conversations.insert(updated, at: 0)
            }
        } else if let totalUsageOverride,
                  let idx = conversations.firstIndex(where: { $0.id == convID }) {
            conversations[idx].totalUsage = totalUsageOverride
        }
        if let msgs {
            messagesByConversation[convID] = msgs
            touchMessageCache(for: convID)
        }
        if let summary {
            totalUsageSummary = summary
        }
        onApply?()
    }

    // MARK: - Bounded LRU Message Cache & Conversation Deletion

    func touchMessageCache(for conversationID: UUID) {
        messageCachePolicy.touch(conversationID)
        var protected = runningConversationIDs
        if let selectedConversationID {
            protected.insert(selectedConversationID)
        }
        for (draftConvID, text) in draftByConversation
        where !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            protected.insert(draftConvID)
        }
        let evicted = messageCachePolicy.evictionCandidates(
            cachedIDs: Set(messagesByConversation.keys),
            protectedIDs: protected
        )
        for evictedID in evicted {
            messagesByConversation.removeValue(forKey: evictedID)
            errorMessageByConversation.removeValue(forKey: evictedID)
            compactionBannerByConversation.removeValue(forKey: evictedID)
        }
    }

    public func deleteConversation(id: UUID) async {
        await agentRunner?.cancelRun(conversationID: id)
        try? await store?.deleteConversation(id: id)
        clearTransientState(for: id)
        messagesByConversation.removeValue(forKey: id)
        draftByConversation.removeValue(forKey: id)
        errorMessageByConversation.removeValue(forKey: id)
        compactionBannerByConversation.removeValue(forKey: id)
        messageCachePolicy.remove(id)
        ChatScrollMemory.shared.remove(for: id)
        conversations.removeAll { $0.id == id }
        if pinnedConversationIDs.remove(id) != nil || archivedConversationIDs.remove(id) != nil {
            saveSidebarPreferences()
        }
        if selectedConversationID == id {
            selectedConversationID = conversations.first?.id
            if let nextID = selectedConversationID {
                await selectConversation(nextID)
            } else {
                openDraftConversation(inProjectID: selectedProjectID, switchToChat: true)
            }
        }
    }
}
