import Foundation
import Testing
@testable import MemkaCore

@Suite struct TrashTests {
    private func store() throws -> (NoteStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("memka-trash-\(UUID().uuidString)")
        var clock = ISO8601DateFormatter().date(from: "2026-12-17T09:00:00Z")!
        let s = NoteStore(directory: dir, now: { clock += 60; return clock })
        try s.load()
        return (s, dir)
    }

    @Test func emptiesOnlyTrashAndUndoes() throws {
        let (s, dir) = try store()
        defer { try? FileManager.default.removeItem(at: dir) }
        let p = try s.addPerson(name: "Загорский")
        let keep = try s.addNote(text: "оставить", personIds: [p.id], source: .typed)
        let done = try s.addNote(text: "сделано", source: .typed)
        try s.setDone(done.id, true)
        let a = try s.addNote(text: "удалить раз", source: .typed)
        let b = try s.addNote(text: "удалить два", personIds: [p.id], source: .typed)
        try s.delete(a.id)
        try s.delete(b.id)

        let model = DashboardModel(store: s)
        s.onChange = { [weak model] in model?.refresh() }
        model.select(.trash)
        #expect(model.trashCount == 2)
        model.emptyTrash()
        #expect(s.notes.map(\.id) == [keep.id, done.id])
        #expect(model.trashCount == 0 && model.section == .inbox && !model.sections.contains(.trash))
        #expect(s.people.count == 1)   // люди не трогаются

        let onDisk = NoteStore(directory: dir)
        try onDisk.load()
        #expect(onDisk.notes.map(\.id) == [keep.id, done.id])

        model.undo()
        #expect(Set(s.notes.map(\.id)) == [keep.id, done.id, a.id, b.id])
        #expect(s.notes.filter(\.isDeleted).count == 2)
        model.redo()
        #expect(model.trashCount == 0)
    }

    @Test func emptyTrashWithNothingWritesNothing() throws {
        let (s, dir) = try store()
        defer { try? FileManager.default.removeItem(at: dir) }
        try s.addNote(text: "одна", source: .typed)
        let model = DashboardModel(store: s)
        let undoBefore = model.canUndo
        model.emptyTrash()
        #expect(model.canUndo == undoBefore)
    }
}
