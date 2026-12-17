import Foundation
import NaturalLanguage

/// Язык короткой фразы. Системный определитель на трёх словах ошибается, поэтому к нему — алфавит и наши словари.
enum LanguageDetector {
    static func detect(_ s: String, preferred: Language) -> Language {
        let words = s.split { !($0.isLetter || $0 == "'" || $0 == "’") }.map { RussianText.normalize(String($0)) }
        guard !words.isEmpty else { return preferred }
        let cyrillic = words.filter(RussianText.isCyrillic).count
        func hits(_ l: Language) -> Double { Double(words.filter((vocabulary[l] ?? []).contains).count) }

        // При равенстве — кириллица: латинское слово в русской фразе обычно название.
        if cyrillic * 2 >= words.count {
            let letters = Set(s.lowercased())
            let uk = hits(.uk) + (letters.isDisjoint(with: "іїєґ") ? 0 : 2)
            let ru = hits(.ru) + (letters.isDisjoint(with: "ыэъё") ? 0 : 2)
            return uk == ru ? (preferred == .uk ? .uk : .ru) : uk > ru ? .uk : .ru
        }

        let latin: [Language] = [.en, .it, .es, .pt, .de, .fr]
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = latin.map { NLLanguage($0.rawValue) }
        recognizer.processString(s)
        let guesses = recognizer.languageHypotheses(withMaximum: latin.count)
        func score(_ l: Language) -> Double {
            (guesses[NLLanguage(l.rawValue)] ?? 0) + 0.4 * hits(l) + (l == preferred ? 0.2 : 0)
        }
        return latin.max { score($0) < score($1) } ?? .en
    }

    /// Слова, по которым узнаётся язык: сигналы, предлоги, сроки.
    private static let vocabulary: [Language: Set<String>] = Grammars.all.mapValues { g in
        var v = g.personPrepositions.union(g.personVerbs).union(g.blockingPrepositions).union(g.speechVerbs).union(g.beforeName)
        switch g {
        case let w as WesternGrammar: v.formUnion(w.lexicon.due.dateWords); v.formUnion(w.lexicon.common)
        case is UkrainianGrammar: v.formUnion(UkrainianGrammar.due.dateWords); v.formUnion(UkrainianGrammar.common)
        default: v.formUnion(["завтра", "сегодня", "послезавтра", "неделю", "пятницу", "среду", "понедельник", "что", "напомни", "купить", "нужно", "и"])
        }
        return v
    }
}
