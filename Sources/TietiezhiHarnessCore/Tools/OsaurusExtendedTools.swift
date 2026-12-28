import Foundation

// MARK: - Shared Helpers for Osaurus-Inspired Web & macOS Native App Tools

private enum OsaurusToolSupport {
    static func parseArgs(_ rawJSON: String) -> [String: JSONValue] {
        guard let data = rawJSON.data(using: .utf8),
              let val = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .object(let map) = val else {
            return [:]
        }
        return map
    }

    static func stringArg(_ key: String, in map: [String: JSONValue]) -> String? {
        guard case .string(let raw) = map[key] else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func intArg(_ key: String, in map: [String: JSONValue], default defaultVal: Int) -> Int {
        switch map[key] {
        case .integer(let n): return n
        case .number(let d): return Int(d)
        case .string(let s): return Int(s) ?? defaultVal
        default: return defaultVal
        }
    }

    static func elapsedMs(since start: Date) -> Int {
        max(0, Int(Date().timeIntervalSince(start) * 1000))
    }

    static func stripHTML(_ html: String) -> String {
        var text = html
        let blockPatterns = [
            "(?is)<script[^>]*>.*?</script>",
            "(?is)<style[^>]*>.*?</style>",
            "(?is)<noscript[^>]*>.*?</noscript>",
            "(?is)<!--.*?-->",
        ]
        for pattern in blockPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
            }
        }
        if let tagRegex = try? NSRegularExpression(pattern: "(?is)<[^>]+>") {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = tagRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "\n")
        }
        let entities: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"),
            ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    static func appleScriptEscape(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    static func runAppleScript(_ script: String, timeoutSeconds: Int = 10) async -> (stdout: String, stderr: String, exitCode: Int32) {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            do {
                try process.run()
            } catch {
                return ("", "无法启动 osascript: \(error.localizedDescription)", -1)
            }

            let deadline = Date().addingTimeInterval(Double(max(2, timeoutSeconds)))
            while process.isRunning && Date() < deadline {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            if process.isRunning {
                process.terminate()
                return ("", "AppleScript 执行超时（>\(timeoutSeconds)s），请确认对应系统应用已响应自动化授权。", -2)
            }

            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let stdout = String(decoding: outData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let stderr = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return (stdout, stderr, process.terminationStatus)
        }.value
    }
}

// MARK: - 1. WebFetchTool (Osaurus `osaurus.fetch`)

public struct WebFetchTool: HarnessTool {
    public let id = "web_fetch"
    public let name = "web_fetch"
    public let description = "抓取指定 HTTP/HTTPS 网页的正文内容或 JSON 响应（对应 Osaurus Fetch）。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "url": .object([
                "type": .string("string"),
                "description": .string("要抓取的完整 http:// 或 https:// 地址。"),
            ]),
            "maxBytes": .object([
                "type": .string("integer"),
                "description": .string("最大返回字节数（默认 32768）。"),
            ]),
        ]),
        "required": .array([.string("url")]),
    ]

    public init() {}

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        let args = OsaurusToolSupport.parseArgs(argumentsJSON)
        guard let urlStr = OsaurusToolSupport.stringArg("url", in: args),
              let url = URL(string: urlStr),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return ToolResult(output: "无效的 URL，仅支持 http:// 或 https:// 地址。", isError: true, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        }

        let maxBytes = min(
            262_144,
            max(1024, OsaurusToolSupport.intArg("maxBytes", in: args, default: context.intParameter("maxBytes", for: id, default: 32_768)))
        )

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("TietiezhiHarness/0.1 (macOS)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            let contentType = ((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let rawText = String(decoding: data.prefix(maxBytes * 2), as: UTF8.self)
            let body: String
            if contentType.contains("html") {
                body = OsaurusToolSupport.stripHTML(rawText)
            } else {
                body = rawText
            }
            let clipped = String(body.prefix(maxBytes))
            return ToolResult(
                output: "HTTP \(status) · \(url.absoluteString)\n\n\(clipped)",
                isError: status >= 400,
                durationMs: OsaurusToolSupport.elapsedMs(since: start)
            )
        } catch {
            return ToolResult(
                output: "抓取网页失败：\(error.localizedDescription)",
                isError: true,
                durationMs: OsaurusToolSupport.elapsedMs(since: start)
            )
        }
    }
}

