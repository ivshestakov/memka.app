import Foundation

/// Что известно об iCloud: последняя серверная версия каждой записи и состояние обмена (`sync.json` рядом с `data.json`).
///
/// Свои правки не журналируются, а находятся сравнением хранилища с этой версией: после сбоя или перезапуска
/// сравнение просто повторится. Сети здесь нет — её даёт `MemkaCloud`. Использовать с главного потока.
public final class SyncBook {
    /// Запись, какой её последний раз видел сервер.
    private struct Shadow: Codable, Equatable {
        var payload: SyncPayload
        var system: Data?
        /// Не смогли прочитать: запись новее, чем понимает приложение, или испорчена. Не показываем и не перезаписываем.
        var blocked: Bool?
    }
    /// Своя неотправленная правка: что именно отличается и когда это заметили.
    private struct Edit: Codable, Equatable {
        var fields: [String: JSONValue]?   // nil — удалено
        var at: Date
    }
    private struct File: Codable {
        var version = 1
        var appVersion: String?
        var account: String?
        var engine: Data?
        var shadows: [String: Shadow] = [:]
        var edits: [String: Edit] = [:]
    }

    public struct Outgoing: Sendable {
        public let payload: SyncPayload
        public let system: Data?
    }

    public struct Pending: Equatable, Sendable {
        /// Люди раньше заметок: заметка не должна прийти раньше своего человека.
        public var save: [SyncKey] = []
        public var delete: [SyncKey] = []
        public var isEmpty: Bool { save.isEmpty && delete.isEmpty }
    }

    private let store: NoteStore
    private let now: () -> Date
    private var file = File()
    private var url: URL { Self.url(store) }
    private static func url(_ store: NoteStore) -> URL { store.directory.appendingPathComponent("sync.json") }

    /// Обмен здесь уже включали.
    public static func exists(for store: NoteStore) -> Bool { store.fm.fileExists(atPath: url(store).path) }

    /// `appVersion` — после обновления приложения непонятные раньше записи запрашиваются заново.
    public init(store: NoteStore, appVersion: String = "", now: @escaping () -> Date = Date.init) throws {
        self.store = store
        self.now = now
        if let data = try? Data(contentsOf: url) {
            // Не читается — начинаем обмен заново: объединение ничего не стирает.
            if let saved = try? NoteStore.decoder.decode(File.self, from: data), saved.version == 1 { file = saved }
        }
        // Данные пропали или подняты из бэкапа — это не удаление на всех устройствах.
        let lost = !store.fm.fileExists(atPath: store.dataURL.path) && !file.shadows.isEmpty
        let recovered = switch store.loadIssue {
        case .recoveredFromBackup, .corruptWithoutBackup: true
        case .newerSchema, nil: false
        }
        if lost || recovered { try forget() }
        if file.appVersion != appVersion {
            file.appVersion = appVersion
            if needsUpdate {
                file.shadows = file.shadows.filter { $0.value.blocked != true }
                file.engine = nil
            }
            try save()
        }
    }

    // MARK: Состояние обмена

    public var account: String? { file.account }
    /// Состояние `CKSyncEngine`; nil — начать сначала.
    public var engineState: Data? { file.engine }
    /// Есть записи от более новой версии приложения: их не показываем и не перезаписываем.
    public var needsUpdate: Bool { file.shadows.values.contains { $0.blocked == true } }

    public func setAccount(_ account: String?) throws {
        guard file.account != account else { return }
        file.account = account
        try save()
    }

    /// Вызывать, только когда всё принятое до этого состояния уже применено.
    public func setEngineState(_ data: Data?) throws {
        guard file.engine != data else { return }
        file.engine = data
        try save()
    }

    /// Забыть серверные версии: следующий обмен начнётся с объединения. Заметки не трогает.
    public func forget() throws {
        file.engine = nil
        file.shadows = [:]
        file.edits = [:]
        try save()
    }

    /// Копия `data.json` перед первым объединением.
    @discardableResult
    public func backUpBeforeFirstSync() throws -> URL? {
        // Обмен уже начинался, просто ещё ничего не отправлено (нет места, нет сети) — копия есть.
        guard file.shadows.isEmpty, file.engine == nil, store.fm.fileExists(atPath: store.dataURL.path) else { return nil }
        try store.fm.createDirectory(at: store.backupsURL, withIntermediateDirectories: true)
        let copy = store.freeName(in: store.backupsURL, prefix: "before-sync-")
        try store.fm.copyItem(at: store.dataURL, to: copy)
        return copy
    }

