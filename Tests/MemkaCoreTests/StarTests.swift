import Foundation
import Testing
@testable import MemkaCore

@Suite struct StarTests {
    private final class Box {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("memka-star-\(UUID().uuidString)")
        let store: NoteStore
        let model: DashboardModel
        let ids: [String: UUID]
        init(_ names: [String]) throws {
            var clock = ISO8601DateFormatter().date(from: "2026-12-21T09:00:00Z")!
            store = NoteStore(directory: dir, now: { clock += 60; return clock })
            try store.load()
            var ids: [String: UUID] = [:]
            for n in names { ids[n] = try store.addPerson(name: n).id }
            self.ids = ids
            model = DashboardModel(store: store)
            let m = model
            store.onChange = { [weak m] in m?.refresh() }
        }
        deinit { try? FileManager.default.removeItem(at: dir) }
        var order: [String] { model.activePeople.map(\.name) }
        func reloaded() throws -> [String] {
            let s = NoteStore(directory: dir)
            try s.load()
            return DashboardModel(store: s).activePeople.map(\.name)
        }
    }

    @Test func starredGoAboveEveryoneInTheirOwnOrder() throws {
        let b = try Box(["Аня", "Борис", "Вера", "Глеб"])
        try b.store.addNote(text: "свежая", personIds: [b.ids["Аня"]!], source: .typed)
        #expect(b.order == ["Аня", "Борис", "Вера", "Глеб"])

        b.model.toggleStar(b.ids["Глеб"]!)
        b.model.toggleStar(b.ids["Вера"]!)
        #expect(b.order == ["Глеб", "Вера", "Аня", "Борис"])   // в порядке, в котором отмечали; свежая заметка Ани не выше
        #expect(try b.reloaded() == b.order)

        b.model.toggleStar(b.ids["Глеб"]!)
        #expect(b.order == ["Вера", "Аня", "Борис", "Глеб"])
    }

    @Test func draggingTakesThePlaceOfTheTarget() throws {
        let b = try Box(["Аня", "Борис", "Вера", "Глеб", "Даша"])
        for n in ["Аня", "Борис", "Вера", "Глеб"] { b.model.toggleStar(b.ids[n]!) }

        #expect(b.model.moveStarred(b.ids["Аня"]!, onto: b.ids["Вера"]!))   // вниз
        #expect(b.order == ["Борис", "Вера", "Аня", "Глеб", "Даша"])
        #expect(b.model.moveStarred(b.ids["Глеб"]!, onto: b.ids["Борис"]!))  // вверх
        #expect(b.order == ["Глеб", "Борис", "Вера", "Аня", "Даша"])
        #expect(try b.reloaded() == b.order)

        // Без звёздочки не двигаем и на такое имя не кладём.
        #expect(!b.model.moveStarred(b.ids["Даша"]!, onto: b.ids["Глеб"]!))
        #expect(!b.model.moveStarred(b.ids["Глеб"]!, onto: b.ids["Даша"]!))
        #expect(b.model.moveStarred(b.ids["Вера"]!, onto: b.ids["Вера"]!))
        #expect(b.order == ["Глеб", "Борис", "Вера", "Аня", "Даша"])
    }

    @Test func undoAndRedo() throws {
        let b = try Box(["Аня", "Борис"])
        b.model.toggleStar(b.ids["Аня"]!)
        b.model.toggleStar(b.ids["Борис"]!)
        b.model.moveStarred(b.ids["Борис"]!, onto: b.ids["Аня"]!)
        #expect(b.order == ["Борис", "Аня"])
        b.model.undo()
        #expect(b.order == ["Аня", "Борис"])
        b.model.undo()
        #expect(b.model.person(b.ids["Борис"]!)?.isStarred == false)
        b.model.redo(); b.model.redo()
        #expect(b.order == ["Борис", "Аня"])
    }

    @Test func survivesRenameArchiveAndMerge() throws {
        let b = try Box(["Аня", "Борис", "Вера"])
        let anya = b.ids["Аня"]!, boris = b.ids["Борис"]!, vera = b.ids["Вера"]!
        b.model.toggleStar(vera)
        #expect(b.model.editPerson(vera, name: "Вероника", aliases: []))
        #expect(b.order.first == "Вероника")
        b.model.setArchived(vera, true)
        #expect(b.order == ["Аня", "Борис"])
        b.model.setArchived(vera, false)
        #expect(b.order.first == "Вероника")

        b.model.mergePerson(vera, into: boris)   // звёздочка переходит
        #expect(b.order == ["Борис", "Аня"])
        b.model.toggleStar(anya)
        b.model.mergePerson(anya, into: boris)   // у цели своя — остаётся
        #expect(b.model.person(boris)?.starOrder == 0)
    }

    @Test func oldFileWithoutStarsAndTransfer() throws {
        let b = try Box(["Аня", "Борис"])
        let text = try String(contentsOf: b.store.dataURL, encoding: .utf8)
        #expect(!text.contains("starOrder"))   // без звёздочек файл прежний
        b.model.toggleStar(b.ids["Борис"]!)
        let t = try Transfer.read(try b.store.transfer(settings: .init(), appVersion: "0.7.0").encoded())
        #expect(t.people.first { $0.name == "Борис" }?.starOrder == 0)
        #expect(t.people.first { $0.name == "Аня" }?.starOrder == nil)
    }
}
