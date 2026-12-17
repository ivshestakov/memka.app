import Foundation

/// Что изменила последняя запись: прежние версии затронутых людей и заметок (nil — записи не было).
/// Отмена возвращает только их, поэтому заметки, добавленные из окошка позже, не теряются.
public struct StoreChange: Equatable, Sendable {
    var people: [UUID: Person?]
    var notes: [UUID: Note?]
    public var isEmpty: Bool { people.isEmpty && notes.isEmpty }

    static func between(people: ([Person], [Person]), notes: ([Note], [Note])) -> StoreChange {
        StoreChange(people: diff(people.0, people.1), notes: diff(notes.0, notes.1))
    }

    private static func diff<T: Identifiable & Equatable>(_ old: [T], _ new: [T]) -> [UUID: T?] where T.ID == UUID {
        let oldById = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
        let newById = Dictionary(uniqueKeysWithValues: new.map { ($0.id, $0) })
        var out: [UUID: T?] = [:]
        for (id, item) in newById where oldById[id] != item { out.updateValue(oldById[id], forKey: id) }
        for (id, item) in oldById where newById[id] == nil { out.updateValue(item, forKey: id) }
        return out
    }

    static func apply<T: Identifiable>(_ before: [UUID: T?], to items: [T]) -> [T] where T.ID == UUID {
        var result = items.compactMap { item -> T? in
            guard let old = before[item.id] else { return item }   // не затронут
            return old                                             // прежняя версия или nil — убрать
        }
        let present = Set(items.map(\.id))
        for (id, old) in before where !present.contains(id) { if let old { result.append(old) } }
        return result
    }
}

/// Куда перенести заметку.
public enum NoteDestination: Equatable, Hashable, Sendable {
    case inbox
    case person(UUID)
    case newPerson(String)
}
