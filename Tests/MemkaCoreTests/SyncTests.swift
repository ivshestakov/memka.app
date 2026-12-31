import Foundation
import Testing
@testable import MemkaCore

/// Ненастоящий iCloud: у записи есть номер версии, сохранить поверх чужой версии нельзя.
private final class FakeCloud {
    struct Stored { var payload: SyncPayload; var tag: Int }
    var records: [SyncKey: Stored] = [:]
    var log: [(tag: Int, key: SyncKey, deleted: Bool)] = []
    var tag = 0
    func put(_ key: SyncKey, _ payload: SyncPayload) -> Data {
        tag += 1
        records[key] = Stored(payload: payload, tag: tag)
        log.append((tag, key, false))
        return Self.system(tag)
    }
    func remove(_ key: SyncKey) {
        tag += 1
        records[key] = nil
        log.append((tag, key, true))
    }
    static func system(_ tag: Int) -> Data { Data("\(tag)".utf8) }
}

private final class Device {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("memka-sync-\(UUID().uuidString)")
    let cloud: FakeCloud
    let clock: Clock
    var store: NoteStore
    var book: SyncBook
    var seen = 0

    init(_ cloud: FakeCloud, _ clock: Clock) throws {
        (self.cloud, self.clock) = (cloud, clock)
        store = NoteStore(directory: dir, now: { clock.now })
        try store.load()
        book = try SyncBook(store: store, now: { clock.now })
    }
    deinit { try? FileManager.default.removeItem(at: dir) }

    func restart(appVersion: String = "") throws {
        store = NoteStore(directory: dir, now: { [clock] in clock.now })
        try store.load()
        book = try SyncBook(store: store, appVersion: appVersion, now: { [clock] in clock.now })
        if book.engineState == nil { seen = 0 }
    }

    func pull() throws {
        let new = cloud.log.filter { $0.tag > seen }
        let keys = Set(new.map(\.key))
        let changed = keys.compactMap { k in
            cloud.records[k].map { SyncIncoming(key: k, payload: $0.payload, system: FakeCloud.system($0.tag)) }
        }
        try book.apply(changed: changed, deleted: keys.filter { cloud.records[$0] == nil })
        seen = cloud.tag
        try book.setEngineState(Data("\(seen)".utf8))
    }

    /// `limit` — оборвать отправку на середине.
    func push(limit: Int = .max) throws {
        var left = limit
        while true {
            let pending = try book.noteLocalChanges()
            var conflict = false
            for key in pending.save where left > 0 {
                left -= 1
                guard let out = book.outgoing(key) else { continue }
                let server = cloud.records[key]
                if let server, out.system != FakeCloud.system(server.tag) {
                    try book.apply(changed: [.init(key: key, payload: server.payload, system: FakeCloud.system(server.tag))], deleted: [])
                    conflict = true
                } else if server == nil, out.system != nil {
                    try book.sent(missing: [key])
                    conflict = true
                } else {
                    let system = cloud.put(key, out.payload)
                    try book.sent(saved: [.init(key: key, payload: out.payload, system: system)])
                }
            }
            for key in pending.delete where left > 0 {
                left -= 1
                if cloud.records[key] != nil { cloud.remove(key) }
                try book.sent(deleted: [key])
            }
            if !conflict || left <= 0 { return }
        }
    }

    func sync() throws { try pull(); try push() }

    func note(_ text: String) -> Note? { store.notes.first { $0.text == text } }
    func owner(_ text: String) -> String? { note(text)?.personIds.first.flatMap { id in store.people.first { $0.id == id }?.name } }
    var view: [String] {
        (store.people.map { "\($0)" } + store.notes.map { "\($0)" }).sorted()
    }
}

private final class Clock {
    var now = Date(timeIntervalSince1970: 1_797_800_000)
    func tick(_ s: TimeInterval = 60) { now += s }
}

@Suite struct SyncTests {
    private let cloud = FakeCloud()
    private let clock = Clock()

