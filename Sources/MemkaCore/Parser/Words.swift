import Foundation
import NaturalLanguage

/// Слово фразы с позицией и формами, по которым его сравниваем с именами.
struct Word {
    let range: Range<String.Index>
    let text: String
    /// Нижний регистр, ё → е.
    let norm: String
    /// Лемма (начальная форма) от NLTagger, нормализованная; если нет — `norm`.
    let lemma: String
    /// Лемматизатор считает слово именем собственным: «загорского» → «Загорский», но «нового» → «новый».
    let lemmaIsProper: Bool
    /// Лемматизатор такого слова не знает: редкая фамилия («Синичкин») или жаргон («роадмап»).
    let isUnknown: Bool
    let isCapitalized: Bool
    /// Первое слово предложения: заглавная буква тут ничего не говорит.
    let atSentenceStart: Bool
    /// Сразу после `@`.
    let afterAt: Bool
    /// Возможные именительные формы: само слово, лемма, догадки по окончаниям.
    let forms: Set<String>
    /// Система распознала тип имени: человек; место или организация (для ru и uk — всегда false).
    var isPersonal = false
    var isPlace = false
    var isUkrainian = false
    var isLatin: Bool { !RussianText.isCyrillic(norm) }
    var isNumber: Bool { text.allSatisfy(\.isNumber) }
}

enum RussianText {
    static func normalize(_ s: String) -> String {
        let lower = s.lowercased().replacingOccurrences(of: "ё", with: "е").replacingOccurrences(of: "’", with: "'")
        // Латиница — без диакритики: «María» = «maria». Кириллицу не трогаем: «й» превратилась бы в «и».
        guard lower.unicodeScalars.contains(where: { (0xC0...0x24F).contains($0.value) || (0x300...0x36F).contains($0.value) }) else { return lower }
        return String(lower.map { c in
            guard let v = c.unicodeScalars.first?.value, v < 0x250 else { return c }
            return String(c).folding(options: .diacriticInsensitive, locale: nil).first ?? c
        })
    }

    static func isCyrillic(_ s: String) -> Bool { s.unicodeScalars.contains { (0x400...0x4FF).contains($0.value) } }
    static func hasUkrainianLetters(_ s: String) -> Bool { s.contains { "іїєґ".contains($0) } }

    /// «Донець» и «Донец», «Марія» и «Мария» — одно имя.
    static func foldUkrainian(_ s: String) -> String {
        String(s.compactMap { c -> Character? in
            switch c {
            case "і", "ї": "и"
            case "є": "е"
            case "ґ": "г"
            case "ь", "'": nil
            default: c
            }
        })
    }

    /// Как имя пишут латиницей: «Юлия» → yuliya, yulia, iuliia, julia.
    static func latinSpellings(_ s: String) -> Set<String> {
        let table: [Character: [String]] = [
            "а": ["a"], "б": ["b"], "в": ["v", "w"], "г": ["g", "h"], "ґ": ["g"], "д": ["d"], "е": ["e", "ye"], "є": ["ye", "ie"], "ж": ["zh", "j"],
            "з": ["z"], "и": ["i", "y"], "і": ["i"], "ї": ["yi", "i"], "й": ["y", "i", ""], "к": ["k", "c"], "л": ["l"], "м": ["m"], "н": ["n"],
            "о": ["o"], "п": ["p"], "р": ["r"], "с": ["s"], "т": ["t"], "у": ["u"], "ф": ["f"], "х": ["kh", "h"], "ц": ["ts", "c"],
            "ч": ["ch"], "ш": ["sh"], "щ": ["shch", "sch"], "ъ": [""], "ы": ["y"], "ь": [""], "э": ["e"], "ю": ["yu", "iu", "ju", "u"], "я": ["ya", "ia", "ja", "a"],
        ]
        var out: Set<String> = [""]
        for c in s {
            let options = table[c] ?? [String(c)]
            // Длинные имена: дальше — только основной вариант, иначе перебор разрастается.
            out = Set(out.flatMap { head in (out.count > 200 ? [options[0]] : options).map { head + $0 } })
        }
        return out
    }

    /// Окончание косвенного падежа → возможные окончания именительного. Длинные — первыми.
    /// Закрывают то, что лемматизатор делает неверно или не знает (Ане → «Ана», редкие имена, фамилии).
    private static let endings: [(String, [String])] = [
        ("ией", ["ия"]), ("ием", ["ий"]), ("ьей", ["ья"]),
        ("ии", ["ия", "ий"]), ("ию", ["ия", "ий"]), ("ье", ["ья"]), ("ьи", ["ья"]), ("ью", ["ья"]),
        ("ой", ["а"]), ("ей", ["я", "ь"]), ("ом", [""]), ("ем", ["й", "ь"]), ("ым", [""]),
        ("у", ["", "а"]), ("ю", ["я", "й", "ь"]), ("а", [""]), ("я", ["й", "ь"]),
        ("е", ["а", "я", ""]), ("и", ["а", "я", "ь"]), ("ы", ["а"]),
    ]

    /// Догадки об именительном падеже: «ане» → «аня», «ана», «ан»… Сравниваются только с известными именами.
    static func nominativeGuesses(_ norm: String) -> [String] {
        var out: [String] = []
        for (suffix, replacements) in endings where norm.hasSuffix(suffix) && norm.count - suffix.count >= 2 {
            let stem = String(norm.dropLast(suffix.count))
            out += replacements.map { stem + $0 }
        }
        return out
    }
}

