import AppKit
import SwiftUI

/// Lightweight native Markdown block renderer for assistant prose and fenced code blocks.
/// Zero WebView overhead; supports headings, lists, blockquotes, inline styles, and copyable code blocks.
public struct MarkdownContentView: View {
    public let markdown: String

    public init(markdown: String) {
        self.markdown = markdown
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(Self.parseBlocks(markdown).enumerated()), id: \.offset) { _, block in
                switch block {
                case .code(let language, let code):
                    CodeBlockCard(language: language, code: code)
                case .heading(let level, let text):
                    inlineMarkdownText(text)
                        .font(headingFont(level: level))
                        .foregroundStyle(.primary)
                        .padding(.top, level == 1 ? 6 : 3)
                case .blockquote(let text):
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(HarnessTheme.mintAccent.opacity(0.65))
                            .frame(width: 2.5)
                        inlineMarkdownText(text)
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                case .bullet(let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        inlineMarkdownText(text)
                            .font(.system(size: 13.5))
                            .lineSpacing(4)
                    }
                    .padding(.leading, 4)
                case .divider:
                    Divider().overlay(HarnessTheme.hairlineBorder)
                case .paragraph(let text):
                    inlineMarkdownText(text)
                        .font(.system(size: 13.5))
                        .lineSpacing(4.5)
                        .foregroundStyle(.primary)
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headingFont(level: Int) -> Font {
        switch level {
        case 1: return .system(size: 18, weight: .semibold)
        case 2: return .system(size: 15.5, weight: .semibold)
        default: return .system(size: 14, weight: .semibold)
        }
    }

    private func inlineMarkdownText(_ raw: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attr = try? AttributedString(markdown: raw, options: options) {
            return Text(attr)
        }
        return Text(raw)
    }

    // MARK: - Block Parser

    enum Block {
        case paragraph(String)
        case heading(Int, String)
        case bullet(String)
        case blockquote(String)
        case code(language: String, code: String)
        case divider
    }

    static func parseBlocks(_ text: String) -> [Block] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [Block] = []
        var paragraphBuffer: [String] = []
        var inCode = false
        var codeLang = ""
        var codeBuffer: [String] = []

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(joined))
            }
            paragraphBuffer.removeAll()
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCode {
                    blocks.append(.code(language: codeLang, code: codeBuffer.joined(separator: "\n")))
                    codeBuffer.removeAll()
                    codeLang = ""
                    inCode = false
                } else {
                    flushParagraph()
                    inCode = true
                    codeLang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
                continue
            }

            if inCode {
                codeBuffer.append(line)
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                blocks.append(.divider)
                continue
            }

            if trimmed.hasPrefix("### ") {
                flushParagraph()
                blocks.append(.heading(3, String(trimmed.dropFirst(4))))
                continue
            }
            if trimmed.hasPrefix("## ") {
                flushParagraph()
                blocks.append(.heading(2, String(trimmed.dropFirst(3))))
                continue
            }
            if trimmed.hasPrefix("# ") {
                flushParagraph()
                blocks.append(.heading(1, String(trimmed.dropFirst(2))))
                continue
            }
            if trimmed.hasPrefix("> ") {
                flushParagraph()
                blocks.append(.blockquote(String(trimmed.dropFirst(2))))
                continue
            }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                flushParagraph()
                blocks.append(.bullet(String(trimmed.dropFirst(2))))
                continue
            }

            paragraphBuffer.append(line)
        }

        if inCode {
            blocks.append(.code(language: codeLang, code: codeBuffer.joined(separator: "\n")))
        } else {
            flushParagraph()
        }

        return blocks
    }
}

private struct CodeBlockCard: View {
    let language: String
    let code: String
    @StateObject private var copied = LocalState(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied.value = true
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied.value = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied.value ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5))
                        Text(copied.value ? "已复制" : "复制")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(copied.value ? HarnessTheme.statusSuccess : .secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(HarnessTheme.secondarySurface.opacity(0.65))

            Divider().overlay(HarnessTheme.hairlineBorder)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineSpacing(3.5)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(HarnessTheme.codeBlockBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
