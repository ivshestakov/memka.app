import Foundation

struct RussianGrammar: Grammar {
    let language = Language.ru
    let personPrepositions: Set<String> = ["у", "для", "с", "со", "к", "ко", "от"]
    let beforeName: Set<String> = []
    let personVerbs: Set<String> = [
        "напомнить", "сказать", "написать", "позвонить", "передать", "отдать", "поздравить", "спросить",
        "попросить", "отправить", "переслать", "ответить", "вернуть", "подарить", "показать", "рассказать",
        "предложить", "уточнить", "обсудить", "встретиться", "купить", "помочь", "сообщить", "скинуть", "набрать",
    ]
    let blockingPrepositions: Set<String> = [
        "в", "во", "на", "по", "за", "из", "о", "об", "про", "под", "над", "при", "без", "через", "и", "или",
    ]
    let conjunctions: Set<String> = ["и", "или"]
    let speechVerbs: Set<String> = [
        "просить", "попросить", "сказать", "говорить", "спросить", "спрашивать", "напомнить", "напоминать", "написать", "хотеть", "велеть",
    ]
    let notNames: Set<String> = [
        "я", "мне", "меня", "мы", "нам", "нас", "ты", "тебе", "вы", "вам", "вас", "он", "она", "они", "его", "ее", "им", "ей",
        "бог", "господи", "спасибо", "привет", "пожалуйста",
        // праздники (по лемме): «к Новому году», «на Рождество»
        "новый", "рождество", "пасха", "масленица",
    ]
    let asksWhy: Set<String> = []
    let reasonRegex = try! NSRegularExpression(
        // «ведь» — только после запятой: внутри фразы это частица («это ведь важно»).
        pattern: #"(?:,\s*)?(?<!\p{L})(потому\s+что|так\s+как|т\.\s?к\.?|поскольку|because)(?!\p{L})|,\s*ведь(?!\p{L})"#,
        options: [.caseInsensitive])

    private static let leadingVerbs: Set<String> = ["напомни", "напомнить", "напомните", "напоминание"]
    private static let leadingObjects: Set<String> = ["мне", "нам", "себе"]

    func isDateWord(_ norm: String) -> Bool { DueRules.isDateWord(norm) }

    func reminderPrefix(_ raw: String, words: [Word]) -> Range<String.Index>? {
        guard let first = words.first, Self.leadingVerbs.contains(first.norm) else { return nil }
        var last = 0
        if words.count > 1, Self.leadingObjects.contains(words[1].norm) { last = 1 }
        if words.count > last + 1, words[last + 1].norm == "что" { last += 1 }
        return first.range.lowerBound..<words[last].range.upperBound
    }

    func findDue(in raw: String, words: [Word], within limit: Range<String.Index>, today: Date, calendar: Calendar) -> DueRules.Match? {
        DueRules.find(in: raw, words: words, within: limit, today: today, calendar: calendar)
    }

    func firstName(_ w: Word) -> String? { RussianNames.match(w) }
    func firstNameWithoutSignal(_ w: Word) -> String? { RussianNames.matchWithoutSignal(w) }
    func firstNameLowercase(_ w: Word) -> String? { RussianNames.matchLowercase(w) }
    func leadingSurname(_ w: Word) -> String? { RussianNames.leadingSurname(w) }
    func mayBeName(_ w: Word) -> Bool { true }

    func surname(_ w: Word, after first: Word) -> String? {
        // Отчества лемматизатор сводит к имени («Сергеевичу» → «Сергей»), поэтому — до проверки на имя.
        if let r = w.norm.range(of: "(ов|ев)ич", options: .regularExpression) { return Self.capitalized(w.norm[..<r.upperBound]) }
        if let r = w.norm.range(of: "(ов|ев)н(?=.{1,2}$)", options: .regularExpression) {
            return Self.capitalized(w.norm[..<r.upperBound] + "а")
        }
        guard RussianNames.match(w) == nil,
              // С заглавной фамилию пишут в том же падеже, что имя, — в лемме она остаётся именем собственным;
              // «Кристина Заполнение анкет» — обычное слово с заглавной.
              w.lemmaIsProper || (w.isUnknown && w.isCapitalized
                  && (RussianNames.isSurnameLike(w) || RussianNames.foreignNorms.contains(first.norm))) else { return nil }
        // «Кристине Загорской»: лемма мужская, фамилия — женская.
        if w.norm.hasSuffix("ой") || w.norm.hasSuffix("ую"), w.lemma.hasSuffix("ый") || w.lemma.hasSuffix("ий") {
            return Self.capitalized(w.lemma.dropLast(2) + "ая")
        }
        return Self.capitalized(w.lemma)
    }

    /// Имя нового человека в именительном: лемма, если она есть, иначе слово как написано.
    func nominative(_ w: Word) -> String {
        var base = w.lemma != w.norm && !w.lemma.isEmpty ? w.lemma : w.norm
        // Дательный на -е у имени после сигнального слова — почти всегда женское на -я/-а («Соне» → «Соня»).
        // Лемматизатор же иногда видит тут обычное слово мужского рода («Соне» → «сон»).
        if w.norm.hasSuffix("е"), base == String(w.norm.dropLast()), let last = base.last {
            base += "шжчщцкгх".contains(last) ? "а" : "я"
        }
        return base.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: "-")
    }
}
