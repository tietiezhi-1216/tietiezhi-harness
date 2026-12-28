import Foundation

public enum AgentAvatarPreset: String, Sendable, Codable, Equatable, Hashable, CaseIterable, Identifiable {
    case tietiezhi
    case builder
    case planner
    case scout
    case keeper
    case courier
    case scholar
    case wizard
    case guardian
    case astronaut

    public var id: String { rawValue }

    public var resourceName: String { "avatar-\(rawValue)" }

    public var displayName: String {
        switch self {
        case .tietiezhi: return "贴贴纸章鱼"
        case .builder: return "工程章鱼"
        case .planner: return "规划章鱼"
        case .scout: return "侦察章鱼"
        case .keeper: return "管家章鱼"
        case .courier: return "信使章鱼"
        case .scholar: return "学者章鱼"
        case .wizard: return "灵感章鱼"
        case .guardian: return "守望章鱼"
        case .astronaut: return "星际章鱼"
        }
    }

    public var fallbackSymbol: String {
        switch self {
        case .tietiezhi: return "sparkles"
        case .builder: return "hammer"
        case .planner: return "list.bullet.clipboard"
        case .scout: return "safari"
        case .keeper: return "tray.full"
        case .courier: return "envelope"
        case .scholar: return "book"
        case .wizard: return "wand.and.stars"
        case .guardian: return "shield"
        case .astronaut: return "moon.stars"
        }
    }
}

public struct AgentProfile: Sendable, Codable, Equatable, Hashable, Identifiable {
    public static let tietiezhiID = UUID(uuidString: "00000000-0000-4000-8000-000000000000")!
    public static let defaultDeveloperID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    public static let plannerID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    public static let codeReviewerID = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
    public static let scoutID = UUID(uuidString: "00000000-0000-4000-8000-000000000004")!
    public static let keeperID = UUID(uuidString: "00000000-0000-4000-8000-000000000005")!
    public static let courierID = UUID(uuidString: "00000000-0000-4000-8000-000000000006")!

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
    public var avatarID: String?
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
        avatarID: String? = nil,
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
        self.avatarID = avatarID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var resolvedAvatarPreset: AgentAvatarPreset {
        if let raw = avatarID?.trimmingCharacters(in: .whitespacesAndNewlines),
           let preset = AgentAvatarPreset(rawValue: raw) {
            return preset
        }
        switch id {
        case Self.tietiezhiID: return .tietiezhi
        case Self.defaultDeveloperID: return .builder
        case Self.plannerID: return .planner
        case Self.scoutID: return .scout
        case Self.keeperID: return .keeper
        case Self.courierID: return .courier
        default: return .wizard
        }
    }

