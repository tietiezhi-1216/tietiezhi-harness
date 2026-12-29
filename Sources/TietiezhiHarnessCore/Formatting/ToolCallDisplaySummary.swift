import Foundation

public enum ToolActivityCategory: String, Sendable, Equatable, Hashable {
    case read
    case edit
    case search
    case command
    case web
    case macos
    case other
}

/// Human-readable, scannable representation of a tool call for OpenCode/Antigravity/Codex-style chat rows.
public struct ToolCallDisplaySummary: Sendable, Equatable, Hashable {
    public let symbolName: String
    public let activeVerb: String
    public let completedVerb: String
    public let failedVerb: String
    public let target: String?
    public let detailBadge: String?
    public let isMonospaceTarget: Bool
    public let category: ToolActivityCategory

    public init(
        symbolName: String,
        activeVerb: String,
        completedVerb: String,
        failedVerb: String,
        target: String? = nil,
        detailBadge: String? = nil,
        isMonospaceTarget: Bool = true,
        category: ToolActivityCategory
    ) {
        self.symbolName = symbolName
        self.activeVerb = activeVerb
        self.completedVerb = completedVerb
        self.failedVerb = failedVerb
        self.target = target
        self.detailBadge = detailBadge
        self.isMonospaceTarget = isMonospaceTarget
        self.category = category
    }

    public func verb(isRunning: Bool, isError: Bool) -> String {
        if isRunning { return activeVerb }
        return isError ? failedVerb : completedVerb
    }
}

/// Pure formatter converting raw tool call names & JSON arguments into concise editorial action lines,
/// turn activity summaries, and live thinking headlines.
public enum ToolCallDisplayFormatter {
    public static func summarize(_ call: ToolCallRecord) -> ToolCallDisplaySummary {
        summarize(name: call.name, argumentsJSON: call.argumentsJSON)
    }

