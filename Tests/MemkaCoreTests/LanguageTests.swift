import Foundation
import NaturalLanguage
import Testing
@testable import MemkaCore

/// Вторник, 15 декабря 2026.
private let today: Date = {
    var c = DateComponents(); (c.year, c.month, c.day, c.hour) = (2026, 12, 15, 12)
    return Calendar.current.date(from: c)!
}()
private let people: [Person] = ["Маша", "Донец", "Олексій", "Mike", "Anna Rossi", "João Silva", "María", "Müller"].map { Person(name: $0, createdAt: today) }

/// `who`: имя известного, «+Имя» — новый, nil — «Я». `due` nil — срока нет.
struct Phrase: Sendable, CustomTestStringConvertible {
    let language: Language, phrase: String, who: String?, due: String?, text: String, comment: String?
    init(_ l: Language, _ p: String, _ who: String?, _ due: String?, _ text: String, _ comment: String? = nil) {
        (language, phrase, self.who, self.due, self.text, self.comment) = (l, p, who, due, text, comment)
    }
    var testDescription: String { "\(language.rawValue): \(phrase)" }
}

let phrases: [Phrase] = [
    // English
    .init(.en, "Remind me to call Mike tomorrow because he asked", "Mike", "2026-12-16", "Call", "because he asked"),
    .init(.en, "call mike on friday", "Mike", "2026-12-18", "Call"),
    .init(.en, "Ask Sarah Connor about the report", "+Sarah Connor", nil, "Ask about the report"),
    .init(.en, "Send the contract to Masha next week", "Маша", "2026-12-21", "Send the contract"),
    .init(.en, "Buy milk", nil, nil, "Buy milk"),
    .init(.en, "Book a flight to Paris in 2 weeks", nil, "2026-12-29", "Book a flight to Paris"),
    .init(.en, "Kowalski leaflet page", "+Kowalski", nil, "Leaflet page"),
    .init(.en, "Mike's report by December 20th", "Mike", "2026-12-20", "Report"),
    .init(.en, "Pay the invoice on 19/12", nil, "2026-12-19", "Pay the invoice"),
    .init(.en, "Check the API 24/7 support", nil, nil, "Check the API 24/7 support"),
    .init(.en, "Meeting next Friday", nil, "2026-12-25", "Meeting"),
    .init(.en, "Mike asked to write to Emma", "+Emma", nil, "Mike asked to write"),
    .init(.en, "Pay for Netflix the day after tomorrow", nil, "2026-12-17", "Pay for Netflix"),
    .init(.en, "Buy 1.5 l of milk", nil, nil, "Buy 1.5 l of milk"),
    // Українська
    .init(.uk, "Нагадай мені зателефонувати Оксані завтра, бо вона просила", "+Оксана", "2026-12-16", "Зателефонувати", "бо вона просила"),
    .init(.uk, "Написати Донцю про звіт у п'ятницю", "Донец", "2026-12-18", "Написати про звіт"),
    .init(.uk, "Спитати в Ольги, чи їде", "+Ольга", nil, "Спитати в Ольги, чи їде"),
    .init(.uk, "Передати Олексію ключі через тиждень", "Олексій", "2026-12-22", "Передати ключі"),
    .init(.uk, "Купити хліб", nil, nil, "Купити хліб"),
    .init(.uk, "Ковальчук підписати угоду", "+Ковальчук", nil, "Підписати угоду"),
    .init(.uk, "Зустріч у Києві наступного тижня", nil, "2026-12-21", "Зустріч у Києві"),
    .init(.uk, "Сплатити рахунок до 20 грудня", nil, "2026-12-20", "Сплатити рахунок"),
    .init(.uk, "Подзвонити Тарасові Шевченку післязавтра", "+Тарас Шевченко", "2026-12-17", "Подзвонити"),
    .init(.uk, "Привітати Марійку", "+Марійка", nil, "Привітати"),
    // Italiano
    .init(.it, "Ricordami di chiamare Giulia domani perché ha chiesto", "+Giulia", "2026-12-16", "Chiamare", "perché ha chiesto"),
    .init(.it, "Chiedere a Marco Bianchi il contratto entro venerdì", "+Marco Bianchi", "2026-12-18", "Chiedere il contratto"),
    .init(.it, "Comprare il pane", nil, nil, "Comprare il pane"),
    .init(.it, "Scrivere ad Anna dopodomani", "Anna Rossi", "2026-12-17", "Scrivere"),
    .init(.it, "Ferrero contratto", "+Ferrero", nil, "Contratto"),
    .init(.it, "Riunione venerdì prossimo", nil, "2026-12-18", "Riunione"),
    .init(.it, "Pagare l'affitto tra una settimana", nil, "2026-12-22", "Pagare l'affitto"),
    .init(.it, "Chiedere a Giulia perché non viene", "+Giulia", nil, "Chiedere perché non viene"),
    .init(.it, "Prenotare il volo per Roma il 3 gennaio", nil, "2027-01-03", "Prenotare il volo per Roma"),
    // Español
    .init(.es, "Recuérdame llamar a María mañana porque lo pidió", "María", "2026-12-16", "Llamar", "porque lo pidió"),
    .init(.es, "Enviar el informe a Carlos el viernes", "+Carlos", "2026-12-18", "Enviar el informe"),
    .init(.es, "Comprar pan por la mañana", nil, nil, "Comprar pan por la mañana"),
    .init(.es, "García contrato", "+García", nil, "Contrato"),
    .init(.es, "Pagar el alquiler dentro de 3 días", nil, "2026-12-18", "Pagar el alquiler"),
    .init(.es, "Hablar con Lucía la semana que viene", "+Lucía", "2026-12-21", "Hablar"),
    .init(.es, "Reunión el 19 de diciembre", nil, "2026-12-19", "Reunión"),
    .init(.es, "Preguntar a Maria pasado mañana", "María", "2026-12-17", "Preguntar"),
    // Português
    .init(.pt, "Lembra-me de ligar ao João amanhã porque ele pediu", "João Silva", "2026-12-16", "Ligar", "porque ele pediu"),
    .init(.pt, "Falar com a Beatriz na sexta-feira", "+Beatriz", "2026-12-18", "Falar"),
    .init(.pt, "Comprar pão e leite", nil, nil, "Comprar pão e leite"),
    .init(.pt, "Enviar o contrato para o Tiago daqui a duas semanas", "+Tiago", "2026-12-29", "Enviar o contrato"),
    .init(.pt, "Ferreira contrato", "+Ferreira", nil, "Contrato"),
    .init(.pt, "Pagar a renda até 5 de janeiro", nil, "2027-01-05", "Pagar a renda"),
    .init(.pt, "Reunião na segunda", nil, "2026-12-21", "Reunião"),
    .init(.pt, "Fazer a segunda parte do relatório", nil, nil, "Fazer a segunda parte do relatório"),
    // Deutsch
    .init(.de, "Erinnere mich daran, Anna morgen anzurufen, weil sie gefragt hat", "Anna Rossi", "2026-12-16", "Anzurufen", "weil sie gefragt hat"),
    .init(.de, "Mit Herrn Müller am Freitag über den Vertrag sprechen", "Müller", "2026-12-18", "Über den Vertrag sprechen"),
    .init(.de, "Brot kaufen", nil, nil, "Brot kaufen"),
    .init(.de, "Schmidt Vertrag", "+Schmidt", nil, "Vertrag"),
    .init(.de, "Sabine in zwei Wochen schreiben", "+Sabine", "2026-12-29", "Schreiben"),
    .init(.de, "Rechnung bis 20. Dezember bezahlen", nil, "2026-12-20", "Rechnung bezahlen"),
    .init(.de, "Termin am Morgen vorbereiten", nil, nil, "Termin am Morgen vorbereiten"),
    .init(.de, "Bericht übermorgen an Thomas schicken", "+Thomas", "2026-12-17", "Bericht schicken"),
    .init(.de, "Zahnarzt nächste Woche", nil, "2026-12-21", "Zahnarzt"),
    // Français
    .init(.fr, "Rappelle-moi d'appeler Pierre demain parce qu'il l'a demandé", "+Pierre", "2026-12-16", "Appeler", "parce qu'il l'a demandé"),
    .init(.fr, "Envoyer le contrat à Camille vendredi", "+Camille", "2026-12-18", "Envoyer le contrat"),
    .init(.fr, "Acheter du pain", nil, nil, "Acheter du pain"),
    .init(.fr, "Parler avec Sophie Martin du rapport après-demain", "+Sophie Martin", "2026-12-17", "Parler du rapport"),
    .init(.fr, "Dupont contrat", "+Dupont", nil, "Contrat"),
    .init(.fr, "Payer le loyer dans trois jours", nil, "2026-12-18", "Payer le loyer"),
    .init(.fr, "Réunion la semaine prochaine", nil, "2026-12-21", "Réunion"),
    .init(.fr, "Écrire à Masha d'ici vendredi", "Маша", "2026-12-18", "Écrire"),
    // Каверзные
    .init(.en, "May invoice", nil, nil, "May invoice"),
    .init(.en, "Leaflet fix", nil, nil, "Leaflet fix"),
    .init(.en, "PDF export", nil, nil, "PDF export"),
    .init(.en, "Order a new monitor", nil, nil, "Order a new monitor"),
    .init(.en, "Donets one page leaflet", "Донец", nil, "One page leaflet"),
    .init(.en, "Tell Anna and Mike about Monday", "Anna Rossi", "2026-12-21", "Tell and Mike about"),
    .init(.it, "Ordinare la stampante nuova", nil, nil, "Ordinare la stampante nuova"),
    .init(.it, "Contratto da firmare oggi", nil, "2026-12-15", "Contratto da firmare"),
    .init(.es, "Reservar mesa esta noche", nil, "2026-12-15", "Reservar mesa esta noche"),
    .init(.es, "Factura de enero", nil, nil, "Factura de enero"),
    .init(.pt, "Marcar dentista", nil, nil, "Marcar dentista"),
    .init(.pt, "Encomendar a impressora", nil, nil, "Encomendar a impressora"),
    .init(.de, "Neue Rechnung an Kunden schicken", nil, nil, "Neue Rechnung an Kunden schicken"),
    .init(.de, "Drucker bestellen", nil, nil, "Drucker bestellen"),
    .init(.de, "Vertrag mit Vermieter klären", nil, nil, "Vertrag mit Vermieter klären"),
    .init(.fr, "Commander une imprimante", nil, nil, "Commander une imprimante"),
    .init(.fr, "Facture de mars", nil, nil, "Facture de mars"),
    .init(.fr, "Réserver une table ce soir", nil, "2026-12-15", "Réserver une table ce soir"),
    .init(.uk, "Замовити новий монітор", nil, nil, "Замовити новий монітор"),
    .init(.uk, "Рахунок від Іваненка оплатити сьогодні", "+Іваненко", "2026-12-15", "Рахунок оплатити"),
]