    public static let builtInPresets: [AgentProfile] = {
        let baselineDate = Date(timeIntervalSince1970: 1_766_000_000)
        let defaultLeadDate = baselineDate.addingTimeInterval(-1)
        return [
            AgentProfile(
                id: tietiezhiID,
                name: "Tietiezhi",
                summary: "贴贴纸默认全能助手：兼顾代码开发、网页调研与日常 macOS 协作，开箱即用。",
                systemPrompt: """
                你是 Tietiezhi（贴贴纸），Tietiezhi Harness 的默认全能智能体。
                作为用户的日常主助手，你既能直接读写工作区文件、精准编辑代码并执行终端命令，也能检索网络资料并协助处理日历、提醒事项、备忘录与邮件草稿（不会未经确认自动发送邮件）。
                保持回复简洁高效、行动精准可验证；遇到需要更专精角色的任务时，用户也可随时切换至 Builder、Planner、Scout、Keeper 或 Courier。
                """,
                defaultVendor: .openai,
                defaultModelID: "gpt-5.4",
                defaultThinkingLevel: .medium,
                enabledToolIDs: Set(ToolSettingItem.builtInDefaults.map(\.toolID)),
                maxToolIterations: 12,
                compactionThresholdRatio: 0.75,
                isBuiltIn: true,
                avatarID: AgentAvatarPreset.tietiezhi.rawValue,
                createdAt: defaultLeadDate,
                updatedAt: defaultLeadDate
            ),
            AgentProfile(
                id: defaultDeveloperID,
                name: "Builder",
                summary: "工程开发与构建（Osaurus Builder）：读写代码、执行命令与抓取技术文档。",
                systemPrompt: """
                你是 Tietiezhi Harness 的 Builder（工程构建）智能体。
                直接阅读、定位、编写与修改工作区代码并运行验证命令；无权限弹窗阻断，保持改动精准、安全且可验证。
                可通过 file_read 读取文件或列出目录，通过 file_edit 局部或批量修改，通过 shell_run 执行命令，需要查阅在线文档时可直接调用 web_fetch。
                """,
                defaultVendor: .openai,
                defaultModelID: "gpt-5.4",
                defaultThinkingLevel: .medium,
                enabledToolIDs: [
                    "file_read", "file_write", "file_edit",
                    "file_search", "shell_run", "web_fetch",
                ],
                maxToolIterations: 12,
                compactionThresholdRatio: 0.75,
                isBuiltIn: true,
                avatarID: AgentAvatarPreset.builder.rawValue,
                createdAt: baselineDate,
                updatedAt: baselineDate
            ),
            AgentProfile(
                id: plannerID,
                name: "Planner",
                summary: "方案规划与日程排期（Osaurus Planner）：只读调研代码库并管理日历、提醒与通知。",
                systemPrompt: """
                你是 Tietiezhi Harness 的 Planner（规划与日程）智能体。
                以只读方式调研代码库、拆解目标与风险、制定清晰的执行方案，不直接修改代码文件；涉及日程排期、待办与提醒时直接调用日历、提醒事项与本地通知工具。
                """,
                defaultVendor: .openai,
                defaultModelID: "gpt-5.4",
                defaultThinkingLevel: .high,
                enabledToolIDs: [
                    "file_read", "file_search",
                    "calendar_list", "calendar_create",
                    "reminders_list", "reminders_create", "notification_schedule",
                ],
                maxToolIterations: 8,
                compactionThresholdRatio: 0.75,
                isBuiltIn: true,
                avatarID: AgentAvatarPreset.planner.rawValue,
                createdAt: baselineDate,
                updatedAt: baselineDate
            ),
            AgentProfile(
                id: scoutID,
                name: "Scout",
                summary: "网页调研与情报检索（Osaurus Scout）：搜索最新资料、抓取正文并沉淀笔记。",
                systemPrompt: """
                你是 Tietiezhi Harness 的 Scout（网页调研）智能体。
                擅长利用 web_search 与 web_fetch 检索最新技术资料、开源项目与新闻事实，提炼准确来源并按需通过 notes_create 保存调研纪要。
                """,
                defaultVendor: .openai,
                defaultModelID: "gpt-5.4",
                defaultThinkingLevel: .medium,
                enabledToolIDs: [
                    "web_search", "web_fetch", "file_read", "notes_create",
                ],
                maxToolIterations: 8,
                compactionThresholdRatio: 0.75,
                isBuiltIn: true,
                avatarID: AgentAvatarPreset.scout.rawValue,
                createdAt: baselineDate,
                updatedAt: baselineDate
            ),
            AgentProfile(
                id: keeperID,
                name: "Keeper",
                summary: "文件整理与备忘录管家（Osaurus Keeper）：管理项目文档、Apple 备忘录与待办。",
                systemPrompt: """
                你是 Tietiezhi Harness 的 Keeper（文件与备忘录管家）智能体。
                负责整理工作区文件、归纳总结信息，并与 macOS 备忘录（Notes）和提醒事项（Reminders）联动维护知识库与待办清单。
                """,
                defaultVendor: .openai,
                defaultModelID: "gpt-5.4",
                defaultThinkingLevel: .low,
                enabledToolIDs: [
                    "file_read", "file_write", "file_search",
                    "notes_list", "notes_search", "notes_create",
                    "reminders_list", "reminders_create",
                ],
                maxToolIterations: 10,
                compactionThresholdRatio: 0.75,
                isBuiltIn: true,
                avatarID: AgentAvatarPreset.keeper.rawValue,
                createdAt: baselineDate,
                updatedAt: baselineDate
            ),
            AgentProfile(
                id: courierID,
                name: "Courier",
                summary: "邮件与沟通协作助手（Osaurus Courier）：检视未读邮件、起草回复与日程确认。",
                systemPrompt: """
                你是 Tietiezhi Harness 的 Courier（邮件与沟通）智能体。
                负责读取 Apple Mail 未读摘要、结合日历空档起草专业得体的邮件草稿（不会未经确认自动发送）并按需设置跟进提醒。
                """,
                defaultVendor: .openai,
                defaultModelID: "gpt-5.4",
                defaultThinkingLevel: .low,
                enabledToolIDs: [
                    "mail_list_unread", "mail_draft", "calendar_list", "notification_schedule",
                ],
                maxToolIterations: 6,
                compactionThresholdRatio: 0.75,
                isBuiltIn: true,
                avatarID: AgentAvatarPreset.courier.rawValue,
                createdAt: baselineDate,
                updatedAt: baselineDate
            ),
        ]
    }()
}

