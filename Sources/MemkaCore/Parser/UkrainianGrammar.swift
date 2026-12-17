import Foundation

/// Лемматизатора для украинского в macOS нет: формы имён — по своим окончаниям.
struct UkrainianGrammar: Grammar {
    let language = Language.uk
    let personPrepositions: Set<String> = ["у", "для", "з", "із", "зі", "до", "від", "к"]
    let beforeName: Set<String> = ["пан", "пана", "пану", "пані", "панові", "паном"]
    let personVerbs: Set<String> = [
        "нагадати", "нагадай", "сказати", "скажи", "написати", "напиши", "подзвонити", "подзвони", "зателефонувати", "зателефонуй",
        "передати", "передай", "віддати", "віддай", "привітати", "привітай", "спитати", "спитай", "запитати", "запитай", "попросити", "попроси",
        "надіслати", "надішли", "відправити", "відправ", "переслати", "перешли", "відповісти", "відповідай", "повернути", "поверни",
        "подарувати", "подаруй", "показати", "покажи", "розповісти", "розкажи", "запропонувати", "запропонуй", "уточнити", "уточни",
        "обговорити", "обговори", "зустрітися", "зустрітись", "купити", "допомогти", "допоможи", "повідомити", "повідом", "скинути", "скинь", "набрати", "набери",
    ]
    let blockingPrepositions: Set<String> = ["в", "на", "по", "за", "про", "під", "над", "при", "без", "через", "і", "й", "та", "або", "чи"]
    let conjunctions: Set<String> = ["і", "й", "та", "або", "чи"]
    let speechVerbs: Set<String> = [
        "просив", "просила", "попросив", "попросила", "сказав", "сказала", "каже", "казав", "казала", "питав", "питала", "спитав", "спитала",
        "запитав", "запитала", "нагадав", "нагадала", "написав", "написала", "хоче", "хотів", "хотіла", "просить",
    ]
    let notNames: Set<String> = [
        "я", "мені", "мене", "ми", "нам", "нас", "ти", "тобі", "ви", "вам", "вас", "він", "вона", "вони", "його", "її", "їм", "йому", "їй",
        "бог", "дякую", "привіт", "різдво", "різдва", "великдень", "новий", "нового",
    ]
    let asksWhy: Set<String> = []
    let reasonRegex = try! NSRegularExpression(
        pattern: #"(?:,\s*)?(?<!\p{L})(тому\s+що|бо|оскільки|через\s+те,?\s+що)(?!\p{L})|,\s*адже(?!\p{L})"#, options: [.caseInsensitive])

    static let common: Set<String> = ["що", "треба", "потрібно", "це", "як", "чому", "тиждень", "тижня", "тижні", "днів", "дні", "зустріч", "хліб", "звіт"]

    static let due = DuePatterns(.init(
        before: "у|в|до|на|цей|цю|це|цього|найближчий|найближчу|найближчої",
        offsets: [("післязавтра", 2), ("завтра", 1), ("сьогодні", 0)],
        weekdays: ["неділя|неділю|неділі", "понеділок|понеділка|понеділку", "вівторок|вівторка|вівторку", "середа|середу|середи|середі",
                   "четвер|четверга|четвергу", "п'ятниця|п'ятницю|п'ятниці|пятниця|пятницю|пятниці", "субота|суботу|суботи|суботі"],
        nextBefore: "наступний|наступну|наступної|наступного|наступна", nextSkipsWeek: true,
        months: ["січня", "лютого", "березня", "квітня", "травня", "червня", "липня", "серпня", "вересня", "жовтня", "листопада", "грудня"],
        inWord: "через|за", dayUnit: "день|дні|днів", weekUnit: "тиждень|тижні|тижнів", monthUnit: "місяць|місяці|місяців",
        numbers: ["один": 1, "два": 2, "дві": 2, "пару": 2, "три": 3, "чотири": 4, "п'ять": 5, "шість": 6, "сім": 7, "вісім": 8, "дев'ять": 9, "десять": 10],
        numberOptional: true,
        nextWeek: #"наступному\s+тижні|наступного\s+тижня|наступний\s+тиждень"#, weekend: #"(?:на|у|в)\s+вихідн(?:их|і)"#,
        ordinal: "-?го", link: "(?!)", numericNeedsPreposition: false, timeWords: "в|у|о|об"))

    func isDateWord(_ norm: String) -> Bool { Self.due.dateWords.contains(norm) }

    private static let reminder = try! NSRegularExpression(
        pattern: #"^\s*(?:нагадай|нагадайте|нагадати|нагадування)(?:\s+(?:мені|нам|собі))?(?:,?\s+що)?(?!\p{L})"#, options: [.caseInsensitive])
    func reminderPrefix(_ raw: String, words: [Word]) -> Range<String.Index>? { WesternGrammar.prefix(Self.reminder, raw) }

    func findDue(in raw: String, words: [Word], within limit: Range<String.Index>, today: Date, calendar: Calendar) -> DueRules.Match? {
        Self.due.find(in: raw, within: limit, today: today, calendar: calendar)
    }

    // MARK: Имена

    /// Окончание косвенного падежа → именительный. Чередования: Ользі → Ольга, Донцю → Донець.
    private static let endings: [(String, [String])] = [
        ("цеві", ["ець"]), ("цем", ["ець"]), ("цю", ["ець"]), ("ця", ["ець"]),
        ("ській", ["ська"]), ("цькій", ["цька"]), ("ському", ["ський"]), ("цькому", ["цький"]), ("ського", ["ський"]), ("цького", ["цький"]), ("ську", ["ська"]),
        ("ові", ["", "о"]), ("еві", ["ь", "й", ""]), ("єві", ["й"]), ("зі", ["га"]), ("ці", ["ка"]), ("сі", ["ха"]),
        ("ою", ["а"]), ("ею", ["я", "а"]), ("єю", ["я"]), ("ом", ["", "о"]), ("ем", ["ь", ""]), ("єм", ["й"]),
        ("у", ["", "а", "о"]), ("ю", ["я", "й", "ь"]), ("і", ["а", "я", "ь", ""]), ("ї", ["я", "й"]), ("и", ["а"]),
        ("а", ["", "о"]), ("я", ["й", "ь"]), ("о", ["а"]), ("е", ["", "а"]), ("є", ["я"]),
    ]

    static func nominativeGuesses(_ norm: String) -> [String] {
        endings.flatMap { suffix, replacements -> [String] in
            guard norm.hasSuffix(suffix), norm.count - suffix.count >= 2 else { return [] }
            return replacements.map { String(norm.dropLast(suffix.count)) + $0 }
        }
    }

    private static let names: [String: String] = {
        let list = """
        Олександр Олександра Олексій Олекса Альона Аліна Аліса Алла Анастасія Анатолій Ангеліна Андрій Анна Антон Аня Арсен Арсеній Артем Артур \
        Богдан Богдана Борис Вадим Валентин Валентина Валерій Валерія Валя Варвара Василь Василина Вася Вероніка Віка Віктор Вікторія Віталій Вітя \
        Влад Владислав Володимир Вова Галина Ганна Геннадій Георгій Гліб Григорій Гриша Данило Дарина Даринка Денис Діана Діма Дмитро Євген Євгенія \
        Єва Єгор Єлизавета Женя Захар Зіна Злата Зоя Іван Іванка Ігор Ілля Інна Інга Іра Ірина Карина Катерина Катя Кирило Кіра Костянтин Костя \
        Крістіна Христина Ксенія Ксюша Лариса Леся Леонід Ліда Лідія Ліза Лілія Люба Людмила Люда Макар Максим Маргарита Марина Марія Марійка Марічка Маруся Наталочка Іринка Юлька \
        Матвій Микита Микола Михайло Мілана Миша Надія Надя Назар Наталія Наталка Настя Наташа Ніна Оксана Олег Олена Оленка Олеся Ольга Оля Орест \
        Остап Павло Паша Петро Петрик Поліна Роман Руслан Руслана Саша Світлана Святослав Семен Сергій Соломія Софія Соня Станіслав Стас Степан \
        Тамара Таня Тарас Тетяна Тимофій Тимур Толя Уляна Федір Юлія Юля Юра Юрій Яна Ярина Ярослав Ярослава Маша Даша Міша Майкл Джон Марко Лука
        """
        return Dictionary(list.split(whereSeparator: \.isWhitespace).map { (RussianText.normalize(String($0)), String($0)) }, uniquingKeysWith: { a, _ in a })
    }()
    /// Совпадают с обычными словами.
    private static let ambiguous: Set<String> = ["роман", "надія", "люба", "злата", "марко"]

    func firstName(_ w: Word) -> String? {
        if let n = Self.names[w.norm] { return n }
        return Self.nominativeGuesses(w.norm).lazy.compactMap { Self.names[$0] }.first
    }
    func firstNameWithoutSignal(_ w: Word) -> String? {
        guard w.isCapitalized, let n = firstName(w), !Self.ambiguous.contains(RussianText.normalize(n)) else { return nil }
        return n
    }
    func firstNameLowercase(_ w: Word) -> String? {
        guard w.norm.count >= 4, let n = firstName(w), !Self.ambiguous.contains(RussianText.normalize(n)) else { return nil }
        return n
    }

    private static let surnameEnding = #"(?:енко|енку|енком|чук|щук|юк|чуку|щуку|юку|ський|цький|ська|цька|ському|цькому|ській|цькій|ов|єв|ова|єва|ець|цю|цеві|дзе|швілі|ович|евич|ян)$"#
    private static let notSurnames: Set<String> = ["кінець", "стілець", "хлопець", "папірець", "олівець", "місяць", "український", "англійський", "міський", "київський",
                                                   "українська", "англійська", "міська", "план", "роман", "екран", "ресторан"]
    private static let places: Set<String> = ["київ", "києва", "києві", "львів", "львова", "одеса", "одеси", "харків", "україна", "україни", "європа", "польща", "тесла", "гугл"]

    private static func looksLikeSurname(_ w: Word) -> Bool {
        w.isCapitalized && w.norm.count >= 5 && !notSurnames.contains(w.norm) && !places.contains(w.norm)
            && w.norm.range(of: surnameEnding, options: .regularExpression) != nil
    }

    func leadingSurname(_ w: Word) -> String? { Self.looksLikeSurname(w) ? nominative(w) : nil }
    func mayBeName(_ w: Word) -> Bool { !Self.places.contains(w.norm) && !w.forms.contains(where: Self.places.contains) }

    func surname(_ w: Word, after first: Word) -> String? {
        guard w.isCapitalized, firstName(w) == nil else { return nil }
        return nominative(w)
    }

    func nominative(_ w: Word) -> String {
        if let n = firstName(w) { return n }
        let rules: [(String, String)] = [
            ("цеві", "ець"), ("цем", "ець"), ("цю", "ець"), ("енку", "енко"), ("енком", "енко"), ("енка", "енко"),
            ("ському", "ський"), ("цькому", "цький"), ("ського", "ський"), ("цького", "цький"), ("ській", "ська"), ("цькій", "цька"), ("ську", "ська"),
            ("ові", ""), ("йку", "йка"), ("йкою", "йка"), ("ком", "к"), ("ку", "к"), ("ову", "ов"), ("єву", "єв"), ("евичу", "евич"), ("овичу", "ович"),
        ]
        for (suffix, ending) in rules where w.norm.hasSuffix(suffix) && w.norm.count - suffix.count >= 3 {
            return Self.capitalized(w.norm.dropLast(suffix.count) + ending)
        }
        return Self.capitalized(w.text)
    }
}
