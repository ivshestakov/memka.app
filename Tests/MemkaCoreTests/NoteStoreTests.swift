import Foundation
import Testing
@testable import MemkaCore

/// Временная папка + управляемые часы для каждого теста.
private final class Fixture {
    let dir: URL
    var clock: Date
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return c
    }()

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("memka-tests-\(UUID().uuidString)")
        clock = ISO8601DateFormatter().date(from: "2026-12-15T09:00:00Z")!
    }

    deinit { try? FileManager.default.removeItem(at: dir) }

    func store() throws -> NoteStore {
        let s = NoteStore(directory: dir, now: { [unowned self] in self.clock }, calendar: calendar)
        try s.load()
        return s
    }

    func advance(days: Int) { clock = clock.addingTimeInterval(TimeInterval(days) * 86_400) }

    var dataURL: URL { dir.appendingPathComponent("data.json") }
    var backups: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("backups").path)) ?? []).sorted()
    }
}

@Suite struct NoteStoreTests {
    @Test func emptyStartCreatesNothingUntilFirstWrite() throws {
        let f = try Fixture()
        let s = try f.store()
        #expect(s.notes.isEmpty && s.people.isEmpty && s.loadIssue == nil)
        #expect(!FileManager.default.fileExists(atPath: f.dataURL.path))
    }

    @Test func roundTripKeepsEverything() throws {
        let f = try Fixture()
        let s = try f.store()
        let ivan = try s.addPerson(name: "Иван", aliases: ["Ваня"])
        let note = try s.addNote(text: "про договор", rawText: "напомнить Ивану про договор", personIds: [ivan.id],
                                 comment: "просил", due: Day(year: 2026, month: 12, day: 19), source: .held)
        try s.addNote(text: "купить лекарство", source: .typed)

        let reloaded = try f.store()
        #expect(reloaded.people == s.people)
        #expect(reloaded.notes.count == 2)
        let back = try #require(reloaded.notes.first { $0.id == note.id })
        #expect(back.rawText == "напомнить Ивану про договор")
        #expect(back.due?.description == "2026-12-19")
        #expect(back.comment == "просил" && back.source == .held && back.personIds == [ivan.id])
        #expect(abs(back.createdAt.timeIntervalSince(f.clock)) < 0.001)
        #expect(reloaded.inbox.map(\.text) == ["купить лекарство"])
        #expect(reloaded.notes(for: ivan.id).map(\.id) == [note.id])
    }

    @Test func fileIsReadableJSON() throws {
        let f = try Fixture()
        let s = try f.store()
        try s.addNote(text: "Соне — лекарство", source: .typed)
        let json = try String(contentsOf: f.dataURL, encoding: .utf8)
        #expect(json.contains("\"schemaVersion\" : 1"))
        #expect(json.contains("Соне — лекарство"))          // кириллица без \u-экранирования
        #expect(json.contains("2026-12-15T09:00:00.000Z"))
    }

