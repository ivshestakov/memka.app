import AppKit
import SwiftUI

/// Поле ввода, которое отдаёт наружу ↑ ↓ Enter Esc (у SwiftUI TextField их забирает редактор поля).
struct CommandTextField: NSViewRepresentable {
    enum Command { case up, down, submit, cancel }
    @Binding var text: String
    let placeholder: String
    var search = false
    /// Забрать фокус при появлении (карточки выбора).
    var autofocus = false
    /// Меняется → забрать фокус (⌘F).
    var focusToken = 0
    let onCommand: (Command) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field: NSTextField = search ? NSSearchField() : NSTextField()
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        context.coordinator.focusToken = focusToken
        if autofocus {
            DispatchQueue.main.async {
                // Карточку могли открыть из «Сегодня»: клавиатура ещё у окошка ввода.
                if field.window?.isKeyWindow == false { field.window?.makeKey() }
                field.window?.makeFirstResponder(field)
            }
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        if field.isEnabled != context.environment.isEnabled { field.isEnabled = context.environment.isEnabled }
        if context.coordinator.focusToken != focusToken {
            context.coordinator.focusToken = focusToken
            DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: CommandTextField
        var focusToken = 0
        init(_ parent: CommandTextField) { self.parent = parent }

        func controlTextDidChange(_ n: Notification) {
            if let f = n.object as? NSTextField { parent.text = f.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): parent.onCommand(.up)
            case #selector(NSResponder.moveDown(_:)): parent.onCommand(.down)
            case #selector(NSResponder.insertNewline(_:)): parent.onCommand(.submit)
            case #selector(NSResponder.cancelOperation(_:)): parent.onCommand(.cancel)
            default: return false
            }
            return true
        }
    }
}