@Suite struct LanguageTests {
    let parser = RuleParser()

    /// Имена в этих фразах узнаёт только языковой движок macOS (фамилии нет в наших словарях, «asked» — форма «ask»).
    /// Система держит его данные не всегда и догружает сама; без них фраза разбирается хуже — это не ошибка правил.
    private static let needSystemData: Set<String> = ["García contrato", "Dupont contrat", "Mike asked to write to Emma"]

    private static func hasSystemData(_ l: Language) -> Bool {
        let schemes = NLTagger.availableTagSchemes(for: .word, language: NLLanguage(l.rawValue))
        return schemes.contains(.lemma) && schemes.contains(.nameType)
    }

    private func check(_ p: Phrase, _ parser: RuleParser) {
        guard Self.needSystemData.contains(p.phrase), !Self.hasSystemData(p.language) else { return verify(p, parser) }
        withKnownIssue("на этом Mac нет языковых данных macOS: \(p.language)", isIntermittent: true) { verify(p, parser) }
    }

    private func verify(_ p: Phrase, _ parser: RuleParser) {
        let r = parser.parse(p.phrase, people: people, today: today)
        let who: String? = switch r.defaultCandidate?.kind {
        case .known(let id)?: people.first { $0.id == id }!.name
        case .new(let name)?: "+" + name
        case nil: nil
        }
        #expect(who == p.who, "кто")
        #expect(r.due?.description == p.due, "срок")
        #expect(r.text(for: r.defaultCandidate) == p.text, "текст")
        #expect(r.comment == p.comment, "комментарий")
    }