/// Разметка NLTagger. Один экземпляр на парсер (создание дорогое), только с одного потока.
final class Lemmatizer {
    struct Tag { var lemma: String?; var isPersonal = false; var isPlace = false }
    private let lemmas = NLTagger(tagSchemes: [.lemma])
    private let full = NLTagger(tagSchemes: [.lemma, .nameType])
    /// К остальным языкам `NLTagger` не обращаемся: спросив без данных, процесс не увидит их до перезапуска (`LanguageData`).
    var languages = Set(LanguageData.supported)

    /// Слово (по его началу в строке) → лемма, как её дал NLTagger (имена собственные — с заглавной), и тип имени.
    /// Нет данных — пусто, как и от самого NLTagger. Украинского он не знает; русские имена по типу не находит.
    func tags(in s: String, _ language: Language) -> [String.Index: Tag] {
        guard !s.isEmpty, languages.contains(language) else { return [:] }
        let tagger = language == .ru ? lemmas : full
        tagger.string = s
        tagger.setLanguage(NLLanguage(language.rawValue), range: s.startIndex..<s.endIndex)
        var out: [String.Index: Tag] = [:]
        tagger.enumerateTags(in: s.startIndex..<s.endIndex, unit: .word, scheme: .lemma,
                             options: [.omitWhitespace, .omitPunctuation]) { tag, range in
            var t = Tag(lemma: tag.flatMap { $0.rawValue.isEmpty ? nil : $0.rawValue })
            if language != .ru {
                let type = tagger.tag(at: range.lowerBound, unit: .word, scheme: .nameType).0
                t.isPersonal = type == .personalName
                t.isPlace = type == .placeName || type == .organizationName
            }
            out[range.lowerBound] = t
            return true
        }
        return out
    }
}

enum Tokenizer {
    /// Слова: буквы и цифры, дефис/апостроф внутри слова («Анна-Мария», «д'Артаньян»).
    static func words(in s: String, tags: [String.Index: Lemmatizer.Tag], language: Language) -> [Word] {
        var result: [Word] = []
        var i = s.startIndex
        while i < s.endIndex {
            guard isWordChar(s[i]) else { i = s.index(after: i); continue }
            let start = i
            while i < s.endIndex {
                if isWordChar(s[i]) { i = s.index(after: i); continue }
                let next = s.index(after: i)
                if "-'’".contains(s[i]), next < s.endIndex, isWordChar(s[next]) {
                    // «d'Anna», «all'avvocato»: предлог — отдельное слово.
                    if s[i] != "-", language == .fr || language == .it, s.distance(from: start, to: i) <= 4 { break }
                    i = next
                    continue
                }
                break
            }
            let range = start..<i
            let text = String(s[range])
            let norm = RussianText.normalize(text)
            let tag = tags[start]
            let rawLemma = tag?.lemma
            let lemma = rawLemma.map(RussianText.normalize) ?? norm
            var forms: Set<String> = [norm, lemma]
            switch language {
            case .ru: forms.formUnion(RussianText.nominativeGuesses(norm))
            case .uk: forms.formUnion(UkrainianGrammar.nominativeGuesses(norm))
            default: if let owner = WesternGrammar.withoutPossessive(norm, language) { forms.insert(owner) }
            }
            result.append(Word(
                range: range, text: text, norm: norm, lemma: lemma,
                lemmaIsProper: rawLemma?.first?.isUppercase == true,
                isUnknown: rawLemma == nil && language != .uk,
                isCapitalized: text.first?.isUppercase == true,
                atSentenceStart: isSentenceStart(s, before: start),
                afterAt: start > s.startIndex && s[s.index(before: start)] == "@",
                forms: forms,
                isPersonal: tag?.isPersonal ?? false,
                isPlace: tag?.isPlace ?? false,
                isUkrainian: language == .uk
            ))
        }
        return result
    }

    private static func isWordChar(_ c: Character) -> Bool { c.isLetter || c.isNumber }

    private static func isSentenceStart(_ s: String, before index: String.Index) -> Bool {
        var j = index
        while j > s.startIndex {
            j = s.index(before: j)
            let c = s[j]
            if c == "@" || c.isWhitespace && !c.isNewline || "«\"(—–-".contains(c) { continue }
            return ".!?…\n".contains(c) || c.isNewline
        }
        return true
    }
}

enum TextCleanup {
    /// Убирает куски и приводит остаток в порядок: пробелы, запятые, первая буква.
    static func compose(_ raw: String, removing ranges: [Range<String.Index>]) -> String {
        var kept = ""
        var cursor = raw.startIndex
        for r in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if r.lowerBound > cursor { kept += raw[cursor..<r.lowerBound] }
            if r.upperBound > cursor { cursor = r.upperBound }
            kept += " "
        }
        if cursor < raw.endIndex { kept += raw[cursor...] }
        return tidy(kept)
    }

    static func tidy(_ s: String) -> String {
        var t = s
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #" +([,.!?;:])"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"[,;:]+(\s*[,;:.!?])"#, with: "$1", options: .regularExpression)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:—–-"))
        while t.hasSuffix(",") || t.hasSuffix(";") || t.hasSuffix(":") { t.removeLast() }
        if t.hasSuffix("."), !t.hasSuffix("..") { t.removeLast() }
        t = t.trimmingCharacters(in: .whitespaces)
        if let first = t.first { t = first.uppercased() + t.dropFirst() }
        return t
    }
}
