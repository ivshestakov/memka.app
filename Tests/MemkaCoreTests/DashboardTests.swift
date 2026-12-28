import Foundation
import Testing
@testable import MemkaCore

/// Хранилище во временной папке; часы идут на минуту вперёд с каждой записью.
private final class Desk {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("memka-dash-\(UUID().uuidString)")
    let store: NoteStore
    let model: DashboardModel
    let ivan: Person, masha: Person
    init(_ seed: (NoteStore, Person, Person) throws -> Void = { _, _, _ in }) throws {
        var clock = ISO8601DateFormatter().date(from: "2026-12-17T09:00:00Z")!
        store = NoteStore(directory: dir, now: { clock += 60; return clock })
        try store.load()
        ivan = try store.addPerson(name: "Иван")
        masha = try store.addPerson(name: "Маша", aliases: ["Мария"])
        try seed(store, ivan, masha)
        model = DashboardModel(store: store)
        let m = model
        store.onChange = { [weak m] in m?.refresh() }
    }
    deinit { try? FileManager.default.removeItem(at: dir) }
    @discardableResult func note(_ text: String, _ p: Person? = nil, due: String? = nil) throws -> Note {
        try store.addNote(text: text, personIds: p.map { [$0.id] } ?? [], due: due.flatMap { Day($0) }, source: .typed)
    }
    /// Состояние без учёта порядка.
    var state: [String] {
        (store.people.map { "\($0)" } + store.notes.map { "\($0)" }).sorted()
    }
    func saved() throws -> NoteStore { let s = NoteStore(directory: dir); try s.load(); return s }
}

@Suite struct DashboardTests {
    /// Карточка открыта, а с другого устройства пришла правка: сохраняем только то, что меняли здесь.
    @Test func openEditorKeepsWhatCameMeanwhile() throws {
        let d = try Desk()
        let opened = try d.note("Позвонить", due: "2027-01-01")
        d.model.refresh()
        var other = opened
        (other.text, other.comment) = ("Позвонить в пять", "по поводу отпуска")
        try d.store.update(other)
        #expect(d.model.editNote(opened.id, text: "Позвонить", comment: "", due: Day("2027-02-02"), opened: opened))
        let now = try #require(d.model.note(opened.id))
        #expect(now.text == "Позвонить в пять" && now.comment == "по поводу отпуска" && now.due == Day("2027-02-02"))
        #expect(d.model.editNote(opened.id, text: "Написать", comment: "", due: nil, opened: opened))
        #expect(d.model.note(opened.id)?.text == "Написать" && d.model.note(opened.id)?.due == nil)
    }

    /// Каждая команда: отмена возвращает ровно прежнее состояние, повтор — новое, и на диске то же.
    @Test func everyCommandUndoesAndRedoes() throws {
        let commands: [(String, (Desk, Note) -> Void)] = [
            ("отметить", { d, n in d.model.toggleDone(n.id) }),
            ("удалить", { d, n in d.model.delete(n.id) }),
            ("в Я", { d, n in d.model.moveNote(n.id, to: .inbox) }),
            ("к Маше", { d, n in d.model.moveNote(n.id, to: .person(d.masha.id)) }),
            ("к новому", { d, n in d.model.moveNote(n.id, to: .newPerson("Олег")) }),
            ("править", { d, n in d.model.editNote(n.id, text: "новый", comment: "так надо", due: Day("2027-01-01")) }),
            ("человек", { d, _ in d.model.editPerson(d.ivan.id, name: "Иван Петров", aliases: ["Ваня"]) }),
            ("архив", { d, _ in d.model.setArchived(d.ivan.id, true) }),
            ("удалить человека", { d, _ in d.model.deletePerson(d.ivan.id) }),
            ("объединить", { d, _ in d.model.mergePerson(d.ivan.id, into: d.masha.id) }),
        ]
        for (name, run) in commands {
            let d = try Desk()
            let n = try d.note("договор", d.ivan)
            let before = d.state
            run(d, n)
            let after = d.state
            #expect(after != before, "\(name): что-то изменилось")
            d.model.undo()
            #expect(d.state == before, "\(name): отмена")
            d.model.redo()
            #expect(d.state == after, "\(name): повтор")
            let disk = try d.saved()
            #expect(disk.notes.map(\.text) == d.store.notes.map(\.text) && disk.people.map(\.name) == d.store.people.map(\.name))
            #expect(disk.notes.map(\.personIds) == d.store.notes.map(\.personIds))
        }
    }

