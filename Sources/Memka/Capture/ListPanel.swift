import AppKit

/// Люди и заметки — под окошком ввода слева. Тот же дешборд, что и в отдельном окне, в компактном виде.
final class ListPanel: GlassPanel {
    static let size = NSSize(width: 560, height: 430)
    /// Клавиша вне текстовых полей или ⌘-сочетание; true — обработана.
    var onKey: ((NSEvent) -> Bool)?

    init(clearGlass: Bool, veil: CGFloat) { super.init(size: Self.size, clearGlass: clearGlass, veil: veil) }

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !event.modifierFlags.contains(.command), !(firstResponder is NSTextView), onKey?(event) == true { return }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.modifierFlags.contains(.command), onKey?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}
