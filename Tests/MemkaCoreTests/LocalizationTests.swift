import Foundation
import Testing
@testable import MemkaCore

/// Язык — общий для процесса: тесты, которые его меняют, только здесь и по очереди.
@Suite struct LocalizationTests {
    static func placeholders(_ s: String) -> [String] {
        s.matches(of: /\{\d\}/).map { String($0.output) }.sorted()
    }

    @Test func everyRowIsComplete() {
        #expect(Translations.table.count > 90)
        for (key, row) in Translations.table {
            #expect(row.count == Language.allCases.count - 1, "\(key)")
            for (language, s) in row {
                #expect(!s.isEmpty && Self.placeholders(s) == Self.placeholders(key), "\(language): \(key)")
                if ![Language.uk].contains(language) {
                    #expect(s.range(of: "[А-Яа-яЁё]", options: .regularExpression) == nil, "\(language): \(s)")
                }
            }
        }
    }

    /// Каждая `L("…")` в коде есть в таблице, и в таблице нет лишнего.
    @Test func tableMatchesCode() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var used: Set<String> = []
        let files = ["Sources", "Mobile"].flatMap {
            FileManager.default.enumerator(at: root.appendingPathComponent($0), includingPropertiesForKeys: nil)!.compactMap { $0 as? URL }
        }
        for url in files where url.pathExtension == "swift" {
            if url.lastPathComponent == "Localization.swift" { continue }
            let code = try String(contentsOf: url, encoding: .utf8)
            used.formUnion(code.matches(of: /\bL\("([^"]+)"/).map { String($0.output.1) })
        }
        #expect(used.subtracting(Translations.table.keys).isEmpty, "нет перевода")
        #expect(Set(Translations.table.keys).subtracting(used).isEmpty, "не используется")
    }

    @Test func substitution() {
        #expect(L("{0} из {1} · {2} %", 3, 4, 75) == "3 из 4 · 75 %")
        #expect(L("нет такой строки") == "нет такой строки")
    }
}
