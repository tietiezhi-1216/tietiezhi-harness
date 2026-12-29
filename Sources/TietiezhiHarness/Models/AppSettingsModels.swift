import Foundation
import TietiezhiHarnessCore

/// Keyboard shortcut behavior for submitting messages in the chat composer.
public enum SendKeyBehavior: String, Codable, CaseIterable, Sendable, Identifiable {
    case enter = "enter"
    case cmdEnter = "cmd_enter"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .enter: return "Enter"
        case .cmdEnter: return "⌘+Enter"
        }
    }
}

/// Tool & intermediate-step expansion level inside the chat stream.
public enum ToolDetailMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case detailed = "detailed"
    case standard = "standard"
    case compact = "compact"
    case minimal = "minimal"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .detailed: return "详细"
        case .standard: return "标准"
        case .compact: return "精简"
        case .minimal: return "极简"
        }
    }

    public var description: String {
        switch self {
        case .detailed: return "所有工具调用与思考过程默认全部展开，适合深度排障。"
        case .standard: return "当前执行中与报错的工具保持展开，成功结束后自动收起。"
        case .compact: return "工具调用默认保持折叠，保留 Agent 在步骤间的思考头与中间对话。"
        case .minimal: return "Agent 完成最终回复后，自动收起本轮全部中间思考、工具与过渡内容。"
        }
    }
}

/// General workspace & title generation preferences persisted in UserDefaults.
public struct GeneralPreferences: Codable, Equatable, Sendable {
    public var autoGenerateTitle: Bool
    public var titleVendor: VendorID?
    public var titleModelID: String?
    public var sendKeyBehavior: SendKeyBehavior
    public var toolDetailMode: ToolDetailMode
    public var tpsCalculationMode: TPSCalculationMode
    public var defaultBrowserURL: String
    public var autoCheckForUpdates: Bool

    public init(
        autoGenerateTitle: Bool = true,
        titleVendor: VendorID? = nil,
        titleModelID: String? = nil,
        sendKeyBehavior: SendKeyBehavior = .enter,
        toolDetailMode: ToolDetailMode = .standard,
        tpsCalculationMode: TPSCalculationMode = .excludeFirstToken,
        defaultBrowserURL: String = "",
        autoCheckForUpdates: Bool = true
    ) {
        self.autoGenerateTitle = autoGenerateTitle
        self.titleVendor = titleVendor
        self.titleModelID = titleModelID
        self.sendKeyBehavior = sendKeyBehavior
        self.toolDetailMode = toolDetailMode
        self.tpsCalculationMode = tpsCalculationMode
        self.defaultBrowserURL = defaultBrowserURL
        self.autoCheckForUpdates = autoCheckForUpdates
    }

    private enum CodingKeys: String, CodingKey {
        case autoGenerateTitle
        case titleVendor
        case titleModelID
        case sendKeyBehavior
        case toolDetailMode
        case tpsCalculationMode
        case defaultBrowserURL
        case autoCheckForUpdates
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.autoGenerateTitle = try container.decodeIfPresent(Bool.self, forKey: .autoGenerateTitle) ?? true
        self.titleVendor = try container.decodeIfPresent(VendorID.self, forKey: .titleVendor)
        self.titleModelID = try container.decodeIfPresent(String.self, forKey: .titleModelID)
        self.sendKeyBehavior = try container.decodeIfPresent(SendKeyBehavior.self, forKey: .sendKeyBehavior) ?? .enter
        self.toolDetailMode = try container.decodeIfPresent(ToolDetailMode.self, forKey: .toolDetailMode) ?? .standard
        self.tpsCalculationMode = try container.decodeIfPresent(TPSCalculationMode.self, forKey: .tpsCalculationMode) ?? .excludeFirstToken
        self.defaultBrowserURL = try container.decodeIfPresent(String.self, forKey: .defaultBrowserURL) ?? ""
        self.autoCheckForUpdates = try container.decodeIfPresent(Bool.self, forKey: .autoCheckForUpdates) ?? true
    }
}

/// User preferences for desktop agent notifications and alert sounds.
public struct NotificationPreferences: Codable, Equatable, Sendable {
    public var isAgentNotificationEnabled: Bool
    public var isSoundEnabled: Bool
    public var soundVolume: Double