    @Test func undoKeepsNotesCapturedLater() throws {
        let d = try Desk()
        let n = try d.note("старая", d.ivan)
        d.model.delete(n.id)
        try d.note("из окошка", d.ivan)
        d.model.undo()
        #expect(d.store.notes(for: d.ivan.id).count == 2)
    }

    @Test func undoingNewPersonSendsLaterNotesToInbox() throws {
        let d = try Desk()
        let n = try d.note("первая")
        d.model.moveNote(n.id, to: .newPerson("Олег"))
        let oleg = try #require(d.store.people.first { $0.name == "Олег" })
        try d.note("вторая", oleg)
        d.model.undo()
        #expect(!d.store.people.contains { $0.name == "Олег" })
        #expect(Set(d.store.inbox.map(\.text)) == ["первая", "вторая"])
    }

    @Test func mergeMovesNotesAndKeepsNames() throws {
        let d = try Desk()
        try d.note("а", d.ivan); try d.note("б", d.masha)
        d.model.mergePerson(d.ivan.id, into: d.masha.id)
        #expect(d.store.people.map(\.name) == ["Маша"])
        #expect(d.store.people[0].aliases == ["Мария", "Иван"])
        #expect(d.model.openNotes.count == 2 && d.model.section == .person(d.masha.id))
    }

    @Test func renameKeepsOldNameAsAlias() throws {
        let d = try Desk()
        d.model.editPerson(d.masha.id, name: "Мария Иванова", aliases: ["Мария"])
        #expect(d.model.person(d.masha.id)?.aliases == ["Мария", "Маша"])
        d.model.editPerson(d.ivan.id, name: "Иван Петров", aliases: [])
        #expect(d.model.person(d.ivan.id)?.aliases == [])
        #expect(!d.model.editPerson(d.ivan.id, name: "  ", aliases: []))
    }

    @Test func deletingPersonKeepsNotes() throws {
        let d = try Desk()
        try d.note("важное", d.ivan)
        d.model.select(.person(d.ivan.id))
        d.model.deletePerson(d.ivan.id)
        #expect(d.model.section == .inbox && d.model.openNotes.map(\.text) == ["важное"])
    }

    @Test func movingToExistingNameDoesNotDuplicate() throws {
        let d = try Desk()
        let n = try d.note("x")
        d.model.moveNote(n.id, to: .newPerson(" маша "))
        #expect(d.store.people.count == 2 && d.store.notes(for: d.masha.id).count == 1)
    }

    @Test func sortButtonOnlyWhenSomeoneIsFound() throws {
        let d = try Desk()
        try d.note("Купить хлеб")
        #expect(!d.model.canSortInbox)   // разбора ещё нет
        d.model.parser = RuleParser()
        d.model.refresh()
        #expect(!d.model.canSortInbox)
        try d.note("Маша отпуск")
        d.model.refresh()
        #expect(d.model.canSortInbox)
        d.model.reparseInbox()
        #expect(!d.model.canSortInbox && d.model.inboxCount == 1)
        d.model.select(.inbox)
        #expect(d.model.title == "Я")
    }

    @Test func reparseInboxIsOneUndo() throws {
        let d = try Desk()
        for t in ["Донец буклет", "Донец статус", "Купить хлеб", "Маша отпуск"] { try d.note(t) }
        let edited = try d.store.addNote(text: "мой текст", rawText: "Лосев бюджет", source: .typed)
        let before = d.state
        d.model.parser = RuleParser()
        d.model.reparseInbox()
        #expect(d.store.inbox.map(\.text) == ["Купить хлеб"])
        let donets = try #require(d.store.people.first { $0.name == "Донец" })
        #expect(Set(d.store.notes(for: donets.id).map(\.text)) == ["Буклет", "Статус"])
        #expect(d.store.notes(for: d.masha.id).map(\.text) == ["Отпуск"])
        #expect(d.model.note(edited.id)?.text == "мой текст")
        #expect(d.store.people.count == 4)
        d.model.undo()
        #expect(d.state == before)
    }

