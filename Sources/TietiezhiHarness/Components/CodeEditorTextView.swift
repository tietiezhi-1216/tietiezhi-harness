import AppKit
import SwiftUI

/// Opaque native AppKit code editor (`NSScrollView` + `NSTextView` + `NSRulerView` line-number gutter)
/// with live syntax highlighting, direct editing (`⌘S`), annotated-line gutter indicators,
/// selection snapshot tracking, and native context-menu Quote / Comment hooks.
struct CodeEditorTextView: NSViewRepresentable {
    @Binding var text: String
    let filePath: String
    let isDark: Bool
    var annotatedLines: Set<Int> = []
    var onSave: () -> Void
    var onSelectionChange: (@MainActor (EditorSelectionSnapshot?) -> Void)? = nil
    var onRequestQuote: (@MainActor (EditorSelectionSnapshot) -> Void)? = nil
    var onRequestComment: (@MainActor (EditorSelectionSnapshot) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = CodeEditorScrollView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = true
        scrollView.backgroundColor = editorBackgroundColor(isDark: isDark)
        scrollView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        scrollView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let textView = HighlightedNSTextView()
        textView.delegate = context.coordinator
        textView.onSave = { context.coordinator.parent.onSave() }
        textView.onBuildSelectionSnapshot = { [weak coordinator = context.coordinator] in
            coordinator?.currentSelectionSnapshot()
        }
        textView.onRequestQuote = { [weak coordinator = context.coordinator] snapshot in
            coordinator?.parent.onRequestQuote?(snapshot)
        }
        textView.onRequestComment = { [weak coordinator = context.coordinator] snapshot in
            coordinator?.parent.onRequestComment?(snapshot)
        }
        textView.drawsBackground = true
        textView.backgroundColor = editorBackgroundColor(isDark: isDark)
        textView.insertionPointColor = isDark ? NSColor(white: 0.94, alpha: 1.0) : NSColor.labelColor
        textView.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 10, height: 12)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 240, height: CGFloat.greatestFiniteMagnitude)

        textView.string = text
        scrollView.documentView = textView

        let ruler = CodeEditorLineNumberRulerView(scrollView: scrollView, textView: textView)
        ruler.isDark = isDark
        ruler.annotatedLines = annotatedLines
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        scrollView.contentView.postsBoundsChangedNotifications = true

        context.coordinator.scrollView = scrollView
        context.coordinator.textView = textView
        context.coordinator.rulerView = ruler
        context.coordinator.lastFilePath = filePath
        context.coordinator.lastIsDark = isDark
        context.coordinator.attachObservers(scrollView: scrollView, textView: textView)
        context.coordinator.applyHighlighting()
        ruler.needsDisplay = true
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        let bg = editorBackgroundColor(isDark: isDark)
        if scrollView.backgroundColor != bg {
            scrollView.backgroundColor = bg
            textView.backgroundColor = bg
            textView.insertionPointColor = isDark ? NSColor(white: 0.94, alpha: 1.0) : NSColor.labelColor
        }

        if let ruler = context.coordinator.rulerView {
            let needsRulerRedraw = ruler.isDark != isDark || ruler.annotatedLines != annotatedLines
            ruler.isDark = isDark
            ruler.annotatedLines = annotatedLines
            if needsRulerRedraw {
                ruler.needsDisplay = true
            }
        }

        let fileChanged = context.coordinator.lastFilePath != filePath
        let themeChanged = context.coordinator.lastIsDark != isDark

        if textView.string != text {
            let savedSelection = textView.selectedRange()
            textView.string = text
            context.coordinator.lastFilePath = filePath
            context.coordinator.lastIsDark = isDark
            context.coordinator.applyHighlighting()
            if !fileChanged {
                let clampedLoc = min(savedSelection.location, (text as NSString).length)
                textView.setSelectedRange(NSRange(location: clampedLoc, length: 0))
            }
            context.coordinator.rulerView?.needsDisplay = true
        } else if fileChanged || themeChanged {
            context.coordinator.lastFilePath = filePath
            context.coordinator.lastIsDark = isDark
            context.coordinator.applyHighlighting()
            context.coordinator.rulerView?.needsDisplay = true
        }
    }

    private func editorBackgroundColor(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(srgbRed: 0.055, green: 0.059, blue: 0.075, alpha: 1.0)
            : NSColor(srgbRed: 0.957, green: 0.965, blue: 0.976, alpha: 1.0)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeEditorTextView
        weak var scrollView: NSScrollView?
        weak var textView: HighlightedNSTextView?
        weak var rulerView: CodeEditorLineNumberRulerView?
        var lastFilePath = ""
        var lastIsDark = true
        private var isHighlighting = false
        nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

        init(_ parent: CodeEditorTextView) {
            self.parent = parent
        }

        deinit {
            for token in observers {
                NotificationCenter.default.removeObserver(token)
            }
        }

        func attachObservers(scrollView: NSScrollView, textView: NSTextView) {
            let center = NotificationCenter.default
            observers.append(center.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.rulerView?.needsDisplay = true
                }
            })
            observers.append(center.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: textView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.rulerView?.needsDisplay = true
                }
            })
        }

        func textDidChange(_ notification: Notification) {
            guard !isHighlighting, let textView else { return }
            let updated = textView.string
            if parent.text != updated {
                parent.text = updated
            }
            applyHighlighting()
            rulerView?.needsDisplay = true
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isHighlighting else { return }
            let snapshot = currentSelectionSnapshot()
            parent.onSelectionChange?(snapshot)
        }

        func currentSelectionSnapshot() -> EditorSelectionSnapshot? {
            guard let textView, let scrollView else { return nil }
            let range = textView.selectedRange()
            guard range.length > 0 else { return nil }
            let nsString = textView.string as NSString
            guard range.location + range.length <= nsString.length else { return nil }
            let selected = nsString.substring(with: range)
            guard !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

            let startLine = lineNumber(atUTF16Offset: range.location, in: nsString)
            let endOffset = max(range.location, range.location + range.length - 1)
            let endLine = lineNumber(atUTF16Offset: endOffset, in: nsString)

            var anchorY: CGFloat = 16
            if let layoutManager = textView.layoutManager, let container = textView.textContainer {
                let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
                rect.origin.x += textView.textContainerOrigin.x
                rect.origin.y += textView.textContainerOrigin.y
                let converted = textView.convert(rect, to: scrollView)
                anchorY = scrollView.isFlipped ? converted.minY : (scrollView.bounds.height - converted.maxY)
            }
            return EditorSelectionSnapshot(
                selectedText: selected,
                startLine: startLine,
                endLine: endLine,
                anchorY: anchorY
            )
        }

        private func lineNumber(atUTF16Offset offset: Int, in text: NSString) -> Int {
            let clamped = min(max(0, offset), text.length)
            var line = 1
            var idx = 0
            while idx < clamped {
                if text.character(at: idx) == 10 { // '\n'
                    line += 1
                }
                idx += 1
            }
            return line
        }

        func applyHighlighting() {
            guard !isHighlighting, let textView, let storage = textView.textStorage else { return }
            isHighlighting = true
            defer { isHighlighting = false }

            let savedRanges = textView.selectedRanges
            let font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
            SyntaxHighlighter.highlight(
                textStorage: storage,
                filePath: parent.filePath,
                font: font,
                isDark: parent.isDark
            )
            textView.selectedRanges = savedRanges
        }
    }
}

