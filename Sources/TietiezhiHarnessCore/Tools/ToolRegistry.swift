import Foundation

public struct ToolResult: Sendable, Equatable {
    public var output: String
    public var isError: Bool
    public var durationMs: Int

    public init(output: String, isError: Bool = false, durationMs: Int = 0) {
        self.output = output
        self.isError = isError
        self.durationMs = max(0, durationMs)
    }
}

public struct ToolExecutionContext: Sendable, Equatable {
    public var conversationID: UUID?
    public var workspacePath: String
    public var toolSettings: [String: ToolSettingItem]

    public init(
        conversationID: UUID? = nil,
        workspacePath: String,
        toolSettings: [String: ToolSettingItem] = [:]
    ) {
        self.conversationID = conversationID
        self.workspacePath = workspacePath
        self.toolSettings = toolSettings
    }

    public init(
        conversationID: UUID? = nil,
        workspacePath: String,
        settingsList: [ToolSettingItem]
    ) {
        self.conversationID = conversationID
        self.workspacePath = workspacePath
        self.toolSettings = Dictionary(uniqueKeysWithValues: settingsList.map { ($0.toolID, $0) })
    }

    public func stringParameter(_ key: String, for toolID: String, default defaultValue: String = "") -> String {
        guard let raw = toolSettings[toolID]?.parameters[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return defaultValue
        }
        return raw
    }

    public func intParameter(_ key: String, for toolID: String, default defaultValue: Int, min minValue: Int = 1) -> Int {
        guard let raw = toolSettings[toolID]?.parameters[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
              let parsed = Int(raw) else {
            return defaultValue
        }
        return max(minValue, parsed)
    }
}

public protocol HarnessTool: Sendable {
    var id: String { get }
    var name: String { get }
    var description: String { get }
    var parametersJSONSchema: [String: JSONValue] { get }
    func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult
}

public extension HarnessTool {
    var llmSchema: LLMToolSchema {
        LLMToolSchema(
            name: name,
            description: description,
            parameters: parametersJSONSchema
        )
    }
}

public final class ToolRegistry: Sendable {
    private let toolsByID: [String: any HarnessTool]
    private let orderedIDs: [String]

    public init(tools: [any HarnessTool]) {
        var map: [String: any HarnessTool] = [:]
        var order: [String] = []
        for tool in tools {
            if map[tool.id] == nil {
                order.append(tool.id)
            }
            map[tool.id] = tool
        }
        self.toolsByID = map
        self.orderedIDs = order
    }

    public static func defaultRegistry(
        calendarService: any CalendarServiceProtocol = EventKitCalendarService(),
        reminderService: any ReminderServiceProtocol = EventKitReminderService(),
        notificationService: any NotificationServiceProtocol = UserNotificationService()
    ) -> ToolRegistry {
        ToolRegistry(tools: [
            ReadFileTool(),
            WriteFileTool(),
            EditFileTool(),
            ListDirectoryTool(),
            SearchTextTool(),
            RunShellTool(),
            CalendarListEventsTool(service: calendarService),
            CalendarCreateEventTool(service: calendarService),
            RemindersListTool(service: reminderService),
            RemindersCreateTool(service: reminderService),
            ScheduleNotificationTool(service: notificationService),
            WebFetchTool(),
            WebSearchTool(),
            NotesListTool(),
            NotesCreateTool(),
            MailListUnreadTool(),
            MailDraftTool(),
        ])
    }

    public func allTools() -> [any HarnessTool] {
        orderedIDs.compactMap { toolsByID[$0] }
    }

    public func tool(id: String) -> (any HarnessTool)? {
        toolsByID[id]
    }

    public func isToolEnabled(
        toolID: String,
        agent: AgentProfile,
        settings: [ToolSettingItem]
    ) -> Bool {
        guard agent.enabledToolIDs.contains(toolID) else { return false }
        if let setting = settings.first(where: { $0.toolID == toolID }) {
            return setting.isEnabled
        }
        return true
    }

    public func enabledTools(
        for agent: AgentProfile,
        settings: [ToolSettingItem]
    ) -> [any HarnessTool] {
        allTools().filter { isToolEnabled(toolID: $0.id, agent: agent, settings: settings) }
    }

    public func enabledToolSchemas(
        for agent: AgentProfile,
        settings: [ToolSettingItem]
    ) -> [LLMToolSchema] {
        enabledTools(for: agent, settings: settings).map(\.llmSchema)
    }

    /// Executes the requested tool immediately with zero approval prompts (PyHarness style).
    public func execute(
        toolName: String,
        argumentsJSON: String,
        agent: AgentProfile,
        settings: [ToolSettingItem],
        context: ToolExecutionContext
    ) async -> ToolResult {
        guard let tool = toolsByID[toolName] else {
            return ToolResult(output: "Unknown tool: \(toolName)", isError: true, durationMs: 0)
        }
        guard isToolEnabled(toolID: tool.id, agent: agent, settings: settings) else {
            return ToolResult(
                output: "Tool '\(tool.id)' is disabled by agent or tool settings.",
                isError: true,
                durationMs: 0
            )
        }
        return await tool.execute(argumentsJSON: argumentsJSON, context: context)
    }
}