    @Test func doneDeleteRestore() throws {
        let f = try Fixture()
        let s = try f.store()
        let n = try s.addNote(text: "x", source: .typed)
        try s.setDone(n.id, true)
        #expect(try f.store().notes[0].isDone)
        try s.setDone(n.id, false)
        try s.delete(n.id)
        #expect(s.inbox.isEmpty)
        let r = try f.store()
        #expect(!r.notes[0].isDone && r.notes[0].isDeleted)
        try s.restore(n.id)
        #expect(try f.store().inbox.count == 1)
        #expect(throws: StoreError.notFound(UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1)))) {
            try s.setDone(UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1)), true)
        }
    }

    @Test func oneBackupPerDayKeepingFourteen() throws {
        let f = try Fixture()
        let s = try f.store()
        try s.addNote(text: "день 0", source: .typed)   // файла ещё не было — бэкапить нечего
        #expect(f.backups.isEmpty)
        try s.addNote(text: "день 0, вторая", source: .typed)
        #expect(f.backups == ["data-2026-12-15.json"])
        try s.addNote(text: "день 0, третья", source: .typed)
        #expect(f.backups.count == 1)                    // второй раз за день не бэкапим

        // Бэкап хранит состояние до первой записи дня.
        let backup = try Data(contentsOf: f.dir.appendingPathComponent("backups/data-2026-12-15.json"))
        let file = try NoteStore.decoder.decode(NoteStore.StoreFile.self, from: backup)
        #expect(file.notes.map(\.text) == ["день 0"])

        for _ in 1...20 {
            f.advance(days: 1)
            try s.addNote(text: "ещё", source: .typed)
        }
        #expect(f.backups.count == NoteStore.backupsToKeep)
        #expect(f.backups.last == "data-2027-01-04.json")
        #expect(f.backups.first == "data-2026-12-22.json")
    }

    @Test func corruptFileIsSetAsideAndBackupRestored() throws {
        let f = try Fixture()
        let s = try f.store()
        try s.addNote(text: "первая", source: .typed)
        f.advance(days: 1)
        try s.addNote(text: "вторая", source: .typed)   // бэкап дня = «первая»
        try Data("{ битый".utf8).write(to: f.dataURL)

        let r = try f.store()
        #expect(r.notes.map(\.text) == ["первая"])
        guard case .recoveredFromBackup(let corrupt, let backup)? = r.loadIssue else {
            Issue.record("ожидали восстановление из бэкапа, получили \(String(describing: r.loadIssue))"); return
        }
        #expect(backup.lastPathComponent == "data-2026-12-16.json")
        #expect(try String(contentsOf: corrupt, encoding: .utf8) == "{ битый")   // битый файл сохранён как есть
        // data.json восстановлен на диске: следующий запуск видит данные без ошибок.
        let again = try f.store()
        #expect(again.loadIssue == nil && again.notes.map(\.text) == ["первая"])
    }

    @Test func corruptFileWithoutBackupStartsEmptyButKeepsFile() throws {
        let f = try Fixture()
        try FileManager.default.createDirectory(at: f.dir, withIntermediateDirectories: true)
        try Data("мусор".utf8).write(to: f.dataURL)
        let s = try f.store()
        guard case .corruptWithoutBackup(let corrupt)? = s.loadIssue else {
            Issue.record("ожидали corruptWithoutBackup"); return
        }
        #expect(FileManager.default.fileExists(atPath: corrupt.path))
        #expect(s.notes.isEmpty)
        try s.addNote(text: "новая", source: .typed)
        #expect(try f.store().notes.count == 1)
    }

    @Test func newerSchemaIsReadOnly() throws {
        let f = try Fixture()
        try FileManager.default.createDirectory(at: f.dir, withIntermediateDirectories: true)
        let original = #"{"schemaVersion": 2, "people": [], "notes": [], "tags": []}"#
        try Data(original.utf8).write(to: f.dataURL)
        let s = try f.store()
        #expect(s.isReadOnly && s.loadIssue == .newerSchema(2))
        #expect(throws: StoreError.readOnly(schemaVersion: 2)) { try s.addNote(text: "x", source: .typed) }
        #expect(s.notes.isEmpty)
        #expect(try String(contentsOf: f.dataURL, encoding: .utf8) == original)
    }

    @Test func failedWriteLeavesStateUnchanged() throws {
        let f = try Fixture()
        let s = try f.store()
        try s.addNote(text: "до сбоя", source: .typed)
        // Папка на месте data.json — атомарная запись не сможет переименовать файл.
        try FileManager.default.removeItem(at: f.dataURL)
        try FileManager.default.createDirectory(at: f.dataURL, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try s.addNote(text: "потеряется?", source: .typed) }
        #expect(s.notes.map(\.text) == ["до сбоя"])
    }

    @Test func draftWithNewPersonIsOneWrite() throws {
        let f = try Fixture()
        let s = try f.store()
        let draft = NoteDraft(rawText: "Позвонить Донцу завтра", text: "Позвонить", newPersonName: "Донец",
                              due: Day("2026-12-16"), source: .typed)
        let note = try s.add(draft)
        let r = try f.store()
        let person = try #require(r.people.first)
        #expect(r.people.count == 1 && person.name == "Донец")
        #expect(r.notes == [note] && note.personIds == [person.id] && note.rawText == "Позвонить Донцу завтра")
        #expect(r.openCount(for: person.id) == 1)
        try s.setDone(note.id, true)
        #expect(s.openCount(for: person.id) == 0)
    }

    @Test func dayParsingAndValidation() {
        #expect(Day("2026-12-19")?.description == "2026-12-19")
        #expect(Day("2026-02-31") == nil)
        #expect(Day("2026-2-1") == nil)
        #expect(Day("19.12.2026") == nil)
        #expect(Day(year: 2028, month: 2, day: 29) != nil)
        #expect(Day("2026-12-19")! < Day("2027-01-01")!)
    }
}

@Suite struct OldDirectoryTests {
    @Test func movesOnceAndNeverOverwrites() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("memka-move-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let old = root.appendingPathComponent("Memory-app"), new = root.appendingPathComponent("Memka")
        #expect(try !NoteStore.adoptOldDirectory(to: new))           // переносить нечего
        let s = NoteStore(directory: old)
        try s.load()
        try s.addNote(text: "первая", source: .typed)
        try s.addNote(text: "вторая", source: .typed)
        #expect(try NoteStore.adoptOldDirectory(to: new))
        let moved = NoteStore(directory: new)
        try moved.load()
        #expect(moved.notes.map(\.text) == ["первая", "вторая"] && !fm.fileExists(atPath: old.path))
        #expect(fm.fileExists(atPath: moved.backupsURL.path))        // вместе с копиями
        // Старая папка появилась снова (запустили старую версию) — новую не затираем.
        let again = NoteStore(directory: old)
        try again.load()
        try again.addNote(text: "чужая", source: .typed)
        #expect(try !NoteStore.adoptOldDirectory(to: new))
        try moved.load()
        #expect(moved.notes.count == 2)
    }
}
