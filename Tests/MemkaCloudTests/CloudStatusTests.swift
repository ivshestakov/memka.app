import CloudKit
import Foundation
import MemkaCore
import Testing
@testable import MemkaCloud

/// Что видит человек, когда iCloud отказал.
@MainActor @Suite struct CloudStatusTests {
    private func partial(_ codes: CKError.Code...) -> Error {
        let inner = Dictionary(uniqueKeysWithValues: codes.enumerated().map { (CKRecord.ID(recordName: "\($0.offset)") as AnyHashable, CKError($0.element) as Error) })
        return CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: inner])
    }

    @Test func reasonIsFound() {
        #expect(CloudSync.Status(CKError(.quotaExceeded)) == .full)
        #expect(CloudSync.Status(CKError(.networkUnavailable)) == .waiting)
        #expect(CloudSync.Status(CKError(.notAuthenticated)) == .noAccount)
        #expect(CloudSync.Status(CKError(.internalError)) == .unavailable)
        #expect(CloudSync.Status(partial(.batchRequestFailed, .quotaExceeded, .internalError)) == .full, "внутри пачки — настоящая причина")
        #expect(CloudSync.Status(partial(.serverRecordChanged, .batchRequestFailed)) == nil, "это обмен решает сам")
    }

    /// Ни для одной ошибки CloudKit на экране нет кода и английского текста системы.
    @Test func noCodesOnScreen() {
        for raw in 1...40 {
            guard let code = CKError.Code(rawValue: raw), let status = CloudSync.Status(CKError(code)) else { continue }
            let text = status.text ?? ""
            #expect(!text.isEmpty && !text.contains("CK") && !text.contains("\(raw)") && text.rangeOfCharacter(from: .decimalDigits) == nil, "\(raw): \(text)")
            if case .failed = status { Issue.record("код \(raw) показан как есть") }
        }
    }
}