    private func pair() throws -> (Device, Device) {
        let a = try Device(cloud, clock), b = try Device(cloud, clock)
        let emma = try a.store.addPerson(name: "Emma")
        try a.store.addNote(text: "call", personIds: [emma.id], source: .typed)
        try a.store.addNote(text: "milk", source: .typed)
        try settle(a, b)
        clock.tick()
        return (a, b)
    }

    private func settle(_ devices: Device...) throws { try settle(devices) }
    private func settle(_ devices: [Device]) throws {
        for _ in 0..<3 { for d in devices { try d.sync() } }
        for d in devices {
            #expect(try d.book.noteLocalChanges().isEmpty)
            #expect(d.view == devices[0].view)
        }
    }

    @Test func listAppearsOnSecondDevice() throws {
        let (a, b) = try pair()
        #expect(b.owner("call") == "Emma" && b.note("milk")?.personIds == [])
        #expect(a.view == b.view)
    }

    @Test func nothingToSendTwice() throws {
        let (a, b) = try pair()
        let tag = cloud.tag
        try a.restart(); try b.restart()
        try settle(a, b)
        #expect(cloud.tag == tag)
    }

    /// Дата, прочитанная из записи, записывается так же: иначе принятое уходило бы обратно как своя правка.
    @Test func receivedDatesAreNotAnEdit() throws {
        let (a, b) = try pair()
        for i in 0..<40 {
            clock.tick(0.7371)
            let n = try a.store.addNote(text: "Note \(i)", source: .typed)
            try a.store.setDone(n.id, true, status: "done")
        }
        try a.sync()
        try b.pull()
        #expect(b.store.notes.count == a.store.notes.count)
        #expect(b.book.pending.isEmpty)
        #expect(try b.book.noteLocalChanges().isEmpty)
    }

    @Test func bothListsSurviveFirstMeeting() throws {
        let a = try Device(cloud, clock), b = try Device(cloud, clock)
        try a.store.addNote(text: "from a", source: .typed)
        try b.store.addNote(text: "from b", source: .typed)
        #expect(try b.book.backUpBeforeFirstSync() != nil)
        try settle(a, b)
        #expect(a.store.notes.count == 2)
        #expect(try b.book.backUpBeforeFirstSync() == nil)
    }

    @Test func differentFieldsMerge() throws {
        let (a, b) = try pair()
        var n = try #require(a.note("call"))
        try a.store.setDone(n.id, true)
        n = try #require(b.note("call"))
        n.text = "call twice"
        try b.store.update(n)
        try settle(a, b)
        #expect(a.note("call twice")?.isDone == true)
    }

    @Test func laterEditOfSameFieldWinsWhoeverSendsFirst() throws {
        for earlyFirst in [true, false] {
            let cloud = FakeCloud(), clock = Clock()
            let a = try Device(cloud, clock), b = try Device(cloud, clock)
            try a.store.addNote(text: "x", source: .typed)
            try settle(a, b)
            var n = try #require(a.note("x"))
            clock.tick(); n.text = "early"; try a.store.update(n); try a.book.noteLocalChanges()
            clock.tick(); n.text = "late"; try b.store.update(n); try b.book.noteLocalChanges()
            clock.tick()
            try settle(earlyFirst ? [a, b] : [b, a])
            #expect(a.store.notes.map(\.text) == ["late"])
        }
    }

    @Test func statusesFromBothDevicesStay() throws {
        let (a, b) = try pair()
        let id = a.note("call")!.id
        try a.store.addStatus(id, "first")
        try settle(a, b)
        clock.tick(); try a.store.addStatus(id, "from a")
        clock.tick(); try b.store.setDone(id, true, status: "from b")
        try b.store.deleteStatus(id, b.note("call")!.statuses[0].id)
        try settle(a, b)
        #expect(a.note("call")?.statuses.map(\.text) == ["from a", "from b"])
        #expect(a.note("call")?.isDone == true && a.note("call")?.statuses.last?.closing == true)
    }

    @Test func editBeatsDeletion() throws {
        let (a, b) = try pair()
        try a.store.delete(a.note("milk")!.id)
        try settle(a, b)
        try a.store.emptyTrash()
        try b.store.restore(b.note("milk")!.id)
        try settle(a, b)
        #expect(a.note("milk")?.isDeleted == false)
    }

