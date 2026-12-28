import Foundation
import MemkaCore

/// Общее у приложения и виджетов. Пишет только приложение, виджеты читают.
enum SharedData {
    static let group = "group.com.panic-kit.memka"

    static var directory: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("Library/Application Support/Memka", isDirectory: true) ?? NoteStore.defaultDirectory
    }

    static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    static func language(_ defaults: UserDefaults = SharedData.defaults) -> Language {
        defaults.string(forKey: "language").flatMap(Language.init(rawValue:))
            ?? Locale.preferredLanguages.lazy.compactMap { Language(rawValue: String($0.prefix(2))) }.first ?? .en
    }
}
