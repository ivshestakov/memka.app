import CloudKit
import Foundation
import MemkaCore
import Testing
@testable import MemkaCloud

/// Запись iCloud туда и обратно. Сам обмен без контейнера и Apple ID не проверить.
@Suite struct CloudRecordTests {
    private let records = CloudRecord()

    private func outgoing() throws -> (SyncKey, SyncBook, NoteStore) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("memka-cloud-\(UUID().uuidString)")
        let store = NoteStore(directory: dir)
        try store.load()
        let note = try store.addNote(text: "Call Emma", source: .typed)
        try store.addStatus(note.id, "wrote")
        let book = try SyncBook(store: store)
        try book.noteLocalChanges()
        return (SyncKey(.note, note.id), book, store)
    }

    @Test func payloadSurvivesAndIsEncrypted() throws {
        let (key, book, _) = try outgoing()
        let out = try #require(book.outgoing(key))
        let record = try records.make(key, out)
        #expect(record.recordType == "Note" && record.recordID == records.id(key))
        #expect(record[CloudRecord.payloadField] == nil && record.allKeys() == [CloudRecord.payloadField], "поле одно и открыто не читается")
        let back = try #require(records.incoming(record))
        let expected = SyncPayload.read(try out.payload.encoded())
        #expect(back.key == key && back.payload == expected)
        #expect(back.payload.fields["text"] == .string("Call Emma"))
    }

    @Test func systemFieldsRestoreSameRecord() throws {
        let (key, book, _) = try outgoing()
        let first = try records.make(key, #require(book.outgoing(key)))
        let incoming = try #require(records.incoming(first))
        try book.sent(saved: [incoming])
        #expect(book.pending.isEmpty)
    }

    @Test func foreignAndBrokenRecords() throws {
        let other = CKRecord(recordType: "Note", recordID: .init(recordName: "note-\(UUID().uuidString)", zoneID: .init(zoneName: "Other")))
        #expect(records.incoming(other) == nil)
        let broken = CKRecord(recordType: "Note", recordID: records.id(SyncKey(.note, UUID())))
        let payload = try #require(records.incoming(broken)).payload
        #expect(payload.version > SyncPayload.currentVersion, "без содержимого — не трогаем")
    }
}
