import Foundation
import Testing
@testable import MemkaCore

@Suite struct StatusTests {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("memka-status-\(UUID().uuidString)")
    private func model() throws -> (NoteStore, DashboardModel, UUID) {
        let s = NoteStore(directory: dir)
        try s.load()
        let n = try s.addNote(text: "Call Emma", source: .typed)
        return (s, DashboardModel(store: s), n.id)
    }

    @Test func checkAsksAndKeepsResult() throws {
        let (_, m, id) = try model()
        m.askDone(id)
        #expect(m.sheet == .completeNote(id) && m.note(id)?.isDone == false, "до ответа не отмечаем")
        m.complete(id, status: "  letter sent ")
        let n = try #require(m.note(id))
        #expect(m.sheet == nil && n.isDone && n.statuses.map(\.text) == ["letter sent"])
        #expect(n.statuses[0].closing == true && n.statuses[0].at == n.doneAt)
        m.undo()
        #expect(m.note(id)?.isDone == false && m.note(id)?.statuses.isEmpty == true, "одна отмена на всё")
    }

    @Test func resultIsOptionalAndUncheckingIsInstant() throws {
        let (_, m, id) = try model()
        m.askDone(id); m.complete(id, status: " ")
        #expect(m.note(id)?.isDone == true && m.note(id)?.statuses.isEmpty == true)
        m.askDone(id)
        #expect(m.sheet == nil && m.note(id)?.isDone == false)
    }

    @Test func reopenedNoteKeepsHistory() throws {
        let (_, m, id) = try model()
        m.complete(id, status: "sent")
        m.askDone(id)
        #expect(m.note(id)?.statuses.map(\.closing) == [nil])
        m.complete(id, status: "answered")
        #expect(m.note(id)?.statuses.map(\.closing) == [nil, true])
    }

    @Test func statusesAreSavedSearchableAndSurviveEditing() throws {
        let (s, m, id) = try model()
        #expect(m.addStatus(id, "wrote") && m.addStatus(id, "waiting") && !m.addStatus(id, "  "))
        m.editNote(id, text: "Call Emma back", comment: "", due: nil)
        let again = NoteStore(directory: dir)
        try again.load()
        #expect(again.notes[0].text == "Call Emma back" && again.notes[0].statuses.map(\.text) == ["wrote", "waiting"])
        m.query = "waiting"
        #expect(m.openNotes.map(\.id) == [id])
        m.deleteStatus(id, s.notes[0].statuses[0].id)
        #expect(m.note(id)?.statuses.map(\.text) == ["waiting"])
    }

    @Test func fileWithoutStatusesStaysAsItWas() throws {
        let (_, _, _) = try model()
        #expect(try !String(contentsOf: dir.appendingPathComponent("data.json"), encoding: .utf8).contains("statuses"))
    }

    /// Слова статуса и дата — порознь: на экране дата не должна заслонять сам статус.
    @Test func headlineIsLatestStatusOrResult() throws {
        let (_, m, id) = try model()
        let en = Locale(identifier: "en")
        #expect(m.note(id)?.headline(locale: en) == nil)
        m.addStatus(id, "wrote"); m.addStatus(id, "waiting")
        let now = try #require(m.note(id)?.headline(locale: en))
        #expect(now.text == "waiting" && now.date?.isEmpty == false)
        m.complete(id, status: "agreed")
        #expect(m.note(id)?.headline(locale: en)?.text == "agreed")
        m.askDone(id); m.complete(id, status: "")
        let done = try #require(m.note(id)?.headline(locale: en))
        #expect(done.date == nil && done.text != "agreed", "без итога — просто «Выполнено», а не прежний статус")
    }
}
