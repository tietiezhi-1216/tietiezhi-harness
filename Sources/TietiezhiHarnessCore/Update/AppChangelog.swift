import Foundation

/// Reference to a merged GitHub pull request listed inside a `changelog.json` entry.
public struct AppChangelogPRRef: Codable, Equatable, Hashable, Sendable {
    public let number: Int
    public let url: String

    public init(number: Int, url: String) {
        self.number = number
        self.url = url
    }
}

/// Categorized release notes group (e.g. `新增`, `优化`, `修复`) inside a changelog entry.
public struct AppChangelogCategory: Codable, Equatable, Hashable, Sendable {
    public let label: String
    public let items: [String]

    public init(label: String, items: [String]) {
        self.label = label
        self.items = items
    }
}

/// Single `0.1.x` version entry decoded from `changelog.json`.
public struct AppChangelogEntry: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String { version }

    public let version: String
    public let date: String
    public let title: String
    public let prs: [AppChangelogPRRef]
    public let categories: [AppChangelogCategory]

    public init(
        version: String,
        date: String,
        title: String,
        prs: [AppChangelogPRRef] = [],
        categories: [AppChangelogCategory] = []
    ) {
        self.version = version
        self.date = date
        self.title = title
        self.prs = prs
        self.categories = categories
    }

    /// Formats ISO-8601 UTC timestamp into `yyyy-MM-dd` for compact UI display.
    public var formattedDate: String {
        if let parsed = Self.parseISO8601Date(date) {
            return Self.displayDateFormatter.string(from: parsed)
        }
        let trimmed = date.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count >= 10 {
            let prefix = String(trimmed.prefix(10))
            if prefix.split(separator: "-").count == 3 {
                return prefix
            }
        }
        return trimmed
    }

    private static func parseISO8601Date(_ raw: String) -> Date? {
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: raw) { return d }
        let basic = ISO8601DateFormatter()
        basic.formatOptions = [.withInternetDateTime]
        return basic.date(from: raw)
    }

    private static let displayDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

/// Top-level `changelog.json` document schema.
public struct AppChangelogDocument: Codable, Equatable, Sendable {
    public let maxEntries: Int
    public let entries: [AppChangelogEntry]

    public init(maxEntries: Int = 100, entries: [AppChangelogEntry]) {
        self.maxEntries = maxEntries
        self.entries = entries
    }

    private enum CodingKeys: String, CodingKey {
        case maxEntries = "max_entries"
        case entries
    }
}

/// Loads bundled or workspace `changelog.json` entries safely without throwing on missing assets.
public enum AppChangelogLoader {
    public static func decode(data: Data) -> [AppChangelogEntry] {
        guard !data.isEmpty,
              let doc = try? JSONDecoder().decode(AppChangelogDocument.self, from: data) else {
            return []
        }
        return doc.entries
    }

    public static func load(from url: URL) -> [AppChangelogEntry] {
        guard let data = try? Data(contentsOf: url) else {
            return []
        }
        return decode(data: data)
    }

    public static func loadBundledEntries(
        bundle: Bundle = .main,
        fallbackWorkingDirectory: URL? = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    ) -> [AppChangelogEntry] {
        if let bundledURL = bundle.url(forResource: "changelog", withExtension: "json") {
            let entries = load(from: bundledURL)
            if !entries.isEmpty {
                return entries
            }
        }
        if let fallbackWorkingDirectory {
            let localURL = fallbackWorkingDirectory.appendingPathComponent("changelog.json")
            let entries = load(from: localURL)
            if !entries.isEmpty {
                return entries
            }
        }
        return []
    }
}
