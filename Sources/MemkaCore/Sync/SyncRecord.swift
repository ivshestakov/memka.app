import Foundation

/// Какая запись: человек или заметка. Имя записи в iCloud — «note-<UUID>».
public struct SyncKey: Hashable, Sendable, CustomStringConvertible {
    public enum Kind: String, Sendable { case person, note }
    public let kind: Kind
    public let id: UUID

    public init(_ kind: Kind, _ id: UUID) { (self.kind, self.id) = (kind, id) }

    public init?(name: String) {
        guard let dash = name.firstIndex(of: "-"), let kind = Kind(rawValue: String(name[..<dash])),
              let id = UUID(uuidString: String(name[name.index(after: dash)...])) else { return nil }
        self.init(kind, id)
    }

    public var name: String { "\(kind.rawValue)-\(id.uuidString)" }
    public var description: String { name }
}

/// Значение JSON. Нужно, чтобы сливать записи по полям и не терять поля, о которых знает только более новая версия.
public enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

/// Содержимое записи в iCloud.
public struct SyncPayload: Codable, Equatable, Sendable {
    /// Увеличивать, только когда старая версия приложения не должна трогать новые записи.
    public static let currentVersion = 1

    public var version: Int
    /// Когда запись правил человек (а не когда она отправлена): решает, чья правка одного и того же поля поздней.
    public var modifiedAt: Date
    public var fields: [String: JSONValue]

    public init(version: Int = SyncPayload.currentVersion, modifiedAt: Date, fields: [String: JSONValue]) {
        self.version = version
        self.modifiedAt = modifiedAt
        self.fields = fields
    }

    public func encoded() throws -> Data { try NoteStore.encoder.encode(self) }

    /// Из более новой версии читаем хотя бы номер: такую запись не трогаем.
    public static func read(_ data: Data) -> SyncPayload? {
        if let payload = try? NoteStore.decoder.decode(SyncPayload.self, from: data) { return payload }
        struct Header: Decodable { let version: Int }
        guard let header = try? NoteStore.decoder.decode(Header.self, from: data), header.version > currentVersion else { return nil }
        return SyncPayload(version: header.version, modifiedAt: .distantPast, fields: [:])
    }
}

/// Запись, пришедшая из iCloud. `system` — служебные поля CloudKit, без них нельзя сохранить поверх.
public struct SyncIncoming: Sendable {
    public let key: SyncKey
    public let payload: SyncPayload
    public let system: Data?

    public init(key: SyncKey, payload: SyncPayload, system: Data?) {
        self.key = key
        self.payload = payload
        self.system = system
    }
}

enum SyncFields {
    /// Поля, о которых знает эта версия. Остальные приходят от более новых и сохраняются как есть.
    static let known: [SyncKey.Kind: Set<String>] = [
        .person: ["id", "name", "aliases", "createdAt", "archivedAt", "starOrder"],
        .note: ["id", "personIds", "text", "comment", "due", "rawText", "createdAt", "doneAt", "deletedAt", "source", "guess", "statuses"],
    ]

    static func encode<T: Encodable>(_ value: T) throws -> [String: JSONValue] {
        try NoteStore.decoder.decode([String: JSONValue].self, from: NoteStore.encoder.encode(value))
    }

    static func decode<T: Decodable>(_ type: T.Type, _ fields: [String: JSONValue]) throws -> T {
        try NoteStore.decoder.decode(type, from: NoteStore.encoder.encode(fields))
    }

    static func ids(_ value: JSONValue?) -> [UUID] {
        guard case .array(let items)? = value else { return [] }
        return items.compactMap { if case .string(let s) = $0 { UUID(uuidString: s) } else { nil } }
    }

    static func value(_ ids: [UUID]) -> JSONValue { .array(ids.map { .string($0.uuidString) }) }

    /// Слияние по полям: меняла одна сторона — берём её, обе — более позднюю правку.
    static func merge(base: [String: JSONValue], local: [String: JSONValue], localAt: Date,
                      remote: [String: JSONValue], remoteAt: Date, known: Set<String>) -> [String: JSONValue] {
        var out = remote
        for k in known where local[k] != base[k] {
            if remote[k] == base[k] { out[k] = local[k] }
            else if k == "statuses" { out[k] = mergeItems(base: base[k], local: local[k], remote: remote[k], localWins: localAt > remoteAt) }
            else if localAt > remoteAt { out[k] = local[k] }
        }
        return out
    }

    /// Список с `id` у каждого элемента: статусы, добавленные на разных устройствах, остаются все.
    private static func mergeItems(base: JSONValue?, local: JSONValue?, remote: JSONValue?, localWins: Bool) -> JSONValue? {
        func field(_ name: String, _ item: JSONValue) -> String? {
            if case .object(let o) = item, case .string(let s)? = o[name] { s } else { nil }
        }
        func items(_ v: JSONValue?) -> [JSONValue] { if case .array(let a)? = v { a } else { [] } }
        func byId(_ v: JSONValue?) -> [String: JSONValue] {
            Dictionary(items(v).compactMap { i in field("id", i).map { ($0, i) } }) { a, _ in a }
        }
        let (b, l, r) = (byId(base), byId(local), byId(remote))
        let out = Set(l.keys).union(r.keys).compactMap { id -> JSONValue? in
            switch (l[id], r[id]) {
            case let (x?, y?): x == b[id] ? y : y == b[id] || localWins ? x : y
            case let (x?, nil), let (nil, x?): x == b[id] ? nil : x   // удалили там, а здесь не меняли
            case (nil, nil): nil
            }
        }
        // Дата ISO 8601 сортируется как строка.
        return out.isEmpty ? nil : .array(out.sorted { (field("at", $0) ?? "", field("id", $0) ?? "") < (field("at", $1) ?? "", field("id", $1) ?? "") })
    }
}