    // MARK: Отправка

    /// Найти свои правки. Повторный вызов без правок ничего не меняет.
    @discardableResult
    public func noteLocalChanges() throws -> Pending {
        guard !store.isReadOnly else { return Pending() }
        let local = try localFields()
        var edits: [String: Edit] = [:]
        for (key, fields) in local where !isBlocked(key) {
            let base = file.shadows[key.name]?.payload.fields
            guard base.map({ differs(fields, $0, key.kind) }) ?? true else { continue }
            edits[key.name] = edit(key, fields)
        }
        for name in file.shadows.keys {
            guard let key = SyncKey(name: name), local[key] == nil, !isBlocked(key) else { continue }
            edits[name] = edit(key, nil)
        }
        if edits != file.edits {
            file.edits = edits
            try save()
        }
        return pending
    }

    private func edit(_ key: SyncKey, _ fields: [String: JSONValue]?) -> Edit {
        if let old = file.edits[key.name], old.fields == fields { return old }
        return Edit(fields: fields, at: now())
    }

    public var pending: Pending {
        var out = Pending()
        for (name, edit) in file.edits {
            guard let key = SyncKey(name: name) else { continue }
            if edit.fields == nil { out.delete.append(key) } else { out.save.append(key) }
        }
        out.save.sort { ($0.kind == .person ? 0 : 1, $0.name) < ($1.kind == .person ? 0 : 1, $1.name) }
        out.delete.sort { $0.name < $1.name }
        return out
    }

    /// Что отправить; nil — отправлять уже нечего.
    public func outgoing(_ key: SyncKey) -> Outgoing? {
        guard let edit = file.edits[key.name], let fields = edit.fields else { return nil }
        let shadow = file.shadows[key.name]
        // Поля, которых мы не знаем, остаются как на сервере.
        var out = shadow?.payload.fields ?? [:]
        for k in SyncFields.known[key.kind]! { out[k] = fields[k] }
        let at = max(edit.at, shadow?.payload.modifiedAt ?? edit.at)
        return Outgoing(payload: SyncPayload(modifiedAt: at, fields: out), system: shadow?.system)
    }

    /// Ответ сервера на отправку, одной записью: `saved` — сохранено, `deleted` — удалено (или там уже не было),
    /// `missing` — сохраняли поверх, а записи на сервере нет: отправить как новую.
    /// Что успели поправить, пока шла отправка, останется в очереди.
    public func sent(saved: [SyncIncoming] = [], deleted: [SyncKey] = [], missing: [SyncKey] = []) throws {
        for r in saved {
            file.shadows[r.key.name] = Shadow(payload: r.payload, system: r.system)
            file.edits[r.key.name] = nil
        }
        for key in deleted {
            file.shadows[key.name] = nil
            file.edits[key.name] = nil
        }
        for key in missing { file.shadows[key.name] = nil }
        try save()
        try noteLocalChanges()
    }

    // MARK: Приём

