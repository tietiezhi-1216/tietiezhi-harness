import Foundation

public enum MarkdownTableAlignment: Sendable, Equatable {
    case leading
    case center
    case trailing
}

public struct MarkdownListItem: Sendable, Equatable {
    public let marker: String
    public let indentLevel: Int
    public let isChecked: Bool?
    public let text: String

    public init(marker: String, indentLevel: Int, isChecked: Bool? = nil, text: String) {
        self.marker = marker
        self.indentLevel = indentLevel
        self.isChecked = isChecked
        self.text = text
    }
}

public enum MarkdownBlock: Sendable, Equatable {
    case paragraph(String)
    case heading(level: Int, text: String)
    case list(ordered: Bool, items: [MarkdownListItem])
    case blockquote(String)
    case table(headers: [String], alignments: [MarkdownTableAlignment], rows: [[String]])
    case code(language: String, code: String)
    case divider
}

/// Pure-Swift GitHub Flavored Markdown block parser with zero WebView overhead.
/// Supports headings (h1-h6), GFM pipe tables, fenced code blocks (``` / ~~~),
/// nested ordered/unordered/task lists, multi-line blockquotes, and horizontal rules.
public enum MarkdownBlockParser {
    public static func parse(_ text: String) -> [MarkdownBlock] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var blocks: [MarkdownBlock] = []
        var paragraphBuffer: [String] = []
        var quoteBuffer: [String] = []
        var listBuffer: (ordered: Bool, items: [MarkdownListItem])?