// MARK: - 2. WebSearchTool (Osaurus `Scout / Research`)

public struct WebSearchTool: HarnessTool {
    public let id = "web_search"
    public let name = "web_search"
    public let description = "在线网页搜索并返回标题、链接与摘要（对应 Osaurus Scout Research）。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "query": .object([
                "type": .string("string"),
                "description": .string("要检索的关键词或问题。"),
            ]),
            "maxResults": .object([
                "type": .string("integer"),
                "description": .string("返回结果条数（默认 6，最多 12）。"),
            ]),
        ]),
        "required": .array([.string("query")]),
    ]

    public init() {}

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        let args = OsaurusToolSupport.parseArgs(argumentsJSON)
        guard let query = OsaurusToolSupport.stringArg("query", in: args) else {
            return ToolResult(output: "缺少 query 参数。", isError: true, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        }
        let maxResults = min(12, max(1, OsaurusToolSupport.intArg("maxResults", in: args, default: 6)))
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: "https://html.duckduckgo.com/html/?q=\(encoded)") else {
            return ToolResult(output: "构造搜索链接失败。", isError: true, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let html = String(decoding: data, as: UTF8.self)
            let results = Self.parseDuckDuckGoResults(html: html, limit: maxResults)
            if results.isEmpty {
                return ToolResult(
                    output: "未提取到结构化搜索结果（关键词：\(query)）。",
                    isError: false,
                    durationMs: OsaurusToolSupport.elapsedMs(since: start)
                )
            }
            let formatted = results.enumerated().map { idx, item in
                "\(idx + 1). \(item.title)\n   URL: \(item.url)\n   \(item.snippet)"
            }.joined(separator: "\n\n")
            return ToolResult(output: formatted, isError: false, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        } catch {
            return ToolResult(
                output: "网页搜索失败：\(error.localizedDescription)",
                isError: true,
                durationMs: OsaurusToolSupport.elapsedMs(since: start)
            )
        }
    }

    private static func parseDuckDuckGoResults(html: String, limit: Int) -> [(title: String, url: String, snippet: String)] {
        guard let linkRegex = try? NSRegularExpression(
            pattern: "(?is)<a[^>]*class=\"result__a\"[^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>"
        ) else {
            return []
        }
        let fullRange = NSRange(html.startIndex..<html.endIndex, in: html)
        let matches = linkRegex.matches(in: html, range: fullRange)
        var items: [(String, String, String)] = []

        for match in matches.prefix(limit) {
            guard let hrefRange = Range(match.range(at: 1), in: html),
                  let titleRange = Range(match.range(at: 2), in: html) else { continue }
            let rawHref = String(html[hrefRange])
            let title = OsaurusToolSupport.stripHTML(String(html[titleRange]))
                .replacingOccurrences(of: "\n", with: " ")
            let resolvedURL = decodeDuckDuckGoRedirect(rawHref)
            items.append((title, resolvedURL, ""))
        }
        return items
    }

    private static func decodeDuckDuckGoRedirect(_ href: String) -> String {
        if let comps = URLComponents(string: href.hasPrefix("//") ? "https:\(href)" : href),
           let uddg = comps.queryItems?.first(where: { $0.name == "uddg" })?.value {
            return uddg
        }
        return href
    }
}

// MARK: - 3. Apple Notes Tools (Osaurus `Keeper` — Notes.app)

