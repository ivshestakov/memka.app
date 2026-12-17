import AppKit

/// Невидимая подложка под окошком на всех экранах: пока окошко открыто, программы под ним не прокручиваются.
/// Прокрутку забирает локальный монитор `CaptureController`, клик — `onClick`.
final class ScrollShield {
    var onClick: (() -> Void)?
    private(set) var windows: [NSWindow] = []

    func show() {
        hide()
        windows = NSScreen.screens.map { screen in
            let w = ShieldPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            // Выше обычных окон, но ниже плавающих (оверлей диктовки), Dock и строки меню.
            w.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1)
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            w.hidesOnDeactivate = false
            w.isReleasedWhenClosed = false
            w.isOpaque = false
            w.hasShadow = false
            w.animationBehavior = .none
            // Совсем прозрачные места окна пропускают мышь насквозь; 1/255 глазу не видно.
            w.backgroundColor = NSColor(white: 0, alpha: 0.005)
            w.ignoresMouseEvents = false
            w.setAccessibilityElement(false)
            let view = ShieldView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.onClick = { [weak self] in self?.onClick?() }
            w.contentView = view
            w.setFrame(screen.frame, display: false)
            w.orderFrontRegardless()
            return w
        }
    }

    func hide() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }
}

/// Не забирает клавиатуру у окошка.
private final class ShieldPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class ShieldView: NSView {
    var onClick: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func rightMouseDown(with event: NSEvent) { onClick?() }
    override func otherMouseDown(with event: NSEvent) { onClick?() }
    override func scrollWheel(with event: NSEvent) {}
}
