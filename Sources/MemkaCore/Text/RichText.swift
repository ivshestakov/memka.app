import Foundation

/// Комментарий с простым форматированием. Хранится строкой Markdown:
/// `**жирный**`, `*курсив*`, `~~зачёркнутый~~`, `- пункт`. Маркеры действуют в пределах строки.
public struct RichText: Equatable, Sendable {
    public struct Style: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let bold = Style(rawValue: 1)
        public static let italic = Style(rawValue: 2)
        public static let strike = Style(rawValue: 4)
    }
    public struct Run: Equatable, Sendable {
        public var text: String
        public var style: Style
        public init(_ text: String, _ style: Style = []) { (self.text, self.style) = (text, style) }
    }
    public struct Line: Equatable, Sendable {
        public var bullet: Bool
        public var runs: [Run]
        public init(bullet: Bool = false, _ runs: [Run]) { (self.bullet, self.runs) = (bullet, runs) }
        public var text: String { runs.map(\.text).joined() }
    }

    /// Так пункт выглядит на экране.
    public static let bulletPrefix = "• "

    public var lines: [Line]
    public init(lines: [Line]) { self.lines = lines }

    /// Обычный текст: ничего в нём не считается разметкой.
    public init(plain: String) {
        lines = plain.components(separatedBy: "\n").map { Line([Run($0)]) }
    }

    public var plain: String { lines.map { ($0.bullet ? Self.bulletPrefix : "") + $0.text }.joined(separator: "\n") }

    /// Без пустых строк и пунктов в начале и в конце; nil — текста нет.
    public var trimmed: RichText? {
        func isEmpty(_ l: Line) -> Bool { l.text.allSatisfy(\.isWhitespace) }
        guard let first = lines.firstIndex(where: { !isEmpty($0) }), let last = lines.lastIndex(where: { !isEmpty($0) }) else { return nil }
        return RichText(lines: Array(lines[first...last]))
    }

    // MARK: Markdown

    public init(markdown: String) {
        lines = markdown.components(separatedBy: "\n").map(Self.parse)
    }

    public var markdown: String { lines.map(Self.write).joined(separator: "\n") }

    private static func write(_ line: Line) -> String {
        var out = ""
        var current: Style = []
        /// Маркер один и тот же на начало и конец, поэтому пишем только то, что изменилось.
        func turn(to style: Style) {
            let change = current.symmetricDifference(style)
            if change.contains(.strike) { out += "~~" }
            if change.contains(.bold) { out += "**" }
            if change.contains(.italic) { out += "*" }
            current = style
        }
        for run in line.runs where !run.text.isEmpty {
            turn(to: run.style)
            for c in run.text {
                if c == "*" || c == "~" || c == "\\" { out += "\\" }
                out.append(c)
            }
        }
        turn(to: [])
        if line.bullet { return "- " + out }
        return out.hasPrefix("- ") ? "\\" + out : out
    }

    private static func parse(_ raw: String) -> Line {
        let bullet = raw.hasPrefix("- ")
        let body = Array(bullet ? raw.dropFirst(2) : raw[...])
        var runs: [Run] = []
        var style: Style = []
        func add(_ c: Character) {
            if runs.last?.style == style { runs[runs.count - 1].text.append(c) } else { runs.append(Run(String(c), style)) }
        }
        var i = 0
        while i < body.count {
            let c = body[i]
            if c == "\\", i + 1 < body.count, "\\*~-".contains(body[i + 1]) {
                add(body[i + 1])
                i += 2
            } else if c == "*" {
                var n = 1
                while n < 3, i + n < body.count, body[i + n] == "*" { n += 1 }
                if n >= 2 { style.formSymmetricDifference(.bold) }
                if n != 2 { style.formSymmetricDifference(.italic) }
                i += n
            } else if c == "~", i + 1 < body.count, body[i + 1] == "~" {
                style.formSymmetricDifference(.strike)
                i += 2
            } else {
                add(c)
                i += 1
            }
        }
        // Маркер не закрыт — писали не мы («5*3»): это просто текст.
        guard style.isEmpty else { return Line(bullet: bullet, [Run(String(body))]) }
        return Line(bullet: bullet, runs)
    }
}
