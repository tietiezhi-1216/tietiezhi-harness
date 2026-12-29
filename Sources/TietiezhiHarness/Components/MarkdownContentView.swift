import AppKit
import SwiftUI
import TietiezhiHarnessCore

/// Native high-performance GitHub Flavored Markdown renderer (zero WebView overhead).
/// Renders headings (h1-h6), GFM pipe tables, syntax-highlighted fenced code blocks,
/// ordered/unordered/nested/task lists, multi-line blockquotes, inline code badges, and links.
public struct MarkdownContentView: View, Equatable {
    public let markdown: String
    public let isStreaming: Bool
    public let inkFrontier: InkFrontierSnapshot
    @Environment(\.colorScheme) private var colorScheme

    public nonisolated static func == (lhs: MarkdownContentView, rhs: MarkdownContentView) -> Bool {
        lhs.markdown == rhs.markdown
            && lhs.isStreaming == rhs.isStreaming
            && lhs.inkFrontier == rhs.inkFrontier
    }

    public init(
        markdown: String,
        isStreaming: Bool = false,
        inkFrontier: InkFrontierSnapshot = .settled
    ) {
        self.markdown = markdown
        self.isStreaming = isStreaming
        self.inkFrontier = inkFrontier
    }

    public var body: some View {
        let blocks = isStreaming
            ? MarkdownBlockParser.parse(markdown)
            : MarkdownRenderCache.shared.blocks(for: markdown)
        let lastIndex = blocks.count - 1
        VStack(alignment: .leading, spacing: 11) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { idx, block in
                let isTail = isStreaming && idx == lastIndex
                let activeInk = isTail ? inkFrontier : .settled

                blockView(block: block, isStreamingTail: isTail, inkFrontier: activeInk)
                    .modifier(SubtleRiseAppearModifier(enabled: isStreaming, yOffset: 4, duration: 0.18))
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(
        block: MarkdownBlock,
        isStreamingTail: Bool,
        inkFrontier: InkFrontierSnapshot
    ) -> some View {
        switch block {
        case .code(let language, let code):
            CodeBlockCard(
                language: language,
                code: code,
                inkFrontier: inkFrontier
            )
        case .table(let headers, let alignments, let rows):
            MarkdownTableView(
                headers: headers,
                alignments: alignments,
                rows: rows,
                colorScheme: colorScheme
            )
        case .heading(let level, let text):
            Self.inlineMarkdownText(
                text,
                colorScheme: colorScheme,
                closeDangling: isStreamingTail,
                inkFrontier: inkFrontier,
                isSecondary: false
            )
            .font(headingFont(level: level))
            .padding(.top, level == 1 ? 8 : level == 2 ? 6 : 4)
        case .blockquote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(HarnessTheme.mintAccent.opacity(0.65))
                    .frame(width: 2.5)
                Self.inlineMarkdownText(
                    text,
                    colorScheme: colorScheme,
                    closeDangling: isStreamingTail,
                    inkFrontier: inkFrontier,
                    isSecondary: true
                )
                .font(.system(size: 13.5))
                .lineSpacing(4)
            }
            .padding(.vertical, 2)
        case .list(_, let items):
            MarkdownListView(
                items: items,
                colorScheme: colorScheme,
                isStreamingTail: isStreamingTail,
                inkFrontier: inkFrontier
            )
        case .divider:
            Divider().overlay(HarnessTheme.hairlineBorder)
        case .paragraph(let text):
            Self.inlineMarkdownText(
                text,
                colorScheme: colorScheme,
                closeDangling: isStreamingTail,
                inkFrontier: inkFrontier,
                isSecondary: false
            )
            .font(.system(size: 13.5))
            .lineSpacing(4.5)
        }
    }

    private func headingFont(level: Int) -> Font {
        switch level {
        case 1: return .system(size: 19, weight: .semibold)
        case 2: return .system(size: 16, weight: .semibold)
        case 3: return .system(size: 14.5, weight: .semibold)
        case 4: return .system(size: 13.5, weight: .semibold)
        case 5: return .system(size: 13, weight: .semibold)
        default: return .system(size: 12.5, weight: .semibold)
        }
    }

    static func concreteTextColor(isSecondary: Bool, colorScheme: ColorScheme) -> Color {
        if isSecondary {
            return colorScheme == .dark
                ? Color(red: 0.64, green: 0.66, blue: 0.71)
                : Color(red: 0.36, green: 0.39, blue: 0.44)
        }
        return colorScheme == .dark
            ? Color(red: 0.92, green: 0.93, blue: 0.95)
            : Color(red: 0.10, green: 0.11, blue: 0.13)
    }

    static func concreteMintAccent(colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.31, green: 0.80, blue: 0.77)
            : Color(red: 0.11, green: 0.64, blue: 0.59)
    }

