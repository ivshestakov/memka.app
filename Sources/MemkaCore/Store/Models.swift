import Foundation

/// Человек, к которому относятся заметки.
public struct Person: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    /// Другие имена того же человека: «Паша», «Павел Андреевич», «папа».
    public var aliases: [String]
    public let createdAt: Date
    public var archivedAt: Date?
    /// Место среди людей со звёздочкой (они всегда сверху); nil — без звёздочки.
    public var starOrder: Int?
    public var isStarred: Bool { starOrder != nil }

    public init(id: UUID = UUID(), name: String, aliases: [String] = [], createdAt: Date, archivedAt: Date? = nil, starOrder: Int? = nil) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.createdAt = createdAt
        self.archivedAt = archivedAt
        self.starOrder = starOrder
    }
}

extension Person {
    /// Без пустых, повторов (без учёта регистра и ё/е) и совпадающих с именем.
    static func cleanAliases(_ aliases: [String], name: String) -> [String] {
        var seen: Set<String> = [RussianText.normalize(name)]
        return aliases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert(RussianText.normalize($0)).inserted }
    }
}

/// Как заметка попала в приложение.
public enum NoteSource: String, Codable, Sendable {
    /// Короткое нажатие: набрал или надиктовал, Enter.
    case typed
    /// Удержание хоткея: сохранено по отпусканию.
    case held
}

/// Короткая отметка о ходе дела: «написал письмо, ответят после обеда».
public struct NoteStatus: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let at: Date
    public var text: String
    /// С ним дело закрыли; nil — обычный.
    public var closing: Bool?

    public init(id: UUID = UUID(), at: Date, text: String, closing: Bool? = nil) {
        (self.id, self.at, self.text, self.closing) = (id, at, text, closing)
    }
}

/// Заметка «что напомнить». Пустой `personIds` = группа «Я»: имени во фразе нет (в коде — `inbox`).
public struct Note: Codable, Identifiable, Equatable, Sendable {
    /// Как называется группа заметок без человека.
    public static var meTitle: String { L("Я") }

    public let id: UUID
    public var personIds: [UUID]
    /// Текст дела после разбора (без имени, срока, комментария).
    public var text: String
    /// Markdown (`RichText`).
    public var comment: String?
    public var due: Day?
    /// Фраза ровно как её ввели — не меняется никогда.
    public let rawText: String
    public let createdAt: Date
    public var doneAt: Date?
    public var deletedAt: Date?
    public let source: NoteSource
    /// Что решил разбор при записи; nil — заметка до 0.0.8 или человек указан явно через `@`.
    public var guess: ParseGuess?
    /// Как идёт дело, старые выше.
    public var statuses: [NoteStatus]

    public init(
        id: UUID = UUID(), personIds: [UUID] = [], text: String, comment: String? = nil, due: Day? = nil,
        rawText: String, createdAt: Date, doneAt: Date? = nil, deletedAt: Date? = nil, source: NoteSource,
        guess: ParseGuess? = nil, statuses: [NoteStatus] = []
    ) {
        self.id = id
        self.personIds = personIds
        self.text = text
        self.comment = comment
        self.due = due
        self.rawText = rawText
        self.createdAt = createdAt
        self.doneAt = doneAt
        self.deletedAt = deletedAt
        self.source = source
        self.guess = guess
        self.statuses = statuses
    }

