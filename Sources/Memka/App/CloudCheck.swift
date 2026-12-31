import CloudKit
import Foundation
import MemkaCloud
import MemkaCore

/// `--cloud-check`: настоящий iCloud, два «устройства» во временных папках. Отдельная зона, в конце она удаляется;
/// заметки пользователя не участвуют. Код выхода 0/1.
enum CloudCheck {
    @MainActor private struct Device {
        let store: NoteStore
        let book: SyncBook
        let sync: CloudSync

        init(_ name: String, container: String, zone: String, automatic: Bool = false) throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("memka-cloud-\(zone)-\(name)", isDirectory: true)
            store = NoteStore(directory: dir)
            try store.load()
            book = try SyncBook(store: store)
            sync = CloudSync(store: store, book: book, container: container, zone: zone, automatic: automatic)
            sync.log = { Log.write("cloud-check \(name): \($0)") }
        }

        func texts() -> [String] { store.notes.filter { !$0.isDeleted }.map(\.text).sorted() }
        func note(_ text: String) throws -> Note {
            guard let n = store.notes.first(where: { $0.text == text }) else { throw Failure.missing(text) }
            return n
        }
    }
    private enum Failure: Error { case missing(String) }

    @MainActor static func run() async -> Int32 {
        guard let id = CloudSwitch.container() else { Log.write("cloud-check: у сборки нет права на iCloud"); return 1 }
        let container = CKContainer(identifier: id)
        let zone = "MemkaCheck-\(UUID().uuidString.prefix(8))"
        var failed = 0
        func check(_ ok: Bool, _ what: String) {
            Log.write("cloud-check: \(ok ? "ok  " : "FAIL") \(what)")
            if !ok { failed += 1 }
        }
        do { try await worksAlone(id, zone, check) } catch { check(false, "без iCloud: \(error)") }
        do {
            let status = try await container.accountStatus()
            check(status == .available, "вход в iCloud (\(status.rawValue))")
            guard status == .available else { return 1 }

            let a = try Device("A", container: id, zone: zone), b = try Device("B", container: id, zone: zone)
            let anna = try a.store.addPerson(name: "Anna")
            try a.store.addNote(text: "Call Anna", personIds: [anna.id], source: .typed)
            try b.store.addNote(text: "Buy milk", source: .typed)
            a.sync.start(); b.sync.start()
            await a.sync.refreshNow(); await b.sync.refreshNow(); await a.sync.refreshNow()
            if a.sync.status == .full {
                Log.write("cloud-check: пользователь увидит «\(a.sync.status.text ?? "")»")
                check(a.texts() == ["Call Anna"] && b.texts() == ["Buy milk"], "свои заметки на месте")
            }
            check(a.texts() == ["Buy milk", "Call Anna"] && b.texts() == a.texts(), "два списка объединились")
            check(try b.note("Call Anna").personIds == [anna.id] && b.store.people.map(\.name) == ["Anna"], "человек и связь дошли")

            // Правят одно и то же дело, не зная друг о друге.
            var edited = try a.note("Call Anna")
            edited.text = "Call Anna tomorrow"
            try a.store.update(edited)
            try b.store.setDone(edited.id, true, status: "done, she is happy")
            await a.sync.refreshNow(); await b.sync.refreshNow(); await a.sync.refreshNow()
            for d in [a, b] {
                let n = try d.note("Call Anna tomorrow")
                check(n.isDone && n.statuses.map(\.text) == ["done, she is happy"], "текст и статус с разных устройств сохранились")
            }

            try b.store.delete(b.note("Buy milk").id)
            await b.sync.refreshNow(); await a.sync.refreshNow()
            check(a.texts() == ["Call Anna tomorrow"], "удаление дошло")

            // Как в жизни: правка уходит сама, чужое видно, когда Memka открыли. Push здесь не проверить:
            // о правке с этого же Mac iCloud его не уведомляет (Apple QA1917), нужно второе устройство.
            let c = try Device("C", container: id, zone: zone, automatic: true)
            c.sync.start()
            check(await wait(60) { c.texts() == ["Call Anna tomorrow"] }, "новое устройство получило список")
            try await Task.sleep(for: .seconds(5))
            try c.store.addNote(text: "From C", source: .typed)
            var sent = Date()
            let left = await wait(60) { c.book.pending.isEmpty }
            check(left && Date().timeIntervalSince(sent) < 15, "правка ушла сама за \(Int(Date().timeIntervalSince(sent))) с")
            await a.sync.refreshNow()
            check(a.texts().contains("From C"), "и видна на другом устройстве")
            try a.store.addNote(text: "From A", source: .typed)
            await a.sync.refreshNow()
            sent = Date()
            c.sync.refresh()
            let shown = await wait(60) { c.texts().contains("From A") }
            check(shown && Date().timeIntervalSince(sent) < 15, "чужая правка видна через \(Int(Date().timeIntervalSince(sent))) с после открытия")
            // Перезапуск: правка, сделанная, пока Memka была закрыта.
            c.sync.stop()
            try a.store.addNote(text: "While away", source: .typed)
            await a.sync.refreshNow()
            sent = Date()
            c.sync.start()
            let caught = await wait(60) { c.texts().contains("While away") }
            check(caught && Date().timeIntervalSince(sent) < 15, "после перезапуска догнал за \(Int(Date().timeIntervalSince(sent))) с")
            await a.sync.refreshNow()
            check(a.book.pending.isEmpty && a.texts() == c.texts(), "списки совпали, лишнего к отправке нет")
            for d in [a, b, c] { d.sync.stop(); try? FileManager.default.removeItem(at: d.store.directory) }
        } catch {
            check(false, "ошибка: \(error)")
        }
        do {
            _ = try await container.privateCloudDatabase.deleteRecordZone(withID: CKRecordZone.ID(zoneName: zone))
            Log.write("cloud-check: проверочная зона удалена")
        } catch { check(false, "зона \(zone) не удалилась: \(error)") }
        Log.write("cloud-check: \(failed == 0 ? "PASSED" : "FAILED \(failed)")")
        return failed == 0 ? 0 : 1
    }

    /// Обмен включён, а iCloud какой есть — хоть полный, хоть недоступный: запись не ждёт его и ничего не теряет.
    @MainActor private static func worksAlone(_ id: String, _ zone: String, _ check: (Bool, String) -> Void) async throws {
        let d = try Device("Local", container: id, zone: zone, automatic: true)
        var lines = 0, slowest = 0.0
        d.sync.log = { lines += 1; if lines <= 10 { Log.write("cloud-check Local: \($0)") } }
        func timed(_ work: () throws -> Void) rethrows {
            let start = Date()
            try work()
            slowest = max(slowest, Date().timeIntervalSince(start))
        }
        let cpu = clock()
        timed { d.sync.start() }
        for i in 0..<20 {
            var note: Note?
            try timed { note = try d.store.addNote(text: "Local \(i)", source: .typed) }
            if i % 2 == 0 { try timed { try d.store.setDone(note!.id, true, status: "done \(i)") } }
            d.sync.refresh()
            try await Task.sleep(for: .milliseconds(200))
        }
        try await Task.sleep(for: .seconds(20))
        let saved = NoteStore(directory: d.store.directory)
        try saved.load()
        // Дату файл округляет — сравниваем содержимое, а даты с допуском.
        let differs = zip(saved.notes, d.store.notes).filter { x, y in
            x.id != y.id || x.text != y.text || x.isDone != y.isDone || x.statuses.map(\.text) != y.statuses.map(\.text)
                || abs(x.createdAt.timeIntervalSince(y.createdAt)) > 1 || abs((x.doneAt ?? .distantPast).timeIntervalSince(y.doneAt ?? .distantPast)) > 1
        }
        check(differs.isEmpty && saved.notes.count == 20 && d.store.notes.count == 20 && saved.notes.filter(\.isDone).count == 10, "20 заметок и 10 отметок на диске, обмен: \(d.sync.status)")
        check(slowest < 0.2, "самая долгая запись — \(Int(slowest * 1000)) мс")
        let seconds = Double(clock() - cpu) / Double(CLOCKS_PER_SEC)
        check(lines < 200 && seconds < 5, "вхолостую не крутится: строк в журнале \(lines), процессор \(String(format: "%.1f", seconds)) с")
        for n in d.store.notes { try d.store.delete(n.id) }
        try d.store.emptyTrash()
        await d.sync.refreshNow()
        d.sync.stop()
        try? FileManager.default.removeItem(at: d.store.directory)
    }

    @MainActor private static func wait(_ seconds: Int, _ done: () -> Bool) async -> Bool {
        for _ in 0..<seconds * 2 {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return done()
    }
}
