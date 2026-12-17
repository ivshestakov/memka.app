import AppKit
import MemkaCore

/// Окошко ввода: поле и подсказка разбора. Список и «Сегодня» — отдельные окошки под ним.
final class CapturePanel: GlassPanel {
    static let size = NSSize(width: 560, height: 82)
    /// ⌘-сочетание, которое относится к списку; true — обработано.
    var onListKey: ((NSEvent) -> Bool)?
    /// Прокрутка; true — не пускать дальше.
    var onScroll: ((NSEvent) -> Bool)?
    let field = NSTextField()
    /// Подсказка разбора под полем: «→ Маша · пт 18 дек · комментарий: …».
    let hint = NSTextField(labelWithString: "")

    init(clearGlass: Bool, veil: CGFloat) {
        super.init(size: Self.size, clearGlass: clearGlass, veil: veil)
        isFloatingPanel = true
        let bounds = content.bounds
        field.frame = NSRect(x: 18, y: 38, width: bounds.width - 36, height: 28)
        field.autoresizingMask = [.width]
        field.font = .systemFont(ofSize: 18)
        field.placeholderAttributedString = NSAttributedString(string: L("Что кому напомнить…"), attributes: [
            .font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor(white: 0, alpha: 0.5),
        ])
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        content.addSubview(field)
        hint.frame = NSRect(x: 20, y: 12, width: bounds.width - 40, height: 18)
        hint.autoresizingMask = [.width]
        hint.font = .systemFont(ofSize: 13)
        hint.textColor = NSColor(white: 0, alpha: 0.7)   // secondaryLabel на тёмном фоне был почти не виден
        hint.lineBreakMode = .byTruncatingTail
        content.addSubview(hint)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, onScroll?(event) == true { return }
        super.sendEvent(event)
    }

    override var canBecomeKey: Bool { true }

    /// ⌘V — вставка, даже если вместе с ним физически зажаты ⌃/⌥ (диктовка вставляет текст,
    /// пока пользователь держит хоткей; стандартное меню ⌃⌥⌘V не принимает).
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 9 /* физическая V при любой раскладке */, mods.contains(.command),
           let editor = field.currentEditor() {
            editor.paste(nil)
            return true
        }
        if mods.contains(.command), onListKey?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// По центру экрана с курсором, на четверти высоты сверху.
    func placeOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let vf = screen?.visibleFrame else { return }
        setFrameOrigin(NSPoint(x: vf.midX - frame.width / 2, y: vf.maxY - vf.height * 0.25))
    }
}
