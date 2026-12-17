import AppKit
import Foundation

/// Журнал событий и ошибок: ~/Library/Logs/Memka.log. Тексты заметок сюда не пишем — только длину.
enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Memka.log")

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// Больше — при запуске журнал откладывается в `Memka.old.log` и начинается заново.
    private static let sizeLimit = 1_000_000

    private static let handle: FileHandle? = {
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > sizeLimit {
            let old = url.deletingPathExtension().appendingPathExtension("old.log")
            try? FileManager.default.removeItem(at: old)
            try? FileManager.default.moveItem(at: url, to: old)
        }
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let h = try? FileHandle(forWritingTo: url)
        h?.seekToEndOfFile()
        return h
    }()

    static func write(_ message: String) {
        let line = Data("\(formatter.string(from: Date())) \(message)\n".utf8)
        FileHandle.standardError.write(line)
        handle?.write(line)
    }

    static func frontApp() -> String {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
    }
}