    public init(
        isAgentNotificationEnabled: Bool = true,
        isSoundEnabled: Bool = true,
        soundVolume: Double = 1.0
    ) {
        self.isAgentNotificationEnabled = isAgentNotificationEnabled
        self.isSoundEnabled = isSoundEnabled
        self.soundVolume = min(1.0, max(0.0, soundVolume))
    }
}

/// Transport mode for an MCP server entry in `~/.tietiezhi/mcp.json`.
public enum MCPTransportKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case stdio
    case http

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .stdio: return "本地命令 (stdio)"
        case .http: return "远程服务 (HTTP / SSE)"
        }
    }
}

/// Model representing an MCP server configuration entry stored in `~/.tietiezhi/mcp.json`.
public struct MCPServerConfig: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var transport: MCPTransportKind
    public var command: String
    public var args: [String]
    public var url: String
    public var isEnabled: Bool

    public init(
        id: String,
        transport: MCPTransportKind = .stdio,
        command: String = "",
        args: [String] = [],
        url: String = "",
        isEnabled: Bool = true
    ) {
        self.id = id
        self.transport = transport
        self.command = command
        self.args = args
        self.url = url
        self.isEnabled = isEnabled
    }

    public var summaryText: String {
        switch transport {
        case .stdio:
            let parts = ([command] + args).filter { !$0.isEmpty }
            return parts.isEmpty ? "未配置启动命令" : parts.joined(separator: " ")
        case .http:
            return url.isEmpty ? "未配置服务地址" : url
        }
    }
}

/// Reads and writes standard `~/.tietiezhi/mcp.json` (`{ "mcpServers": { ... } }`)
/// compatible with Claude / Cursor / Antigravity conventions.
public enum MCPConfigStore {
    public static var configDirectoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".tietiezhi", isDirectory: true)
    }

    public static var configFileURL: URL {
        configDirectoryURL.appendingPathComponent("mcp.json")
    }

    private struct RawServerEntry: Codable {
        var command: String?
        var args: [String]?
        var url: String?
        var disabled: Bool?
    }

    private struct RawDocument: Codable {
        var mcpServers: [String: RawServerEntry]
    }

    public static func ensureFileExists() -> URL {
        let fm = FileManager.default
        try? fm.createDirectory(at: configDirectoryURL, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: configFileURL.path) {
            let empty = "{\n  \"mcpServers\": {}\n}\n"
            try? empty.write(to: configFileURL, atomically: true, encoding: .utf8)
        }
        return configFileURL
    }

    public static func load() -> [MCPServerConfig] {
        guard let data = try? Data(contentsOf: configFileURL),
              let doc = try? JSONDecoder().decode(RawDocument.self, from: data) else {
            return []
        }
        return doc.mcpServers.keys.sorted().compactMap { name in
            guard let entry = doc.mcpServers[name] else { return nil }
            let isHTTP = (entry.url?.isEmpty == false) && (entry.command?.isEmpty != false)
            return MCPServerConfig(
                id: name,
                transport: isHTTP ? .http : .stdio,
                command: entry.command ?? "",
                args: entry.args ?? [],
                url: entry.url ?? "",
                isEnabled: !(entry.disabled ?? false)
            )
        }
    }

    public static func save(_ servers: [MCPServerConfig]) {
        try? FileManager.default.createDirectory(at: configDirectoryURL, withIntermediateDirectories: true)
        var map: [String: RawServerEntry] = [:]
        for srv in servers {
            let key = srv.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            switch srv.transport {
            case .stdio:
                map[key] = RawServerEntry(
                    command: srv.command,
                    args: srv.args.isEmpty ? nil : srv.args,
                    url: nil,
                    disabled: srv.isEnabled ? nil : true
                )
            case .http:
                map[key] = RawServerEntry(
                    command: nil,
                    args: nil,
                    url: srv.url,
                    disabled: srv.isEnabled ? nil : true
                )
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(RawDocument(mcpServers: map)) {
            try? data.write(to: configFileURL, options: .atomic)
        }
    }
}
