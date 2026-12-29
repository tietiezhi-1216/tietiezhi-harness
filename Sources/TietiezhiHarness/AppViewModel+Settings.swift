import AppKit
import Foundation
import TietiezhiHarnessCore

/// Notification preferences, MCP server configuration (`~/.tietiezhi/mcp.json`),
/// pasteboard copy helpers, and agent completion desktop/sound alerts.
extension AppViewModel {
    private static let generalPrefsKey = "TietiezhiHarness.GeneralPreferences.v1"
    private static let sendKeyDefaultEnterMigratedKey = "TietiezhiHarness.SendKeyDefaultEnterMigrated.v1"
    private static let notificationPrefsKey = "TietiezhiHarness.NotificationPreferences.v1"

    public func loadSettingsPreferences() {
        if let data = UserDefaults.standard.data(forKey: Self.generalPrefsKey),
           let decoded = try? JSONDecoder().decode(GeneralPreferences.self, from: data) {
            generalPreferences = decoded
            if !decoded.defaultBrowserURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                browserURLString = decoded.defaultBrowserURL
            }
        }
        if !UserDefaults.standard.bool(forKey: Self.sendKeyDefaultEnterMigratedKey) {
            UserDefaults.standard.set(true, forKey: Self.sendKeyDefaultEnterMigratedKey)
            if generalPreferences.sendKeyBehavior != .enter {
                generalPreferences.sendKeyBehavior = .enter
                if let data = try? JSONEncoder().encode(generalPreferences) {
                    UserDefaults.standard.set(data, forKey: Self.generalPrefsKey)
                }
            }
        }
        if let data = UserDefaults.standard.data(forKey: Self.notificationPrefsKey),
           let decoded = try? JSONDecoder().decode(NotificationPreferences.self, from: data) {
            notificationPreferences = decoded
        }
        mcpServers = MCPConfigStore.load()
    }

    public func saveGeneralPreferences() {
        if let data = try? JSONEncoder().encode(generalPreferences) {
            UserDefaults.standard.set(data, forKey: Self.generalPrefsKey)
        }
        Task { await syncTitleGenerationConfigToRunner() }
    }

    public func syncTitleGenerationConfigToRunner() async {
        guard let runner = agentRunner else { return }
        let config = TitleGenerationConfig(
            autoGenerate: generalPreferences.autoGenerateTitle,
            vendor: generalPreferences.titleVendor,
            modelID: generalPreferences.titleModelID
        )
        await runner.updateTitleGenerationConfig(config)
    }

    /// Flat list of all models across explicitly added & enabled providers for title generation model selection.
    public var availableTitleModels: [(vendor: VendorID, model: ModelDescriptor)] {
        var result: [(VendorID, ModelDescriptor)] = []
        for vendor in enabledModelVendors {
            let customIDs = providerConfigs.first { $0.vendor == vendor }?.customModelIDs ?? []
            for model in ModelCatalog.models(for: vendor, customModelIDs: customIDs) {
                result.append((vendor, model))
            }
        }
        return result
    }

    public func saveNotificationPreferences() {
        if let data = try? JSONEncoder().encode(notificationPreferences) {
            UserDefaults.standard.set(data, forKey: Self.notificationPrefsKey)
        }
    }

    public func openSystemNotificationSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications",
        ]
        for raw in candidates {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    // MARK: - MCP Server Management

    public func reloadMCPServers() {
        mcpServers = MCPConfigStore.load()
    }

    public func saveMCPServer(_ server: MCPServerConfig) {
        let trimmedID = server.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { return }
        var normalized = server
        normalized.id = trimmedID
        if let idx = mcpServers.firstIndex(where: { $0.id == trimmedID }) {
            mcpServers[idx] = normalized
        } else {
            mcpServers.append(normalized)
            mcpServers.sort { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        }
        MCPConfigStore.save(mcpServers)
        statusNotice = "已保存 MCP 服务器「\(trimmedID)」"
    }

    public func toggleMCPServer(id: String, enabled: Bool) {
        guard let idx = mcpServers.firstIndex(where: { $0.id == id }) else { return }
        mcpServers[idx].isEnabled = enabled
        MCPConfigStore.save(mcpServers)
    }

    public func deleteMCPServer(id: String) {
        mcpServers.removeAll { $0.id == id }
        MCPConfigStore.save(mcpServers)
        statusNotice = "已移除 MCP 服务器「\(id)」"
    }

    public func openMCPConfigInEditor() {
        let url = MCPConfigStore.ensureFileExists()
        openFile(at: url.path)
        isSettingsPresented = false
    }

    // MARK: - Agent Completion Alert & Sound

    public func notifyAgentRunFinished(conversationID: UUID, succeeded: Bool) {
        if notificationPreferences.isSoundEnabled {
            if let sound = NSSound(named: NSSound.Name("Glass"))?.copy() as? NSSound {
                sound.volume = Float(min(1.0, max(0.0, notificationPreferences.soundVolume)))
                sound.play()
            }
        }

        guard notificationPreferences.isAgentNotificationEnabled, !NSApp.isActive else { return }
        let convTitle = conversations.first(where: { $0.id == conversationID })?.title ?? "对话任务"
        let title = succeeded ? "智能体已完成任务" : "智能体任务需要处理"
        let body = succeeded ? "「\(convTitle)」已回复完成。" : "「\(convTitle)」执行过程中出现异常。"
        let service = notificationService
        Task {
            _ = try? await service.scheduleNotification(
                title: title,
                body: body,
                triggerDate: Date().addingTimeInterval(0.5)
            )
        }
    }

    // MARK: - Software Updates

    public func checkForUpdatesFromUI() {
        openSettings(.general)
        Task {
            await updateController.checkForUpdates(userInitiated: true)
            switch updateController.phase {
            case .upToDate(let latest):
                statusNotice = "当前已是最新版本 v\(latest)"
            case .noPublishedRelease:
                statusNotice = "仓库尚未发布正式 Release"
            case .available(let release):
                statusNotice = "发现新版本 v\(release.version)"
            default:
                break
            }
        }
    }

    // MARK: - Pasteboard Copy Helper

    public func copyToPasteboard(_ text: String, notice: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        statusNotice = notice
    }
}