        var inCode = false
        var codeFenceChar: Character = "`"
        var codeFenceLen = 3
        var codeLang = ""
        var codeBuffer: [String] = []

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(joined))
            }
            paragraphBuffer.removeAll()
        }

        func flushQuote() {
            guard !quoteBuffer.isEmpty else { return }
            let joined = quoteBuffer.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.blockquote(joined))
            }
            quoteBuffer.removeAll()
        }

        func flushList() {
            guard let current = listBuffer, !current.items.isEmpty else {
                listBuffer = nil
                return
            }
            blocks.append(.list(ordered: current.ordered, items: current.items))
            listBuffer = nil
        }

        func flushAllOpenBlocks() {
            flushParagraph()
            flushQuote()
            flushList()
        }

        var idx = 0
        while idx < lines.count {
            let line = lines[idx]

            // 1. Inside fenced code block
            if inCode {
                if isClosingFence(line, char: codeFenceChar, minLength: codeFenceLen) {
                    blocks.append(.code(language: codeLang, code: codeBuffer.joined(separator: "\n")))
                    codeBuffer.removeAll()
                    codeLang = ""
                    inCode = false
                } else {
                    codeBuffer.append(line)
                }
                idx += 1
                continue
            }

            // 2. Opening fenced code block (``` or ~~~)
            if let fence = parseOpeningFence(line) {
                flushAllOpenBlocks()
                inCode = true
                codeFenceChar = fence.char
                codeFenceLen = fence.length
                codeLang = fence.language
                idx += 1
                continue
            }

            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // 3. Blank line
            if trimmed.isEmpty {
                flushAllOpenBlocks()
                idx += 1
                continue
            }

            // 4. GFM Pipe Table (header row + delimiter row)
            if idx + 1 < lines.count,
               line.contains("|"),
               let alignments = parseTableDelimiterRow(lines[idx + 1]) {
                let headers = splitTableRow(line)
                if !headers.isEmpty && headers.count == alignments.count {
                    flushAllOpenBlocks()
                    var rows: [[String]] = []
                    idx += 2
                    while idx < lines.count {
                        let rowLine = lines[idx]
                        let rowTrimmed = rowLine.trimmingCharacters(in: .whitespaces)
                        if rowTrimmed.isEmpty || !rowLine.contains("|") {
                            break
                        }
                        if parseOpeningFence(rowLine) != nil
                            || parseHeading(rowTrimmed) != nil
                            || isHorizontalRule(rowTrimmed)
                            || rowTrimmed.hasPrefix(">") {
                            break
                        }
                        var cells = splitTableRow(rowLine)
                        if cells.count < headers.count {
                            cells.append(contentsOf: Array(repeating: "", count: headers.count - cells.count))
                        } else if cells.count > headers.count {
                            cells = Array(cells.prefix(headers.count))
                        }
                        rows.append(cells)
                        idx += 1
                    }
                    blocks.append(.table(headers: headers, alignments: alignments, rows: rows))
                    continue
                }
            }

            // 5. Headings (# through ######)
            if let heading = parseHeading(trimmed) {
                flushAllOpenBlocks()
                blocks.append(.heading(level: heading.level, text: heading.text))
                idx += 1
                continue
            }

            // 6. Horizontal rule (---, ***, ___)
            if isHorizontalRule(trimmed) {
                flushAllOpenBlocks()
                blocks.append(.divider)
                idx += 1
                continue
            }

            // 7. Blockquote (> ...)
            if trimmed.hasPrefix(">") {
                flushParagraph()
                flushList()
                var after = String(trimmed.dropFirst())
                if after.hasPrefix(" ") { after.removeFirst() }
                quoteBuffer.append(after)
                idx += 1
                continue
            } else {
                flushQuote()
            }

            // 8. Lists (ordered, unordered, nested, task lists)
            if let parsed = parseListItem(line) {
                flushParagraph()
                if var current = listBuffer {
                    if parsed.item.indentLevel > 0 || current.ordered == parsed.ordered {
                        current.items.append(parsed.item)
                        listBuffer = current
                    } else {
                        flushList()
                        listBuffer = (ordered: parsed.ordered, items: [parsed.item])
                    }
                } else {
                    listBuffer = (ordered: parsed.ordered, items: [parsed.item])
                }
                idx += 1
                continue
            } else {
                flushList()
            }

            // 9. Paragraph text
            paragraphBuffer.append(line)
            idx += 1
        }

        if inCode {
            blocks.append(.code(language: codeLang, code: codeBuffer.joined(separator: "\n")))
        } else {
            flushAllOpenBlocks()
        }

        return blocks
    }

    // MARK: - Helpers

    private static func parseOpeningFence(_ line: String) -> (char: Character, length: Int, language: String)? {
        var leadingSpaces = 0
        var idx = line.startIndex
        while idx < line.endIndex && line[idx] == " " {
            leadingSpaces += 1
            idx = line.index(after: idx)
        }
        guard leadingSpaces <= 3, idx < line.endIndex else { return nil }
        let fenceChar = line[idx]
        guard fenceChar == "`" || fenceChar == "~" else { return nil }

        var count = 0
        while idx < line.endIndex && line[idx] == fenceChar {
            count += 1
            idx = line.index(after: idx)
        }
        guard count >= 3 else { return nil }

        let info = String(line[idx...]).trimmingCharacters(in: .whitespaces)
        if fenceChar == "`" && info.contains("`") {
            return nil
        }
        let lang = info.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
        return (fenceChar, count, lang)
    }

    private static func isClosingFence(_ line: String, char: Character, minLength: Int) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= minLength else { return false }
        return trimmed.allSatisfy { $0 == char }
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        var level = 0
        var idx = trimmed.startIndex
        while idx < trimmed.endIndex && trimmed[idx] == "#" && level < 6 {
            level += 1
            idx = trimmed.index(after: idx)
        }
        guard level >= 1, idx < trimmed.endIndex, trimmed[idx] == " " else { return nil }
        var title = String(trimmed[trimmed.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
        while title.hasSuffix("#") {
            let withoutHash = title.dropLast()
            if withoutHash.last == " " || withoutHash.last == "#" {
                title = String(withoutHash).trimmingCharacters(in: .whitespaces)
            } else {
                break
            }
        }
        guard !title.isEmpty else { return nil }
        return (level, title)
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let stripped = trimmed.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3, let first = stripped.first,
              first == "-" || first == "*" || first == "_" else {
            return false
        }
        return stripped.allSatisfy { $0 == first }
    }

    private static func parseTableDelimiterRow(_ line: String) -> [MarkdownTableAlignment]? {
        guard line.contains("|") else { return nil }
        let cells = splitTableRow(line)
        guard !cells.isEmpty else { return nil }
        let minDashes = cells.count == 1 ? 3 : 1
        var alignments: [MarkdownTableAlignment] = []
        alignments.reserveCapacity(cells.count)

        for rawCell in cells {
            let cell = rawCell.trimmingCharacters(in: .whitespaces)
            guard !cell.isEmpty else { return nil }
            let startsColon = cell.hasPrefix(":")
            let endsColon = cell.hasSuffix(":")
            var middle = cell[...]
            if startsColon { middle = middle.dropFirst() }
            if endsColon && !middle.isEmpty { middle = middle.dropLast() }
            guard middle.count >= minDashes, middle.allSatisfy({ $0 == "-" }) else {
                return nil
            }
            if startsColon && endsColon {
                alignments.append(.center)
            } else if endsColon {
                alignments.append(.trailing)
            } else {
                alignments.append(.leading)
            }
        }
        return alignments
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") {
            text.removeFirst()
        }
        if text.hasSuffix("|") {
            // Only strip trailing pipe if it is NOT escaped (\|)
            var slashCount = 0
            var scan = text.index(before: text.endIndex)
            while scan > text.startIndex {
                let prev = text.index(before: scan)
                if text[prev] == "\\" {
                    slashCount += 1
                    scan = prev
                } else {
                    break
                }
            }
            if slashCount % 2 == 0 {
                text.removeLast()
            }
        }

        var cells: [String] = []
        var current = ""
        var idx = text.startIndex
        while idx < text.endIndex {
            let ch = text[idx]
            if ch == "\\" {
                let next = text.index(after: idx)
                if next < text.endIndex && text[next] == "|" {
                    current.append("|")
                    idx = text.index(after: next)
                    continue
                }
            }
            if ch == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current.removeAll(keepingCapacity: true)
            } else {
                current.append(ch)
            }
            idx = text.index(after: idx)
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    private static func parseListItem(_ line: String) -> (ordered: Bool, item: MarkdownListItem)? {
        var leadingSpaces = 0
        var idx = line.startIndex
        while idx < line.endIndex {
            let ch = line[idx]
            if ch == " " {
                leadingSpaces += 1
            } else if ch == "\t" {
                leadingSpaces += 2
            } else {
                break
            }
            idx = line.index(after: idx)
        }
        guard idx < line.endIndex else { return nil }
        let indentLevel = leadingSpaces / 2
        let remainder = line[idx...]

        // Unordered list: -, *, + followed by space
        if let first = remainder.first,
           (first == "-" || first == "*" || first == "+") {
            let afterMarker = remainder.index(after: remainder.startIndex)
            if afterMarker < remainder.endIndex && remainder[afterMarker] == " " {
                let rawContent = String(remainder[remainder.index(after: afterMarker)...])
                if rawContent.hasPrefix("[ ] ") {
                    return (
                        ordered: false,
                        item: MarkdownListItem(
                            marker: String(first),
                            indentLevel: indentLevel,
                            isChecked: false,
                            text: String(rawContent.dropFirst(4))
                        )
                    )
                }
                if rawContent.hasPrefix("[x] ") || rawContent.hasPrefix("[X] ") {
                    return (
                        ordered: false,
                        item: MarkdownListItem(
                            marker: String(first),
                            indentLevel: indentLevel,
                            isChecked: true,
                            text: String(rawContent.dropFirst(4))
                        )
                    )
                }
                return (
                    ordered: false,
                    item: MarkdownListItem(
                        marker: String(first),
                        indentLevel: indentLevel,
                        isChecked: nil,
                        text: rawContent
                    )
                )
            }
        }

        // Ordered list: digits followed by ". " or ") "
        var digitEnd = remainder.startIndex
        while digitEnd < remainder.endIndex && remainder[digitEnd].isASCII && remainder[digitEnd].isNumber {
            digitEnd = remainder.index(after: digitEnd)
        }
        if digitEnd > remainder.startIndex && digitEnd < remainder.endIndex {
            let punct = remainder[digitEnd]
            if punct == "." || punct == ")" {
                let afterPunct = remainder.index(after: digitEnd)
                if afterPunct < remainder.endIndex && remainder[afterPunct] == " " {
                    let numberStr = String(remainder[remainder.startIndex..<digitEnd])
                    let content = String(remainder[remainder.index(after: afterPunct)...])
                    return (
                        ordered: true,
                        item: MarkdownListItem(
                            marker: "\(numberStr).",
                            indentLevel: indentLevel,
                            isChecked: nil,
                            text: content
                        )
                    )
                }
            }
        }

        return nil
    }
}
