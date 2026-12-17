import AppKit
import SwiftUI

/// Стеклянное окошко без рамки поверх всех окон (и полноэкранных приложений). Приложение не активирует:
/// прежнее остаётся активным, поэтому после закрытия фокус возвращать не нужно.
class GlassPanel: NSPanel {
    /// Расстояние между окошками.
    static let gap: CGFloat = 12
    /// Сюда кладётся содержимое.
    let content = NSView()
    /// Белая пелена поверх стекла: без неё текст сливался и с тёмным, и со светлым фоном.
    var veil: CGFloat { didSet { applyVeil() } }

    init(size: NSSize, clearGlass: Bool, veil: CGFloat) {
        self.veil = veil
        let bounds = NSRect(origin: .zero, size: size)
        super.init(contentRect: bounds, styleMask: [.borderless, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        // Окошко всегда светлое, поэтому и текст всегда тёмный — при любой теме системы.
        appearance = NSAppearance(named: .aqua)
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        content.wantsLayer = true
        content.layer?.cornerRadius = 18
        content.layer?.masksToBounds = true
        contentView = Self.glass(around: content, clear: clearGlass)
        applyVeil()
    }

    override var canBecomeMain: Bool { false }

    /// Спискам нужно больше белого: мелкий текст на большой площади.
    static func listVeil(_ veil: CGFloat) -> CGFloat { min(1, veil + 0.15) }

    func fill(with view: NSView) {
        content.subviews.forEach { $0.removeFromSuperview() }
        view.frame = content.bounds
        view.autoresizingMask = [.width, .height]
        content.addSubview(view)
    }

    /// Появиться рядом с `parent` и закрываться вместе с ним.
    func show(with parent: NSWindow, animated: Bool = true) {
        parent.addChildWindow(self, ordered: .above)
        guard animated else { alphaValue = 1; return }
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { $0.duration = 0.22; animator().alphaValue = 1 }
    }

    func hide() {
        parent?.removeChildWindow(self)
        orderOut(nil)
    }

    private func applyVeil() { content.layer?.backgroundColor = NSColor(white: 1, alpha: veil).cgColor }

    private static func glass(around content: NSView, clear: Bool) -> NSView {
        if #available(macOS 26.0, *) {
            // Liquid Glass: .clear — прозрачное , .regular — плотнее и читаемее.
            let glass = NSGlassEffectView(frame: content.frame)
            glass.cornerRadius = 18
            glass.style = clear ? .clear : .regular
            glass.contentView = content
            return glass
        }
        let bg = NSVisualEffectView(frame: content.frame)
        bg.material = .hudWindow
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 18
        bg.layer?.masksToBounds = true
        bg.addSubview(content)
        return bg
    }
}

/// Клик срабатывает сразу, даже если клавиатура сейчас у другого окошка.
final class FirstClickHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
