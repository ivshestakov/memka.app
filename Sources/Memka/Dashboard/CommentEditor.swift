import AppKit
import MemkaCore
import SwiftUI

/// Поле «Комментарий»: `* ` → пункт, ⌘B / ⌘I / ⌘⇧X — жирный, курсив, зачёркнутый. Наружу — Markdown.
struct CommentEditor: NSViewRepresentable {
    @Binding var markdown: String
    /// Меняется → забрать фокус (Tab из поля «Что»).
    let focusToken: Int
    let onSubmit: () -> Void
    let onCancel: () -> Void
    /// Tab и ⇧Tab: в карточке всего два текстовых поля.
    let onTab: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = CommentTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 80))
        view.setUp()
        view.load(RichText(markdown: markdown))
        view.delegate = context.coordinator
        view.onSubmit = { context.coordinator.parent.onSubmit() }
        view.onCancel = { context.coordinator.parent.onCancel() }
        view.onTab = { context.coordinator.parent.onTab() }
        context.coordinator.focusToken = focusToken
        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        return scroll
    }

    // Пока карточка открыта, правит только само поле — обратно в него ничего не записываем.
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard context.coordinator.focusToken != focusToken else { return }
        context.coordinator.focusToken = focusToken
        DispatchQueue.main.async { scroll.window?.makeFirstResponder(scroll.documentView) }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CommentEditor
        var focusToken = 0
        init(_ parent: CommentEditor) { self.parent = parent }
        func textDidChange(_ n: Notification) {
            if let v = n.object as? CommentTextView { parent.markdown = v.rich.markdown }
        }
    }
}

final class CommentTextView: NSTextView {
    static let fontSize: CGFloat = 13
    var onSubmit: () -> Void = {}
    var onCancel: () -> Void = {}
    var onTab: () -> Void = {}

    private static let bullet = RichText.bulletPrefix
    private static let bulletLength = (bullet as NSString).length
    private static var hint: String { L("* и пробел — пункт · ⌘B · ⌘I · ⌘⇧X") }

    func setUp() {
        isRichText = true
        importsGraphics = false
        usesFontPanel = false
        usesRuler = false
        allowsUndo = true
        // Не превращаем «--» и кавычки во что-то другое: текст остаётся как набран.
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textContainer?.widthTracksTextView = true
        textContainerInset = NSSize(width: 2, height: 5)
        typingAttributes = Self.attributes([])
        setAccessibilityLabel(L("Комментарий"))
    }

    // MARK: Текст ↔ RichText

    private static func attributes(_ style: RichText.Style) -> [NSAttributedString.Key: Any] {
        var font = NSFont.systemFont(ofSize: fontSize, weight: style.contains(.bold) ? .bold : .regular)
        if style.contains(.italic) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.textColor]
        if style.contains(.strike) { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return a
    }

    private static func style(_ a: [NSAttributedString.Key: Any]) -> RichText.Style {
        var s: RichText.Style = []
        if let f = a[.font] as? NSFont {
            let traits = f.fontDescriptor.symbolicTraits
            if traits.contains(.bold) { s.insert(.bold) }
            if traits.contains(.italic) { s.insert(.italic) }
        }
        if (a[.strikethroughStyle] as? Int ?? 0) != 0 { s.insert(.strike) }
        return s
    }

    func load(_ rich: RichText) {
        let out = NSMutableAttributedString()
        for (i, line) in rich.lines.enumerated() {
            if i > 0 { out.append(NSAttributedString(string: "\n", attributes: Self.attributes([]))) }
            if line.bullet { out.append(NSAttributedString(string: Self.bullet, attributes: Self.attributes([]))) }
            for run in line.runs { out.append(NSAttributedString(string: run.text, attributes: Self.attributes(run.style))) }
        }
        textStorage?.setAttributedString(out)
        indentBullets()
    }

    var rich: RichText {
        guard let storage = textStorage else { return RichText(lines: []) }
        let text = storage.string as NSString
        var lines: [RichText.Line] = []
        var start = 0
        while true {
            let rest = NSRange(location: start, length: text.length - start)
            let end = text.range(of: "\n", range: rest)
            var range = NSRange(location: start, length: (end.location == NSNotFound ? text.length : end.location) - start)
            let bullet = text.substring(with: range).hasPrefix(Self.bullet)
            if bullet { range = NSRange(location: range.location + Self.bulletLength, length: range.length - Self.bulletLength) }
            var runs: [RichText.Run] = []
            storage.enumerateAttributes(in: range) { a, r, _ in runs.append(.init(text.substring(with: r), Self.style(a))) }
            lines.append(.init(bullet: bullet, runs))
            guard end.location != NSNotFound else { return RichText(lines: lines) }
            start = end.location + 1
        }
    }

    // MARK: Пункты

