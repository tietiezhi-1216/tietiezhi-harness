import AppKit
import Foundation

/// Lightweight, zero-dependency syntax highlighter supporting JSON, Swift, JS/TS, Python, Shell, YAML, Markdown, and XML/HTML.
enum SyntaxHighlighter {
    struct Palette {
        let base: NSColor
        let key: NSColor
        let string: NSColor
        let number: NSColor
        let keyword: NSColor
        let comment: NSColor
        let punctuation: NSColor
        let typeName: NSColor

        static func forAppearance(isDark: Bool) -> Palette {
            if isDark {
                return Palette(
                    base: NSColor(srgbRed: 0.89, green: 0.91, blue: 0.94, alpha: 1.0),
                    key: NSColor(srgbRed: 0.45, green: 0.86, blue: 0.82, alpha: 1.0),        // Mint / Cyan for JSON keys
                    string: NSColor(srgbRed: 0.96, green: 0.76, blue: 0.49, alpha: 1.0),     // Warm Amber for strings
                    number: NSColor(srgbRed: 0.75, green: 0.88, blue: 0.56, alpha: 1.0),     // Soft Lime for numbers
                    keyword: NSColor(srgbRed: 0.78, green: 0.62, blue: 0.97, alpha: 1.0),    // Lavender for booleans/null/keywords
                    comment: NSColor(srgbRed: 0.50, green: 0.54, blue: 0.60, alpha: 1.0),    // Muted Slate for comments
                    punctuation: NSColor(srgbRed: 0.58, green: 0.62, blue: 0.68, alpha: 1.0),
                    typeName: NSColor(srgbRed: 0.48, green: 0.74, blue: 0.98, alpha: 1.0)    // Sky Blue for types/headings
                )
            } else {
                return Palette(
                    base: NSColor(srgbRed: 0.12, green: 0.14, blue: 0.17, alpha: 1.0),
                    key: NSColor(srgbRed: 0.04, green: 0.48, blue: 0.46, alpha: 1.0),
                    string: NSColor(srgbRed: 0.72, green: 0.28, blue: 0.08, alpha: 1.0),
                    number: NSColor(srgbRed: 0.14, green: 0.46, blue: 0.20, alpha: 1.0),
                    keyword: NSColor(srgbRed: 0.50, green: 0.18, blue: 0.72, alpha: 1.0),
                    comment: NSColor(srgbRed: 0.46, green: 0.50, blue: 0.56, alpha: 1.0),
                    punctuation: NSColor(srgbRed: 0.44, green: 0.48, blue: 0.54, alpha: 1.0),
                    typeName: NSColor(srgbRed: 0.12, green: 0.40, blue: 0.76, alpha: 1.0)
                )
            }
        }
    }

