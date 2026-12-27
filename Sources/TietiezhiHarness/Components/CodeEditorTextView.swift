import AppKit
import SwiftUI

/// Opaque native AppKit code editor (`NSScrollView` + `NSTextView`) with live syntax highlighting.
/// Using an opaque AppKit backing surface eliminates macOS 26 `.inspector` `NSGlassEffectView`
/// layer smearing/ghosting when resizing or switching sidebar projects.
struct CodeEditorTextView: NSViewRepresentable {
    @Binding var text: String
    let filePath: String
    let isDark: Bool
    var onSave: () -> Void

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
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 240, height: CGFloat.greatestFiniteMagnitude)

        textView.string = text
        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.lastFilePath = filePath
        context.coordinator.lastIsDark = isDark
        context.coordinator.applyHighlighting()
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
        } else if fileChanged || themeChanged {
            context.coordinator.lastFilePath = filePath
            context.coordinator.lastIsDark = isDark
            context.coordinator.applyHighlighting()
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
        weak var textView: HighlightedNSTextView?
        var lastFilePath = ""
        var lastIsDark = true
        private var isHighlighting = false

        init(_ parent: CodeEditorTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isHighlighting, let textView else { return }
            let updated = textView.string
            if parent.text != updated {
                parent.text = updated
            }
            applyHighlighting()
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

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "s" {
            onSave?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Subclass preventing AppKit's `NSScrollView` from reporting a wide content-driven intrinsic width
/// to SwiftUI's `.inspector` layout pass, and keeping `NSTextContainer` width locked to visible bounds.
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