    @Test func ordering() throws {
        let d = try Desk { s, ivan, masha in
            try s.addNote(text: "без срока старая", personIds: [ivan.id], source: .typed)
            try s.addNote(text: "позже", personIds: [ivan.id], due: Day("2026-12-30"), source: .typed)
            try s.addNote(text: "раньше", personIds: [ivan.id], due: Day("2026-12-18"), source: .typed)
            try s.addNote(text: "без срока новая", personIds: [ivan.id], source: .typed)
            try s.addPerson(name: "Анна")
        }
        #expect(d.model.section == .person(d.ivan.id))   // «Я» пусты — сразу к человеку с делами
        #expect(d.model.openNotes.map(\.text) == ["раньше", "позже", "без срока новая", "без срока старая"])
        #expect(d.model.activePeople.map(\.name) == ["Иван", "Анна", "Маша"])
        try d.note("свежая", d.masha)
        #expect(d.model.activePeople.map(\.name) == ["Маша", "Иван", "Анна"])
    }

    @Test func checkingWalksDownTheList() throws {
        let d = try Desk { s, ivan, _ in
            for t in ["в", "б", "а"] { try s.addNote(text: t, personIds: [ivan.id], source: .typed) }
        }
        let m = d.model
        func selected() -> String? { m.selectedNote.flatMap { m.note($0)?.text } }
        m.focusNotes()
        #expect(selected() == "а")
        m.toggleDone(m.selectedNote!)
        #expect(selected() == "б")
        m.move(by: 1)
        #expect(selected() == "в")
        m.toggleDone(m.selectedNote!)
        #expect(selected() == "б")   // последний ушёл — назад вверх
        m.toggleDone(m.selectedNote!)
        #expect(m.openNotes.isEmpty && m.doneNotes.count == 3 && m.pane == .people)
        m.undo()
        #expect(selected() == "б")
        m.move(by: 100); m.move(by: -100)   // за края не выходит
        m.showDone = true
        #expect(m.doneExpanded)
    }

    @Test func arrowsWalkSections() throws {
        let d = try Desk()
        let m = d.model
        #expect(m.sections == [.inbox] + m.activePeople.map { .person($0.id) })
        m.move(by: 1)
        #expect(m.section == .person(d.ivan.id))
        m.move(by: 10)
        #expect(m.section == .person(d.masha.id))
        m.move(by: -10)
        #expect(m.section == .inbox)
    }

    @Test func searchLooksEverywhere() throws {
        let d = try Desk()
        try d.store.addNote(text: "Про договор", rawText: "напомнить Ивану про договор", personIds: [d.ivan.id], source: .typed)
        let done = try d.note("Ёлка", d.masha)
        d.model.toggleDone(done.id)
        d.model.query = "ивану"
        #expect(d.model.openNotes.map(\.text) == ["Про договор"])
        d.model.query = "елка"
        #expect(d.model.doneNotes.count == 1 && d.model.doneExpanded)
        d.model.query = "маша"
        #expect(d.model.doneNotes.count == 1)
        d.model.select(.inbox)
        #expect(!d.model.isSearching)
    }

    @Test func trashRestores() throws {
        let d = try Desk()
        let n = try d.note("x", d.ivan)
        d.model.delete(n.id)
        #expect(d.model.sections.last == .trash)
        d.model.select(.trash)
        #expect(d.model.openNotes.map(\.id) == [n.id])
        d.model.restore(n.id)
        #expect(d.model.section == .inbox && d.store.notes(for: d.ivan.id).count == 1)
    }

    @Test func failedWriteReportsAndKeepsState() throws {
        let d = try Desk()
        let n = try d.note("x", d.ivan)
        var errors = 0
        d.model.onError = { _ in errors += 1 }
        try FileManager.default.removeItem(at: d.store.dataURL)
        try FileManager.default.createDirectory(at: d.store.dataURL, withIntermediateDirectories: true)
        d.model.toggleDone(n.id)
        #expect(errors == 1 && d.model.note(n.id)?.isDone == false && !d.model.canUndo)
    }

