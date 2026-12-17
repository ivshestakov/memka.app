import Foundation

/// Разбор фразы в заметку. Сейчас — правила (`RuleParser`); позже за тем же протоколом может стоять модель.
public protocol NoteParser: AnyObject {
    func parse(_ text: String, people: [Person], today: Date) -> ParsedNote
    /// Слово назвали человеком: кто это — уже известный или новый, с именем в именительном падеже. nil — слова в тексте нет.
    func person(fromWord word: String, in text: String, people: [Person]) -> PersonCandidate.Kind?
}

public enum Confidence: Int, Comparable, Sendable {
    case low, medium, high
    public static func < (a: Confidence, b: Confidence) -> Bool { a.rawValue < b.rawValue }
}

/// Кому может относиться заметка.
public struct PersonCandidate: Sendable {
    public enum Kind: Equatable, Hashable, Sendable {
        case known(UUID)
        /// Человека ещё нет — будет создан с этим именем (в именительном падеже, насколько угадали).
        case new(String)
    }

    public let kind: Kind
    public let confidence: Confidence
    /// Что убрать из текста, если выбран этот человек: его имя и предлог перед ним («у Маши»).
    let removal: [Range<String.Index>]
}

/// Итог разбора. Текст зависит от выбранного человека: выбран — его имя из текста убирается,
/// «Я» — остаётся (иначе потом не понять, о ком заметка).
public struct ParsedNote: Sendable {
    public let rawText: String
    /// По убыванию вероятности; первый — выбор по умолчанию. Пусто — «Я».
    public let candidates: [PersonCandidate]
    /// Написали `@я` — в «Я», даже если во фразе есть имя.
    public let explicitMe: Bool
    /// Для статистики; nil — человека указали сами (`@`).
    public let guess: ParseGuess?
    /// Хвост «потому что…», обычным текстом.
    public let comment: String?
    public let due: Day?
    /// Убирается из текста при любом выборе: срок, комментарий, «напомни мне», знак `@`.
    let baseRemoval: [Range<String.Index>]

    public var defaultCandidate: PersonCandidate? { explicitMe ? nil : candidates.first }

    public func text(for candidate: PersonCandidate?) -> String {
        TextCleanup.compose(rawText, removing: baseRemoval + (candidate?.removal ?? []))
    }

    /// Готовая к сохранению заметка с выбранным человеком (nil — «Я»).
    public func draft(choosing candidate: PersonCandidate?, source: NoteSource) -> NoteDraft {
        var personIds: [UUID] = []
        var newPerson: String?
        switch candidate?.kind {
        case .known(let id)?: personIds = [id]
        case .new(let name)?: newPerson = name
        case nil: break
        }
        let text = self.text(for: candidate)
        return NoteDraft(rawText: rawText, text: text.isEmpty ? rawText : text, personIds: personIds,
                         newPersonName: newPerson, comment: comment.map { RichText(plain: $0).markdown }, due: due, source: source, guess: guess)
    }
}

/// Заметка перед сохранением.
public struct NoteDraft: Equatable, Sendable {
    public var rawText: String
    public var text: String
    public var personIds: [UUID]
    /// Создать человека с этим именем и отнести заметку к нему.
    public var newPersonName: String?
    public var comment: String?
    public var due: Day?
    public var source: NoteSource
    public var guess: ParseGuess?

    public init(rawText: String, text: String, personIds: [UUID] = [], newPersonName: String? = nil,
                comment: String? = nil, due: Day? = nil, source: NoteSource, guess: ParseGuess? = nil) {
        self.rawText = rawText
        self.text = text
        self.personIds = personIds
        self.newPersonName = newPersonName
        self.comment = comment
        self.due = due
        self.source = source
        self.guess = guess
    }
}
