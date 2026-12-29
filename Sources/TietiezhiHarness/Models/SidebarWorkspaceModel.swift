import AppKit
import Foundation
import TietiezhiHarnessCore

/// Sidebar project entity supporting BOTH:
/// - Single-folder projects (OpenCode style: 1 folder = 1 project)
/// - Multi-folder workspaces (Antigravity style: 1 workspace containing multiple project folders)
public struct SidebarProject: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var rootPaths: [String]
    public var isCollapsed: Bool
    public var isPinned: Bool
    public var sortOrder: Int
    /// Tool IDs explicitly disabled strictly for this project (layered on top of Global Tools).
    public var disabledToolIDs: Set<String>

    public init(
        id: UUID = UUID(),
        name: String? = nil,
        rootPaths: [String],
        isCollapsed: Bool = false,
        isPinned: Bool = false,
        sortOrder: Int = 0,
        disabledToolIDs: Set<String> = []
    ) {
        let normalized = Self.normalizePaths(rootPaths)
        self.id = id
        self.rootPaths = normalized
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.name = name
        } else if let first = normalized.first {
            self.name = URL(fileURLWithPath: first).lastPathComponent
        } else {
            self.name = "未命名项目"
        }
        self.isCollapsed = isCollapsed
        self.isPinned = isPinned
        self.sortOrder = sortOrder
        self.disabledToolIDs = disabledToolIDs
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, rootPaths, isCollapsed, isPinned, sortOrder, disabledToolIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.rootPaths = try container.decode([String].self, forKey: .rootPaths)
        self.isCollapsed = try container.decodeIfPresent(Bool.self, forKey: .isCollapsed) ?? false
        self.isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        self.sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        let rawDisabled = try container.decodeIfPresent(Set<String>.self, forKey: .disabledToolIDs) ?? []
        self.disabledToolIDs = Set(rawDisabled.map(ToolSettingItem.canonicalToolID))
    }

    public var primaryPath: String {
        rootPaths.first ?? ""
    }

    public var isMultiFolderWorkspace: Bool {
        rootPaths.count > 1
    }

    public func owns(workspacePath: String) -> Bool {
        let candidate = Self.standardize(workspacePath)
        return rootPaths.contains { Self.standardize($0) == candidate }
    }

    public static func standardize(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    public static func normalizePaths(_ paths: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in paths {
            let clean = standardize(raw)
            guard !clean.isEmpty, seen.insert(clean).inserted else { continue }
            result.append(clean)
        }
        return result
    }
}

public enum SidebarProjectDisplayStyle: String, Codable, CaseIterable, Sendable {
    case antigravityFolder = "antigravity_folder"
    case openCodeLogo = "opencode_logo"

    public var displayName: String {
        switch self {
        case .antigravityFolder: return "文件夹样式（Antigravity 默认）"
        case .openCodeLogo: return "项目图标样式（OpenCode）"
        }
    }
}

public enum SidebarProjectSortOrder: String, Codable, CaseIterable, Sendable {
    case manual = "manual"
    case recentActivity = "recent_activity"
    case nameAscending = "name_ascending"

    public var displayName: String {
        switch self {
        case .manual: return "手动拖拽排序"
        case .recentActivity: return "按最近活跃"
        case .nameAscending: return "按名称排序 (A-Z)"
        }
    }
}

public enum SidebarProjectFilter: String, Codable, CaseIterable, Sendable {
    case all = "all"
    case withConversations = "with_conversations"

    public var displayName: String {
        switch self {
        case .all: return "全部项目"
        case .withConversations: return "隐藏无对话项目"
        }
    }
}

public struct SidebarPreferencesSnapshot: Codable, Equatable, Sendable {
    public var projects: [SidebarProject]
    public var displayStyle: SidebarProjectDisplayStyle
    public var sortOrder: SidebarProjectSortOrder
    public var filter: SidebarProjectFilter
    public var isProjectsSectionCollapsed: Bool
    public var isStandaloneSectionCollapsed: Bool
    public var showStandaloneSection: Bool
    public var pinnedConversationIDs: Set<UUID>
    public var archivedConversationIDs: Set<UUID>
    public var showArchivedConversations: Bool