    /// Принять изменения с других устройств — все сразу, одной записью в `data.json`.
    public func apply(changed: [SyncIncoming], deleted: [SyncKey]) throws {
        if let v = store.readOnlySchema { throw StoreError.readOnly(schemaVersion: v) }
        try noteLocalChanges()   // время своих правок — до слияния
        var people = Dictionary(uniqueKeysWithValues: store.people.map { ($0.id, $0) })
        var notes = Dictionary(uniqueKeysWithValues: store.notes.map { ($0.id, $0) })
        var order = (people: store.people.map(\.id), notes: store.notes.map(\.id))
        let before = file

        do {
            for key in deleted {
                // Здесь успели поправить — правка важнее удаления, запись вернётся на сервер.
                let edited = file.edits[key.name]?.fields != nil
                file.shadows[key.name] = nil
                file.edits[key.name] = nil
                if edited { continue }
                switch key.kind {
                case .person: people[key.id] = nil
                case .note: notes[key.id] = nil
                }
            }
            for incoming in changed {
                let key = incoming.key
                let old = file.shadows[key.name]
                let shadow = Shadow(payload: incoming.payload, system: incoming.system)
                func block() {
                    file.shadows[key.name] = Shadow(payload: incoming.payload, system: incoming.system, blocked: true)
                    file.edits[key.name] = nil
                }
                if incoming.payload.version > SyncPayload.currentVersion { block(); continue }
                guard let fields = merged(incoming, base: old?.payload.fields) else {   // удалено у нас и с тех пор не менялось
                    file.shadows[key.name] = shadow
                    continue
                }
                // Испорченная запись не должна останавливать обмен остальных.
                switch key.kind {
                case .person:
                    guard let p = try? SyncFields.decode(Person.self, fields), p.id == key.id else { block(); continue }
                    if people[p.id] == nil, !order.people.contains(p.id) { order.people.append(p.id) }
                    people[p.id] = p
                case .note:
                    guard let n = try? SyncFields.decode(Note.self, fields), n.id == key.id else { block(); continue }
                    if notes[n.id] == nil, !order.notes.contains(n.id) { order.notes.append(n.id) }
                    notes[n.id] = n
                }
                file.shadows[key.name] = shadow
            }

            let newPeople = order.people.compactMap { people[$0] }
            let alive = Set(newPeople.map(\.id))
            let oldPeople = Set(store.people.map(\.id))
            let newNotes = order.notes.compactMap { id -> Note? in
                guard var n = notes[id] else { return nil }
                n.personIds = owners(of: n, wereAlive: oldPeople, alive: alive)
                return n
            }
            try store.commitSynced(people: newPeople, notes: newNotes)
        } catch {
            file = before
            throw error
        }
        let times = file.edits.mapValues(\.at)
        try save()
        try noteLocalChanges()
        // Слияние — не новая правка: время остаётся тем, когда правил человек.
        for (name, at) in times where file.edits[name] != nil { file.edits[name]!.at = at }
        try save()
    }

    private func merged(_ incoming: SyncIncoming, base: [String: JSONValue]?) -> [String: JSONValue]? {
        let remote = incoming.payload.fields
        let known = SyncFields.known[incoming.key.kind]!
        guard let edit = file.edits[incoming.key.name] else { return remote }
        // Встретились впервые: сравнивать не с чем, на сервере — то, что видели другие устройства.
        guard let base else { return remote }
        guard let local = edit.fields else {
            return known.allSatisfy { remote[$0] == base[$0] } ? nil : remote
        }
        return SyncFields.merge(base: base, local: local, localAt: edit.at,
                                remote: remote, remoteAt: incoming.payload.modifiedAt, known: known)
    }

    /// Люди заметки. Удалённых (или ещё не пришедших) не показываем, но помним по серверной версии: появятся — вернутся.
    private func owners(of note: Note, wereAlive: Set<UUID>, alive: Set<UUID>) -> [UUID] {
        if let shadow = file.shadows[SyncKey(.note, note.id).name] {
            let server = SyncFields.ids(shadow.payload.fields["personIds"])
            if note.personIds == server.filter(wereAlive.contains) { return server.filter(alive.contains) }
        }
        return note.personIds.filter(alive.contains)
    }

    // MARK: Сравнение

    private func isBlocked(_ key: SyncKey) -> Bool {
        file.shadows[key.name]?.blocked == true
    }

    private func localFields() throws -> [SyncKey: [String: JSONValue]] {
        let alive = Set(store.people.map(\.id))
        var out: [SyncKey: [String: JSONValue]] = [:]
        for p in store.people { out[SyncKey(.person, p.id)] = try SyncFields.encode(p) }
        for n in store.notes {
            let key = SyncKey(.note, n.id)
            var fields = try SyncFields.encode(n)
            // Человека удалили — это правка человека, а не каждой его заметки.
            if let server = file.shadows[key.name].map({ SyncFields.ids($0.payload.fields["personIds"]) }),
               server.filter(alive.contains) == n.personIds {
                fields["personIds"] = SyncFields.value(server)
            }
            out[key] = fields
        }
        return out
    }

    private func differs(_ a: [String: JSONValue], _ b: [String: JSONValue], _ kind: SyncKey.Kind) -> Bool {
        SyncFields.known[kind]!.contains { a[$0] != b[$0] }
    }

    private func save() throws {
        try store.fm.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try NoteStore.encoder.encode(file).write(to: url, options: .atomic)
    }
}