    @Test func emptiedTrashDisappearsEverywhere() throws {
        let (a, b) = try pair()
        try a.store.delete(a.note("milk")!.id)
        try settle(a, b)
        try a.store.emptyTrash()
        try settle(a, b)
        #expect(b.store.notes.count == 1 && cloud.records.count == 2)
    }

    @Test func deletedPersonLeavesNotesAndUndoRestoresLinkEverywhere() throws {
        let (a, b) = try pair()
        try a.store.deletePerson(a.store.people[0].id)
        let undo = try #require(a.store.lastChange)
        try settle(a, b)
        #expect(b.store.people.isEmpty && b.note("call")?.personIds == [])
        try a.store.revert(undo)
        try settle(a, b)
        #expect(a.owner("call") == "Emma" && b.owner("call") == "Emma")
    }

    @Test func noteThatArrivesBeforeItsPersonFindsHimLater() throws {
        let a = try Device(cloud, clock), b = try Device(cloud, clock)
        let emma = try a.store.addPerson(name: "Emma")
        let note = try a.store.addNote(text: "call", personIds: [emma.id], source: .typed)
        try a.push()
        let person = SyncKey(.person, emma.id), key = SyncKey(.note, note.id)
        func incoming(_ k: SyncKey) -> SyncIncoming { .init(key: k, payload: cloud.records[k]!.payload, system: FakeCloud.system(cloud.records[k]!.tag)) }
        try b.book.apply(changed: [incoming(key)], deleted: [])
        #expect(b.note("call")?.personIds == [])
        #expect(try b.book.noteLocalChanges().isEmpty, "потерянную связь не отправляем")
        try b.restart()
        try b.book.apply(changed: [incoming(person)], deleted: [])
        #expect(b.owner("call") == "Emma")
    }

    @Test func mergedPeopleMergeEverywhere() throws {
        let (a, b) = try pair()
        let em = try a.store.addPerson(name: "Em")
        try a.store.mergePerson(a.store.people.first { $0.name == "Emma" }!.id, into: em.id)
        try settle(a, b)
        #expect(b.store.people.map(\.name) == ["Em"] && b.owner("call") == "Em")
    }

    @Test func lostOrCorruptFileIsNotDeletion() throws {
        for corrupt in [true, false] {
            let (a, b) = try pair()
            try FileManager.default.removeItem(at: a.store.backupsURL)
            if corrupt { try Data("{".utf8).write(to: a.store.dataURL) } else { try FileManager.default.removeItem(at: a.store.dataURL) }
            try a.restart()
            #expect(a.store.notes.isEmpty)
            try settle(a, b)
            #expect(a.store.notes.contains { $0.text == "milk" } && b.store.notes.contains { $0.text == "milk" })
        }
    }

    @Test func remoteChangeIsNotUndoableAndCallsOnChangeOnly() throws {
        let (a, b) = try pair()
        var changes = 0, local = 0
        b.store.onChange = { changes += 1 }
        b.store.onLocalChange = { local += 1 }
        try a.store.addNote(text: "new", source: .typed)
        try a.sync(); try b.sync()
        #expect(changes == 1 && local == 0 && b.store.lastChange == nil)
        try b.store.addNote(text: "own", source: .typed)
        #expect(changes == 2 && local == 1)
    }

    @Test func newerRecordIsLeftAloneUntilUpdate() throws {
        let (a, b) = try pair()
        let key = SyncKey(.note, a.note("milk")!.id)
        var p = cloud.records[key]!.payload
        p.version = 2
        p.fields["text"] = .string("from the future")
        _ = cloud.put(key, p)
        try a.sync()
        #expect(a.book.needsUpdate && a.note("milk") != nil)
        try a.store.setDone(key.id, true)
        try a.sync()
        #expect(cloud.records[key]?.payload == p, "чужую новую запись не перезаписали")
        p.version = 1
        cloud.records[key]!.payload = p
        try a.restart(appVersion: "next")
        #expect(!a.book.needsUpdate)
        try a.sync()
        #expect(a.note("from the future") != nil)
        _ = b
    }