    /// Текущая строка без перевода строки и сколько в ней до курсора.
    private func currentLine() -> (range: NSRange, text: String, before: String) {
        let text = string as NSString
        let cursor = selectedRange().location
        var range = text.lineRange(for: NSRange(location: cursor, length: 0))
        if range.length > 0, text.character(at: NSMaxRange(range) - 1) == 10 { range.length -= 1 }
        return (range, text.substring(with: range), text.substring(with: NSRange(location: range.location, length: cursor - range.location)))
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if (string as? String) == " ", selectedRange().length == 0, !hasMarkedText() {
            let line = currentLine()
            if line.before == "*" || line.before == "-" {
                super.insertText(Self.bullet, replacementRange: NSRange(location: line.range.location, length: 1))
                return
            }
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    override func insertNewline(_ sender: Any?) {
        let line = currentLine()
        guard selectedRange().length == 0, line.before.hasPrefix(Self.bullet) else { return super.insertNewline(sender) }
        if line.text.dropFirst(Self.bullet.count).allSatisfy(\.isWhitespace) {
            super.insertText("", replacementRange: line.range)   // пустой пункт — список закончен
        } else {
            super.insertText("\n" + Self.bullet, replacementRange: selectedRange())
        }
    }

    override func deleteBackward(_ sender: Any?) {
        let line = currentLine()
        if selectedRange().length == 0, line.before == Self.bullet {
            super.insertText("", replacementRange: NSRange(location: line.range.location, length: Self.bulletLength))
        } else {
            super.deleteBackward(sender)
        }
    }

    /// Всегда простым текстом; строки с `* ` и `- ` — пункты.
    override func paste(_ sender: Any?) {
        guard var s = NSPasteboard.general.string(forType: .string) else { return }
        s = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines = s.components(separatedBy: "\n")
        let atLineStart = currentLine().before.isEmpty
        for i in lines.indices where i > 0 || atLineStart {
            lines[i] = lines[i].replacingOccurrences(of: #"^[ \t]*[*•-][ \t]+"#, with: Self.bullet, options: .regularExpression)
        }
        super.insertText(lines.joined(separator: "\n"), replacementRange: selectedRange())
    }

    /// Вторая строка длинного пункта — под текстом, а не под точкой.
    private func indentBullets() {
        guard let storage = textStorage else { return }
        let text = storage.string as NSString
        let width = (Self.bullet as NSString).size(withAttributes: Self.attributes([])).width
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byParagraphs]) { line, _, full, _ in
            let p = NSMutableParagraphStyle()
            if line?.hasPrefix(Self.bullet) == true { p.headIndent = width }
            storage.addAttribute(.paragraphStyle, value: p, range: full)
        }
    }

    override func didChangeText() {
        indentBullets()
        super.didChangeText()
        needsDisplay = true
    }

    // MARK: Клавиши

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        switch (event.keyCode, event.modifierFlags.intersection([.command, .shift, .option, .control])) {
        case (11, [.command]): toggle(.bold)
        case (34, [.command]): toggle(.italic)
        case (7, [.command, .shift]): toggle(.strike)
        case (36, [.command]), (76, [.command]): onSubmit()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    /// Всё выделенное уже такое — снимаем, иначе добавляем. Без выделения — для того, что напечатают дальше.
    func toggle(_ style: RichText.Style) {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else {
            typingAttributes = Self.attributes(Self.style(typingAttributes).symmetricDifference(style))
            return
        }
        var all = true
        storage.enumerateAttributes(in: range) { a, _, _ in if !Self.style(a).contains(style) { all = false } }
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        storage.enumerateAttributes(in: range) { a, r, _ in
            var s = Self.style(a)
            if all { s.remove(style) } else { s.insert(style) }
            storage.setAttributes(Self.attributes(s), range: r)
        }
        storage.endEditing()
        didChangeText()
    }

    override func insertTab(_ sender: Any?) { onTab() }
    override func insertBacktab(_ sender: Any?) { onTab() }
    override func cancelOperation(_ sender: Any?) { onCancel() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty else { return }
        let x = textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0)
        (Self.hint as NSString).draw(at: NSPoint(x: x, y: textContainerInset.height), withAttributes: [
            .font: NSFont.systemFont(ofSize: Self.fontSize), .foregroundColor: NSColor.placeholderTextColor,
        ])
    }
}

extension RichText {
    /// Для показа в списке.
    var attributed: AttributedString {
        var out = AttributedString()
        for (i, line) in lines.enumerated() {
            if i > 0 { out += AttributedString("\n") }
            if line.bullet { out += AttributedString(Self.bulletPrefix) }
            for run in line.runs {
                var part = AttributedString(run.text)
                var intent: InlinePresentationIntent = []
                if run.style.contains(.bold) { intent.insert(.stronglyEmphasized) }
                if run.style.contains(.italic) { intent.insert(.emphasized) }
                if run.style.contains(.strike) { intent.insert(.strikethrough) }
                if !intent.isEmpty { part.inlinePresentationIntent = intent }
                out += part
            }
        }
        return out
    }
}