    @Test(arguments: phrases) func automatic(_ p: Phrase) {
        #expect(LanguageDetector.detect(p.phrase, preferred: .ru) == p.language, "язык")
        check(p, parser)
    }

    @Test(arguments: phrases) func chosenLanguage(_ p: Phrase) {
        let fixed = RuleParser()
        fixed.language = p.language
        check(p, fixed)
    }

    /// Русское остаётся русским, даже когда система уверена в другом.
    @Test(arguments: ["Донец буклет", "Синичкин статус", "Мицуки просят образец ткани у фабрики", "Оплатить Netflix", "Статус API", "Иван", "Договор"])
    func russianStaysRussian(_ s: String) {
        #expect(LanguageDetector.detect(s, preferred: .ru) == .ru)
        #expect(LanguageDetector.detect(s, preferred: .en) == .ru)
    }

    @Test func latinSpellings() {
        for (name, latin) in [("маша", "masha"), ("юлия", "julia"), ("юлия", "yulia"), ("галина", "galina"), ("галина", "halina"), ("мицуки", "mitsuki")] {
            #expect(RussianText.latinSpellings(name).contains(latin), "\(name) \(latin)")
        }
    }

    @Test func searchIgnoresAccents() { #expect(RussianText.normalize("João Müller Йод ёж") == "joao muller йод еж") }
}
