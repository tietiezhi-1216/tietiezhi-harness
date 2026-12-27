import Foundation

public struct AgentProfile: Sendable, Codable, Equatable, Hashable, Identifiable {
    public static let defaultDeveloperID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    public static let plannerID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    public static let codeReviewerID = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!

    public var id: UUID
    public var name: String
    public var summary: String
    public var systemPrompt: String
    public var defaultVendor: VendorID
    public var defaultModelID: String
    public var defaultThinkingLevel: ThinkingLevel
    public var enabledToolIDs: Set<String>
    public var maxToolIterations: Int
    public var compactionThresholdRatio: Double
    public var isBuiltIn: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        summary: String = "",
        systemPrompt: String,
        defaultVendor: VendorID = .openai,
        defaultModelID: String = "gpt-5.4",
        defaultThinkingLevel: ThinkingLevel = .medium,
        enabledToolIDs: Set<String>,
        maxToolIterations: Int = 12,
        compactionThresholdRatio: Double = 0.75,
        isBuiltIn: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.systemPrompt = systemPrompt
        self.defaultVendor = defaultVendor
        self.defaultModelID = defaultModelID
        self.defaultThinkingLevel = defaultThinkingLevel
        self.enabledToolIDs = enabledToolIDs
        self.maxToolIterations = max(1, maxToolIterations)
        self.compactionThresholdRatio = min(0.95, max(0.2, compactionThresholdRatio))
        self.isBuiltIn = isBuiltIn
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public static let builtInPresets: [AgentProfile] = {
        let baselineDate = Date(timeIntervalSince1970: 1_766_000_000)
        return [
            AgentProfile(
                id: defaultDeveloperID,
                name: "Build",
                summary: "执行开发与日常任务：直接读写代码、运行命令并调用 macOS 原生工具。",
                systemPrompt: """
                你是 Tietiezhi Harness 的 Build 执行型 Agent。
                直接阅读、定位、编写与修改代码并运行验证命令；无权限弹窗阻断，保持改动精准、安全且可验证。
                涉及日程、提醒或通知需求时，可直接调用对应的 macOS 原生工具。
                """,
                defaultVendor: .openai,
                defaultModelID: "gpt-5.4",
                defaultThinkingLevel: .medium,
                enabledToolIDs: Set(ToolSettingItem.builtInDefaults.map(\.toolID)),
                maxToolIterations: 12,
                compactionThresholdRatio: 0.75,
                isBuiltIn: true,
                createdAt: baselineDate,
                updatedAt: baselineDate
            ),
            AgentProfile(
                id: plannerID,
                name: "Plan",
                summary: "专注需求拆解、方案规划与只读代码分析，不直接修改文件。",
                systemPrompt: """
                你是 Tietiezhi Harness 的 Plan 规划型 Agent。
                以只读方式调研代码库、拆解目标与风险、制定清晰的执行方案与验收标准，不直接修改代码文件；必要时可调用日历、提醒事项与通知工具落地计划。
                """,
                defaultVendor: .openai,
                defaultModelID: "gpt-5.4",
                defaultThinkingLevel: .high,
                enabledToolIDs: [
                    "read_file",
                    "list_directory",
                    "search_text",
                    "calendar_list_events",
                    "calendar_create_event",
                    "reminders_list",
                    "reminders_create",
                    "schedule_notification",
                ],
                maxToolIterations: 8,
                compactionThresholdRatio: 0.75,
                isBuiltIn: true,
                createdAt: baselineDate,
                updatedAt: baselineDate
            ),
        ]
    }()
}

public enum ToolCategory: String, Sendable, Codable, Equatable, Hashable, CaseIterable {
    case workspace
    case system
    case macosNative = "macos_native"

    public var displayName: String {
        switch self {
        case .workspace: return "工作区文件"
        case .system: return "系统命令"
        case .macosNative: return "macOS 原生能力"
        }
    }
}

public struct ToolSettingItem: Sendable, Codable, Equatable, Hashable, Identifiable {
    public var id: String { toolID }
    public var toolID: String
    public var displayName: String
    public var description: String
    public var category: ToolCategory
    public var isEnabled: Bool
    public var parameters: [String: String]

    public init(
        toolID: String,
        displayName: String,
        description: String,
        category: ToolCategory,
        isEnabled: Bool = true,
        parameters: [String: String] = [:]
    ) {
        self.toolID = toolID
        self.displayName = displayName
        self.description = description
        self.category = category
        self.isEnabled = isEnabled
        self.parameters = parameters
    }

    /// Minimal optimal 5-tool v1 core set displayed prominently in Settings.
    public static let v1CoreToolIDs: [String] = [
        "read_file",
        "write_file",
        "edit_file",
        "search_text",
        "run_shell",
    ]

    public static let builtInDefaults: [ToolSettingItem] = [
        ToolSettingItem(
            toolID: "read_file",
            displayName: "读取文件",
            description: "读取工作区内指定文件及行号范围。",
            category: .workspace,
            isEnabled: true,
            parameters: ["maxReadBytes": "262144"]
        ),
        ToolSettingItem(
            toolID: "write_file",
            displayName: "写入文件",
            description: "创建或覆盖写入工作区文件。",
            category: .workspace,
            isEnabled: true
        ),
        ToolSettingItem(
            toolID: "edit_file",
            displayName: "精准编辑",
            description: "按文本匹配局部替换文件内容。",
            category: .workspace,
            isEnabled: true
        ),
        ToolSettingItem(
            toolID: "list_directory",
            displayName: "列出目录",
            description: "浏览目录树结构并支持深度控制。",
            category: .workspace,
            isEnabled: true
        ),
        ToolSettingItem(
            toolID: "search_text",
            displayName: "搜索文本",
            description: "在工作区文件内搜索关键字或正则表达式。",
            category: .workspace,
            isEnabled: true,
            parameters: ["maxResults": "100"]
        ),
        ToolSettingItem(
            toolID: "run_shell",
            displayName: "执行 Shell 命令",
            description: "在工作区目录内非交互执行 zsh 命令并限制超时。",
            category: .system,
            isEnabled: true,
            parameters: [
                "shellTimeoutSeconds": "30",
                "maxReadBytes": "262144",
            ]
        ),
        ToolSettingItem(
            toolID: "calendar_list_events",
            displayName: "读取系统日历",
            description: "查询 macOS 日历中指定时间段内的行程事件。",
            category: .macosNative,
            isEnabled: true,
            parameters: ["defaultCalendarName": ""]
        ),
        ToolSettingItem(
            toolID: "calendar_create_event",
            displayName: "创建日历行程",
            description: "向 macOS 日历添加新的日程事件。",
            category: .macosNative,
            isEnabled: true,
            parameters: ["defaultCalendarName": ""]
        ),
        ToolSettingItem(
            toolID: "reminders_list",
            displayName: "读取提醒事项",
            description: "列出 macOS 提醒事项列表中的待办或已完成条目。",
            category: .macosNative,
            isEnabled: true,
            parameters: ["defaultReminderList": ""]
        ),
        ToolSettingItem(
            toolID: "reminders_create",
            displayName: "创建提醒事项",
            description: "向 macOS 提醒事项新增待办条目并可选到期时间。",
            category: .macosNative,
            isEnabled: true,
            parameters: ["defaultReminderList": ""]
        ),
        ToolSettingItem(
            toolID: "schedule_notification",
            displayName: "发送/定时本地通知",
            description: "调度 macOS 本地通知或闹钟式提醒。",
            category: .macosNative,
            isEnabled: true
        ),
    ]
}
