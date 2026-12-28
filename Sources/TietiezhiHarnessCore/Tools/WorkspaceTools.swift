import Darwin
import Foundation

// MARK: - Shared Tool Argument & Path Helpers

enum WorkspaceToolHelper {
    static func parseArguments(_ json: String) -> [String: Any]? {
        let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [:] }
        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    static func stringArg(_ dict: [String: Any], _ key: String) -> String? { dict[key] as? String }
    static func intArg(_ dict: [String: Any], _ key: String) -> Int? {
        (dict[key] as? Int) ?? (dict[key] as? Double).map(Int.init) ?? (dict[key] as? String).flatMap(Int.init)
    }
    static func boolArg(_ dict: [String: Any], _ key: String) -> Bool? {
        (dict[key] as? Bool) ?? (dict[key] as? String).map { ($0 as NSString).boolValue }
    }

    static func resolveURL(path: String?, workspacePath: String) -> URL {
        let baseURL = URL(fileURLWithPath: workspacePath, isDirectory: true)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        guard let path = path?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else {
            return baseURL
        }
        if path.hasPrefix("~") {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                .resolvingSymlinksInPath()
                .standardizedFileURL
        }
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path)
                .resolvingSymlinksInPath()
                .standardizedFileURL
        }
        return baseURL.appendingPathComponent(path)
            .resolvingSymlinksInPath()
            .standardizedFileURL
    }

    static func elapsedMs(since start: Date) -> Int {
        max(0, Int(Date().timeIntervalSince(start) * 1000.0))
    }

    static func readLimitedData(at url: URL, maxBytes: Int) throws -> (data: Data, truncated: Bool) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let chunk = try handle.read(upToCount: maxBytes + 1) ?? Data()
        return chunk.count > maxBytes ? (chunk.prefix(maxBytes), true) : (chunk, false)
    }

    static func decodeUTF8(_ data: Data, truncated: Bool) -> String? {
        if let str = String(data: data, encoding: .utf8) { return str }
        guard truncated, !data.isEmpty else { return nil }
        for drop in 1...min(3, data.count) {
            if let str = String(data: data.prefix(data.count - drop), encoding: .utf8) {
                return str
            }
        }
        return nil
    }
}

// MARK: - file_read

