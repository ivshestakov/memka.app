import CloudKit
import Foundation
import MemkaCore

/// Запись iCloud ↔ `SyncPayload`. Содержимое — одно зашифрованное поле: схему в iCloud менять не придётся.
struct CloudRecord {
    static let zoneName = "Memka"
    static let payloadField = "payload"
    let zoneID: CKRecordZone.ID

    /// Другая зона — только для проверки вживую.
    init(zone: String = zoneName) { zoneID = CKRecordZone.ID(zoneName: zone, ownerName: CKCurrentUserDefaultName) }

    func id(_ key: SyncKey) -> CKRecord.ID { CKRecord.ID(recordName: key.name, zoneID: zoneID) }
    func key(_ id: CKRecord.ID) -> SyncKey? { id.zoneID.zoneName == zoneID.zoneName ? SyncKey(name: id.recordName) : nil }
    private static func type(_ key: SyncKey) -> CKRecord.RecordType { key.kind == .person ? "Person" : "Note" }

    func make(_ key: SyncKey, _ out: SyncBook.Outgoing) throws -> CKRecord {
        let record = out.system.flatMap(Self.restore) ?? CKRecord(recordType: Self.type(key), recordID: id(key))
        record.encryptedValues[Self.payloadField] = try out.payload.encoded()
        return record
    }

    /// nil — запись не наша. Содержимое не прочиталось — как от более новой версии: не трогаем.
    func incoming(_ record: CKRecord) -> SyncIncoming? {
        guard let key = key(record.recordID) else { return nil }
        let data: Data? = record.encryptedValues[Self.payloadField]
        let payload = data.flatMap(SyncPayload.read) ?? SyncPayload(version: .max, modifiedAt: .distantPast, fields: [:])
        return SyncIncoming(key: key, payload: payload, system: Self.system(record))
    }

    private static func system(_ record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    private static func restore(_ data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        defer { coder.finishDecoding() }
        coder.requiresSecureCoding = true
        return CKRecord(coder: coder)
    }
}
