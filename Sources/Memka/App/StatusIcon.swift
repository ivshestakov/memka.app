import AppKit

/// Иконка в строке меню. Точка в углу — есть обновление.
enum StatusIcon {
    static func image(dot: Bool) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Memka") else { return nil }
        symbol.isTemplate = true
        guard dot else { return symbol }
        let d: CGFloat = 5, gap: CGFloat = 1.5
        let size = NSSize(width: symbol.size.width + d / 2, height: symbol.size.height + d / 2)
        let image = NSImage(size: size, flipped: false) { _ in
            symbol.draw(in: NSRect(origin: .zero, size: symbol.size))
            let spot = NSRect(x: size.width - d, y: size.height - d, width: d, height: d)
            // Просвет вокруг точки, чтобы она не сливалась с рисунком.
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: spot.insetBy(dx: -gap, dy: -gap)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: spot).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Memka"
        return image
    }
}
