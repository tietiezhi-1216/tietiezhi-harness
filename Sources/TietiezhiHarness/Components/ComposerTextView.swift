import AppKit
import SwiftUI

/// Native AppKit multiline composer input:
/// - Draws placeholder directly at `textContainerOrigin` using the exact same font & paragraph metrics as live text,
///   so the blinking insertion caret is 100% pixel-aligned with the placeholder.
/// - Disables vertical scrollbar completely while content fits within `maxHeight` (eliminating macOS's always-visible
///   preset scrollbar thumb on empty or short messages).
/// - Smoothly auto-grows from `minHeight` up to `maxHeight`, defaults to `Enter` submit and `Shift+Enter` newline (configurable in Settings).
struct ComposerTextView: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    @Binding var measuredHeight: CGFloat
    var minHeight: CGFloat = 24
    var maxHeight: CGFloat = 140
    var sendWithPlainEnter: Bool = true
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay

        let textView = PlaceholderTextView()
        textView.delegate = context.coordinator
        textView.placeholderText = placeholder
        textView.sendWithPlainEnter = sendWithPlainEnter
        textView.onSubmit = { context.coordinator.parent.onSubmit() }

        let font = NSFont.systemFont(ofSize: 13.5)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3.5

        textView.font = font
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
        textView.textColor = .labelColor
        textView.insertionPointColor = .labelColor
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: scrollView.contentSize.width,
            height: CGFloat.greatestFiniteMagnitude
        )

        textView.string = text
        scrollView.documentView = textView

        context.coordinator.scrollView = scrollView
        context.coordinator.textView = textView
        context.coordinator.recalculateHeight()

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        if textView.placeholderText != placeholder {
            textView.placeholderText = placeholder
            textView.needsDisplay = true
        }
        textView.sendWithPlainEnter = sendWithPlainEnter
        if textView.string != text {
            textView.string = text
            textView.needsDisplay = true
            context.coordinator.recalculateHeight()
        }
        // Keep text color synced with Dark/Light appearance
        textView.textColor = .labelColor
        textView.insertionPointColor = .labelColor
        if var attrs = textView.typingAttributes as [NSAttributedString.Key: Any]? {
            attrs[.foregroundColor] = NSColor.labelColor
            textView.typingAttributes = attrs
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerTextView
        weak var scrollView: NSScrollView?
        weak var textView: PlaceholderTextView?

        init(_ parent: ComposerTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            let updated = textView.string
            if parent.text != updated {
                parent.text = updated
            }
            textView.needsDisplay = true
            recalculateHeight()
        }

        func recalculateHeight() {
            guard let textView, let scrollView,
                  let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer else { return }

            let availableWidth = scrollView.contentSize.width
            if availableWidth > 0, textContainer.containerSize.width != availableWidth {
                textContainer.containerSize = NSSize(width: availableWidth, height: .greatestFiniteMagnitude)
            }

            layoutManager.ensureLayout(for: textContainer)
            let usedRect = layoutManager.usedRect(for: textContainer)
            let rawHeight = ceil(usedRect.height + textView.textContainerInset.height * 2)
            let clamped = min(parent.maxHeight, max(parent.minHeight, rawHeight))
            let needsVerticalScroll = rawHeight > parent.maxHeight + 1

            if scrollView.hasVerticalScroller != needsVerticalScroll {
                scrollView.hasVerticalScroller = needsVerticalScroll
            }
            if abs(parent.measuredHeight - clamped) >= 1 {
                DispatchQueue.main.async { [weak self] in
                    self?.parent.measuredHeight = clamped
                }
            }
        }
    }
}

final class PlaceholderTextView: NSTextView {
    var placeholderText: String = ""
    var sendWithPlainEnter: Bool = true
    var onSubmit: (() -> Void)?

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholderText.isEmpty else { return }

        let font = self.font ?? NSFont.systemFont(ofSize: 13.5)
        let paragraph = self.defaultParagraphStyle ?? NSParagraphStyle.default
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.tertiaryLabelColor,
            .paragraphStyle: paragraph,
        ]
        let origin = textContainerOrigin
        let drawRect = NSRect(
            x: origin.x + (textContainer?.lineFragmentPadding ?? 0),
            y: origin.y,
            width: max(0, bounds.width - origin.x * 2),
            height: max(0, bounds.height - origin.y * 2)
        )
        (placeholderText as NSString).draw(in: drawRect, withAttributes: attrs)
    }

    override func keyDown(with event: NSEvent) {
        let isReturnKey = (event.keyCode == 36 || event.keyCode == 76)
        if isReturnKey && !hasMarkedText() {
            let mods = event.modifierFlags.intersection([.shift, .command, .option, .control])
            if sendWithPlainEnter {
                if mods.isEmpty {
                    onSubmit?()
                    return
                }
                if mods == .shift || mods == .option || mods == .control {
                    insertNewlineIgnoringFieldEditor(nil)
                    return
                }
            } else if mods.contains(.command) {
                onSubmit?()
                return
            }
        }
        super.keyDown(with: event)
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        textColor = .labelColor
        insertionPointColor = .labelColor
        needsDisplay = true
    }
}