    @Test func archivedPersonHidesButStays() throws {
        let d = try Desk()
        d.model.select(.person(d.ivan.id))
        d.model.setArchived(d.ivan.id, true)
        #expect(d.model.section == .inbox && d.model.archivedPeople.map(\.name) == ["Иван"])
        #expect(!d.model.sections.contains(.person(d.ivan.id)))
        d.model.showArchived = true
        #expect(d.model.sections.contains(.person(d.ivan.id)))
    }
}

@Suite struct WordIsPersonTests {
    let parser = RuleParser()

    @Test(arguments: [
        ("Донец", "Донец буклет", "Донец"), ("Донцу", "Отдать ключи Донцу", "Донец"),
        ("юристу", "Написать юристу про договор", "Юрист"), ("жене", "купить жене цветы", "Жена"),
        ("Роман", "Роман дочитать", "Роман"), ("Козлова", "Козлова отпуск", "Козлова"), ("Оффер", "Оффер кандидату", "Оффер"),
    ])
    func nominative(_ word: String, _ text: String, _ name: String) {
        #expect(parser.person(fromWord: word, in: text, people: []) == .new(name))
    }

    @Test func knownPersonIsOffered() throws {
        let d = try Desk()
        #expect(parser.person(fromWord: "Маше", in: "Маше цветы", people: d.store.people) == .known(d.masha.id))
        #expect(parser.person(fromWord: "нет", in: "Маше цветы", people: d.store.people) == nil)
    }

    @Test func wholeListIsReviewed() throws {
        let d = try Desk()
        d.model.parser = parser
        func add(_ s: String) throws -> Note { try d.store.add(parser.parse(s, people: d.store.people, today: Date()).draft(choosing: parser.parse(s, people: d.store.people, today: Date()).defaultCandidate, source: .typed)) }
        let target = try add("написать юристу про договор")
        let other = try add("Юрист: аренда")
        let lower = try add("Позвонить юристу завтра")
        let mashas = try add("Маша встреча с юристом")      // первой остаётся Маша
        let bread = try add("Купить хлеб")
        let moved = try add("Отдать юристу папку")
        d.model.moveNote(moved.id, to: .person(d.ivan.id))     // решил Иван
        let edited = try add("Юристу оплатить счёт")
        d.model.editNote(edited.id, text: "Счёт юриста", comment: "", due: nil)
        let before = d.state

        let kind = try #require(d.model.person(fromWord: "юристу", in: target.id))
        d.model.declarePerson(kind, in: target.id)
        let lawyer = try #require(d.store.people.first { $0.name == "Юрист" })
        func owner(_ n: Note) -> UUID? { d.model.note(n.id)?.personIds.first }
        #expect(owner(target) == lawyer.id && d.model.note(target.id)?.text == "Написать про договор")
        #expect(owner(other) == lawyer.id && owner(lower) == lawyer.id)
        #expect(owner(mashas) == d.masha.id && owner(bread) == nil && owner(moved) == d.ivan.id)
        #expect(owner(edited) == lawyer.id && d.model.note(edited.id)?.text == "Счёт юриста")
        d.model.undo()
        #expect(d.state == before)
        d.model.redo()
        #expect(owner(target) != nil)
    }

    /// Живая речь: без запятых, несколько предложений.
    @Test func wholePhrases() throws {
        let d = try Desk()
        d.model.parser = parser
        let a = try d.note("Мицуки просят образец ткани у фабрики берем или нет?")
        let b = try d.store.addNote(text: "Мицуки фабрика настаивает на цвете и размере. Попробуем", rawText: "Мицуки фабрика настаивает на цвете и размере. Попробуем.", source: .typed)
        let kind = try #require(d.model.person(fromWord: "Мицуки", in: a.id))
        #expect(kind == .new("Мицуки"))
        d.model.declarePerson(kind, in: a.id)
        let p = try #require(d.store.people.first { $0.name == "Мицуки" })
        #expect(d.store.notes(for: p.id).count == 2 && d.model.inboxCount == 0)
        #expect(d.model.note(a.id)?.text == "Просят образец ткани у фабрики берем или нет?")
        #expect(d.model.note(b.id)?.text == "Фабрика настаивает на цвете и размере. Попробуем")
    }

