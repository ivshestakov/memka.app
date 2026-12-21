import Foundation
import MemkaCore
import Network

/// Вспомогательный процесс: `Memka --language-data [коды]`. Без окон и без NSApplication.
/// Говорит, для каких языков есть данные macOS, просит систему догрузить недостающие из `коды` и выходит.
enum LanguageDataHelper {
    static let argument = "--language-data"

    static func run(_ args: [String]) -> Never {
        let available = LanguageData.available()
        say(.available(available))
        let missing = args.compactMap(Language.init(rawValue:)).filter { LanguageData.supported.contains($0) && !available.contains($0) }
        guard !missing.isEmpty, networkIsFree() else { exit(0) }
        missing.forEach(LanguageData.request)
        say(.asked(missing))
        // Дальше качает система; даём ей принять запрос.
        RunLoop.main.run(until: Date().addingTimeInterval(20))
        exit(0)
    }

    private static func say(_ r: LanguageData.Report) {
        FileHandle.standardOutput.write(Data((r.line + "\n").utf8))
    }

    /// Есть сеть, и она не мобильная и не в режиме экономии: наборы весят до 190 МБ.
    private static func networkIsFree() -> Bool {
        let monitor = NWPathMonitor()
        let answered = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var free = false
        monitor.pathUpdateHandler = { path in
            free = path.status == .satisfied && !path.isExpensive && !path.isConstrained
            answered.signal()
        }
        monitor.start(queue: DispatchQueue(label: "memka.path"))
        guard answered.wait(timeout: .now() + 3) == .success else { return false }
        monitor.cancel()
        return free
    }
}
