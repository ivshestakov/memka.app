import Foundation
import Testing
@testable import MemkaCore

@Suite struct LanguageDataTests {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func notes(_ phrases: [String]) -> [Note] {
        phrases.enumerated().map { i, p in Note(text: p, rawText: p, createdAt: now.addingTimeInterval(Double(i)), source: .typed) }
    }

    @Test func chosenPhraseLanguageIsTheOnlyOne() {
        let french = notes(Array(repeating: "Appeler le docteur demain", count: 5))
        #expect(LanguageData.wanted(phraseLanguage: .de, interface: .ru, notes: french) == [.de])
        #expect(LanguageData.wanted(phraseLanguage: .uk, interface: .ru, notes: french) == [])
    }

    @Test func automaticTakesInterfaceAndLanguagesOfNotes() {
        #expect(LanguageData.wanted(phraseLanguage: nil, interface: .ru, notes: []) == [.ru])
        #expect(LanguageData.wanted(phraseLanguage: nil, interface: .uk, notes: []) == [])
        let french = "Appeler le docteur demain"
        #expect(LanguageData.wanted(phraseLanguage: nil, interface: .ru, notes: notes([french, french])) == [.ru])
        #expect(LanguageData.wanted(phraseLanguage: nil, interface: .ru, notes: notes([french, french, french])) == [.ru, .fr])
        // Старые заметки не в счёт.
        let old = notes([french, french, french] + Array(repeating: "Купить хлеб завтра", count: 200))
        #expect(LanguageData.wanted(phraseLanguage: nil, interface: .ru, notes: old) == [.ru])
    }

    @Test func asksOnceAWeek() {
        let day = 86400.0
        let asked = ["fr": now.addingTimeInterval(-6 * day), "en": now.addingTimeInterval(-7 * day), "de": now.addingTimeInterval(day)]
        #expect(LanguageData.due([.fr, .en, .de, .es], asked: asked, now: now) == [.en, .de, .es])
    }

    @Test func reportSurvivesTheTrip() {
        for r in [LanguageData.Report.available([.ru, .en]), .available([]), .asked([.fr])] {
            #expect(LanguageData.Report(r.line) == r)
        }
        #expect(LanguageData.Report("") == nil)
        #expect(LanguageData.Report("noise ru") == nil)
    }

    @Test func parserWorksWithoutDataAndPicksItUpLater() {
        let parser = RuleParser()
        parser.taggedLanguages = []
        let maria = Person(name: "Мария", createdAt: now)
        func who() -> PersonCandidate.Kind? { parser.parse("Позвонить Марии завтра", people: [maria], today: now).defaultCandidate?.kind }
        #expect(who() == .known(maria.id))
        parser.taggedLanguages = [.ru]
        #expect(who() == .known(maria.id))
    }
}