public struct NotesListTool: HarnessTool {
    public let id = "notes_list"
    public let name = "notes_list"
    public let description = "列出 macOS 备忘录（Notes.app）中最近的备忘录标题与所属文件夹。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "limit": .object([
                "type": .string("integer"),
                "description": .string("最多返回条数（默认 15）。"),
            ]),
        ]),
    ]

    public init() {}

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        let args = OsaurusToolSupport.parseArgs(argumentsJSON)
        let limit = min(50, max(1, OsaurusToolSupport.intArg("limit", in: args, default: 15)))
        let script = """
        tell application "Notes"
            set outList to {}
            set maxCount to \(limit)
            set allNotes to every note
            set n to count of allNotes
            if n > maxCount then set n to maxCount
            repeat with i from 1 to n
                set cur to item i of allNotes
                set end of outList to ((name of cur) & " | " & ((modification date of cur) as string))
            end repeat
            set AppleScript's text item delimiters to linefeed
            return outList as text
        end tell
        """
        let res = await OsaurusToolSupport.runAppleScript(script)
        if res.exitCode != 0 {
            return ToolResult(output: res.stderr.isEmpty ? "读取备忘录失败" : res.stderr, isError: true, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        }
        return ToolResult(
            output: res.stdout.isEmpty ? "备忘录为空。" : res.stdout,
            isError: false,
            durationMs: OsaurusToolSupport.elapsedMs(since: start)
        )
    }
}

public struct NotesSearchTool: HarnessTool {
    public let id = "notes_search"
    public let name = "notes_search"
    public let description = "按关键字搜索 macOS 备忘录（Notes.app）的标题或正文并返回匹配条目。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "query": .object([
                "type": .string("string"),
                "description": .string("搜索关键字。"),
            ]),
            "limit": .object([
                "type": .string("integer"),
                "description": .string("最多返回条数（默认 15）。"),
            ]),
        ]),
        "required": .array([.string("query")]),
    ]

    public init() {}

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        let args = OsaurusToolSupport.parseArgs(argumentsJSON)
        guard let query = OsaurusToolSupport.stringArg("query", in: args) else {
            return ToolResult(output: "需要提供 query 参数。", isError: true, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        }
        let limit = min(50, max(1, OsaurusToolSupport.intArg("limit", in: args, default: 15)))
        let escQuery = OsaurusToolSupport.appleScriptEscape(query)
        let script = """
        tell application "Notes"
            set matched to (every note whose name contains "\(escQuery)" or plaintext contains "\(escQuery)")
            set n to count of matched
            if n > \(limit) then set n to \(limit)
            set outList to {}
            repeat with i from 1 to n
                set cur to item i of matched
                set snippet to plaintext of cur
                if (length of snippet) > 160 then set snippet to (text 1 thru 160 of snippet) & "..."
                set end of outList to ((name of cur) & " | " & ((modification date of cur) as string) & " | " & snippet)
            end repeat
            set AppleScript's text item delimiters to linefeed
            return outList as text
        end tell
        """
        let res = await OsaurusToolSupport.runAppleScript(script)
        if res.exitCode != 0 {
            return ToolResult(output: res.stderr.isEmpty ? "搜索备忘录失败" : res.stderr, isError: true, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        }
        return ToolResult(
            output: res.stdout.isEmpty ? "未找到包含「\(query)」的备忘录。" : res.stdout,
            isError: false,
            durationMs: OsaurusToolSupport.elapsedMs(since: start)
        )
    }
}

public struct NotesCreateTool: HarnessTool {
    public let id = "notes_create"
    public let name = "notes_create"
    public let description = "在 macOS 备忘录（Notes.app）中新建一条备忘录。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "title": .object([
                "type": .string("string"),
                "description": .string("备忘录标题。"),
            ]),
            "body": .object([
                "type": .string("string"),
                "description": .string("备忘录正文内容。"),
            ]),
        ]),
        "required": .array([.string("title"), .string("body")]),
    ]

    public init() {}

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        let args = OsaurusToolSupport.parseArgs(argumentsJSON)
        guard let title = OsaurusToolSupport.stringArg("title", in: args),
              let body = OsaurusToolSupport.stringArg("body", in: args) else {
            return ToolResult(output: "需要提供 title 和 body 参数。", isError: true, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        }
        let htmlBody = "<h1>\(OsaurusToolSupport.appleScriptEscape(title))</h1><p>\(OsaurusToolSupport.appleScriptEscape(body).replacingOccurrences(of: "\\n", with: "<br>"))</p>"
        let script = """
        tell application "Notes"
            make new note with properties {body:"\(htmlBody)"}
            return "Created note: \(OsaurusToolSupport.appleScriptEscape(title))"
        end tell
        """
        let res = await OsaurusToolSupport.runAppleScript(script)
        if res.exitCode != 0 {
            return ToolResult(output: res.stderr.isEmpty ? "创建备忘录失败" : res.stderr, isError: true, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        }
        return ToolResult(output: res.stdout, isError: false, durationMs: OsaurusToolSupport.elapsedMs(since: start))
    }
}