final class HighlightedNSTextView: NSTextView {
    var onSave: (() -> Void)?
    var onBuildSelectionSnapshot: (@MainActor () -> EditorSelectionSnapshot?)?
    var onRequestQuote: (@MainActor (EditorSelectionSnapshot) -> Void)?
    var onRequestComment: (@MainActor (EditorSelectionSnapshot) -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "s" {
            onSave?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let baseMenu = super.menu(for: event) ?? NSMenu()
        guard let snapshot = onBuildSelectionSnapshot?() else {
            return baseMenu
        }

        let quoteItem = NSMenuItem(
            title: "引用选中内容到对话 (\(snapshot.lineLabel))",
            action: #selector(handleQuoteSelection),
            keyEquivalent: ""
        )
        quoteItem.target = self
        quoteItem.image = NSImage(systemSymbolName: "quote.opening", accessibilityDescription: nil)

        let commentItem = NSMenuItem(
            title: "对选中内容添加评论…",
            action: #selector(handleCommentSelection),
            keyEquivalent: ""
        )
        commentItem.target = self
        commentItem.image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: nil)

        baseMenu.insertItem(.separator(), at: 0)
        baseMenu.insertItem(commentItem, at: 0)
        baseMenu.insertItem(quoteItem, at: 0)
        return baseMenu
    }

    @objc private func handleQuoteSelection() {
        if let snapshot = onBuildSelectionSnapshot?() {
            onRequestQuote?(snapshot)
        }
    }