    public static func summarize(name rawName: String, argumentsJSON: String) -> ToolCallDisplaySummary {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let args = parseArguments(argumentsJSON)

        switch name {
        case "file_read", "read_file":
            let rawPath = stringValue(args, keys: ["path"])
            let displayPath = displayPathName(rawPath)
            let startLine = intValue(args, keys: ["start_line", "startLine"])
            let endLine = intValue(args, keys: ["end_line", "endLine"])
            let maxDepth = intValue(args, keys: ["max_depth", "maxDepth"])
            let badge: String?
            if let s = startLine, let e = endLine {
                badge = "L\(s)-\(e)"
            } else if let s = startLine {
                badge = "L\(s)+"
            } else if maxDepth != nil {
                badge = "目录"
            } else {
                badge = nil
            }
            let isDirOnly = (displayPath == "工作区" || maxDepth != nil) && startLine == nil && endLine == nil
            return ToolCallDisplaySummary(
                symbolName: isDirOnly ? "folder" : "doc.text",
                activeVerb: isDirOnly ? "正在浏览目录" : "正在读取",
                completedVerb: isDirOnly ? "已浏览目录" : "已读取",
                failedVerb: isDirOnly ? "浏览目录失败" : "读取失败",
                target: displayPath,
                detailBadge: badge,
                isMonospaceTarget: true,
                category: .read
            )

        case "list_directory":
            let rawPath = stringValue(args, keys: ["path"])
            return ToolCallDisplaySummary(
                symbolName: "folder",
                activeVerb: "正在浏览目录",
                completedVerb: "已浏览目录",
                failedVerb: "浏览目录失败",
                target: displayPathName(rawPath),
                detailBadge: nil,
                isMonospaceTarget: true,
                category: .read
            )

        case "file_write", "write_file":
            let rawPath = stringValue(args, keys: ["path"])
            return ToolCallDisplaySummary(
                symbolName: "square.and.pencil",
                activeVerb: "正在写入",
                completedVerb: "已写入",
                failedVerb: "写入失败",
                target: displayPathName(rawPath),
                detailBadge: nil,
                isMonospaceTarget: true,
                category: .edit
            )

        case "file_edit", "edit_file":
            let rawPath = stringValue(args, keys: ["path"])
            let editsCount = (args["edits"] as? [Any])?.count ?? 0
            let badge = editsCount > 1 ? "\(editsCount) 处修改" : nil
            return ToolCallDisplaySummary(
                symbolName: "pencil.line",
                activeVerb: "正在编辑",
                completedVerb: "已编辑",
                failedVerb: "编辑失败",
                target: displayPathName(rawPath),
                detailBadge: badge,
                isMonospaceTarget: true,
                category: .edit
            )

        case "file_search", "search_text":
            let query = stringValue(args, keys: ["query", "pattern"])
            let scopePath = stringValue(args, keys: ["path"]).flatMap { trimmed -> String? in
                let clean = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty, clean != "." else { return nil }
                return displayPathName(clean)
            }
            return ToolCallDisplaySummary(
                symbolName: "magnifyingglass",
                activeVerb: "正在搜索",
                completedVerb: "已搜索",
                failedVerb: "搜索失败",
                target: query.map { "“\(truncate($0, limit: 36))”" },
                detailBadge: scopePath,
                isMonospaceTarget: false,
                category: .search
            )

        case "shell_run", "run_shell":
            let command = stringValue(args, keys: ["command", "cmd"]).map {
                truncate(collapseWhitespace($0), limit: 56)
            }
            return ToolCallDisplaySummary(
                symbolName: "terminal",
                activeVerb: "正在运行",
                completedVerb: "已运行",
                failedVerb: "运行失败",
                target: command,
                detailBadge: nil,
                isMonospaceTarget: true,
                category: .command
            )

        case "web_search":
            let query = stringValue(args, keys: ["query", "q"])
            return ToolCallDisplaySummary(
                symbolName: "globe",
                activeVerb: "正在联网搜索",
                completedVerb: "已联网搜索",
                failedVerb: "联网搜索失败",
                target: query.map { "“\(truncate($0, limit: 42))”" },
                detailBadge: nil,
                isMonospaceTarget: false,
                category: .web
            )

        case "web_fetch":
            let url = stringValue(args, keys: ["url"]).map(displayURL)
            return ToolCallDisplaySummary(
                symbolName: "link",
                activeVerb: "正在抓取网页",
                completedVerb: "已抓取网页",
                failedVerb: "抓取网页失败",
                target: url,
                detailBadge: nil,
                isMonospaceTarget: true,
                category: .web
            )

        case "calendar_list", "calendar_list_events":
            let calName = stringValue(args, keys: ["calendar_name"])
            return ToolCallDisplaySummary(
                symbolName: "calendar",
                activeVerb: "正在查看日历",
                completedVerb: "已查看日历",
                failedVerb: "查看日历失败",
                target: calName.map { truncate($0, limit: 32) },
                detailBadge: nil,
                isMonospaceTarget: false,
                category: .macos
            )

        case "calendar_create", "calendar_create_event":
            let title = stringValue(args, keys: ["title"])
            return ToolCallDisplaySummary(
                symbolName: "calendar.badge.plus",
                activeVerb: "正在创建日程",
                completedVerb: "已创建日程",
                failedVerb: "创建日程失败",
                target: title.map { truncate($0, limit: 36) },
                detailBadge: nil,
                isMonospaceTarget: false,
                category: .macos
            )

        case "reminders_list":
            let listName = stringValue(args, keys: ["list_name"])
            return ToolCallDisplaySummary(
                symbolName: "checklist",
                activeVerb: "正在查看提醒",
                completedVerb: "已查看提醒",
                failedVerb: "查看提醒失败",
                target: listName.map { truncate($0, limit: 32) },
                detailBadge: nil,
                isMonospaceTarget: false,
                category: .macos
            )

        case "reminders_create":
            let title = stringValue(args, keys: ["title"])
            return ToolCallDisplaySummary(
                symbolName: "checklist",
                activeVerb: "正在创建提醒",
                completedVerb: "已创建提醒",
                failedVerb: "创建提醒失败",
                target: title.map { truncate($0, limit: 36) },
                detailBadge: nil,
                isMonospaceTarget: false,
                category: .macos
            )

        case "notes_list":
            return ToolCallDisplaySummary(
                symbolName: "note.text",
                activeVerb: "正在查看备忘录",
                completedVerb: "已查看备忘录",
                failedVerb: "查看备忘录失败",
                target: nil,
                detailBadge: nil,
                isMonospaceTarget: false,
                category: .macos
            )

        case "notes_search":
            let query = stringValue(args, keys: ["query"])
            return ToolCallDisplaySummary(
                symbolName: "note.text",
                activeVerb: "正在搜索备忘录",
                completedVerb: "已搜索备忘录",
                failedVerb: "搜索备忘录失败",
                target: query.map { "“\(truncate($0, limit: 36))”" },
                detailBadge: nil,
                isMonospaceTarget: false,
                category: .macos
            )

        case "notes_create":
            let title = stringValue(args, keys: ["title"])
            return ToolCallDisplaySummary(
                symbolName: "note.text.badge.plus",
                activeVerb: "正在创建备忘录",
                completedVerb: "已创建备忘录",
                failedVerb: "创建备忘录失败",
                target: title.map { truncate($0, limit: 36) },
                detailBadge: nil,
                isMonospaceTarget: false,
                category: .macos
            )

        case "mail_list_unread":
            return ToolCallDisplaySummary(
                symbolName: "envelope",
                activeVerb: "正在查看未读邮件",
                completedVerb: "已查看未读邮件",
                failedVerb: "查看邮件失败",
                target: nil,
                detailBadge: nil,
                isMonospaceTarget: false,
                category: .macos
            )

        case "mail_draft":
            let target = stringValue(args, keys: ["subject", "to"])
            return ToolCallDisplaySummary(
                symbolName: "envelope.badge",
                activeVerb: "正在起草邮件",
                completedVerb: "已起草邮件",
                failedVerb: "起草邮件失败",
                target: target.map { truncate($0, limit: 36) },
                detailBadge: nil,
                isMonospaceTarget: false,
                category: .macos
            )

        case "notification_schedule", "schedule_notification":
            let title = stringValue(args, keys: ["title"])
            return ToolCallDisplaySummary(
                symbolName: "bell",
                activeVerb: "正在安排通知",
                completedVerb: "已安排通知",
                failedVerb: "安排通知失败",
                target: title.map { truncate($0, limit: 36) },
                detailBadge: nil,
                isMonospaceTarget: false,
                category: .macos
            )

        default:
            let cleanedName = name.hasPrefix("mcp__") ? String(name.dropFirst(5)) : name
            let firstHint = firstShortStringArg(args)
            return ToolCallDisplaySummary(
                symbolName: "wrench.and.screwdriver",
                activeVerb: "正在调用",
                completedVerb: "已调用",
                failedVerb: "调用失败",
                target: cleanedName.isEmpty ? "工具" : cleanedName,
                detailBadge: firstHint.map { truncate($0, limit: 28) },
                isMonospaceTarget: true,
                category: .other
            )
        }
    }