    static func inlineMarkdownText(
        _ raw: String,
        colorScheme: ColorScheme,
        closeDangling: Bool = false,
        inkFrontier: InkFrontierSnapshot = .settled,
        isSecondary: Bool = false
    ) -> Text {
        Text(
            inlineMarkdownAttributedString(
                raw,
                colorScheme: colorScheme,
                closeDangling: closeDangling,
                inkFrontier: inkFrontier,
                isSecondary: isSecondary
            )
        )
    }

    @MainActor
    static func inlineMarkdownAttributedString(
        _ raw: String,
        colorScheme: ColorScheme,
        closeDangling: Bool = false,
        inkFrontier: InkFrontierSnapshot = .settled,
        isSecondary: Bool = false
    ) -> AttributedString {
        if !closeDangling && !inkFrontier.isActive {
            return MarkdownRenderCache.shared.inlineAttributedString(
                for: raw,
                colorScheme: colorScheme,
                isSecondary: isSecondary
            ) {
                buildInlineMarkdownAttributedString(
                    raw,
                    colorScheme: colorScheme,
                    closeDangling: false,
                    inkFrontier: .settled,
                    isSecondary: isSecondary
                )
            }
        }
        return buildInlineMarkdownAttributedString(
            raw,
            colorScheme: colorScheme,
            closeDangling: closeDangling,
            inkFrontier: inkFrontier,
            isSecondary: isSecondary
        )
    }

    private static func buildInlineMarkdownAttributedString(
        _ raw: String,
        colorScheme: ColorScheme,
        closeDangling: Bool,
        inkFrontier: InkFrontierSnapshot,
        isSecondary: Bool
    ) -> AttributedString {
        let source = closeDangling
            ? StreamingMarkdownSanitizer.closeDanglingInlineMarkdown(raw)
            : raw
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        var attr = (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)

        let resolvedBase = concreteTextColor(isSecondary: isSecondary, colorScheme: colorScheme)
        attr.foregroundColor = resolvedBase

        let codeBg = colorScheme == .dark
            ? Color.white.opacity(0.09)
            : Color.black.opacity(0.06)
        let codeFg = colorScheme == .dark
            ? Color(red: 0.68, green: 0.90, blue: 0.87)
            : Color(red: 0.05, green: 0.45, blue: 0.43)
        let linkFg = concreteMintAccent(colorScheme: colorScheme)

        for run in attr.runs {
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                attr[run.range].font = .system(size: 12.2, design: .monospaced)
                attr[run.range].backgroundColor = codeBg
                attr[run.range].foregroundColor = codeFg
            }
            if run.link != nil {
                attr[run.range].foregroundColor = linkFg
                attr[run.range].underlineStyle = .single
            }
        }

        if inkFrontier.isActive {
            applyInkFrontier(&attr, inkFrontier: inkFrontier, fallbackColor: resolvedBase)
        }
        return attr
    }

    static func applyInkFrontier(
        _ attr: inout AttributedString,
        inkFrontier: InkFrontierSnapshot,
        fallbackColor: Color
    ) {
        let alphas = inkFrontier.trailingAlphas
        guard !alphas.isEmpty else { return }
        let charIndices = Array(attr.characters.indices)
        let totalChars = charIndices.count
        guard totalChars > 0 else { return }

        let fadeCount = min(alphas.count, totalChars)
        let alphaOffset = alphas.count - fadeCount
        let startPos = totalChars - fadeCount

        for i in 0..<fadeCount {
            let charIdx = charIndices[startPos + i]
            let nextIdx = attr.characters.index(after: charIdx)
            let alpha = alphas[alphaOffset + i]
            guard alpha < 0.999 else { continue }
            let range = charIdx..<nextIdx
            let existingColor = attr[range].foregroundColor ?? fallbackColor
            attr[range].foregroundColor = existingColor.opacity(alpha)
            if let existingBg = attr[range].backgroundColor {
                attr[range].backgroundColor = existingBg.opacity(alpha)
            }
        }
    }
}

// MARK: - List Renderer (Ordered, Unordered, Nested, Task Lists)

private struct MarkdownListView: View {
    let items: [MarkdownListItem]
    let colorScheme: ColorScheme
    var isStreamingTail: Bool = false
    var inkFrontier: InkFrontierSnapshot = .settled

