import AppKit
import SwiftUI

/// Borderless native AppKit `NSTextField` for in-place sidebar title editing:
/// - Immediately acquires first responder and selects all existing text.
/// - Handles Chinese/Japanese IME composition natively (Return during IME confirms candidates, not rename).
/// - Return commits, Escape cancels without system beep, and focus loss commits cleanly once.
struct InlineRenameTextField: NSViewRepresentable {
    let initialText: String
    let fontSize: CGFloat
    let fontWeight: NSFont.Weight
    let onCommit: @MainActor (String) -> Void
    let onCancel: @MainActor () -> Void

    init(
        initialText: String,
        fontSize: CGFloat = 12.5,
        fontWeight: NSFont.Weight = .medium,
        onCommit: @escaping @MainActor (String) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.initialText = initialText
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.onCommit = onCommit
        self.onCancel = onCancel
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onCommit: onCommit, onCancel: onCancel)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: initialText)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: fontSize, weight: fontWeight)
        field.textColor = .labelColor
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.required, for: .vertical)
        context.coordinator.textField = field

        Task { @MainActor [weak field] in
            guard let field else { return }
            if field.window == nil {
                try? await Task.sleep(nanoseconds: 25_000_000)
            }
            guard let window = field.window else { return }
            if window.firstResponder !== field.currentEditor() {
                window.makeFirstResponder(field)
                field.currentEditor()?.selectAll(nil)
            }
        }
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.onCommit = onCommit
        context.coordinator.onCancel = onCancel
        nsView.font = .systemFont(ofSize: fontSize, weight: fontWeight)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var onCommit: @MainActor (String) -> Void
        var onCancel: @MainActor () -> Void
        weak var textField: NSTextField?
        private var didFinish = false

        init(
            onCommit: @escaping @MainActor (String) -> Void,
            onCancel: @escaping @MainActor () -> Void
        ) {
            self.onCommit = onCommit
            self.onCancel = onCancel
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                finishCommit(from: control)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                finishCancel()
                return true
            }
            return false
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard !didFinish, let control = obj.object as? NSControl else { return }
            finishCommit(from: control)
        }

        private func finishCommit(from control: NSControl) {
            guard !didFinish else { return }
            didFinish = true
            let value = control.stringValue
            onCommit(value)
        }

        private func finishCancel() {
            guard !didFinish else { return }
            didFinish = true
            onCancel()
        }
    }
}