    /// Aggregates a turn's tool calls into a concise natural-language summary (OpenCode/Antigravity style).
    public static func summarizeTurn(
        toolCalls: [ToolCallRecord],
        hasReasoning: Bool,
        earlierSteps: Int = 0
    ) -> String {
        guard !toolCalls.isEmpty else {
            if earlierSteps > 0 {
                return "已收起 \(earlierSteps) 条中间过程"
            }
            return hasReasoning ? "已思考" : "查看执行过程"
        }

        var readCount = 0
        var editCount = 0
        var searchCount = 0
        var commandCount = 0
        var webCount = 0
        var macosCount = 0
        var otherCount = 0

        for call in toolCalls {
            switch summarize(call).category {
            case .read: readCount += 1
            case .edit: editCount += 1
            case .search: searchCount += 1
            case .command: commandCount += 1
            case .web: webCount += 1
            case .macos: macosCount += 1
            case .other: otherCount += 1
            }
        }

        var parts: [String] = []
        if readCount > 0 { parts.append("读取 \(readCount) 个文件") }
        if editCount > 0 { parts.append("修改 \(editCount) 个文件") }
        if searchCount > 0 { parts.append("搜索 \(searchCount) 次") }
        if commandCount > 0 { parts.append("运行 \(commandCount) 条命令") }
        if webCount > 0 { parts.append("联网检索 \(webCount) 次") }
        if macosCount > 0 { parts.append("系统协作 \(macosCount) 次") }
        if otherCount > 0 { parts.append("调用 \(otherCount) 次工具") }

        guard !parts.isEmpty else { return "已调用 \(toolCalls.count) 次工具" }
        return "已" + parts.joined(separator: " · ")
    }