    public init(
        projects: [SidebarProject] = [],
        displayStyle: SidebarProjectDisplayStyle = .antigravityFolder,
        sortOrder: SidebarProjectSortOrder = .manual,
        filter: SidebarProjectFilter = .all,
        isProjectsSectionCollapsed: Bool = false,
        isStandaloneSectionCollapsed: Bool = false,
        showStandaloneSection: Bool = true,
        pinnedConversationIDs: Set<UUID> = [],
        archivedConversationIDs: Set<UUID> = [],
        showArchivedConversations: Bool = false
    ) {
        self.projects = projects
        self.displayStyle = displayStyle
        self.sortOrder = sortOrder
        self.filter = filter
        self.isProjectsSectionCollapsed = isProjectsSectionCollapsed
        self.isStandaloneSectionCollapsed = isStandaloneSectionCollapsed
        self.showStandaloneSection = showStandaloneSection
        self.pinnedConversationIDs = pinnedConversationIDs
        self.archivedConversationIDs = archivedConversationIDs
        self.showArchivedConversations = showArchivedConversations
    }

    private enum CodingKeys: String, CodingKey {
        case projects, displayStyle, sortOrder, filter
        case isProjectsSectionCollapsed, isStandaloneSectionCollapsed, showStandaloneSection
        case pinnedConversationIDs, archivedConversationIDs, showArchivedConversations
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.projects = try c.decodeIfPresent([SidebarProject].self, forKey: .projects) ?? []
        self.displayStyle = try c.decodeIfPresent(SidebarProjectDisplayStyle.self, forKey: .displayStyle) ?? .antigravityFolder
        self.sortOrder = try c.decodeIfPresent(SidebarProjectSortOrder.self, forKey: .sortOrder) ?? .manual
        self.filter = try c.decodeIfPresent(SidebarProjectFilter.self, forKey: .filter) ?? .all
        self.isProjectsSectionCollapsed = try c.decodeIfPresent(Bool.self, forKey: .isProjectsSectionCollapsed) ?? false
        self.isStandaloneSectionCollapsed = try c.decodeIfPresent(Bool.self, forKey: .isStandaloneSectionCollapsed) ?? false
        self.showStandaloneSection = try c.decodeIfPresent(Bool.self, forKey: .showStandaloneSection) ?? true
        self.pinnedConversationIDs = try c.decodeIfPresent(Set<UUID>.self, forKey: .pinnedConversationIDs) ?? []
        self.archivedConversationIDs = try c.decodeIfPresent(Set<UUID>.self, forKey: .archivedConversationIDs) ?? []
        self.showArchivedConversations = try c.decodeIfPresent(Bool.self, forKey: .showArchivedConversations) ?? false
    }
}

/// Discovers and caches local brand icons inside a project folder for OpenCode-style project rows.
@MainActor
public enum ProjectLogoDiscoverer {
    private static var cache: [String: NSImage?] = [:]

    private static let relativeCandidates: [String] = [
        "Resources/App/AppIcon.icns",
        "AppIcon.icns",
        "assets/icons/tietiezhi-octopus-clean-1024.png",
        "src-tauri/icons/128x128.png",
        "src-tauri/icons/icon.png",
        "public/apple-touch-icon.png",
        "public/favicon.png",
        "public/logo.png",
        "assets/logo.png",
        "assets/icon.png",
        "app/icon.png",
        "icon.png",
        "logo.png",
    ]

    public static func icon(for project: SidebarProject) -> NSImage? {
        for root in project.rootPaths {
            let key = SidebarProject.standardize(root)
            if let cached = cache[key] {
                if let img = cached { return img }
                continue
            }
            let discovered = probeIcon(in: key)
            cache[key] = discovered
            if let discovered { return discovered }
        }
        return nil
    }

    public static func monogram(for name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "P" }
        return String(first).uppercased()
    }

    private static func probeIcon(in rootPath: String) -> NSImage? {
        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: rootPath, isDirectory: true)
        for rel in relativeCandidates {
            let candidate = rootURL.appendingPathComponent(rel)
            if fm.fileExists(atPath: candidate.path), let img = NSImage(contentsOf: candidate) {
                return img
            }
        }
        // Fallback: first PNG inside `assets/icons` if present
        let iconsDir = rootURL.appendingPathComponent("assets/icons", isDirectory: true)
        if let files = try? fm.contentsOfDirectory(at: iconsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            if let png = files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).first(where: { $0.pathExtension.lowercased() == "png" }),
               let img = NSImage(contentsOf: png) {
                return img
            }
        }
        return nil
    }
}
