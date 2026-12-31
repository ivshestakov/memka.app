import Foundation

public enum StoreError: Error, Equatable {
    /// Файл записан более новой версией приложения — пишем только после обновления.
    case readOnly(schemaVersion: Int)
    case notFound(UUID)
}

/// Что случилось при загрузке и о чём стоит сказать пользователю.
public enum LoadIssue: Equatable, Sendable {
    /// `data.json` не читался: он отложен в сторону, данные подняты из бэкапа.
    case recoveredFromBackup(corruptFile: URL, backup: URL)
    /// `data.json` не читался, читаемых бэкапов нет: он отложен в сторону, начинаем с пустого.
    case corruptWithoutBackup(corruptFile: URL)
    /// Файл новее, чем знает приложение: показываем, но не пишем.
    case newerSchema(Int)
}

/// Все люди и заметки в памяти + один JSON-файл на диске.
///
/// Каждое изменение сначала записывается в файл и только потом применяется в памяти:
/// если запись не удалась, состояние не меняется, а ошибка уходит вызывающему.
/// Не потокобезопасен — используется с главного потока.
public final class NoteStore {
    public static let schemaVersion = 1
    public static let backupsToKeep = 14

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Memka", isDirectory: true)
    }

    /// До 0.4.0 папка называлась «Memory-app». Переименование — одна операция: либо перенеслось всё, либо ничего.
    /// Если новая папка уже есть, старую не трогаем. true — перенесено.
    @discardableResult
    public static func adoptOldDirectory(to new: URL = defaultDirectory, from old: URL? = nil) throws -> Bool {
        let old = old ?? new.deletingLastPathComponent().appendingPathComponent("Memory-app", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: old.appendingPathComponent("data.json").path), !fm.fileExists(atPath: new.path) else { return false }
        try fm.moveItem(at: old, to: new)
        return true
    }

    public let directory: URL
    public var dataURL: URL { directory.appendingPathComponent("data.json") }
    public var backupsURL: URL { directory.appendingPathComponent("backups", isDirectory: true) }

    public private(set) var people: [Person] = []
    public private(set) var notes: [Note] = []
    public private(set) var loadIssue: LoadIssue?
    /// Версия схемы файла, если она новее нашей: тогда только чтение.
    public private(set) var readOnlySchema: Int?
    public var isReadOnly: Bool { readOnlySchema != nil }
    /// Бэкап не удался (запись самих данных при этом прошла). Сбрасывается при следующем удачном бэкапе.
    public private(set) var lastBackupError: Error?

    /// Что изменила последняя удачная запись — для отмены.
    public private(set) var lastChange: StoreChange?
    /// Вызывается после каждой удачной записи (дешборд обновляется, когда заметку добавило окошко).
    public var onChange: (() -> Void)?
    /// Только правки на этом устройстве, без пришедших с других, — чтобы отправить их в iCloud.
    public var onLocalChange: (() -> Void)?

    private let now: () -> Date
    private let calendar: Calendar
    let fm = FileManager.default

    public init(directory: URL = NoteStore.defaultDirectory, now: @escaping () -> Date = Date.init, calendar: Calendar = .current) {
        self.directory = directory
        self.now = now
        self.calendar = calendar
    }

    // MARK: Чтение

    /// Не заметки людей и не удалённые — «Я», новые сверху.
    public var inbox: [Note] {
        notes.filter { $0.personIds.isEmpty && !$0.isDeleted }.sorted { $0.createdAt > $1.createdAt }
    }

    public func notes(for personId: UUID) -> [Note] {
        notes.filter { $0.personIds.contains(personId) && !$0.isDeleted }.sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: Загрузка

    public func load() throws {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        people = []
        notes = []
        loadIssue = nil
        readOnlySchema = nil

        guard fm.fileExists(atPath: dataURL.path) else { return }
        let data = try Data(contentsOf: dataURL)   // нет доступа к файлу — ошибка наверх, ничего не трогаем

        if let header = try? Self.decoder.decode(Header.self, from: data), header.schemaVersion > Self.schemaVersion {
            readOnlySchema = header.schemaVersion
            loadIssue = .newerSchema(header.schemaVersion)
            if let file = try? Self.decoder.decode(StoreFile.self, from: data) { apply(file) }
            return
        }
        if let file = try? Self.decoder.decode(StoreFile.self, from: data) {
            apply(file)
            return
        }

        // Файл битый: не перезаписываем — откладываем и поднимаем свежайший читаемый бэкап.
        let corrupt = try moveAside(dataURL)
        for backup in backupFiles() {
            guard let backupData = try? Data(contentsOf: backup),
                  let file = try? Self.decoder.decode(StoreFile.self, from: backupData),
                  file.schemaVersion <= Self.schemaVersion else { continue }
            // Сразу кладём на место data.json: иначе при следующем запуске увидим пустоту.
            try backupData.write(to: dataURL, options: .atomic)
            apply(file)
            loadIssue = .recoveredFromBackup(corruptFile: corrupt, backup: backup)
            return
        }
        loadIssue = .corruptWithoutBackup(corruptFile: corrupt)
    }

    /// Только посмотреть, ничего не создавая и не чиня: для виджетов, пока пишет само приложение.
    public static func peek(_ directory: URL) -> (people: [Person], notes: [Note])? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("data.json")),
              let file = try? decoder.decode(StoreFile.self, from: data) else { return nil }
        return (file.people, file.notes)
    }

    // MARK: Изменения

    @discardableResult
    public func addNote(
        text: String, rawText: String? = nil, personIds: [UUID] = [], comment: String? = nil,
        due: Day? = nil, source: NoteSource
    ) throws -> Note {
        let note = Note(personIds: personIds, text: text, comment: comment, due: due,
                        rawText: rawText ?? text, createdAt: now(), source: source)
        try commit(people: people, notes: notes + [note])
        return note
    }

    /// Заметка из окошка: если указан новый человек — создаёт его и заметку одной записью.
    @discardableResult
    public func add(_ draft: NoteDraft) throws -> Note {
        var newPeople = people
        var personIds = draft.personIds
        if let name = draft.newPersonName?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
            let person = Person(name: name, createdAt: now())
            newPeople.append(person)
            personIds.append(person.id)
        }
        let note = Note(personIds: personIds, text: draft.text, comment: draft.comment, due: draft.due,
                        rawText: draft.rawText, createdAt: now(), source: draft.source, guess: draft.guess)
        try commit(people: newPeople, notes: notes + [note])
        return note
    }

    /// Открытые (не сделанные, не удалённые) заметки человека.
    public func openCount(for personId: UUID) -> Int {
        notes.filter { $0.personIds.contains(personId) && !$0.isDone && !$0.isDeleted }.count
    }

    @discardableResult
    public func addPerson(name: String, aliases: [String] = []) throws -> Person {
        let person = Person(name: name, aliases: aliases, createdAt: now())
        try commit(people: people + [person], notes: notes)
        return person
    }

    /// Заменяет заметку с тем же id (текст, люди, срок, комментарий).
    public func update(_ note: Note) throws {
        try changeNote(note.id) { $0 = note }
    }

    /// `status` — итог: «письмо отправил». Пустой — просто сделано.
    public func setDone(_ id: UUID, _ done: Bool, status: String? = nil) throws {
        let at = now()
        let text = status?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        try changeNote(id) { n in
            n.doneAt = done ? at : nil
            for i in n.statuses.indices { n.statuses[i].closing = nil }   // открыли снова — прежний итог остаётся обычным статусом
            if done, !text.isEmpty { n.statuses.append(NoteStatus(at: at, text: text, closing: true)) }
        }
    }

    public func addStatus(_ id: UUID, _ text: String) throws {
        let at = now()
        try changeNote(id) { $0.statuses.append(NoteStatus(at: at, text: text)) }
    }

    public func deleteStatus(_ id: UUID, _ status: UUID) throws {
        try changeNote(id) { $0.statuses.removeAll { $0.id == status } }
    }

    /// Мягкое удаление (в корзину).
    public func delete(_ id: UUID) throws {
        let at = now()
        try changeNote(id) { $0.deletedAt = at }
    }

    public func restore(_ id: UUID) throws {
        try changeNote(id) { $0.deletedAt = nil }
    }

    /// Удалить заметки корзины насовсем — одной записью (и одной отменой).
    public func emptyTrash() throws {
        guard notes.contains(where: \.isDeleted) else { return }
        try commit(people: people, notes: notes.filter { !$0.isDeleted })
    }

    // MARK: Люди и перенос

    public func updatePerson(_ person: Person) throws {
        guard let i = people.firstIndex(where: { $0.id == person.id }) else { throw StoreError.notFound(person.id) }
        var updated = people
        updated[i] = person
        try commit(people: updated, notes: notes)
    }

    public func setArchived(_ id: UUID, _ archived: Bool) throws {
        guard var person = people.first(where: { $0.id == id }) else { throw StoreError.notFound(id) }
        person.archivedAt = archived ? now() : nil
        try updatePerson(person)
    }

    /// Звёздочка: человек всегда сверху. Новая встаёт последней среди отмеченных.
    public func setStarred(_ id: UUID, _ starred: Bool) throws {
        guard var person = people.first(where: { $0.id == id }) else { throw StoreError.notFound(id) }
        guard person.isStarred != starred else { return }
        person.starOrder = starred ? (people.compactMap(\.starOrder).max() ?? -1) + 1 : nil
        try updatePerson(person)
    }

    /// Человека со звёздочкой перетащили на другого: он встаёт на его место, остальные сдвигаются.
    public func moveStarred(_ id: UUID, onto target: UUID) throws {
        var order = people.filter(\.isStarred).sorted { $0.starOrder! < $1.starOrder! }.map(\.id)
        guard let from = order.firstIndex(of: id), let to = order.firstIndex(of: target), from != to else { return }
        order.remove(at: from)
        order.insert(id, at: to)   // вниз — после цели, вверх — перед ней
        let place = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        try commit(people: people.map { p in
            guard let n = place[p.id], n != p.starOrder else { return p }
            var q = p
            q.starOrder = n
            return q
        }, notes: notes)
    }

    /// Удаляет человека; его заметки остаются — уходят в «Я» (или к другим своим людям).
    public func deletePerson(_ id: UUID) throws {
        guard people.contains(where: { $0.id == id }) else { throw StoreError.notFound(id) }
        try commit(people: people.filter { $0.id != id }, notes: replacePerson(id, with: nil))
    }

    /// Объединяет: заметки `source` переходят к `target`, имя и псевдонимы `source` становятся псевдонимами `target`.
    public func mergePerson(_ source: UUID, into target: UUID) throws {
        guard source != target else { return }
        guard let from = people.first(where: { $0.id == source }) else { throw StoreError.notFound(source) }
        guard var to = people.first(where: { $0.id == target }) else { throw StoreError.notFound(target) }
        to.aliases = Person.cleanAliases(to.aliases + [from.name] + from.aliases, name: to.name)
        to.starOrder = to.starOrder ?? from.starOrder
        try commit(people: people.filter { $0.id != source }.map { $0.id == target ? to : $0 },
                   notes: replacePerson(source, with: target))
    }

    public func move(_ noteId: UUID, to destination: NoteDestination) throws {
        guard let i = notes.firstIndex(where: { $0.id == noteId }) else { throw StoreError.notFound(noteId) }
        var newPeople = people
        var updated = notes
        switch destination {
        case .inbox:
            updated[i].personIds = []
        case .person(let id):
            guard people.contains(where: { $0.id == id }) else { throw StoreError.notFound(id) }
            updated[i].personIds = [id]
        case .newPerson(let name):
            let person = Person(name: name, createdAt: now())
            newPeople.append(person)
            updated[i].personIds = [person.id]
        }
        try commit(people: newPeople, notes: updated)
    }

    /// Разобрать «Я» заново (парсер поумнел или появились люди). Всё одной записью — и одной отменой.
    /// Текст, который уже правили руками, не трогаем.
    public func reparseInbox(_ parser: NoteParser) throws {
        var newPeople = people
        var updated = notes
        for i in updated.indices where updated[i].personIds.isEmpty && !updated[i].isDeleted && !updated[i].isDone {
            let note = updated[i]
            // «Сегодня» — относительно дня, когда записали.
            let parsed = parser.parse(note.rawText, people: newPeople, today: note.createdAt)
            guard let candidate = parsed.defaultCandidate else { continue }
            let draft = parsed.draft(choosing: candidate, source: note.source)
            if let name = draft.newPersonName {
                let person = Person(name: name, createdAt: now())
                newPeople.append(person)
                updated[i].personIds = [person.id]
            } else {
                updated[i].personIds = draft.personIds
            }
            if note.text == parsed.text(for: nil) { updated[i].text = draft.text }
            updated[i].due = note.due ?? draft.due
            updated[i].comment = note.comment ?? draft.comment
        }
        try commit(people: newPeople, notes: updated)
    }

    /// Слово в заметке назвали человеком: создаём его (если новый), заметку — ему, остальные открытые заметки разбираем заново.
    /// То, что пользователь решил сам (лежит не там, куда положил бы разбор), не трогаем. Одна запись — одна отмена.
    public func declarePerson(_ kind: PersonCandidate.Kind, in noteId: UUID, parser: NoteParser) throws {
        guard notes.contains(where: { $0.id == noteId }) else { throw StoreError.notFound(noteId) }
        var newPeople = people
        let personId: UUID
        switch kind {
        case .known(let id):
            guard people.contains(where: { $0.id == id }) else { throw StoreError.notFound(id) }
            personId = id
        case .new(let name):
            // Такой в архиве — возвращаем, а не заводим второго.
            if let i = people.firstIndex(where: { RussianText.normalize($0.name) == RussianText.normalize(name) }) {
                newPeople[i].archivedAt = nil
                personId = people[i].id
            } else {
                let person = Person(name: name, createdAt: now())
                newPeople.append(person)
                personId = person.id
            }
        }

        var updated = notes
        for i in updated.indices where !updated[i].isDeleted && (!updated[i].isDone || updated[i].id == noteId) {
            let note = updated[i]
            let isTarget = note.id == noteId
            if note.personIds == [personId] || (note.personIds.count > 1 && !isTarget) { continue }
            let old = parser.parse(note.rawText, people: people, today: note.createdAt)
            let new = parser.parse(note.rawText, people: newPeople, today: note.createdAt)
            if !isTarget {
                let decidedByParser: Bool
                if let owner = note.personIds.first {
                    decidedByParser = old.defaultCandidate?.kind == .known(owner)
                } else {
                    decidedByParser = note.guess?.person == nil   // в «Я» попала сама, а не через Tab или перенос
                }
                guard decidedByParser, new.defaultCandidate?.kind == .known(personId) else { continue }
            }
            let oldOwner = old.candidates.first { $0.kind == note.personIds.first.map(PersonCandidate.Kind.known) }
            if note.text == old.text(for: oldOwner) {
                let text = new.text(for: new.candidates.first { $0.kind == .known(personId) })
                updated[i].text = text.isEmpty ? note.rawText : text
            }
            updated[i].personIds = [personId]
        }
        try commit(people: newPeople, notes: updated)
    }

    /// Уточнение моделью. Применяется, только если заметку с тех пор не меняли (`saved`); false — не применено.
    @discardableResult
    public func refine(_ saved: Note, with r: Refinement) throws -> Bool {
        guard let i = notes.firstIndex(where: { $0.id == saved.id }), notes[i] == saved else { return false }
        var newPeople = people
        var note = saved
        switch r.owner {
        case .me: note.personIds = []
        case .known(let id):
            guard people.contains(where: { $0.id == id }) else { return false }
            note.personIds = [id]
        case .new(let name):
            // Пока ждали ответа, такой человек мог появиться.
            if let p = people.first(where: { RussianText.normalize($0.name) == RussianText.normalize(name) }) {
                if p.archivedAt != nil { return false }
                note.personIds = [p.id]
            } else {
                let person = Person(name: name, createdAt: now())
                newPeople.append(person)
                note.personIds = [person.id]
            }
        }
        note.text = r.text
        note.comment = r.comment.map { RichText(plain: $0).markdown }
        note.due = r.due ?? saved.due   // срок, который нашли правила, не теряем
        // Правила завели человека этой же заметкой, а он оказался не нужен.
        let orphans = Set(saved.personIds).subtracting(note.personIds).filter { id in
            guard let p = people.first(where: { $0.id == id }) else { return false }
            return abs(p.createdAt.timeIntervalSince(saved.createdAt)) < 1 && !notes.contains { $0.id != saved.id && $0.personIds.contains(id) }
        }
        newPeople.removeAll { orphans.contains($0.id) }
        guard note != saved else { return false }
        var updated = notes
        updated[i] = note
        try commit(people: newPeople, notes: updated)
        return true
    }

    /// Отмена: возвращает прежние версии затронутых записей. После неё `lastChange` — повтор.
    public func revert(_ change: StoreChange) throws {
        let newPeople = StoreChange.apply(change.people, to: people)
        // Отменили создание человека, а к нему уже попали заметки — они не пропадают, а уходят в «Я».
        let ids = Set(newPeople.map(\.id))
        let newNotes = StoreChange.apply(change.notes, to: notes).map { note -> Note in
            guard note.personIds.contains(where: { !ids.contains($0) }) else { return note }
            var n = note
            n.personIds.removeAll { !ids.contains($0) }
            return n
        }
        try commit(people: newPeople, notes: newNotes)
    }

    private func replacePerson(_ id: UUID, with other: UUID?) -> [Note] {
        notes.map { note in
            guard let i = note.personIds.firstIndex(of: id) else { return note }
            var n = note
            n.personIds.remove(at: i)
            if let other, !n.personIds.contains(other) { n.personIds.insert(other, at: i) }
            return n
        }
    }

    private func changeNote(_ id: UUID, _ change: (inout Note) -> Void) throws {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound(id) }
        var updated = notes
        change(&updated[index])
        try commit(people: people, notes: updated)
    }

    /// Правки с других устройств. В отмену не попадают: ⌘Z отменяет только своё.
    func commitSynced(people newPeople: [Person], notes newNotes: [Note]) throws {
        guard newPeople != people || newNotes != notes else { return }
        try write(people: newPeople, notes: newNotes)
        lastChange = nil
        onChange?()
    }

    func commit(people newPeople: [Person], notes newNotes: [Note]) throws {
        try write(people: newPeople, notes: newNotes)
        onChange?()
        onLocalChange?()
    }

    /// Сначала файл, потом память.
    private func write(people newPeople: [Person], notes newNotes: [Note]) throws {
        if let v = readOnlySchema { throw StoreError.readOnly(schemaVersion: v) }
        let data = try Self.encoder.encode(StoreFile(schemaVersion: Self.schemaVersion, people: newPeople, notes: newNotes))
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        backupIfNeeded()
        try data.write(to: dataURL, options: .atomic)   // временный файл + переименование
        lastChange = .between(people: (people, newPeople), notes: (notes, newNotes))
        people = newPeople
        notes = newNotes
    }

    // MARK: Бэкапы

    /// Перед первой записью дня копирует текущий `data.json` в `backups/data-ГГГГ-ММ-ДД.json`, держит 14 последних.
    private func backupIfNeeded() {
        guard fm.fileExists(atPath: dataURL.path) else { return }
        let target = backupsURL.appendingPathComponent("data-\(Day(now(), calendar: calendar)).json")
        guard !fm.fileExists(atPath: target.path) else { return }
        do {
            try fm.createDirectory(at: backupsURL, withIntermediateDirectories: true)
            try fm.copyItem(at: dataURL, to: target)
            for old in backupFiles().dropFirst(Self.backupsToKeep) { try fm.removeItem(at: old) }
            lastBackupError = nil
        } catch {
            lastBackupError = error
        }
    }

    /// Бэкапы, свежие первыми (имя содержит дату, поэтому сортировка по имени = по дате).
    func backupFiles() -> [URL] {
        let names = (try? fm.contentsOfDirectory(atPath: backupsURL.path)) ?? []
        return names
            .filter { $0.hasPrefix("data-") && $0.hasSuffix(".json") }
            .sorted(by: >)
            .map { backupsURL.appendingPathComponent($0) }
    }

    private func moveAside(_ url: URL) throws -> URL {
        let target = freeName(in: directory, prefix: "data.corrupt-")
        try fm.moveItem(at: url, to: target)
        return target
    }

    /// `<папка>/<prefix><время>.json`, а если такой уже есть — с номером.
    func freeName(in folder: URL, prefix: String) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        let stamp = f.string(from: now())
        var target = folder.appendingPathComponent("\(prefix)\(stamp).json")
        var n = 1
        while fm.fileExists(atPath: target.path) {
            n += 1
            target = folder.appendingPathComponent("\(prefix)\(stamp)-\(n).json")
        }
        return target
    }

    private func apply(_ file: StoreFile) {
        people = file.people
        notes = file.notes
    }

    // MARK: Формат файла

    private struct Header: Decodable { let schemaVersion: Int }

    struct StoreFile: Codable {
        var schemaVersion: Int
        var people: [Person]
        var notes: [Note]
    }

    private static let dateStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// До ближайшей миллисекунды: `formatted` отбрасывает остаток, и прочитанная дата записывалась бы на миллисекунду
    /// раньше — обмен принимал это за правку.
    private static func string(_ date: Date) -> String {
        let ms = (date.timeIntervalSinceReferenceDate * 1000).rounded()
        return Date(timeIntervalSinceReferenceDate: (ms + 0.5) / 1000).formatted(dateStyle)
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(string(date))
        }
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            if let date = try? dateStyle.parse(s) { return date }
            if let date = try? Date.ISO8601FormatStyle().parse(s) { return date }   // правка руками без долей секунды
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Не дата ISO 8601: \(s)")
        }
        return d
    }()
}