public struct ReadFileTool: HarnessTool, Sendable {
    public let id = "file_read"
    public let name = "file_read"
    public let description = "读取指定文件内容（可选 start_line/end_line，1-indexed），或传入目录路径（或留空）列出目录树（可选 max_depth/include_hidden）。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "path": .object(["type": .string("string")]),
            "start_line": .object(["type": .string("integer")]),
            "end_line": .object(["type": .string("integer")]),
            "max_depth": .object(["type": .string("integer")]),
            "include_hidden": .object(["type": .string("boolean")]),
        ]),
    ]
    private static let ignoredDirs: Set<String> = [".git", ".build", "node_modules", ".worktrees"]
    public init() {}

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        guard let args = WorkspaceToolHelper.parseArguments(argumentsJSON) else {
            return ToolResult(output: "Invalid JSON arguments.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let targetURL = WorkspaceToolHelper.resolveURL(path: WorkspaceToolHelper.stringArg(args, "path"), workspacePath: context.workspacePath)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir) else {
            return ToolResult(output: "Readable file or directory not found: \(targetURL.path)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        if isDir.boolValue {
            let maxDepth = min(6, max(1, WorkspaceToolHelper.intArg(args, "max_depth") ?? 2))
            let includeHidden = WorkspaceToolHelper.boolArg(args, "include_hidden") ?? false
            var lines: [String] = []
            collectEntries(at: targetURL, prefix: "", depth: 1, maxDepth: maxDepth, includeHidden: includeHidden, into: &lines)
            return ToolResult(output: lines.isEmpty ? "(empty directory)" : lines.joined(separator: "\n"), isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let maxBytes = context.intParameter("maxReadBytes", for: id, default: 262_144, min: 1024)
        do {
            let (data, truncated) = try WorkspaceToolHelper.readLimitedData(at: targetURL, maxBytes: maxBytes)
            guard let text = WorkspaceToolHelper.decodeUTF8(data, truncated: truncated) else {
                return ToolResult(output: "Binary or non-UTF8 file cannot be displayed as text: \(targetURL.path)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
            }
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            let startLine = max(1, WorkspaceToolHelper.intArg(args, "start_line") ?? 1)
            let endLine = min(lines.count, WorkspaceToolHelper.intArg(args, "end_line") ?? lines.count)
            var outputLines: [String] = []
            if startLine <= endLine && !lines.isEmpty {
                for lineNumber in startLine...endLine { outputLines.append("\(lineNumber): \(lines[lineNumber - 1])") }
            }
            var body = outputLines.joined(separator: "\n")
            if truncated { body += "\n\n[Truncated at maxReadBytes=\(maxBytes)]" }
            return ToolResult(output: body, isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        } catch {
            return ToolResult(output: "Failed to read file: \(error.localizedDescription)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
    }

    private func collectEntries(at dirURL: URL, prefix: String, depth: Int, maxDepth: Int, includeHidden: Bool, into lines: inout [String]) {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: dirURL, includingPropertiesForKeys: [.isDirectoryKey], options: includeHidden ? [] : [.skipsHiddenFiles]
        ) else { return }
        for child in children.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            let name = child.lastPathComponent
            if !includeHidden && Self.ignoredDirs.contains(name) { continue }
            let isChildDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            lines.append("\(prefix)\(name)\(isChildDir ? "/" : "")")
            if isChildDir && depth < maxDepth && lines.count < 1000 {
                collectEntries(at: child, prefix: prefix + "  ", depth: depth + 1, maxDepth: maxDepth, includeHidden: includeHidden, into: &lines)
            }
        }
    }
}

// MARK: - file_write

public struct WriteFileTool: HarnessTool, Sendable {
    public let id = "file_write"
    public let name = "file_write"
    public let description = "创建或覆盖写入文件，必要时自动创建父目录。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object(["path": .object(["type": .string("string")]), "content": .object(["type": .string("string")])]),
        "required": .array([.string("path"), .string("content")]),
    ]
    public init() {}

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        guard let args = WorkspaceToolHelper.parseArguments(argumentsJSON),
              let rawPath = WorkspaceToolHelper.stringArg(args, "path"),
              let content = WorkspaceToolHelper.stringArg(args, "content"),
              !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ToolResult(output: "Invalid arguments: 'path' and 'content' are required.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let fileURL = WorkspaceToolHelper.resolveURL(path: rawPath, workspacePath: context.workspacePath)
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            return ToolResult(output: "Wrote \(content.utf8.count) bytes to \(fileURL.path)", isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        } catch {
            return ToolResult(output: "Failed to write file: \(error.localizedDescription)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
    }
}

// MARK: - file_edit

public struct EditFileTool: HarnessTool, Sendable {
    public let id = "file_edit"
    public let name = "file_edit"
    public let description = "精准替换文件中的目标文本片段，支持单次替换或通过 edits 数组一次原子执行多处替换。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "path": .object(["type": .string("string")]),
            "old_text": .object(["type": .string("string")]),
            "new_text": .object(["type": .string("string")]),
            "replace_all": .object(["type": .string("boolean")]),
            "edits": .object([
                "type": .string("array"),
                "items": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "old_text": .object(["type": .string("string")]),
                        "new_text": .object(["type": .string("string")]),
                        "replace_all": .object(["type": .string("boolean")]),
                    ]),
                    "required": .array([.string("old_text"), .string("new_text")]),
                ]),
            ]),
        ]),
        "required": .array([.string("path")]),
    ]
    public init() {}

    private struct EditOp {
        let oldText: String
        let newText: String
        let replaceAll: Bool
    }

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        guard let args = WorkspaceToolHelper.parseArguments(argumentsJSON),
              let rawPath = WorkspaceToolHelper.stringArg(args, "path"),
              !rawPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ToolResult(output: "Invalid arguments: 'path' is required.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }

        var ops: [EditOp] = []
        if let rawEdits = args["edits"] {
            guard let editArray = rawEdits as? [[String: Any]], !editArray.isEmpty else {
                return ToolResult(output: "Invalid arguments: 'edits' must be a non-empty array of edit objects.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
            }
            for (idx, item) in editArray.enumerated() {
                guard let oldText = WorkspaceToolHelper.stringArg(item, "old_text"),
                      let newText = WorkspaceToolHelper.stringArg(item, "new_text"),
                      !oldText.isEmpty else {
                    return ToolResult(output: "Invalid arguments: edit #\(idx + 1) requires non-empty 'old_text' and 'new_text'.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
                }
                ops.append(EditOp(oldText: oldText, newText: newText, replaceAll: WorkspaceToolHelper.boolArg(item, "replace_all") ?? false))
            }
        } else {
            guard let oldText = WorkspaceToolHelper.stringArg(args, "old_text"),
                  let newText = WorkspaceToolHelper.stringArg(args, "new_text"),
                  !oldText.isEmpty else {
                return ToolResult(output: "Invalid arguments: 'path', non-empty 'old_text', and 'new_text' (or non-empty 'edits') are required.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
            }
            ops.append(EditOp(oldText: oldText, newText: newText, replaceAll: WorkspaceToolHelper.boolArg(args, "replace_all") ?? false))
        }

        let fileURL = WorkspaceToolHelper.resolveURL(path: rawPath, workspacePath: context.workspacePath)
        do {
            var working = try String(contentsOf: fileURL, encoding: .utf8)
            var totalReplacements = 0
            for (idx, op) in ops.enumerated() {
                let editTag = ops.count > 1 ? " (edit #\(idx + 1))" : ""
                var occurrences = 0
                var searchStart = working.startIndex
                while let range = working.range(of: op.oldText, range: searchStart..<working.endIndex) {
                    occurrences += 1
                    searchStart = range.upperBound
                }
                if occurrences == 0 {
                    return ToolResult(output: "Target 'old_text' not found in \(fileURL.path)\(editTag)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
                }
                if !op.replaceAll && occurrences > 1 {
                    return ToolResult(output: "Found \(occurrences) occurrences of 'old_text' in \(fileURL.path)\(editTag). Set replace_all=true or provide a more specific snippet.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
                }
                if op.replaceAll {
                    working = working.replacingOccurrences(of: op.oldText, with: op.newText)
                    totalReplacements += occurrences
                } else if let range = working.range(of: op.oldText) {
                    working = working.replacingCharacters(in: range, with: op.newText)
                    totalReplacements += 1
                }
            }
            try working.write(to: fileURL, atomically: true, encoding: .utf8)
            return ToolResult(output: "Updated \(fileURL.path) (\(totalReplacements) replacement(s)).", isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        } catch {
            return ToolResult(output: "Failed to edit file: \(error.localizedDescription)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
    }
}

// MARK: - file_search

public struct SearchTextTool: HarnessTool, Sendable {
    public let id = "file_search"
    public let name = "file_search"
    public let description = "在工作区文件内搜索关键字或正则表达式。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object([
            "query": .object(["type": .string("string")]), "path": .object(["type": .string("string")]),
            "is_regex": .object(["type": .string("boolean")]), "max_results": .object(["type": .string("integer")]),
        ]),
        "required": .array([.string("query")]),
    ]
    private static let ignoredDirs: Set<String> = [".git", ".build", "node_modules", ".worktrees"]
    private static let allowedHiddenDirs: Set<String> = [".agents", ".github"]
    public init() {}

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        guard let args = WorkspaceToolHelper.parseArguments(argumentsJSON),
              let query = WorkspaceToolHelper.stringArg(args, "query"), !query.isEmpty else {
            return ToolResult(output: "Invalid arguments: 'query' is required.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let targetURL = WorkspaceToolHelper.resolveURL(path: WorkspaceToolHelper.stringArg(args, "path"), workspacePath: context.workspacePath)
        let isRegex = WorkspaceToolHelper.boolArg(args, "is_regex") ?? false
        let configuredMax = context.intParameter("maxResults", for: id, default: 100, min: 1)
        let maxResults = min(500, max(1, WorkspaceToolHelper.intArg(args, "max_results") ?? configuredMax))
        let maxFileBytes = context.intParameter("maxReadBytes", for: id, default: 262_144, min: 1024) * 4
        let regex: NSRegularExpression?
        if isRegex {
            do { regex = try NSRegularExpression(pattern: query) }
            catch { return ToolResult(output: "Invalid regex '\(query)': \(error.localizedDescription)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start)) }
        } else { regex = nil }

        var matches: [String] = []
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: targetURL.path, isDirectory: &isDir) else {
            return ToolResult(output: "Path not found: \(targetURL.path)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let canonicalTargetURL = targetURL.resolvingSymlinksInPath().standardizedFileURL
        if !isDir.boolValue {
            let values = try? canonicalTargetURL.resourceValues(forKeys: [.fileSizeKey])
            if let size = values?.fileSize, size > maxFileBytes {
                return ToolResult(output: "File exceeds maximum searchable size (\(maxFileBytes) bytes): \(canonicalTargetURL.path)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
            }
            searchFile(canonicalTargetURL, basePath: canonicalTargetURL.deletingLastPathComponent().path, query: query, regex: regex, maxResults: maxResults, matches: &matches)
        } else if let enumerator = fm.enumerator(at: canonicalTargetURL, includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey], options: []) {
            while let itemURL = enumerator.nextObject() as? URL {
                let name = itemURL.lastPathComponent
                let values = try? itemURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey])
                if Self.ignoredDirs.contains(name) || (name.hasPrefix(".") && !Self.allowedHiddenDirs.contains(name)) {
                    if values?.isDirectory == true { enumerator.skipDescendants() }
                    continue
                }
                guard values?.isRegularFile == true, (values?.fileSize ?? 0) <= maxFileBytes else { continue }
                searchFile(itemURL, basePath: canonicalTargetURL.path, query: query, regex: regex, maxResults: maxResults, matches: &matches)
                if matches.count >= maxResults { break }
            }
        }
        return ToolResult(output: matches.isEmpty ? "No matches found for '\(query)'." : matches.joined(separator: "\n"), isError: false, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
    }

    private func searchFile(_ fileURL: URL, basePath: String, query: String, regex: NSRegularExpression?, maxResults: Int, matches: inout [String]) {
        let canonicalFilePath = fileURL.resolvingSymlinksInPath().standardizedFileURL.path
        let canonicalBasePath = URL(fileURLWithPath: basePath).resolvingSymlinksInPath().standardizedFileURL.path
        guard matches.count < maxResults, let data = try? Data(contentsOf: fileURL), !data.contains(0), let content = String(data: data, encoding: .utf8) else { return }
        let relPath = canonicalFilePath.hasPrefix(canonicalBasePath + "/")
            ? String(canonicalFilePath.dropFirst(canonicalBasePath.count + 1))
            : fileURL.lastPathComponent
        for (idx, line) in content.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if matches.count >= maxResults { break }
            let lineStr = String(line)
            let hit = regex.map { $0.firstMatch(in: lineStr, range: NSRange(lineStr.startIndex..<lineStr.endIndex, in: lineStr)) != nil }
                ?? lineStr.localizedCaseInsensitiveContains(query)
            if hit { matches.append("\(relPath):\(idx + 1): \(lineStr.prefix(240))") }
        }
    }
}

// MARK: - shell_run

public struct RunShellTool: HarnessTool, Sendable {
    public let id = "shell_run"
    public let name = "shell_run"
    public let description = "在工作区目录内非交互执行 zsh 命令并限制超时与输出大小。"
    public let parametersJSONSchema: [String: JSONValue] = [
        "type": .string("object"),
        "properties": .object(["command": .object(["type": .string("string")]), "working_directory": .object(["type": .string("string")])]),
        "required": .array([.string("command")]),
    ]
    public init() {}

    public func execute(argumentsJSON: String, context: ToolExecutionContext) async -> ToolResult {
        let start = Date()
        guard let args = WorkspaceToolHelper.parseArguments(argumentsJSON),
              let command = WorkspaceToolHelper.stringArg(args, "command"),
              !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ToolResult(output: "Invalid arguments: 'command' is required.", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let cwdURL = WorkspaceToolHelper.resolveURL(path: WorkspaceToolHelper.stringArg(args, "working_directory"), workspacePath: context.workspacePath)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: cwdURL.path, isDirectory: &isDir), isDir.boolValue else {
            return ToolResult(output: "Working directory does not exist: \(cwdURL.path)", isError: true, durationMs: WorkspaceToolHelper.elapsedMs(since: start))
        }
        let timeoutSeconds = context.intParameter("shellTimeoutSeconds", for: id, default: 30, min: 1)
        let maxReadBytes = context.intParameter("maxReadBytes", for: id, default: 262_144, min: 1024)
        let outcome = await Self.runZshCommand(command: command, workingDirectory: cwdURL.path, timeoutSeconds: timeoutSeconds, maxOutputBytes: maxReadBytes)
        let durationMs = WorkspaceToolHelper.elapsedMs(since: start)

        var output = outcome.output
        if outcome.truncated { output += "\n\n[Output truncated at maxReadBytes=\(maxReadBytes)]" }
        if outcome.timedOut {
            return ToolResult(output: ("[Timed out after \(timeoutSeconds)s and terminated process group]\n" + output).trimmingCharacters(in: .whitespacesAndNewlines), isError: true, durationMs: durationMs)
        }
        if outcome.cancelled { return ToolResult(output: "[Command cancelled]", isError: true, durationMs: durationMs) }
        return ToolResult(output: "exit_code=\(outcome.exitCode)\n" + output, isError: outcome.exitCode != 0, durationMs: durationMs)
    }

    private struct ShellOutcome: Sendable {
        var exitCode: Int32
        var output: String
        var timedOut: Bool
        var cancelled: Bool
        var truncated: Bool
    }

    private final class ShellRunState: @unchecked Sendable {
        private let lock = NSLock()
        private var pid: pid_t = 0
        private var buffer = Data()
        private var truncated = false
        private var timedOut = false
        private var cancelled = false
        private var exitCode: Int32 = -1
        private var hasExited = false
        private var hasClosedPipe = false
        private var didResume = false
        private var continuation: CheckedContinuation<ShellOutcome, Never>?
        private var timeoutTimer: DispatchSourceTimer?
        private var readSource: DispatchSourceRead?
        private var procSource: DispatchSourceProcess?

        func configure(pid: pid_t, continuation: CheckedContinuation<ShellOutcome, Never>, timeoutTimer: DispatchSourceTimer, readSource: DispatchSourceRead, procSource: DispatchSourceProcess) -> Bool {
            lock.withLock {
                self.pid = pid
                self.continuation = continuation
                self.timeoutTimer = timeoutTimer
                self.readSource = readSource
                self.procSource = procSource
                return self.cancelled
            }
        }

        func appendOutput(_ chunk: Data, maxBytes: Int) {
            lock.withLock {
                guard buffer.count < maxBytes else { truncated = true; return }
                let remaining = maxBytes - buffer.count
                if chunk.count > remaining {
                    buffer.append(chunk.prefix(remaining))
                    truncated = true
                } else {
                    buffer.append(chunk)
                }
            }
        }

        func markTimedOut() -> pid_t { lock.withLock { timedOut = true; return pid } }
        func markCancelled() -> pid_t { lock.withLock { cancelled = true; return pid } }
        func markPipeClosed() { lock.withLock { hasClosedPipe = true }; tryResumeIfReady() }
        func markExited(code: Int32) { lock.withLock { exitCode = code; hasExited = true }; tryResumeIfReady() }

        private func tryResumeIfReady() {
            let resumed: (CheckedContinuation<ShellOutcome, Never>, ShellOutcome)? = lock.withLock {
                guard !didResume, hasExited, hasClosedPipe, let cont = continuation else { return nil }
                didResume = true
                continuation = nil
                timeoutTimer?.cancel(); timeoutTimer = nil
                readSource = nil; procSource = nil
                return (cont, ShellOutcome(exitCode: exitCode, output: String(decoding: buffer, as: UTF8.self), timedOut: timedOut, cancelled: cancelled, truncated: truncated))
            }
            if let (cont, outcome) = resumed { cont.resume(returning: outcome) }
        }
    }

    private static func runZshCommand(command: String, workingDirectory: String, timeoutSeconds: Int, maxOutputBytes: Int) async -> ShellOutcome {
        let state = ShellRunState()
        let queue = DispatchQueue(label: "com.tietiezhi.harness.runshell.\(UUID().uuidString)")
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                var pipeFDs: [Int32] = [0, 0]
                guard Darwin.pipe(&pipeFDs) == 0 else {
                    continuation.resume(returning: ShellOutcome(exitCode: -1, output: "Failed to create output pipe.", timedOut: false, cancelled: false, truncated: false))
                    return
                }
                let readFD = pipeFDs[0], writeFD = pipeFDs[1]
                let devNullFD = Darwin.open("/dev/null", O_RDONLY)
                if devNullFD < 0 {
                    Darwin.close(readFD); Darwin.close(writeFD)
                    continuation.resume(returning: ShellOutcome(exitCode: -1, output: "Failed to open /dev/null.", timedOut: false, cancelled: false, truncated: false))
                    return
                }
                var fileActions: posix_spawn_file_actions_t?
                posix_spawn_file_actions_init(&fileActions)
                defer { posix_spawn_file_actions_destroy(&fileActions) }
                posix_spawn_file_actions_adddup2(&fileActions, devNullFD, STDIN_FILENO)
                posix_spawn_file_actions_adddup2(&fileActions, writeFD, STDOUT_FILENO)
                posix_spawn_file_actions_adddup2(&fileActions, writeFD, STDERR_FILENO)
                posix_spawn_file_actions_addclose(&fileActions, readFD)
                posix_spawn_file_actions_addclose(&fileActions, writeFD)
                posix_spawn_file_actions_addclose(&fileActions, devNullFD)
                posix_spawn_file_actions_addchdir_np(&fileActions, workingDirectory)

                var spawnAttrs: posix_spawnattr_t?
                posix_spawnattr_init(&spawnAttrs)
                defer { posix_spawnattr_destroy(&spawnAttrs) }
                posix_spawnattr_setflags(&spawnAttrs, Int16(POSIX_SPAWN_SETPGROUP))
                posix_spawnattr_setpgroup(&spawnAttrs, 0)

                let argvStrings = ["/bin/zsh", "-c", command]
                let cArgs = argvStrings.map { strdup($0) } + [nil]
                defer { for ptr in cArgs { if let ptr { free(ptr) } } }
                let envStrings = ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" }
                let cEnvs = envStrings.map { strdup($0) } + [nil]
                defer { for ptr in cEnvs { if let ptr { free(ptr) } } }

                var childPID: pid_t = 0
                let spawnStatus = posix_spawn(&childPID, "/bin/zsh", &fileActions, &spawnAttrs, cArgs, cEnvs)
                Darwin.close(writeFD); Darwin.close(devNullFD)
                guard spawnStatus == 0, childPID > 0 else {
                    Darwin.close(readFD)
                    continuation.resume(returning: ShellOutcome(exitCode: -1, output: "posix_spawn failed with errno \(spawnStatus)", timedOut: false, cancelled: false, truncated: false))
                    return
                }
                _ = fcntl(readFD, F_SETFL, fcntl(readFD, F_GETFL) | O_NONBLOCK)
                let readSource = DispatchSource.makeReadSource(fileDescriptor: readFD, queue: queue)
                let procSource = DispatchSource.makeProcessSource(identifier: childPID, eventMask: .exit, queue: queue)
                let timer = DispatchSource.makeTimerSource(queue: queue)
                let alreadyCancelled = state.configure(pid: childPID, continuation: continuation, timeoutTimer: timer, readSource: readSource, procSource: procSource)

                readSource.setEventHandler {
                    var temp = [UInt8](repeating: 0, count: 8192)
                    while true {
                        let n = Darwin.read(readFD, &temp, temp.count)
                        if n > 0 { state.appendOutput(Data(temp[0..<n]), maxBytes: maxOutputBytes) }
                        else if n == 0 { readSource.cancel(); break }
                        else { if errno == EAGAIN || errno == EWOULDBLOCK { break }; readSource.cancel(); break }
                    }
                }
                readSource.setCancelHandler { Darwin.close(readFD); state.markPipeClosed() }
                readSource.resume()

                procSource.setEventHandler {
                    var status: Int32 = 0
                    _ = Darwin.waitpid(childPID, &status, 0)
                    let exitCode = (status & 0x7f) == 0 ? ((status >> 8) & 0xff) : (128 + (status & 0x7f))
                    procSource.cancel()
                    state.markExited(code: exitCode)
                }
                procSource.resume()

                timer.schedule(deadline: .now() + .seconds(timeoutSeconds))
                timer.setEventHandler {
                    let targetPID = state.markTimedOut()
                    if targetPID > 0 { Darwin.killpg(targetPID, SIGKILL) }
                }
                timer.resume()
                if alreadyCancelled { Darwin.killpg(childPID, SIGKILL) }
            }
        } onCancel: {
            let targetPID = state.markCancelled()
            if targetPID > 0 { Darwin.killpg(targetPID, SIGKILL) }
        }
    }
}