    @Test func nameStaysAfterAbout() {
        let masha = Person(name: "Маша", createdAt: Date())
        let r = parser.parse("Спросить про Машу завтра", people: [masha], today: Date())
        #expect(r.text(for: r.candidates.first) == "Спросить про Машу")
    }

    /// Слово, которое разбор сам никогда не примет за имя: заметка всё равно уходит к человеку.
    @Test func pointedNoteAlwaysMoves() throws {
        let d = try Desk()
        d.model.parser = parser
        let n = try d.note("купить сосед ключ")
        d.model.declarePerson(.new("Сосед"), in: n.id)
        #expect(d.model.note(n.id)?.personIds.count == 1 && d.model.inboxCount == 0)
    }

    @Test func stats() throws {
        let d = try Desk()
        d.model.parser = parser
        func add(_ s: String, tab: Bool = false) throws -> Note {
            let p = parser.parse(s, people: d.store.people, today: Date())
            return try d.store.add(p.draft(choosing: tab ? nil : p.defaultCandidate, source: .typed))
        }
        func stats() -> ParseStats { ParseStats(notes: d.store.notes, people: d.store.people, since: .distantPast) }
        _ = try add("Маша отпуск")
        _ = try add("Купить хлеб")
        _ = try add("@Иван Роадмап")                              // указан сам — не считается
        #expect(stats().total == 2 && stats().correct == 2)
        _ = try add("Маша в кино", tab: true)                    // выбрал «Я» в окошке
        let wrong = try add("Роадмап на квартал")
        d.model.moveNote(wrong.id, to: .person(d.ivan.id))        // перенёс позже
        #expect(stats().total == 4)
        #expect(stats().misses.map(\.phrase) == ["Роадмап на квартал", "Маша в кино"])
        #expect(stats().misses.map(\.guessed) == [nil, "Маша"] && stats().misses.map(\.actual) == ["Иван", nil])
        d.model.editPerson(d.masha.id, name: "Мария Смирнова", aliases: [])   // переименование — не промах
        #expect(stats().misses.count == 2)
        d.model.mergePerson(d.masha.id, into: d.ivan.id)          // и объединение тоже
        #expect(stats().misses.count == 2)
        d.model.undo(); d.model.undo(); d.model.undo()
        #expect(stats().misses.count == 1)
        #expect(ParseStats(notes: d.store.notes, people: d.store.people, since: .distantFuture).total == 0)
        #expect(try d.saved().notes.map(\.guess) == d.store.notes.map(\.guess))
    }
}

@Suite struct TodayTests {
    let today = Day("2027-01-01")!

    @Test(arguments: [
        ("2027-01-01", "сегодня"), ("2026-12-31", "вчера"), ("2026-12-30", "позавчера"), ("2026-12-29", "3 дня назад"),
        ("2026-12-27", "5 дней назад"), ("2026-12-21", "11 дней назад"), ("2026-12-11", "21 день назад"), ("2027-01-02", nil),
    ])
    func label(_ due: String, _ expected: String?) { #expect(Day(due)!.dueLabel(today: today) == expected) }

    @Test func dueNotes() throws {
        let d = try Desk()
        let a = try d.note("сегодня", d.ivan, due: "2027-01-01")
        let b = try d.note("давно", due: "2026-12-20")
        let c = try d.note("вчера", d.masha, due: "2026-12-31")
        try d.note("завтра", due: "2027-01-02")
        try d.note("без срока")
        func shown() -> [String] { d.model.dueNotes(today: today).map(\.text) }
        #expect(shown() == ["давно", "вчера", "сегодня"])
        d.model.toggleDone(b.id)
        #expect(shown() == ["вчера", "сегодня"])
        d.model.undo()
        #expect(shown().count == 3)
        d.model.delete(a.id)
        d.model.setArchived(d.masha.id, true)
        #expect(shown() == ["давно"])
        d.model.reveal(c.id)
        #expect(d.model.section == .person(d.masha.id) && d.model.selectedNote == c.id)
    }
}
