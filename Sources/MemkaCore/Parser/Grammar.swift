import Foundation

/// Всё, что в разборе зависит от языка фразы. Порядок разбора — общий, в `RuleParser`.
protocol Grammar: Sendable {
    var language: Language { get }
    /// После них стоит адресат: «спросить у Маши», «для Сони», «с Аней». Убираются вместе с именем.
    var personPrepositions: Set<String> { get }
    /// Между предлогом и именем, тоже убираются: «Herrn Müller», «com a Maria».
    var beforeName: Set<String> { get }
    /// Глаголы (леммы), после которых обычно идёт адресат: «позвонить Донцу».
    var personVerbs: Set<String> { get }
    /// Через эти слова сигнал не «перепрыгивает»: «позвонить в Сбер» — не человек.
    var blockingPrepositions: Set<String> { get }
    /// Союзы из `blockingPrepositions`: имя после них убирать можно.
    var conjunctions: Set<String> { get }
    /// «Маша сказала позвонить Игорю»: Маша — источник просьбы, а не адресат.
    var speechVerbs: Set<String> { get }
    /// С заглавной, но не люди.
    var notNames: Set<String> { get }
    /// «Потому что…».
    var reasonRegex: NSRegularExpression { get }
    /// После этих глаголов «почему» — часть дела: «chiedere perché».
    var asksWhy: Set<String> { get }

    func isDateWord(_ norm: String) -> Bool
    /// Служебное начало «напомни мне (что)…» — обращение к приложению, а не дело.
    func reminderPrefix(_ raw: String, words: [Word]) -> Range<String.Index>?
    func findDue(in raw: String, words: [Word], within limit: Range<String.Index>, today: Date, calendar: Calendar) -> DueRules.Match?

    /// Имя в именительном падеже, если слово — форма известного имени.
    func firstName(_ w: Word) -> String?
    /// То же без слова-сигнала рядом: только однозначное.
    func firstNameWithoutSignal(_ w: Word) -> String?
    /// Строчное слово после сигнала: «позвонить кристине».
    func firstNameLowercase(_ w: Word) -> String?
    /// Первое слово фразы — фамилия: «Донец буклет».
    func leadingSurname(_ w: Word) -> String?
    /// С заглавной после сигнала, но ни в одном словаре: похоже ли на человека.
    func mayBeName(_ w: Word) -> Bool
    /// Слово сразу после имени — фамилия (в именительном)?
    func surname(_ w: Word, after first: Word) -> String?
    func nominative(_ w: Word) -> String
}

extension Grammar {
    static func capitalized<S: StringProtocol>(_ s: S) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}

enum Grammars {
    static let all: [Language: any Grammar] = {
        var out: [Language: any Grammar] = [.ru: RussianGrammar(), .uk: UkrainianGrammar()]
        for lexicon in WesternLexicon.all { out[lexicon.language] = WesternGrammar(lexicon) }
        return out
    }()
    static func of(_ language: Language) -> any Grammar { all[language]! }
}