    private enum CodingKeys: String, CodingKey {
        case id, personIds, text, comment, due, rawText, createdAt, doneAt, deletedAt, source, guess, statuses
    }
    private enum OldKeys: String, CodingKey { case reason }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        personIds = try c.decode([UUID].self, forKey: .personIds)
        text = try c.decode(String.self, forKey: .text)
        comment = try c.decodeIfPresent(String.self, forKey: .comment)
        due = try c.decodeIfPresent(Day.self, forKey: .due)
        rawText = try c.decode(String.self, forKey: .rawText)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        doneAt = try c.decodeIfPresent(Date.self, forKey: .doneAt)
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
        source = try c.decode(NoteSource.self, forKey: .source)
        guess = try c.decodeIfPresent(ParseGuess.self, forKey: .guess)
        statuses = try c.decodeIfPresent([NoteStatus].self, forKey: .statuses) ?? []
        // До 0.0.8 было поле «почему» обычным текстом.
        if comment == nil {
            comment = try decoder.container(keyedBy: OldKeys.self).decodeIfPresent(String.self, forKey: .reason)
                .map { RichText(plain: $0).markdown }
        }
    }

    /// Пустые статусы не пишем: файл читается глазами, и заметки без них не считаются изменёнными при обмене.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(personIds, forKey: .personIds)
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(comment, forKey: .comment)
        try c.encodeIfPresent(due, forKey: .due)
        try c.encode(rawText, forKey: .rawText)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(doneAt, forKey: .doneAt)
        try c.encodeIfPresent(deletedAt, forKey: .deletedAt)
        try c.encode(source, forKey: .source)
        try c.encodeIfPresent(guess, forKey: .guess)
        if !statuses.isEmpty { try c.encode(statuses, forKey: .statuses) }
    }

    /// Главное о деле сейчас: слова статуса крупно, когда — рядом мельче.
    public struct Headline: Equatable, Sendable {
        public let text: String
        public let date: String?
        public init(text: String, date: String?) { (self.text, self.date) = (text, date) }
    }

    /// Сделано — с каким итогом и когда, иначе последний статус. nil — показывать нечего.
    public func headline(locale: Locale, now: Date = Date()) -> Headline? {
        if let doneAt {
            let done = L("Выполнено {0}", doneAt.statusLabel(locale: locale, now: now))
            guard let closing = statuses.last(where: { $0.closing == true })?.text else { return Headline(text: done, date: nil) }
            return Headline(text: closing, date: done)
        }
        return statuses.last.map { Headline(text: $0.text, date: $0.at.statusLabel(locale: locale, now: now)) }
    }

    public var isDone: Bool { doneAt != nil }
    public var isDeleted: Bool { deletedAt != nil }
}

/// Календарный день без времени и часового пояса (срок заметки). В JSON — строка `ГГГГ-ММ-ДД`.
public struct Day: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        var c = DateComponents()
        (c.year, c.month, c.day) = (year, month, day)
        // Отсекаем 31.02 и подобное: такой день в григорианском календаре не существует.
        guard c.isValidDate(in: Self.calendar) else { return nil }
        (self.year, self.month, self.day) = (year, month, day)
    }

    /// День, в который попадает момент `date` по календарю `calendar` (по умолчанию — текущий пояс).
    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        (year, month, day) = (c.year!, c.month!, c.day!)
    }

    /// Полночь этого дня в текущем поясе — для выбора даты и показа.
    public var date: Date? {
        var c = DateComponents()
        (c.year, c.month, c.day) = (year, month, day)
        return Calendar.current.date(from: c)
    }

    /// Сколько дней от этого дня до `other` (отрицательное — `other` раньше).
    public func days(to other: Day) -> Int {
        func noon(_ d: Day) -> Date? { Self.calendar.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: 12)) }
        guard let a = noon(self), let b = noon(other) else { return 0 }
        return Self.calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }

    /// Пометка для наступившего срока: «сегодня», «вчера», «позавчера», «3 дня назад»; nil — срок впереди.
    public func dueLabel(today: Day) -> String? {
        let n = days(to: today)
        switch n {
        case ..<0: return nil
        case 0: return L("сегодня")
        case 1: return L("вчера")
        case 2: return L("позавчера")
        default:
            if (11...14).contains(n % 100) { return L("{0} дней назад", n) }
            return n % 10 == 1 ? L("{0} день назад", n) : (2...4).contains(n % 10) ? L("{0} дня назад", n) : L("{0} дней назад", n)
        }
    }

    public init?(_ string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let day = Day(s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Не дата ГГГГ-ММ-ДД: \(s)"))
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }

    private static let calendar = Calendar(identifier: .gregorian)
}

extension Date {
    /// «21 дек., 12:55»; год — если не этот.
    public func statusLabel(locale: Locale, now: Date = Date()) -> String {
        let style = Date.FormatStyle(locale: locale).day().month(.abbreviated).hour().minute()
        return formatted(Calendar.current.isDate(self, equalTo: now, toGranularity: .year) ? style : style.year())
    }
}
