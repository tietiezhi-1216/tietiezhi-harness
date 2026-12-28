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
        context.coordinator.installOutsideClickMonitor()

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

    static func dismantleNSView(_ nsView: NSTextField, coordinator: Coordinator) {
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var onCommit: @MainActor (String) -> Void
        var onCancel: @MainActor () -> Void
        weak var textField: NSTextField?
        private var didFinish = false
        private var mouseMonitor: Any?
        private var resignKeyObserver: NSObjectProtocol?

        init(
            onCommit: @escaping @MainActor (String) -> Void,
            onCancel: @escaping @MainActor () -> Void
        ) {
            self.onCommit = onCommit
            self.onCancel = onCancel
        }

        func installOutsideClickMonitor() {
            teardown()

            mouseMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
            ) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self,
                          !self.didFinish,
                          let field = self.textField,
                          let fieldWindow = field.window else {
                        return
                    }
                    if event.window !== fieldWindow {
                        self.commitFromOutsideEvent(field)
                        return
                    }
                    let pt = field.convert(event.locationInWindow, from: nil)
                    if !field.bounds.insetBy(dx: -14, dy: -8).contains(pt) {
                        self.commitFromOutsideEvent(field)
                    }
                }
                return event
            }

            resignKeyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let resignedWindowID = (notification.object as? AnyObject).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self,
                          !self.didFinish,
                          let field = self.textField,
                          let fieldWindow = field.window,
                          resignedWindowID == ObjectIdentifier(fieldWindow) else {
                        return
                    }
                    self.commitFromOutsideEvent(field)
                }
            }
        }

        func teardown() {
            if let mouseMonitor {
                NSEvent.removeMonitor(mouseMonitor)
                self.mouseMonitor = nil
            }
            if let resignKeyObserver {
                NotificationCenter.default.removeObserver(resignKeyObserver)
                self.resignKeyObserver = nil
            }
        }

        private func commitFromOutsideEvent(_ field: NSTextField) {
            guard !didFinish else { return }
            // Resign first responder first so AppKit flushes any active IME marked text
            // into `field.stringValue` (usually firing `controlTextDidEndEditing` synchronously).
            if let window = field.window,
               window.firstResponder === field.currentEditor() || window.firstResponder === field {
                window.makeFirstResponder(nil)
            }
            if !didFinish {
                finishCommit(from: field)
            }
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
            teardown()
            let value = control.stringValue
            onCommit(value)
        }

        private func finishCancel() {
            guard !didFinish else { return }
            didFinish = true
            teardown()
            onCancel()
        }
    }
}