    static func languageDisplayName(for path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "json", "jsonc": return "JSON"
        case "swift": return "Swift"
        case "ts", "tsx": return "TypeScript"
        case "js", "jsx", "mjs": return "JavaScript"
        case "py": return "Python"
        case "sh", "zsh", "bash": return "Shell"
        case "yml", "yaml": return "YAML"
        case "md", "markdown": return "Markdown"
        case "plist", "xml": return "XML"
        case "html", "htm": return "HTML"
        case "css", "scss": return "CSS"
        case "toml": return "TOML"
        default: return "Text"
        }
    }

    /// Applies syntax color attributes directly onto an `NSTextStorage` inside an editing batch.
    static func highlight(
        textStorage: NSTextStorage,
        filePath: String,
        font: NSFont,
        isDark: Bool
    ) {
        let text = textStorage.string
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard fullRange.length > 0 else { return }

        let palette = Palette.forAppearance(isDark: isDark)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3.5

        textStorage.beginEditing()
        textStorage.setAttributes([
            .font: font,
            .foregroundColor: palette.base,
            .paragraphStyle: paragraph,
        ], range: fullRange)

        // Cap syntax regex pass for huge files (>200K chars) to preserve instant 120fps responsiveness
        guard fullRange.length <= 200_000 else {
            textStorage.endEditing()
            return
        }

        let ext = (filePath as NSString).pathExtension.lowercased()
        switch ext {
        case "json", "jsonc":
            highlightJSON(text: text, storage: textStorage, range: fullRange, palette: palette)
        case "md", "markdown":
            highlightMarkdown(text: text, storage: textStorage, range: fullRange, palette: palette)
        case "yml", "yaml":
            highlightYAML(text: text, storage: textStorage, range: fullRange, palette: palette)
        case "swift", "ts", "tsx", "js", "jsx", "mjs", "cjs", "py", "sh", "zsh", "bash", "css", "scss", "go", "rs", "c", "cpp", "h", "hpp", "java", "kt", "sql", "rb", "php":
            highlightCode(ext: ext, text: text, storage: textStorage, range: fullRange, palette: palette)
        case "xml", "plist", "html", "htm":
            highlightMarkup(text: text, storage: textStorage, range: fullRange, palette: palette)
        default:
            // Basic comment highlight for dotfiles like .viminfo, .gitconfig, etc.
            apply(pattern: "(?m)^\\s*#.*$", color: palette.comment, in: text, storage: textStorage, range: fullRange)
        }

        textStorage.endEditing()
    }

    private static func highlightJSON(text: String, storage: NSTextStorage, range: NSRange, palette: Palette) {
        // 1. Structural punctuation
        apply(pattern: "[\\{\\}\\[\\]:,]", color: palette.punctuation, in: text, storage: storage, range: range)
        // 2. Numbers
        apply(pattern: "(?<![\\w\"])-?(?:0|[1-9]\\d*)(?:\\.\\d+)?(?:[eE][+-]?\\d+)?(?![\\w\"])", color: palette.number, in: text, storage: storage, range: range)
        // 3. Booleans & null
        apply(pattern: "\\b(?:true|false|null)\\b", color: palette.keyword, in: text, storage: storage, range: range)
        // 4. All JSON string literals (values)
        apply(pattern: "\"(?:\\\\.|[^\"\\\\\\r\\n])*\"", color: palette.string, in: text, storage: storage, range: range)
        // 5. JSON object keys ("key":) override string color cleanly
        applyCapture(pattern: "(\"(?:\\\\.|[^\"\\\\\\r\\n])*\")\\s*:", group: 1, color: palette.key, in: text, storage: storage, range: range)
        // 6. Optional JSONC comments
        apply(pattern: "(?m)//.*$", color: palette.comment, in: text, storage: storage, range: range)
    }

    private static func highlightYAML(text: String, storage: NSTextStorage, range: NSRange, palette: Palette) {
        applyCapture(pattern: "(?m)^\\s*([A-Za-z0-9_.-]+)\\s*:", group: 1, color: palette.key, in: text, storage: storage, range: range)
        apply(pattern: "\"(?:\\\\.|[^\"\\\\])*\"|'(?:\\\\.|[^'\\\\])*'", color: palette.string, in: text, storage: storage, range: range)
        apply(pattern: "\\b(?:true|false|null|yes|no)\\b", color: palette.keyword, in: text, storage: storage, range: range)
        apply(pattern: "(?m)#.*$", color: palette.comment, in: text, storage: storage, range: range)
    }

    private static func highlightMarkdown(text: String, storage: NSTextStorage, range: NSRange, palette: Palette) {
        apply(pattern: "(?m)^#{1,6}\\s+.*$", color: palette.typeName, in: text, storage: storage, range: range)
        apply(pattern: "`[^`\\n]+`", color: palette.key, in: text, storage: storage, range: range)
        apply(pattern: "\\*\\*[^*\\n]+\\*\\*", color: palette.string, in: text, storage: storage, range: range)
        apply(pattern: "(?m)^>.*$", color: palette.comment, in: text, storage: storage, range: range)
    }

    private static func highlightMarkup(text: String, storage: NSTextStorage, range: NSRange, palette: Palette) {
        apply(pattern: "</?[A-Za-z0-9:_-]+|/?>", color: palette.typeName, in: text, storage: storage, range: range)
        apply(pattern: "\"[^\"]*\"", color: palette.string, in: text, storage: storage, range: range)
        apply(pattern: "(?s)<!--.*?-->", color: palette.comment, in: text, storage: storage, range: range)
    }

    private final class HighlightedCodeEntry: NSObject {
        let attributed: AttributedString
        init(_ attributed: AttributedString) { self.attributed = attributed }
    }

    private final class RegexStore: @unchecked Sendable {
        private let lock = NSLock()
        private var cache: [String: NSRegularExpression] = [:]

        func regex(for pattern: String) -> NSRegularExpression? {
            lock.lock()
            if let existing = cache[pattern] {
                lock.unlock()
                return existing
            }
            lock.unlock()

            guard let compiled = try? NSRegularExpression(pattern: pattern) else { return nil }
            lock.lock()
            cache[pattern] = compiled
            lock.unlock()
            return compiled
        }
    }

    private final class HighlightedCacheStore: @unchecked Sendable {
        let cache: NSCache<NSString, HighlightedCodeEntry> = {
            let c = NSCache<NSString, HighlightedCodeEntry>()
            c.countLimit = 256
            c.totalCostLimit = 8 * 1024 * 1024
            return c
        }()
    }

    private static let regexStore = RegexStore()
    private static let highlightedCache = HighlightedCacheStore()
    private static let maxCachedSnippetUTF8Bytes = 32_768

    /// Produces a syntax-highlighted SwiftUI `AttributedString` for fenced Markdown code blocks.
    static func highlightedAttributedString(
        code: String,
        language: String,
        fontSize: CGFloat = 12,
        isDark: Bool
    ) -> AttributedString {
        guard !code.isEmpty else { return AttributedString() }
        let ext = normalizedExtension(forLanguage: language)
        let byteCount = code.utf8.count
        let cacheKey: NSString? = byteCount <= maxCachedSnippetUTF8Bytes
            ? "\(ext)|\(isDark ? 1 : 0)|\(Int(fontSize * 10))|\(byteCount)|\(code)" as NSString
            : nil

        if let cacheKey, let cached = highlightedCache.cache.object(forKey: cacheKey) {
            return cached.attributed
        }

        let storage = NSTextStorage(string: code)
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        highlight(textStorage: storage, filePath: "snippet.\(ext)", font: font, isDark: isDark)
        let result = AttributedString(storage)

        if let cacheKey {
            highlightedCache.cache.setObject(
                HighlightedCodeEntry(result),
                forKey: cacheKey,
                cost: max(1, byteCount * 4)
            )
        }
        return result
    }

    private static func normalizedExtension(forLanguage raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "js", "javascript", "jsx", "node", "mjs", "cjs": return "js"
        case "ts", "tsx", "typescript": return "ts"
        case "py", "python", "python3": return "py"
        case "sh", "bash", "zsh", "shell", "console": return "sh"
        case "json", "jsonc", "json5": return "json"
        case "yml", "yaml": return "yaml"
        case "md", "markdown": return "md"
        case "html", "htm", "xml", "plist", "svg": return "html"
        case "swift": return "swift"
        case "css", "scss", "less": return "css"
        case "go", "golang": return "go"
        case "rust", "rs": return "rs"
        case "c", "h": return "c"
        case "cpp", "c++", "cc", "cxx", "hpp": return "cpp"
        case "java": return "java"
        case "kotlin", "kt": return "kt"
        case "sql", "sqlite", "postgres", "postgresql", "mysql": return "sql"
        case "rb", "ruby": return "rb"
        case "php": return "php"
        default: return "txt"
        }
    }

    private static func highlightCode(ext: String, text: String, storage: NSTextStorage, range: NSRange, palette: Palette) {
        let keywords: String
        switch ext {
        case "swift":
            keywords = "\\b(?:import|public|private|internal|fileprivate|open|struct|class|enum|actor|protocol|extension|func|var|let|return|if|else|guard|switch|case|default|for|while|in|try|catch|throw|throws|async|await|nil|true|false|self|Self|init|deinit|some|any|where|static|nonisolated|override|final|weak|typealias)\\b"
        case "py", "rb":
            keywords = "\\b(?:def|class|import|from|as|return|if|elif|else|for|while|in|try|except|finally|with|async|await|None|True|False|lambda|yield|pass|break|continue|raise|and|or|not|is|end|do|module|require)\\b"
        case "sh", "zsh", "bash":
            keywords = "\\b(?:if|then|else|elif|fi|for|do|done|while|case|esac|function|local|export|return|exit|set|unset|echo|true|false)\\b"
        case "sql":
            keywords = "(?i)\\b(?:SELECT|FROM|WHERE|INSERT|INTO|VALUES|UPDATE|SET|DELETE|CREATE|TABLE|ALTER|ADD|COLUMN|INDEX|JOIN|LEFT|RIGHT|INNER|ON|GROUP|BY|ORDER|ASC|DESC|LIMIT|OFFSET|AND|OR|NOT|NULL|AS|DISTINCT|CASE|WHEN|THEN|ELSE|END|PRIMARY|KEY|UNIQUE|DEFAULT|PRAGMA|BEGIN|COMMIT|ROLLBACK)\\b"
        case "go", "rs":
            keywords = "\\b(?:fn|func|package|import|use|pub|struct|enum|impl|trait|interface|type|let|mut|var|const|return|if|else|match|switch|case|for|while|loop|in|go|defer|async|await|nil|None|Some|Ok|Err|true|false|self|Self|where|mod)\\b"
        default:
            keywords = "\\b(?:import|export|from|const|let|var|function|return|if|else|switch|case|default|for|while|try|catch|finally|throw|async|await|class|interface|type|enum|extends|implements|new|null|undefined|true|false|this|super|public|private|readonly|require|module|exports)\\b"
        }

        apply(pattern: "\\b[A-Z][A-Za-z0-9_]*\\b", color: palette.typeName, in: text, storage: storage, range: range)
        apply(pattern: keywords, color: palette.keyword, in: text, storage: storage, range: range)
        apply(pattern: "(?<![\\w])\\d+(?:\\.\\d+)?(?![\\w])", color: palette.number, in: text, storage: storage, range: range)
        apply(pattern: "\"(?:\\\\.|[^\"\\\\\\r\\n])*\"|'(?:\\\\.|[^'\\\\\\r\\n])*'|`(?:\\\\.|[^`\\\\])*`", color: palette.string, in: text, storage: storage, range: range)
        if ext == "py" || ext == "sh" || ext == "zsh" || ext == "bash" || ext == "rb" {
            apply(pattern: "(?m)#.*$", color: palette.comment, in: text, storage: storage, range: range)
        } else if ext == "sql" {
            apply(pattern: "(?m)--.*$", color: palette.comment, in: text, storage: storage, range: range)
        } else {
            apply(pattern: "(?m)//.*$", color: palette.comment, in: text, storage: storage, range: range)
            apply(pattern: "(?s)/\\*.*?\\*/", color: palette.comment, in: text, storage: storage, range: range)
        }
    }

    private static func apply(pattern: String, color: NSColor, in text: String, storage: NSTextStorage, range: NSRange) {
        guard let regex = regexStore.regex(for: pattern) else { return }
        for match in regex.matches(in: text, range: range) {
            storage.addAttribute(.foregroundColor, value: color, range: match.range)
        }
    }

    private static func applyCapture(pattern: String, group: Int, color: NSColor, in text: String, storage: NSTextStorage, range: NSRange) {
        guard let regex = regexStore.regex(for: pattern) else { return }
        for match in regex.matches(in: text, range: range) where match.numberOfRanges > group {
            let r = match.range(at: group)
            if r.location != NSNotFound {
                storage.addAttribute(.foregroundColor, value: color, range: r)
            }
        }
    }
}