    @Test func brokenRecordDoesNotStopOthers() throws {
        let (a, b) = try pair()
        let key = SyncKey(.note, a.note("milk")!.id)
        var p = cloud.records[key]!.payload
        p.fields["source"] = .string("telepathy")
        _ = cloud.put(key, p)
        try b.store.addNote(text: "fine", source: .typed)
        try b.push()
        try a.store.setDone(key.id, true)
        try a.sync()
        #expect(a.note("fine") != nil && a.book.needsUpdate)
        #expect(cloud.records[key]?.payload == p)
    }

    @Test func unknownFieldsSurviveOldApp() throws {
        let (a, b) = try pair()
        let key = SyncKey(.note, a.note("milk")!.id)
        var p = cloud.records[key]!.payload
        p.fields["color"] = .string("red")
        _ = cloud.put(key, p)
        try settle(a, b)
        try a.store.setDone(key.id, true)
        try settle(a, b)
        #expect(cloud.records[key]?.payload.fields["color"] == .string("red"))
        #expect(b.note("milk")?.isDone == true)
    }

    @Test func recordNames() {
        let key = SyncKey(.person, UUID())
        #expect(SyncKey(name: key.name) == key)
        #expect(SyncKey(name: "note-x") == nil && SyncKey(name: "other") == nil)
    }

    /// Три устройства, случайные правки, обрывы и перезапуски: в конце у всех одно и то же и открытые заметки целы.
    @Test(arguments: 0..<40) func randomHistoryConverges(seed: Int) throws {
        var rng = SplitMix(state: UInt64(seed) &* 7919 &+ 1)
        let devices = try (0..<3).map { _ in try Device(cloud, clock) }
        var written: Set<UUID> = [], trashed: Set<UUID> = []
        for step in 0..<120 {
            let d = devices[Int.random(in: 0..<3, using: &rng)], s = d.store
            clock.tick(Double.random(in: 1...30, using: &rng))
            let note = s.notes.randomElement(using: &rng), person = s.people.randomElement(using: &rng)
            switch Int.random(in: 0..<16, using: &rng) {
            case 0, 1: written.insert(try s.addNote(text: "n\(step)", personIds: person.map { [$0.id] } ?? [], source: .typed).id)
            case 2: try s.addPerson(name: "p\(step)")
            case 3: if let note { try s.setDone(note.id, !note.isDone) }
            case 4: if var note { note.text += "+"; try s.update(note) }
            case 5: if let note { try s.delete(note.id); trashed.insert(note.id) }
            case 6: if let note { try s.restore(note.id) }
            case 7: if step % 3 == 0 { try s.emptyTrash() }
            case 8: if let person { try s.deletePerson(person.id) }
            case 9: if let person, let other = s.people.randomElement(using: &rng) { try s.mergePerson(person.id, into: other.id) }
            case 10: if let note { try s.move(note.id, to: person.map { .person($0.id) } ?? .inbox) }
            case 11:
                if let change = s.lastChange {
                    let before = Set(s.notes.map(\.id))
                    try s.revert(change)
                    trashed.formUnion(before.subtracting(s.notes.map(\.id)))   // отменили саму запись
                }
            case 12: try d.pull(); try d.push(limit: Int.random(in: 0..<4, using: &rng))
            case 13: if let note { try s.addStatus(note.id, "s\(step)") }
            case 14: if let note, let status = note.statuses.randomElement(using: &rng) { try s.deleteStatus(note.id, status.id) }
            default: try d.restart()
            }
            if Bool.random(using: &rng) { try d.book.noteLocalChanges() }
        }
        try settle(devices)
        let left = Set(devices[0].store.notes.map(\.id))
        #expect(Set(cloud.records.keys.filter { $0.kind == .note }.map(\.id)) == left)
        #expect(!written.isEmpty && written.subtracting(trashed).isSubset(of: left), "пропала заметка, которую никто не удалял")
        let alive = Set(devices[0].store.people.map(\.id))
        #expect(devices[0].store.notes.allSatisfy { $0.personIds.allSatisfy(alive.contains) })
    }
}

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
