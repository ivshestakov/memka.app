import Foundation
import MemkaCore
import Testing
@testable import MemkaCloud

/// Memka не зависит от обмена. У тестов нет права на iCloud: тронь выключатель CloudKit — программа бы завершилась.
@MainActor @Suite struct CloudSwitchTests {
    private let store: NoteStore
    private let defaults: UserDefaults
    private var syncFile: URL { store.directory.appendingPathComponent("sync.json") }

    init() throws {
        store = NoteStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("memka-switch-\(UUID().uuidString)"))
        try store.load()
        defaults = try #require(UserDefaults(suiteName: "memka-switch-\(UUID().uuidString)"))
    }

    private func make(on: Bool) -> CloudSwitch {
        CloudSwitch(store: store, container: "iCloud.test", defaults: defaults, onByDefault: on)
    }

    @Test func offLeavesNoTrace() throws {
        let cloud = make(on: false)
        cloud.start()
        cloud.refresh()
        try store.addNote(text: "Call Emma", source: .typed)
        #expect(cloud.sync == nil && cloud.status == .off)
        #expect(!FileManager.default.fileExists(atPath: syncFile.path))
    }

    /// Обмен не может начаться: заметки пишутся, причина видна в настройках, выключатель слушается.
    @Test func brokenSetupDoesNotTouchNotes() throws {
        try FileManager.default.createDirectory(at: syncFile, withIntermediateDirectories: true)   // файл не записать
        let cloud = make(on: true)
        cloud.start()
        cloud.refresh()
        let note = try store.addNote(text: "Call Emma", source: .typed)
        try store.setDone(note.id, true, status: "called")
        let saved = NoteStore(directory: store.directory)
        try saved.load()
        #expect(saved.notes.first?.statuses.last?.text == "called")
        guard case .failed = cloud.status else { Issue.record("\(cloud.status)"); return }
        cloud.isOn = false
        #expect(cloud.status == .off)
    }

    /// Обмен выключен, данные подняты из бэкапа: серверные версии забываем сразу, а не когда включат.
    @Test func recoveryIsNoticedWhileOff() throws {
        try store.addNote(text: "Call Emma", source: .typed)
        let book = try SyncBook(store: store)
        try book.noteLocalChanges()
        try book.setEngineState(Data([1]))
        try Data("broken".utf8).write(to: store.dataURL)
        try store.load()
        #expect(store.loadIssue != nil)
        let cloud = make(on: false)
        #expect(cloud.sync?.isRunning == false && cloud.status == .off)
        #expect(try SyncBook(store: store).engineState == nil)
    }
}