    /// Extracts the most recent concise heading/clause from streaming reasoning text for collapsed live previews.
    public static func extractReasoningHeadline(_ reasoning: String) -> String? {
        let lines = reasoning.split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return nil }

        // Prefer the latest markdown heading or bolded thought milestone when present
        let candidate = lines.last(where: { line in
            line.hasPrefix("#") || (line.hasPrefix("**") && line.count >= 4)
        }) ?? lines.last

        guard let raw = candidate else { return nil }
        let cleaned = raw
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "#*-•> \t:"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return truncate(collapseWhitespace(cleaned), limit: 46)
    }

    public static func formatDuration(ms: Int) -> String {
        if ms < 1000 {
            return "\(max(0, ms))ms"
        }
        return String(format: "%.1fs", Double(ms) / 1000.0)
    }

    /// Merges all non-empty reasoning blocks across a multi-step agent turn into a single clean archive.
    public static func mergeTurnReasoning(_ segments: [String]) -> (text: String, segmentCount: Int)? {
        let cleaned = segments
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return nil }
        if cleaned.count == 1 {
            return (cleaned[0], 1)
        }
        let merged = cleaned.enumerated()
            .map { index, segment in "第 \(index + 1) 步思考\n\(segment)" }
            .joined(separator: "\n\n")
        return (merged, cleaned.count)
    }

    // MARK: - Helpers

    private static func parseArguments(_ raw: String) -> [String: Any] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [:] }
        if let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        // Best-effort extraction for partial/streaming JSON arguments so running rows show target immediately
        var partial: [String: Any] = [:]
        for key in ["path", "command", "query", "url", "title", "subject", "to", "calendar_name", "list_name"] {
            if let extracted = extractPartialJSONString(forKey: key, from: trimmed) {
                partial[key] = extracted
            }
        }
        return partial
    }

    private static func extractPartialJSONString(forKey key: String, from raw: String) -> String? {
        let pattern = "\"\(key)\"\\s*:\\s*\"([^\"\\\\]*(?:\\\\.[^\"\\\\]*)*)\""
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: raw) else {
            return nil
        }
        return String(raw[range])
            .replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\n", with: " ")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func stringValue(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func intValue(_ dict: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            if let intVal = dict[key] as? Int { return intVal }
            if let numVal = dict[key] as? NSNumber { return numVal.intValue }
        }
        return nil
    }

    private static func firstShortStringArg(_ dict: [String: Any]) -> String? {
        for key in dict.keys.sorted() {
            if let val = dict[key] as? String {
                let trimmed = collapseWhitespace(val)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func displayPathName(_ rawPath: String?) -> String? {
        guard let rawPath else { return nil }
        let clean = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty || clean == "." || clean == "./" {
            return "工作区"
        }
        let trimmedTrailing = clean.hasSuffix("/") && clean.count > 1
            ? String(clean.dropLast())
            : clean
        let last = (trimmedTrailing as NSString).lastPathComponent
        if last.isEmpty || last == "." {
            return "工作区"
        }
        return truncate(last, limit: 42)
    }

    private static func displayURL(_ rawURL: String) -> String {
        guard let components = URLComponents(string: rawURL),
              let host = components.host, !host.isEmpty else {
            return truncate(rawURL, limit: 48)
        }
        let path = components.path
        if path.isEmpty || path == "/" {
            return host
        }
        return truncate("\(host)\(path)", limit: 48)
    }

    private static func collapseWhitespace(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func truncate(_ text: String, limit: Int) -> String {
        guard text.count > limit, limit > 1 else { return text }
        let idx = text.index(text.startIndex, offsetBy: limit - 1)
        return String(text[..<idx]) + "…"
    }
}
