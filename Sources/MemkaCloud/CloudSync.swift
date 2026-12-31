import CloudKit
import Foundation
import MemkaCore
import Observation

/// Обмен с личной базой iCloud пользователя. Что и как сливать, решает `SyncBook`; здесь только сеть и учётная запись.
@MainActor @Observable public final class CloudSync {
    public enum Status: Equatable, Sendable {
        case off
        case syncing
        case upToDate(Date)
        /// Нет сети или сервер занят: правки отправятся сами.
        case waiting
        /// На устройстве не вошли в iCloud (или доступ к нему закрыт).
        case noAccount
        /// В iCloud закончилось место: отправить нельзя, получать можно.
        case full
        /// iCloud отвечает ошибкой, с которой пользователь ничего не сделает; код — в журнале.
        case unavailable
        /// Вошли под другим Apple ID: чужие списки не смешиваем.
        case otherAccount
        /// Данные Memka стёрли в настройках iCloud: заново без спроса не выгружаем.
        case removedFromCloud
        /// Не записалось у нас, на устройстве.
        case failed(String)
    }

    public private(set) var status: Status = .off
    public var needsUpdate: Bool { book.needsUpdate }
    /// Обмен остановлен до решения пользователя — выключить его в настройках.
    @ObservationIgnored public var onStopped: ((Status) -> Void)?
    /// Для журнала; текстов заметок здесь нет.
    @ObservationIgnored public var log: ((String) -> Void)?

    @ObservationIgnored private let store: NoteStore
    @ObservationIgnored private let book: SyncBook
    /// Создаётся с началом обмена: пока он выключен, CloudKit не нужен.
    @ObservationIgnored private lazy var container = CKContainer(identifier: containerID)
    @ObservationIgnored private let containerID: String
    @ObservationIgnored private let records: CloudRecord
    @ObservationIgnored private let automatic: Bool
    @ObservationIgnored private var engine: CKSyncEngine?
    /// Нынешний `engine` ждёт push и на просьбу проверить новое к серверу не идёт — см. `round`.
    @ObservationIgnored private var listening = false
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    /// Принятое, но ещё не применённое: применяем разом, когда зона получена целиком.
    @ObservationIgnored private var changed: [SyncKey: SyncIncoming] = [:]
    @ObservationIgnored private var deleted: Set<SyncKey> = []
    @ObservationIgnored private var engineState: CKSyncEngine.State.Serialization?
    /// Что именно отправили: ответ сервера относится к этому, а не к тому, что успели набрать потом.
    @ObservationIgnored private var inFlight: [SyncKey: SyncPayload] = [:]
    /// Что мешает отправить. Удачный приём этого не отменяет: пока есть неотправленное, причину показываем.
    @ObservationIgnored private var problem: Status?
    /// Ждём, не будет ли ещё правок, — и отправляем разом.
    @ObservationIgnored private var sending: Task<Void, Never>?

    private static let batchSize = 100
    private static let sendDelay = Duration.seconds(1)

    /// Без права на этот контейнер в подписи CloudKit завершает программу — начинать обмен, только когда оно есть.
    /// `zone` и `automatic: false` — для проверки вживую: своя зона, обмен только по `refreshNow`.
    public init(store: NoteStore, book: SyncBook, container: String, zone: String? = nil, automatic: Bool = true) {
        records = CloudRecord(zone: zone ?? CloudRecord.zoneName)
        self.automatic = automatic
        self.store = store
        self.book = book
        containerID = container
    }

    // MARK: Управление

    public var isRunning: Bool { engine != nil }

    public func start() {
        guard engine == nil else { return }
        do {
            try book.backUpBeforeFirstSync()
        } catch {
            return fail(error)   // без копии чужое к своему не подмешиваем
        }
        makeEngine(listening: false)
        status = .syncing
        store.onLocalChange = { [weak self] in MainActor.assumeIsolated { self?.localChanged(); self?.sendSoon() } }
        localChanged()
        if automatic { refresh() }
    }

