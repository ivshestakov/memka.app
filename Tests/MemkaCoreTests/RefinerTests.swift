import Foundation
import Testing
@testable import MemkaCore

private let today = Day("2026-12-17")!
private let now = ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z")!
private let people = [Person(name: "Аня", aliases: ["Анна"], createdAt: now), Person(name: "Донец", createdAt: now), Person(name: "Старый", createdAt: now, archivedAt: now)]

private func reply(_ person: String?, _ task: String, comment: String? = nil, due: String? = nil, stop: String = "end_turn") -> Data {
    let answer: [String: Any] = ["person": person ?? NSNull(), "task": task, "comment": comment ?? NSNull(), "due": due ?? NSNull()]
    let text = String(decoding: try! JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
    return try! JSONSerialization.data(withJSONObject: [
        "content": [["type": "thinking", "thinking": "", "signature": "x"], ["type": "text", "text": text]], "stop_reason": stop,
    ] as [String: Any])
}

@Suite struct RefinerTests {
    private func refine(_ data: Data, status: Int = 200) async throws -> Refinement {
        try await NoteRefiner(key: "k", transport: { _ in (data, status) }).refine("скажи ане чтобы она спросила у пети про визу завтра", people: people, today: today)
    }

    @Test func goodAnswers() async throws {
        var r = try await refine(reply("Аня", "сказать, чтобы спросила у Пети про визу", comment: " ", due: "2026-12-18"))
        #expect(r == Refinement(owner: .known(people[0].id), text: "Сказать, чтобы спросила у Пети про визу", comment: nil, due: Day("2026-12-18")))
        r = try await refine(reply("анна", "Визу"))
        #expect(r.owner == .known(people[0].id))          // по псевдониму, без учёта регистра
        r = try await refine(reply("Петя", "Визу", due: "2026-12-01"))
        #expect(r.owner == .new("Петя") && r.due == nil)   // прошедшую дату не берём
        r = try await refine(reply(nil, "Визу"))
        #expect(r.owner == .me)
        r = try await refine(reply("Я", "Визу"))
        #expect(r.owner == .me)
    }

    @Test func badAnswersAreRefused() async {
        for data in [
            reply("Аня", "Визу", stop: "max_tokens"), reply("Аня", "Визу", stop: "refusal"), reply("Аня", "  "),
            reply("Аня", String(repeating: "длинно ", count: 40)), reply(String(repeating: "я", count: 80), "Визу"),
            Data("{}".utf8), Data("<html>".utf8), Data(#"{"content":[],"stop_reason":"end_turn"}"#.utf8),
        ] {
            await #expect(throws: RefineError.badAnswer) { try await refine(data) }
        }
    }

    @Test(arguments: [(401, RefineError.invalidKey), (403, .invalidKey), (402, .noMoney), (429, .rateLimited), (529, .server(529)), (400, .server(400))])
    func statuses(_ status: Int, _ error: RefineError) async {
        await #expect(throws: error) { try await refine(Data(), status: status) }
    }

    @Test func noNetwork() async {
        for (code, error) in [(URLError.notConnectedToInternet, RefineError.offline), (.cannotFindHost, .offline), (.timedOut, .timeout)] {
            let refiner = NoteRefiner(key: "k", transport: { _ in throw URLError(code) })
            await #expect(throws: error) { try await refiner.refine("x", people: [], today: today) }
        }
    }

    /// Уходит только то, что обещано в настройках.
    @Test func requestContents() throws {
        let r = try NoteRefiner(key: "secret", transport: { _ in (Data(), 200) }).request("Позвонить «Ане»", people: Array(people.prefix(2)), today: today)
        #expect(r.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(r.value(forHTTPHeaderField: "x-api-key") == "secret")
        let body = try #require(try JSONSerialization.jsonObject(with: r.httpBody!) as? [String: Any])
        #expect(body["model"] as? String == "claude-haiku-5-5")
        #expect(Set(body.keys) == ["model", "max_tokens", "output_config", "system", "messages"])
        let content = ((body["messages"] as? [[String: Any]])?.first?["content"] as? String) ?? ""
        let input = try #require(try JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
        #expect(Set(input.keys) == ["today", "weekday", "note", "people"])
        #expect(input["note"] as? String == "Позвонить «Ане»" && input["weekday"] as? String == "Thursday")
        #expect(!String(decoding: r.httpBody!, as: UTF8.self).contains("secret"))
    }
}

@Suite struct RefineStoreTests {
    private func desk() throws -> (NoteStore, DashboardModel) {
        let s = NoteStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("memka-refine-\(UUID().uuidString)"), now: { now })
        try s.load()
        let m = DashboardModel(store: s)
        m.parser = RuleParser()
        s.onChange = { [weak m] in m?.refresh() }
        return (s, m)
    }
    private func add(_ raw: String, _ s: NoteStore) throws -> Note {
        let p = RuleParser().parse(raw, people: s.people, today: now)
        return try s.add(p.draft(choosing: p.defaultCandidate, source: .typed))
    }

    @Test func appliesAndUndoes() throws {
        let (s, m) = try desk()
        let anya = try s.addPerson(name: "Аня")
        let saved = try add("Кристина Заполнение анкет завтра", s)      // правила завели Кристину
        #expect(s.people.count == 2 && saved.due != nil)
        let before = (s.people, s.notes)
        #expect(m.refine(saved, with: Refinement(owner: .known(anya.id), text: "Файлы", comment: "2*2", due: nil)))
        let n = try #require(m.note(saved.id))
        #expect(n.personIds == [anya.id] && n.text == "Файлы" && n.due == saved.due)
        #expect(n.comment.map { RichText(markdown: $0).plain } == "2*2")
        #expect(s.people.map(\.name) == ["Аня"])                           // лишнего человека нет
        m.undo()
        #expect(s.notes == before.1 && Set(s.people.map(\.name)) == Set(before.0.map(\.name)))
    }

    @Test func leavesUserChangesAlone() throws {
        let (s, m) = try desk()
        let saved = try add("купить хлеб", s)
        let r = Refinement(owner: .new("Аня"), text: "Хлеб", comment: nil, due: nil)
        m.sheet = .editNote(saved.id)
        #expect(!m.refine(saved, with: r))                                  // карточка открыта
        m.sheet = nil
        m.toggleDone(saved.id)
        #expect(!m.refine(saved, with: r))                                  // заметку уже изменили
        m.undo()                                                            // отменяет отметку, а не что-то старое
        #expect(m.note(saved.id)?.isDone == false && s.people.isEmpty)
        #expect(m.refine(saved, with: r) && s.people.map(\.name) == ["Аня"])
        let same = try #require(m.note(saved.id))
        #expect(!m.refine(same, with: Refinement(owner: .new("аня"), text: "Хлеб", comment: nil, due: nil)))   // то же самое
        m.undo()
        #expect(s.people.isEmpty && s.notes.count == 1)                     // сама заметка осталась
    }

    @Test func olderPeopleStay() throws {
        let (s, m) = try desk()
        _ = try add("Донец буклет", s)
        let second = try add("Донец статус", s)
        #expect(m.refine(second, with: Refinement(owner: .me, text: "Статус", comment: nil, due: nil)))
        #expect(s.people.map(\.name) == ["Донец"])                        // у него есть другая заметка
    }

    @Test func userChoiceIsNotSent() throws {
        let (s, _) = try desk()
        _ = try s.addPerson(name: "Маша")
        let p = RuleParser().parse("Маша в кино", people: s.people, today: now)
        #expect(ParseStats.placedByRules(try s.add(p.draft(choosing: p.defaultCandidate, source: .typed)), people: s.people))
        #expect(!ParseStats.placedByRules(try s.add(p.draft(choosing: nil, source: .typed)), people: s.people))    // Tab → «Я»
        #expect(!ParseStats.placedByRules(try add("@Маша кино", s), people: s.people))
    }
}
