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
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = true
        scrollView.backgroundColor = editorBackgroundColor(isDark: isDark)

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
        textView.textContainer?.containerSize = NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude)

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
