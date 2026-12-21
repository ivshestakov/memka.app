import Foundation
import MemkaCore

/// Узнаёт у вспомогательного процесса, для каких языков есть данные macOS, и просит догрузить нужные. Главный поток.
final class LanguageDataLoader {
    /// Языки, с которыми разбору можно работать. Приходит не раз: данные появляются по мере загрузки.
    var onAvailable: (([Language]) -> Void)?

    private let defaults: UserDefaults
    private static let askedKey = "languageDataAsked"
    /// Когда проверять после запроса.
    private static let checks: [TimeInterval] = [30, 120, 600, 3600]
    private var available: Set<Language> = []
    private var pendingChecks: [DispatchWorkItem] = []

    init(defaults: UserDefaults) { self.defaults = defaults }

    /// Проверить всё и попросить недостающее из `wanted`, если давно не просили.
    func refresh(wanted: [Language]) {
        guard !available.isSuperset(of: LanguageData.supported) else { return }
        let asked = defaults.dictionary(forKey: Self.askedKey) as? [String: Date] ?? [:]
        let due = LanguageData.due(wanted, asked: asked, now: Date())
        launch(due.filter { !available.contains($0) })
    }

    private func launch(_ request: [Language]) {
        let p = Process(), out = Pipe()
        p.executableURL = Bundle.main.executableURL
        p.arguments = [LanguageDataHelper.argument] + request.map(\.rawValue)
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        var reported = false
        // Помощник не ответил — разбираем как раньше, со всеми языками: хуже, чем без него, быть не должно.
        let fallback = { [weak self] (why: String) in
            guard !reported else { return }
            reported = true
            Log.write("language data: helper \(why) — using every language")
            self?.took(LanguageData.supported)
        }
        var buffer = Data()
        out.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { [weak self] in
                if data.isEmpty { return fallback("said nothing") }
                buffer.append(data)
                while let end = buffer.firstIndex(of: 0x0A) {
                    let line = String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self)
                    buffer = Data(buffer[buffer.index(after: end)...])
                    switch LanguageData.Report(line) {
                    case .available(let l)?:
                        guard !reported else { break }
                        reported = true
                        self?.took(l)
                    case .asked(let l)?: self?.asked(l)
                    case nil: break
                    }
                }
            }
        }
        do { try p.run() } catch {
            out.fileHandleForReading.readabilityHandler = nil
            return fallback("did not start (\(error.localizedDescription))")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { fallback("is silent") }
    }

    private func took(_ languages: [Language]) {
        let new = languages.filter { !available.contains($0) }
        guard !new.isEmpty else { return }
        available.formUnion(new)
        Log.write("language data: available \(available.map(\.rawValue).sorted().joined(separator: " "))")
        onAvailable?(new)
    }

    private func asked(_ languages: [Language]) {
        Log.write("language data: asked macOS for \(languages.map(\.rawValue).joined(separator: " "))")
        var asked = defaults.dictionary(forKey: Self.askedKey) as? [String: Date] ?? [:]
        for l in languages { asked[l.rawValue] = Date() }
        defaults.set(asked, forKey: Self.askedKey)
        pendingChecks.forEach { $0.cancel() }
        pendingChecks = Self.checks.map { delay in
            let check = DispatchWorkItem { [weak self] in
                guard let self, !self.available.isSuperset(of: languages) else { return }
                self.launch([])
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: check)
            return check
        }
    }
}