    @objc private func handleCommentSelection() {
        if let snapshot = onBuildSelectionSnapshot?() {
            onRequestComment?(snapshot)
        }
    }
}

/// Synchronized monospace line-number gutter with subtle mint accent bars on annotated lines.
final class CodeEditorLineNumberRulerView: NSRulerView {
    weak var textView: NSTextView?
    var isDark: Bool = true
    var annotatedLines: Set<Int> = []

    init(scrollView: NSScrollView, textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 42
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        let bg = isDark
            ? NSColor(srgbRed: 0.055, green: 0.059, blue: 0.075, alpha: 1.0)
            : NSColor(srgbRed: 0.957, green: 0.965, blue: 0.976, alpha: 1.0)
        bg.setFill()
        rect.fill()

        guard let textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        let normalColor = isDark
            ? NSColor(white: 1.0, alpha: 0.30)
            : NSColor(srgbRed: 0.06, green: 0.09, blue: 0.16, alpha: 0.38)
        let accentColor = isDark
            ? NSColor(srgbRed: 0.31, green: 0.80, blue: 0.77, alpha: 0.95)
            : NSColor(srgbRed: 0.11, green: 0.64, blue: 0.59, alpha: 0.95)

        let visibleRect = scrollView?.contentView.bounds ?? textView.visibleRect
        let textInsetY = textView.textContainerOrigin.y
        let nsString = textView.string as NSString

        func drawLine(_ lineNum: Int, yTop: CGFloat, height: CGFloat) {
            let isAnnotated = annotatedLines.contains(lineNum)
            let label = "\(lineNum)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: isAnnotated ? accentColor : normalColor,
            ]
            let size = label.size(withAttributes: attrs)
            let drawY = yTop + (height - size.height) * 0.5
            let drawX = ruleThickness - size.width - 10
            label.draw(at: NSPoint(x: drawX, y: drawY), withAttributes: attrs)

            if isAnnotated {
                accentColor.setFill()
                NSRect(x: 2, y: yTop + 2, width: 2.5, height: max(8, height - 4)).fill()
            }
        }

        if nsString.length == 0 {
            let lineH = layoutManager.defaultLineHeight(for: textView.font ?? font)
            drawLine(1, yTop: textInsetY - visibleRect.minY, height: lineH)
            return
        }

        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let firstVisibleChar = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil).location

        var lineNumber = 1
        var scanIdx = 0
        while scanIdx < firstVisibleChar && scanIdx < nsString.length {
            if nsString.character(at: scanIdx) == 10 {
                lineNumber += 1
            }
            scanIdx += 1
        }

        var charIndex = firstVisibleChar
        let maxVisibleChar = NSMaxRange(layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil))

        while charIndex < nsString.length {
            let lineRange = nsString.lineRange(for: NSRange(location: charIndex, length: 0))
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineRange.location)
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil, withoutAdditionalLayout: true)
            let yTop = lineRect.minY + textInsetY - visibleRect.minY
            drawLine(lineNumber, yTop: yTop, height: lineRect.height)

            lineNumber += 1
            let nextIndex = NSMaxRange(lineRange)
            if nextIndex <= charIndex || nextIndex > maxVisibleChar {
                break
            }
            charIndex = nextIndex
        }

        // Handle trailing newline extra line
        if nsString.length > 0 && nsString.character(at: nsString.length - 1) == 10 {
            let extraRect = layoutManager.extraLineFragmentRect
            if extraRect.height > 0 {
                let yTop = extraRect.minY + textInsetY - visibleRect.minY
                if yTop >= rect.minY - 20 && yTop <= rect.maxY + 20 {
                    drawLine(lineNumber, yTop: yTop, height: extraRect.height)
                }
            }
        }
    }
}

/// Subclass preventing AppKit's `NSScrollView` from reporting a wide content-driven intrinsic width
/// and keeping `NSTextContainer` width locked to visible bounds.
private final class CodeEditorScrollView: NSScrollView {
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    override func layout() {
        super.layout()
        guard let textView = documentView as? NSTextView else { return }
        let visibleWidth = max(80, contentSize.width)
        if abs(textView.frame.width - visibleWidth) >= 0.5 {
            var f = textView.frame
            f.size.width = visibleWidth
            textView.frame = f
        }
        let containerWidth = max(60, visibleWidth - textView.textContainerInset.width * 2)
        if let container = textView.textContainer, abs(container.containerSize.width - containerWidth) >= 0.5 {
            container.containerSize = NSSize(width: containerWidth, height: .greatestFiniteMagnitude)
        }
    }
}