    var body: some View {
        let lastIndex = items.count - 1
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                let isTailItem = isStreamingTail && idx == lastIndex
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    if let checked = item.isChecked {
                        Image(systemName: checked ? "checkmark.square.fill" : "square")
                            .font(.system(size: 12.5))
                            .foregroundStyle(checked ? HarnessTheme.mintAccent : .secondary)
                            .frame(width: 16, alignment: .center)
                    } else if item.marker.hasSuffix(".") {
                        Text(item.marker)
                            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 18, alignment: .trailing)
                    } else {
                        Text(bulletGlyph(for: item.indentLevel))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 14, alignment: .center)
                    }

                    MarkdownContentView.inlineMarkdownText(
                        item.text,
                        colorScheme: colorScheme,
                        closeDangling: isTailItem,
                        inkFrontier: isTailItem ? inkFrontier : .settled,
                        isSecondary: false
                    )
                    .font(.system(size: 13.5))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, CGFloat(min(item.indentLevel, 4)) * 16 + 2)
                .modifier(SubtleRiseAppearModifier(enabled: isStreamingTail, yOffset: 3, duration: 0.16))
            }
        }
    }

    private func bulletGlyph(for indentLevel: Int) -> String {
        switch indentLevel % 3 {
        case 0: return "•"
        case 1: return "◦"
        default: return "▪"
        }
    }
}

// MARK: - Native GFM Table Renderer

private struct MarkdownTableView: View {
    let headers: [String]
    let alignments: [MarkdownTableAlignment]
    let rows: [[String]]
    let colorScheme: ColorScheme

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { col, header in
                        MarkdownContentView.inlineMarkdownText(header, colorScheme: colorScheme)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(textAlignment(for: col))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(
                                minWidth: 72,
                                maxWidth: 420,
                                alignment: cellAlignment(for: col)
                            )
                            .frame(maxHeight: .infinity, alignment: cellAlignment(for: col))
                            .background(HarnessTheme.subtleSurface)
                            .overlay(alignment: .leading) {
                                if col > 0 {
                                    Rectangle()
                                        .fill(HarnessTheme.hairlineBorder.opacity(0.75))
                                        .frame(width: 1)
                                }
                            }
                    }
                }

                if !rows.isEmpty {
                    Rectangle()
                        .fill(HarnessTheme.hairlineBorder)
                        .frame(height: 1)
                        .gridCellUnsizedAxes(.horizontal)
                }

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    if rowIdx > 0 {
                        Rectangle()
                            .fill(HarnessTheme.hairlineBorder.opacity(0.65))
                            .frame(height: 1)
                            .gridCellUnsizedAxes(.horizontal)
                    }

                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { col, cell in
                            MarkdownContentView.inlineMarkdownText(cell, colorScheme: colorScheme)
                                .font(.system(size: 12.5))
                                .lineSpacing(3.5)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(textAlignment(for: col))
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .frame(
                                    minWidth: 72,
                                    maxWidth: 420,
                                    alignment: cellAlignment(for: col)
                                )
                                .frame(maxHeight: .infinity, alignment: cellAlignment(for: col))
                                .background(
                                    rowIdx % 2 == 1
                                        ? HarnessTheme.subtleSurface.opacity(0.35)
                                        : Color.clear
                                )
                                .overlay(alignment: .leading) {
                                    if col > 0 {
                                        Rectangle()
                                            .fill(HarnessTheme.hairlineBorder.opacity(0.55))
                                            .frame(width: 1)
                                    }
                                }
                        }
                    }
                }
            }
            .background(HarnessTheme.codeBlockBackground.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(HarnessTheme.hairlineBorder, lineWidth: 1)
            )
        }
    }

    private func columnAlignment(for col: Int) -> MarkdownTableAlignment {
        col < alignments.count ? alignments[col] : .leading
    }

    private func cellAlignment(for col: Int) -> Alignment {
        switch columnAlignment(for: col) {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func textAlignment(for col: Int) -> TextAlignment {
        switch columnAlignment(for: col) {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

// MARK: - Syntax-Highlighted Fenced Code Block

private struct CodeBlockCard: View {
    let language: String
    let code: String
    var inkFrontier: InkFrontierSnapshot = .settled
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var copied = LocalState(false)

    private var highlightedCode: AttributedString {
        var attr = SyntaxHighlighter.highlightedAttributedString(
            code: code,
            language: language,
            fontSize: 12,
            isDark: colorScheme == .dark
        )
        if inkFrontier.isActive {
            let fallback = MarkdownContentView.concreteTextColor(isSecondary: false, colorScheme: colorScheme)
            MarkdownContentView.applyInkFrontier(&attr, inkFrontier: inkFrontier, fallbackColor: fallback)
        }
        return attr
    }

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
            .background(HarnessTheme.subtleSurface)

            Divider().overlay(HarnessTheme.hairlineBorder)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(highlightedCode)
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