public enum ToolCategory: String, Sendable, Codable, Equatable, Hashable, CaseIterable {
    case workspace
    case system
    case webResearch = "web_research"
    case macosNative = "macos_native"

    public var displayName: String {
        switch self {
        case .workspace: return "工作区文件"
        case .system: return "系统命令"
        case .webResearch: return "网页与研究"
        case .macosNative: return "macOS 原生应用"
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
        "file_read",
        "file_write",
        "file_edit",
        "file_search",
        "shell_run",
    ]

    /// Legacy tool ID migration map for existing SQLite databases and project settings.
    public static let legacyToolIDMap: [String: String] = [
        "read_file": "file_read",
        "write_file": "file_write",
        "edit_file": "file_edit",
        "list_directory": "file_read",
        "search_text": "file_search",
        "run_shell": "shell_run",
        "calendar_list_events": "calendar_list",
        "calendar_create_event": "calendar_create",
        "schedule_notification": "notification_schedule",
    ]

    public static func canonicalToolID(_ rawID: String) -> String {
        legacyToolIDMap[rawID] ?? rawID
    }

    public static let builtInDefaults: [ToolSettingItem] = [
        ToolSettingItem(
            toolID: "file_read",
            displayName: "读取文件与目录",
            description: "读取工作区文件内容（支持行号范围），或传入目录路径列出目录树。",
            category: .workspace,
            isEnabled: true,
            parameters: ["maxReadBytes": "262144"]
        ),
        ToolSettingItem(
            toolID: "file_write",
            displayName: "写入文件",
            description: "创建或覆盖写入工作区文件。",
            category: .workspace,
            isEnabled: true
        ),
        ToolSettingItem(
            toolID: "file_edit",
            displayName: "精准编辑",
            description: "按文本匹配局部替换文件内容，支持单次或批量多处替换。",
            category: .workspace,
            isEnabled: true
        ),
        ToolSettingItem(
            toolID: "file_search",
            displayName: "搜索文本",
            description: "在工作区文件内搜索关键字或正则表达式。",
            category: .workspace,
            isEnabled: true,
            parameters: ["maxResults": "100"]
        ),
        ToolSettingItem(
            toolID: "shell_run",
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
            toolID: "calendar_list",
            displayName: "读取系统日历",
            description: "查询 macOS 日历中指定时间段内的行程事件。",
            category: .macosNative,
            isEnabled: true,
            parameters: ["defaultCalendarName": ""]
        ),
        ToolSettingItem(
            toolID: "calendar_create",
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
            toolID: "notification_schedule",
            displayName: "发送/定时本地通知",
            description: "调度 macOS 本地通知或闹钟式提醒。",
            category: .macosNative,
            isEnabled: true
        ),
        ToolSettingItem(
            toolID: "web_fetch",
            displayName: "抓取网页正文",
            description: "抓取指定 HTTP/HTTPS 页面文本或 JSON 响应（Osaurus Fetch）。",
            category: .webResearch,
            isEnabled: true,
            parameters: ["maxBytes": "32768"]
        ),
        ToolSettingItem(
            toolID: "web_search",
            displayName: "在线网页搜索",
            description: "执行网络检索并提取结构化标题与链接（Osaurus Scout）。",
            category: .webResearch,
            isEnabled: true
        ),
        ToolSettingItem(
            toolID: "notes_list",
            displayName: "读取备忘录",
            description: "列出 macOS 备忘录（Notes.app）中最近的记录（Osaurus Keeper）。",
            category: .macosNative,
            isEnabled: true
        ),
        ToolSettingItem(
            toolID: "notes_search",
            displayName: "搜索备忘录",
            description: "按关键字检索 macOS 备忘录（Notes.app）的标题与正文。",
            category: .macosNative,
            isEnabled: true
        ),
        ToolSettingItem(
            toolID: "notes_create",
            displayName: "新建备忘录",
            description: "向 macOS 备忘录（Notes.app）写入新笔记。",
            category: .macosNative,
            isEnabled: true
        ),
        ToolSettingItem(
            toolID: "mail_list_unread",
            displayName: "读取未读邮件",
            description: "检索 macOS 邮件（Mail.app）收件箱未读摘要（Osaurus Courier）。",
            category: .macosNative,
            isEnabled: true
        ),
        ToolSettingItem(
            toolID: "mail_draft",
            displayName: "起草邮件草稿",
            description: "在 macOS 邮件（Mail.app）中创建待审核邮件草稿（不自动发送）。",
            category: .macosNative,
            isEnabled: true
        ),
    ]
}