    /// Продолжает с сохранённого состояния, поэтому движок можно заменить в любой момент.
    @discardableResult
    private func makeEngine(listening: Bool) -> CKSyncEngine {
        let state = book.engineState.flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
        var configuration = CKSyncEngine.Configuration(database: container.privateCloudDatabase, stateSerialization: state, delegate: self)
        configuration.automaticallySync = listening
        let engine = CKSyncEngine(configuration)
        (self.engine, self.listening) = (engine, listening)
        if state == nil { engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: records.zoneID))]) }
        return engine
    }

    /// Заметки и серверные версии остаются: включат снова — продолжим с того же места.
    public func stop() { stop(as: .off) }

    private func stop(as status: Status) {
        let engine = engine
        self.engine = nil
        store.onLocalChange = nil
        sending?.cancel()
        (sending, refreshing) = (nil, nil)
        (changed, deleted, engineState, inFlight, problem) = ([:], [], nil, [:], nil)
        self.status = status
        Task { await engine?.cancelOperations() }
        if status != .off { onStopped?(status) }
    }

    /// Проверить прямо сейчас: приложение открыли, потянули список вниз.
    public func refresh() {
        Task { await refreshNow() }
    }

    public func refreshNow() async {
        if let refreshing { return await refreshing.value }
        let task = Task { await round() }
        refreshing = task
        await task.value
        if refreshing == task { refreshing = nil }
    }

    /// `CKSyncEngine` с `automaticallySync` спрашивает сервер, только если пришёл push: без него `fetchChanges()` сразу
    /// возвращается ни с чем, даже после перезапуска (проверено 2026-12-31, macOS 26.2). А push может не дойти.
    /// Поэтому проверяем движком без автоматики, а слушать push и повторять отправку оставляем автоматический.
    private func round() async {
        if listening, let old = engine {
            await old.cancelOperations()   // прерванное отправим сами
            guard engine === old else { return }
            makeEngine(listening: false)
        }
        guard let engine else { return }
        await exchange(engine)
        guard automatic, self.engine === engine else { return }
        enqueue(makeEngine(listening: true))
    }

    private func exchange(_ engine: CKSyncEngine) async {
        do {
            guard try await container.accountStatus() == .available else {
                if self.engine === engine { (problem, status) = (.noAccount, .noAccount) }
                return
            }
            enqueue(engine)   // после отказа (например, не было места) CKSyncEngine сам эти записи не повторит
            try await engine.fetchChanges()
            try await engine.sendChanges()
            if self.engine === engine { settle() }
        } catch {
            if self.engine === engine { fail(error) }
        }
    }

    private func localChanged() {
        guard let engine else { return }
        do {
            try book.noteLocalChanges()
            enqueue(engine)
        } catch { fail(error) }
    }

    /// `CKSyncEngine` отправляет, когда сочтёт удобным система, — бывает и через полторы минуты. Правку ждут на другом
    /// устройстве сразу, поэтому отправляем сами; не вышло — у `CKSyncEngine` она остаётся в очереди.
    private func sendSoon() {
        guard automatic, sending == nil else { return }
        sending = Task { [weak self] in
            try? await Task.sleep(for: Self.sendDelay)
            await self?.refreshing?.value   // движок сейчас сменится
            guard !Task.isCancelled, let self, let engine = self.engine else { return }
            self.sending = nil   // правки, сделанные во время отправки, отправит следующая
            do {
                try await engine.sendChanges()
                if self.engine === engine { self.settle() }
            } catch {
                if self.engine === engine { self.fail(error) }
            }
        }
    }

    /// Очередь `CKSyncEngine` повторяет нашу; лишнее отсеется при отправке.
    private func enqueue(_ engine: CKSyncEngine) {
        let p = book.pending
        engine.state.add(pendingRecordZoneChanges: p.save.map { .saveRecord(records.id($0)) } + p.delete.map { .deleteRecord(records.id($0)) })
    }

    private func fail(_ error: Error) {
        let inner = Set(((error as? CKError)?.partialErrorsByItemID ?? [:]).values.map { ($0 as NSError).code }).sorted()
        log?("icloud: FAILED \((error as NSError).domain) \((error as NSError).code)\(inner.isEmpty ? "" : " \(inner)")")
        guard let found = Status(error) else { return }
        (problem, status) = (found, found)
    }

    /// Обмен закончил круг.
    private func settle() {
        if book.pending.isEmpty, changed.isEmpty, deleted.isEmpty {
            (problem, status) = (nil, .upToDate(Date()))
        } else if let problem {
            status = problem
        }
    }

    // MARK: События

    private func handle(_ event: CKSyncEngine.Event, _ engine: CKSyncEngine) {
        guard engine === self.engine else { return }
        do {
            switch event {
            case .stateUpdate(let e):
                engineState = e.stateSerialization
                try saveEngineState()
            case .accountChange(let e):
                try accountChanged(e.changeType, engine)
            case .fetchedDatabaseChanges(let e):
                if let d = e.deletions.first(where: { $0.zoneID.zoneName == records.zoneID.zoneName }) { try zoneDeleted(d.reason, engine) }
            case .fetchedRecordZoneChanges(let e):
                for m in e.modifications {
                    guard let r = records.incoming(m.record) else { continue }
                    changed[r.key] = r
                    deleted.remove(r.key)
                }
                for d in e.deletions {
                    guard let key = records.key(d.recordID) else { continue }
                    deleted.insert(key)
                    changed[key] = nil
                }
            case .didFetchRecordZoneChanges(let e):
                if let error = e.error { fail(error) } else { try applyFetched(engine) }
            case .sentDatabaseChanges(let e):
                if let failed = e.failedZoneSaves.first { fail(failed.error) }
            case .sentRecordZoneChanges(let e):
                try sent(e, engine)
            case .willFetchChanges, .willSendChanges:
                status = .syncing
            case .didFetchChanges, .didSendChanges:
                if status == .syncing { settle() }
            default:
                break
            }
        } catch { fail(error) }
    }

    private func applyFetched(_ engine: CKSyncEngine) throws {
        guard !changed.isEmpty || !deleted.isEmpty else { return }
        try book.apply(changed: Array(changed.values), deleted: Array(deleted))   // не вышло — останется до следующего раза
        log?("icloud: received \(changed.count), deleted \(deleted.count)")
        (changed, deleted) = ([:], [])
        try saveEngineState()
        enqueue(engine)
    }

    /// Состояние запоминаем, только когда применено всё, что ему предшествовало: иначе после сбоя пропустим изменения.
    private func saveEngineState() throws {
        guard changed.isEmpty, deleted.isEmpty, let engineState else { return }
        try book.setEngineState(JSONEncoder().encode(engineState))
    }

    private func sent(_ e: CKSyncEngine.Event.SentRecordZoneChanges, _ engine: CKSyncEngine) throws {
        var saved: [SyncIncoming] = [], removed: [SyncKey] = [], missing: [SyncKey] = [], conflicts: [SyncIncoming] = []
        for record in e.savedRecords {
            guard let r = records.incoming(record) else { continue }
            saved.append(SyncIncoming(key: r.key, payload: inFlight[r.key] ?? r.payload, system: r.system))
            inFlight[r.key] = nil
        }
        removed = e.deletedRecordIDs.compactMap(records.key)
        for f in e.failedRecordSaves {
            guard let key = records.key(f.record.recordID) else { continue }
            inFlight[key] = nil
            switch f.error.code {
            case .serverRecordChanged:
                if let server = f.error.serverRecord.flatMap(records.incoming) { conflicts.append(server) }
            case .zoneNotFound:
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: records.zoneID))])
                missing.append(key)
            case .unknownItem:
                missing.append(key)
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .requestRateLimited, .notAuthenticated, .operationCancelled:
                break   // CKSyncEngine повторит сам
            case .batchRequestFailed:
                break   // помешала другая запись пачки, причина — в её ошибке
            default:
                fail(f.error)
            }
        }
        for (id, error) in e.failedRecordDeletes where error.code == .unknownItem || error.code == .zoneNotFound {
            if let key = records.key(id) { removed.append(key) }
        }
        try book.sent(saved: saved, deleted: removed, missing: missing)
        if !conflicts.isEmpty { try book.apply(changed: conflicts, deleted: []) }
        log?("icloud: sent \(saved.count), deleted \(removed.count), conflicts \(conflicts.count), missing \(missing.count)")
        if !saved.isEmpty || !removed.isEmpty || !conflicts.isEmpty || !missing.isEmpty { enqueue(engine) }
    }

    private func accountChanged(_ change: CKSyncEngine.Event.AccountChange.ChangeType, _ engine: CKSyncEngine) throws {
        log?("icloud: account changed")
        switch change {
        case .signIn(let user):
            // Первый запуск тоже приходит сюда.
            if let known = book.account, known != user.recordName { return stop(as: .otherAccount) }
            try book.setAccount(user.recordName)
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: records.zoneID))])
            try book.noteLocalChanges()   // после выхода из iCloud серверные версии забыты: отправляем всё
            enqueue(engine)
        case .signOut:
            (changed, deleted, inFlight) = ([:], [], [:])
            try book.forget()   // вернутся под тем же Apple ID — объединим заново
            status = .noAccount
        case .switchAccounts:
            stop(as: .otherAccount)
        @unknown default:
            break
        }
    }

    private func zoneDeleted(_ reason: CKDatabase.DatabaseChange.Deletion.Reason, _ engine: CKSyncEngine) throws {
        (changed, deleted, inFlight) = ([:], [], [:])
        try book.forget()
        log?("icloud: zone deleted (\(reason))")
        if case .encryptedDataReset = reason {   // пользователь сбросил ключи: содержимое не прочитать, выгружаем заново
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: records.zoneID))])
            try book.noteLocalChanges()
            enqueue(engine)
        } else {
            stop(as: .removedFromCloud)
        }
    }

    /// Пользователь решил объединить свой список с тем, что в нынешнем iCloud (другой Apple ID или данные стёрты).
    public func startOver() throws {
        stop()
        try book.setAccount(nil)
        try book.forget()
        start()
    }

    private func nextBatch(_ context: CKSyncEngine.SendChangesContext, _ engine: CKSyncEngine) -> CKSyncEngine.RecordZoneChangeBatch? {
        guard engine === self.engine else { return nil }
        let queued = Set(engine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) })
        let pending = book.pending
        let wanted = pending.save.map { CKSyncEngine.PendingRecordZoneChange.saveRecord(records.id($0)) }
            + pending.delete.map { .deleteRecord(records.id($0)) }
        // Устарело: правку отменили или запись уже такая же.
        engine.state.remove(pendingRecordZoneChanges: Array(queued.subtracting(wanted)))

        var saves: [CKRecord] = [], removals: [CKRecord.ID] = []
        for change in wanted.lazy.filter(queued.contains).prefix(Self.batchSize) {
            switch change {
            case .saveRecord(let id):
                guard let key = records.key(id), let out = book.outgoing(key), let record = try? records.make(key, out) else { continue }
                inFlight[key] = out.payload
                saves.append(record)
            case .deleteRecord(let id):
                removals.append(id)
            @unknown default:
                break
            }
        }
        return saves.isEmpty && removals.isEmpty ? nil : .init(recordsToSave: saves, recordIDsToDelete: removals)
    }
}

extension CloudSync.Status {
    /// Что сказать об ошибке; nil — говорить не о чем: обмен разберётся сам.
    init?(_ error: Error) {
        guard let e = error as? CKError else { self = .failed(error.localizedDescription); return }
        switch e.code {
        case .quotaExceeded:
            self = .full
        case .notAuthenticated, .accountTemporarilyUnavailable, .managedAccountRestricted:
            self = .noAccount
        case .networkUnavailable, .networkFailure:
            self = .waiting
        case .operationCancelled, .serverRecordChanged, .batchRequestFailed, .unknownItem, .zoneNotFound, .changeTokenExpired:
            return nil
        case .partialFailure:
            // Причин может быть несколько — говорим о той, с которой пользователь может что-то сделать.
            let found = (e.partialErrorsByItemID ?? [:]).values.compactMap(Self.init)
            guard let first = [.full, .noAccount, .waiting].first(where: found.contains) ?? found.first else { return nil }
            self = first
        default:
            self = .unavailable
        }
    }
}

extension CloudSync: CKSyncEngineDelegate {
    public nonisolated func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        await handle(event, syncEngine)
    }

    public nonisolated func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        await nextBatch(context, syncEngine)
    }
}
