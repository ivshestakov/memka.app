import Foundation
import NaturalLanguage

/// Языковые данные macOS для `NLTagger`: по ним узнаются незнакомые имена. Система держит их не всегда —
/// чистит, когда мало места, — но догружает по просьбе.
///
/// Ответ «данных нет» запоминается процессом до перезапуска. Поэтому `available` и `request` вызывает только
/// вспомогательный процесс (`--language-data`), а Memka берётся за язык, когда тот сообщит, что данные есть.
public enum LanguageData {
    /// Языки, для которых у системы такие данные бывают: украинского нет.
    public static let supported: [Language] = Language.allCases.filter { $0 != .uk }

    /// Набор весит 50–190 МБ: на полном диске система чистила бы его, а мы качали бы по кругу.
    static let interval: TimeInterval = 7 * 86400

    /// Какие языки нужны этому человеку: выбранный для фраз, иначе язык интерфейса и те, на которых он пишет.
    /// Одной-двух фраз мало: короткая фраза определяется и неверно.
    public static func wanted(phraseLanguage: Language?, interface: Language, notes: [Note]) -> [Language] {
        if let phraseLanguage { return supported.filter { $0 == phraseLanguage } }
        let recent = notes.sorted { $0.createdAt > $1.createdAt }.prefix(200)
        let counts = Dictionary(grouping: recent) { LanguageDetector.detect($0.rawText, preferred: interface) }.mapValues(\.count)
        return supported.filter { $0 == interface || (counts[$0] ?? 0) >= 3 }
    }

    /// О каких пора просить: `asked` — код языка → когда просили в последний раз.
    public static func due(_ languages: [Language], asked: [String: Date], now: Date) -> [Language] {
        languages.filter { l in
            guard let last = asked[l.rawValue] else { return true }
            // Дата из будущего — часы переводили: не ждать её.
            return last > now || now.timeIntervalSince(last) >= interval
        }
    }

    // MARK: Только во вспомогательном процессе

    public static func available() -> [Language] {
        supported.filter { l in
            let schemes = NLTagger.availableTagSchemes(for: .word, language: NLLanguage(l.rawValue))
            return schemes.contains(.lemma) && (l == .ru || schemes.contains(.nameType))
        }
    }

    /// Ответа можно не дождаться вовсе — готовность видна по `available` в новом процессе.
    public static func request(_ l: Language) {
        for scheme in l == .ru ? [NLTagScheme.lemma] : [.lemma, .nameType] {
            NLTagger.requestAssets(for: NLLanguage(l.rawValue), tagScheme: scheme) { _, _ in }
        }
    }

    // MARK: Что помощник пишет в вывод

    /// Строка вывода: «available ru en», «asked fr».
    public enum Report: Equatable, Sendable {
        case available([Language]), asked([Language])

        public init?(_ line: String) {
            let words = line.split(separator: " ").map(String.init)
            let languages = words.dropFirst().compactMap(Language.init(rawValue:))
            switch words.first {
            case "available": self = .available(languages)
            case "asked": self = .asked(languages)
            default: return nil
            }
        }

        public var line: String {
            switch self {
            case .available(let l): (["available"] + l.map(\.rawValue)).joined(separator: " ")
            case .asked(let l): (["asked"] + l.map(\.rawValue)).joined(separator: " ")
            }
        }
    }
}
