// Иконка приложения: стеклянная карточка с двумя делами, верхнее отмечено.
// swift scripts/make_icon.swift <папка.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let k = CGFloat(px) / 1024
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x * k, y: y * k, width: w * k, height: h * k) }
    // Поля по сетке Apple: 824 из 1024.
    let body = NSBezierPath(roundedRect: r(100, 100, 824, 824), xRadius: 186 * k, yRadius: 186 * k)
    NSGradient(colors: [NSColor(srgbRed: 0.36, green: 0.62, blue: 1.0, alpha: 1), NSColor(srgbRed: 0.35, green: 0.33, blue: 0.86, alpha: 1)])!.draw(in: body, angle: -65)
    NSColor(white: 1, alpha: 0.26).setFill()
    let card = NSBezierPath(roundedRect: r(212, 292, 600, 440), xRadius: 92 * k, yRadius: 92 * k)
    card.fill()
    NSColor(white: 1, alpha: 0.55).setStroke()
    card.lineWidth = 6 * k
    card.stroke()
    NSColor.white.setFill()
    NSColor.white.setStroke()
    for (y, done) in [(CGFloat(608), true), (CGFloat(416), false)] {
        let circle = NSBezierPath(ovalIn: r(272, y - 50, 100, 100))
        circle.lineWidth = 20 * k
        if done { circle.fill() }
        circle.stroke()
        if done {
            let check = NSBezierPath()
            check.move(to: NSPoint(x: 296 * k, y: (y - 2) * k))
            check.line(to: NSPoint(x: 316 * k, y: (y - 24) * k))
            check.line(to: NSPoint(x: 350 * k, y: (y + 22) * k))
            check.lineWidth = 18 * k
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            NSColor(srgbRed: 0.35, green: 0.40, blue: 0.92, alpha: 1).setStroke()
            check.stroke()
            NSColor.white.setStroke()
        }
        NSBezierPath(roundedRect: r(430, y - 18, done ? 300 : 220, 36), xRadius: 18 * k, yRadius: 18 * k).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
