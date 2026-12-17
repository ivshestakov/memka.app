import AppKit
import MemkaCore
import SwiftUI

/// Текст по словам: выглядит как обычный, но на слове можно подержать кнопку мыши (или щёлкнуть, если `click`).
struct WordsText: View {
    let text: String
    /// nil — слова не нажимаются.
    let onWord: ((String) -> Void)?
    /// Достаточно щелчка: там, где он больше ни для чего не нужен.
    var click = false
    @State private var pressed: Int?
    @State private var hovered: Int?
    /// Самопроверка: где на экране какой текст (nil — не следим).
    static var framesForTest: [String: CGRect]?

    var body: some View {
        let words = Self.split(text)
        WordsLayout {
            ForEach(Array(words.enumerated()), id: \.offset) { i, word in
                // Неразрывный пробел — часть слова: зачёркивание идёт без разрывов.
                Text(word.text + (word.breakAfter || i == words.count - 1 ? "" : "\u{00A0}"))
                    .background(RoundedRectangle(cornerRadius: 4).fill(pressed == i || (click && hovered == i) ? Color.accentColor.opacity(0.3) : .clear))
                    .layoutValue(key: BreakAfter.self, value: word.breakAfter)
                    .onHover { inside in if inside { hovered = i } else if hovered == i { hovered = nil } }
                    .modifier(WordPress(click: click) { hold(i, word.text) })
            }
        }
        .onGeometryChange(for: CGRect.self) { Self.framesForTest == nil ? .zero : $0.frame(in: .global) } action: {
            Self.framesForTest?[text] = $0
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    private func hold(_ i: Int, _ word: String) {
        let clean = word.trimmingCharacters(in: .alphanumerics.inverted)
        guard let onWord, clean.contains(where: \.isLetter) else { return }
        pressed = i
        Self.afterRelease {
            onWord(clean)
            pressed = nil
        }
    }

    /// Меню, открытое при зажатой кнопке, закрылось бы её отпусканием.
    private static func afterRelease(_ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            NSEvent.pressedMouseButtons & 1 == 0 ? action() : afterRelease(action)
        }
    }

    /// Слова, которые могут быть именем, — для меню.
    static func words(_ text: String) -> [String] {
        var seen: Set<String> = []
        return text.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .alphanumerics.inverted) }
            .filter { $0.filter(\.isLetter).count >= 3 && seen.insert($0.lowercased()).inserted }
    }

    private static func split(_ text: String) -> [(text: String, breakAfter: Bool)] {
        let lines = text.components(separatedBy: "\n").map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
        return lines.enumerated().flatMap { n, words in
            words.enumerated().map { ($1, $0 == words.count - 1 && n < lines.count - 1) }
        }
    }
}

/// В списке щелчок достаётся строке (выделить, править), поэтому там — только долгое нажатие.
private struct WordPress: ViewModifier {
    let click: Bool
    let action: () -> Void
    func body(content: Content) -> some View {
        if click { content.contentShape(Rectangle()).onTapGesture(perform: action) }
        else { content.onLongPressGesture(minimumDuration: 0.4, maximumDistance: 6, perform: action) }
    }
}

private struct BreakAfter: LayoutValueKey { static let defaultValue = false }

/// Слова в строку с переносом, как обычный текст.
private struct WordsLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, arrange(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Subviews, cache: inout ()) -> CGFloat? {
        guide == .firstTextBaseline ? subviews.first?.dimensions(in: .unspecified)[.firstTextBaseline] : nil
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = []
        var (x, y, lineHeight, maxX): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        for view in subviews {
            // Слово длиннее строки (ссылка) переносится внутри себя.
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width + 0.5 { (x, y, lineHeight) = (0, y + lineHeight, 0) }
            points.append(CGPoint(x: x, y: y))
            x += size.width
            maxX = max(maxX, x)
            lineHeight = max(lineHeight, size.height)
            if view[BreakAfter.self] { (x, y, lineHeight) = (0, y + lineHeight, 0) }
        }
        return (points, CGSize(width: min(maxX, width), height: y + lineHeight))
    }
}

/// Меню из одного пункта под курсором.
final class WordMenu: NSObject {
    /// Самопроверка: вместо показа меню сразу выбирать пункт.
    static var pickForTest: ((String) -> Void)?
    private var action: (() -> Void)?

    /// Спросить, человек ли это слово; `before` — что сделать перед тем, как список изменится.
    static func ask(_ model: DashboardModel, _ word: String, _ n: Note, before: @escaping () -> Bool = { true }) {
        switch model.person(fromWord: word, in: n.id) {
        case .new(let name)?:
            show(L("{0} — новый человек", name)) { if before() { model.declarePerson(.new(name), in: n.id) } }
        case .known(let id)?:
            let name = model.person(id)?.name ?? ""
            if n.personIds == [id] { show(L("Уже у человека: {0}", name), action: nil) }
            else { show(L("Это {0}", name)) { if before() { model.declarePerson(.known(id), in: n.id) } } }
        case nil: break
        }
    }

    static func show(_ title: String, action: (() -> Void)?) {
        if let pickForTest {
            pickForTest(title)
            action?()
            return
        }
        let target = WordMenu()
        target.action = action
        let menu = NSMenu()
        let item = NSMenuItem(title: title, action: action == nil ? nil : #selector(pick), keyEquivalent: "")
        item.target = target
        item.image = NSImage(systemSymbolName: "person.badge.plus", accessibilityDescription: nil)
        menu.addItem(item)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)   // ждёт выбора; target жив до конца
        withExtendedLifetime(target) {}
    }

    @objc private func pick() { action?() }
}
