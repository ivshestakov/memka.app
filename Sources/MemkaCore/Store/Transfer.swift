import Foundation

/// Файл переноса на другой Mac (`.memka`): все люди и заметки и часть настроек.
public struct Transfer: Equatable, Sendable {
    public static let fileExtension = "memka"
    static let formatName = "memka-transfer"
    static let formatVersion = 1

    public var exportedAt: Date
    public var appVersion: String
    public var people: [Person]
    public var notes: [Note]
    public var settings: Settings

    /// Настройки, которые имеет смысл взять на другой Mac. Чего нет — не трогаем; только `phraseLanguage == nil` значит «определять автоматически».
    /// Ключ Claude, разрешения macOS и автозапуск сюда не входят.
    public struct Settings: Codable, Equatable, Sendable {
        public var language: String?
        public var phraseLanguage: String?
        public var clearGlass: Bool?
        public var veil: Double?
        public var shortcutKey: Int?
        public var shortcutModifiers: Int?

        public init(language: String? = nil, phraseLanguage: String? = nil, clearGlass: Bool? = nil, veil: Double? = nil,
                    shortcutKey: Int? = nil, shortcutModifiers: Int? = nil) {
            self.language = language
            self.phraseLanguage = phraseLanguage
            self.clearGlass = clearGlass
            self.veil = veil
            self.shortcutKey = shortcutKey
            self.shortcutModifiers = shortcutModifiers
        }
    }

    public enum ReadError: Error, Equatable {
        /// Не выгрузка Memka или файл повреждён.
        case notTransfer
        /// Выгружено более новой версией Memka.
        case newer
    }

    /// Заметки без корзины — для вопроса «загрузить N заметок».
    public var noteCount: Int { notes.filter { !$0.isDeleted }.count }

    // MARK: Файл

    private struct File: Codable {
        var format: String
        var formatVersion: Int
        var exportedAt: Date
        var appVersion: String
        var data: NoteStore.StoreFile
        var settings: Settings
    }

    private struct Header: Decodable {
        var format: String
        var formatVersion: Int
        var data: DataHeader?
        struct DataHeader: Decodable { var schemaVersion: Int }
    }

    public func encoded() throws -> Data {
        try NoteStore.encoder.encode(File(
            format: Self.formatName, formatVersion: Self.formatVersion, exportedAt: exportedAt, appVersion: appVersion,
            data: .init(schemaVersion: NoteStore.schemaVersion, people: people, notes: notes), settings: settings))
    }

    /// Читает и проверяет. Заметки со ссылками на людей, которых в файле нет, уходят в «Я».
    public static func read(_ data: Data) throws -> Transfer {
        guard let header = try? NoteStore.decoder.decode(Header.self, from: data), header.format == formatName else {
            throw ReadError.notTransfer
        }
        if header.formatVersion > formatVersion || (header.data?.schemaVersion ?? 0) > NoteStore.schemaVersion {
            throw ReadError.newer
        }
        guard let file = try? NoteStore.decoder.decode(File.self, from: data) else { throw ReadError.notTransfer }
        let ids = Set(file.data.people.map(\.id))
        let notes = file.data.notes.map { note -> Note in
            var n = note
            n.personIds.removeAll { !ids.contains($0) }
            return n
        }
        return Transfer(exportedAt: file.exportedAt, appVersion: file.appVersion,
                        people: file.data.people, notes: notes, settings: file.settings)
    }
}

extension NoteStore {
    public func transfer(settings: Transfer.Settings, appVersion: String) -> Transfer {
        Transfer(exportedAt: Date(), appVersion: appVersion, people: people, notes: notes, settings: settings)
    }

    /// Заменить все данные данными из файла. Нынешний `data.json` сначала копируется в
    /// `backups/before-import-<время>.json` (вне ротации и восстановления). Возвращает копию, если она сделана.
    @discardableResult
    public func replaceAll(with t: Transfer) throws -> URL? {
        if let v = readOnlySchema { throw StoreError.readOnly(schemaVersion: v) }
        var copy: URL?
        if fm.fileExists(atPath: dataURL.path) {
            try fm.createDirectory(at: backupsURL, withIntermediateDirectories: true)
            let target = freeName(in: backupsURL, prefix: "before-import-")
            try fm.copyItem(at: dataURL, to: target)   // не скопировалось — не заменяем
            copy = target
        }
        try commit(people: t.people, notes: t.notes)
        return copy
    }
}
