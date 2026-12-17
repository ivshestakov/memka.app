import Foundation
import Testing
@testable import MemkaCore

/// Два «Mac» — две папки данных.
private final class Macs {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("memka-transfer-\(UUID().uuidString)")
    var clock = ISO8601DateFormatter().date(from: "2026-12-17T09:00:00Z")!
    deinit { try? FileManager.default.removeItem(at: root) }

    func store(_ name: String) throws -> NoteStore {
        let s = NoteStore(directory: root.appendingPathComponent(name), now: { [unowned self] in self.clock += 60; return self.clock })
        try s.load()
        return s
    }

    func backups(_ name: String) -> [String] {
        let dir = root.appendingPathComponent(name).appendingPathComponent("backups")
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
    }
}

private let settings = Transfer.Settings(language: "uk", phraseLanguage: nil, clearGlass: false, veil: 0.8,
                                         shortcutKey: 46, shortcutModifiers: 2304)

/// Всё, что бывает в данных: человек с псевдонимами и в архиве, комментарий, срок, сделанная, удалённая, «Я».
private func fill(_ s: NoteStore) throws {
    let emma = try s.addPerson(name: "Эмма", aliases: ["Эммочка"])
    let lev = try s.addPerson(name: "Лосев")
    try s.setArchived(lev.id, true)
    try s.add(NoteDraft(rawText: "Эмме про отпуск завтра", text: "про отпуск", personIds: [emma.id], comment: "**важно**",
                        due: Day(year: 2026, month: 12, day: 18), source: .typed,
                        guess: ParseGuess(parser: 4, person: "Эмма")))
    let done = try s.addNote(text: "сдать отчёт", personIds: [emma.id], source: .held)
    try s.setDone(done.id, true)
    let gone = try s.addNote(text: "старое", personIds: [lev.id], source: .typed)
    try s.delete(gone.id)
    try s.addNote(text: "купить батарейки", source: .typed)
}

@Suite struct TransferTests {
    @Test func movesEverythingToAnotherMac() throws {
        let m = Macs()
        let old = try m.store("old")
        try fill(old)
        let data = try old.transfer(settings: settings, appVersion: "0.6.0").encoded()

        let new = try m.store("new")
        let t = try Transfer.read(data)
        #expect(t.settings == settings && t.appVersion == "0.6.0")
        #expect(t.noteCount == 3)
        #expect(try new.replaceAll(with: t) == nil)   // на новом Mac было пусто — копировать нечего
        #expect(new.people == old.people && new.notes == old.notes)

        let reloaded = try m.store("new")   // и на диске то же
        #expect(reloaded.people == old.people && reloaded.notes == old.notes)
    }

    @Test func keepsCopyOfWhatWasReplaced() throws {
        let m = Macs()
        let old = try m.store("old")
        try fill(old)
        let t = try Transfer.read(try old.transfer(settings: .init(), appVersion: "0.6.0").encoded())

        let new = try m.store("new")
        let mine = try new.addNote(text: "своё на новом Mac", source: .typed)
        let copy = try #require(try new.replaceAll(with: t))
        let again = try #require(try new.replaceAll(with: t))   // дважды подряд — две разные копии
        #expect(copy != again)
        #expect(m.backups("new").filter { $0.hasPrefix("before-import-") }.count == 2)

        let saved = try NoteStore.decoder.decode(NoteStore.StoreFile.self, from: Data(contentsOf: copy))
        #expect(saved.notes.map(\.id) == [mine.id])
        #expect(!new.notes.contains { $0.id == mine.id })
        // Копия перед загрузкой не считается ежедневным бэкапом: не чистится и не поднимается вместо битого файла.
        #expect(!new.backupFiles().contains(copy))
    }

    @Test func refusesWhatIsNotTransfer() throws {
        let m = Macs()
        let s = try m.store("a")
        try fill(s)
        let dataJSON = try Data(contentsOf: s.dataURL)   // сам data.json — не выгрузка
        for bad in [Data(), Data("{}".utf8), Data("not json".utf8), dataJSON] {
            #expect(throws: Transfer.ReadError.notTransfer) { try Transfer.read(bad) }
        }
        // Обрезанный файл.
        let good = try s.transfer(settings: .init(), appVersion: "0.6.0").encoded()
        #expect(throws: Transfer.ReadError.notTransfer) { try Transfer.read(good.prefix(good.count / 2)) }
    }

    @Test func refusesNewerFormatOrSchema() throws {
        let m = Macs()
        let s = try m.store("a")
        try fill(s)
        let good = try s.transfer(settings: .init(), appVersion: "0.6.0").encoded()
        var json = try #require(try JSONSerialization.jsonObject(with: good) as? [String: Any])
        json["formatVersion"] = 2
        #expect(throws: Transfer.ReadError.newer) { try Transfer.read(try JSONSerialization.data(withJSONObject: json)) }

        json["formatVersion"] = 1
        var data = try #require(json["data"] as? [String: Any])
        data["schemaVersion"] = NoteStore.schemaVersion + 1
        json["data"] = data
        #expect(throws: Transfer.ReadError.newer) { try Transfer.read(try JSONSerialization.data(withJSONObject: json)) }
    }

    @Test func noteOfMissingPersonGoesToMe() throws {
        let m = Macs()
        let s = try m.store("a")
        try fill(s)
        var json = try #require(try JSONSerialization.jsonObject(with: s.transfer(settings: .init(), appVersion: "x").encoded()) as? [String: Any])
        var data = try #require(json["data"] as? [String: Any])
        data["people"] = []   // правили руками и удалили людей
        json["data"] = data
        let t = try Transfer.read(try JSONSerialization.data(withJSONObject: json))
        #expect(t.people.isEmpty && t.notes.count == s.notes.count)
        #expect(t.notes.allSatisfy { $0.personIds.isEmpty })
    }

    @Test func importClearsUndoAndSelection() throws {
        let m = Macs()
        let old = try m.store("old")
        try fill(old)
        let t = try Transfer.read(try old.transfer(settings: .init(), appVersion: "0.6.0").encoded())

        let new = try m.store("new")
        let p = try new.addPerson(name: "Синичкин")
        let model = DashboardModel(store: new)
        new.onChange = { [weak model] in model?.refresh() }
        model.select(.person(p.id))
        #expect(model.editPerson(p.id, name: "Синичкина", aliases: []))
        #expect(model.canUndo)

        try model.replaceAll(with: t)
        #expect(!model.canUndo)
        #expect(model.section == .inbox)   // человека, которого смотрели, больше нет
        model.undo()   // ничего не делает и не возвращает прежнее
        #expect(new.people == old.people && new.notes == old.notes)
    }

    @Test func readOnlyStoreRefuses() throws {
        let m = Macs()
        let s = try m.store("a")
        try fill(s)
        let t = try Transfer.read(try s.transfer(settings: .init(), appVersion: "x").encoded())
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: s.dataURL)) as? [String: Any])
        json["schemaVersion"] = NoteStore.schemaVersion + 1
        try JSONSerialization.data(withJSONObject: json).write(to: s.dataURL)
        let newer = try m.store("a")
        #expect(throws: StoreError.readOnly(schemaVersion: NoteStore.schemaVersion + 1)) { try newer.replaceAll(with: t) }
        #expect(m.backups("a").allSatisfy { !$0.hasPrefix("before-import-") })
    }
}