// MARK: - 4. Apple Mail Tools (Osaurus `Courier` — Mail.app)

public struct MailListUnreadTool: HarnessTool {
    public let id = "mail_list_unread"
    public let name = "mail_list_unread"
    public let description = "读取 macOS 邮件（Mail.app）收件箱中最近的未读邮件摘要。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "limit": .object([
                "type": .string("integer"),
                "description": .string("最多返回未读邮件条数（默认 10）。"),
            ]),
        ]),
    ]

    public init() {}

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        let args = OsaurusToolSupport.parseArgs(argumentsJSON)
        let limit = min(30, max(1, OsaurusToolSupport.intArg("limit", in: args, default: 10)))
        let script = """
        tell application "Mail"
            set unreadMsgs to (messages of inbox whose read status is false)
            set n to count of unreadMsgs
            if n > \(limit) then set n to \(limit)
            set outList to {}
            repeat with i from 1 to n
                set m to item i of unreadMsgs
                set end of outList to ((sender of m) & " | " & (subject of m) & " | " & ((date received of m) as string))
            end repeat
            set AppleScript's text item delimiters to linefeed
            return outList as text
        end tell
        """
        let res = await OsaurusToolSupport.runAppleScript(script)
        if res.exitCode != 0 {
            return ToolResult(output: res.stderr.isEmpty ? "读取未读邮件失败" : res.stderr, isError: true, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        }
        return ToolResult(
            output: res.stdout.isEmpty ? "收件箱暂无未读邮件。" : res.stdout,
            isError: false,
            durationMs: OsaurusToolSupport.elapsedMs(since: start)
        )
    }
}

public struct MailDraftTool: HarnessTool {
    public let id = "mail_draft"
    public let name = "mail_draft"
    public let description = "在 macOS 邮件（Mail.app）中创建一封邮件草稿（不会自动发送）。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "to": .object([
                "type": .string("string"),
                "description": .string("收件人邮箱地址。"),
            ]),
            "subject": .object([
                "type": .string("string"),
                "description": .string("邮件主题。"),
            ]),
            "body": .object([
                "type": .string("string"),
                "description": .string("邮件正文。"),
            ]),
        ]),
        "required": .array([.string("to"), .string("subject"), .string("body")]),
    ]

    public init() {}

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        let args = OsaurusToolSupport.parseArgs(argumentsJSON)
        guard let to = OsaurusToolSupport.stringArg("to", in: args),
              let subject = OsaurusToolSupport.stringArg("subject", in: args),
              let body = OsaurusToolSupport.stringArg("body", in: args) else {
            return ToolResult(output: "需要提供 to、subject 与 body 参数。", isError: true, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        }
        let escTo = OsaurusToolSupport.appleScriptEscape(to)
        let escSub = OsaurusToolSupport.appleScriptEscape(subject)
        let escBody = OsaurusToolSupport.appleScriptEscape(body)
        let script = """
        tell application "Mail"
            set newMsg to make new outgoing message with properties {subject:"\(escSub)", content:"\(escBody)", visible:true}
            tell newMsg
                make new to recipient at end of to recipients with properties {address:"\(escTo)"}
            end tell
            return "Created Mail draft to \(escTo)"
        end tell
        """
        let res = await OsaurusToolSupport.runAppleScript(script)
        if res.exitCode != 0 {
            return ToolResult(output: res.stderr.isEmpty ? "创建邮件草稿失败" : res.stderr, isError: true, durationMs: OsaurusToolSupport.elapsedMs(since: start))
        }
        return ToolResult(output: res.stdout, isError: false, durationMs: OsaurusToolSupport.elapsedMs(since: start))
    }
}
