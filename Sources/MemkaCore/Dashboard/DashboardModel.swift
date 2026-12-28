import Foundation
import Observation

/// Состояние дешборда: что показано, что выделено, команды с отменой. Без AppKit — проверяется тестами.
@Observable
public final class DashboardModel {
    public enum Section: Hashable, Sendable { case inbox, person(UUID), trash }
    public enum Pane: Sendable { case people, notes }
    /// Открытая карточка поверх окна.
    public enum Sheet: Identifiable, Hashable, Sendable {
        case editNote(UUID), moveNote(UUID), editPerson(UUID), mergePerson(UUID)
        /// Поставили галочку: спрашиваем, чем закончилось.
        case completeNote(UUID)
        public var id: Self { self }
    }

    public private(set) var people: [Person] = []
    public private(set) var notes: [Note] = []
    public private(set) var section: Section = .inbox
    public private(set) var selectedNote: UUID?
    public var pane: Pane = .people
    public var sheet: Sheet?
    public var showDone = false { didSet { fixSelection() } }
    public var showArchived = false
    public var query = "" { didSet { if query != oldValue { selectedNote = nil; fixSelection() } } }

    @ObservationIgnored public var onError: ((Error) -> Void)?
    @ObservationIgnored public var parser: NoteParser? { didSet { sortable = [:] } }
    @ObservationIgnored private let store: NoteStore
    @ObservationIgnored private var undoStack: [StoreChange] = []
    @ObservationIgnored private var redoStack: [StoreChange] = []

    public init(store: NoteStore) {
        self.store = store
        refresh()
        if let first = activePeople.first, openCount(first.id) > 0, inboxCount == 0 { section = .person(first.id) }
        fixSelection()
    }

    /// Перечитать хранилище (после своих команд и после заметок из окошка).
    public func refresh() {
        people = store.people
        notes = store.notes
        if case .person(let id) = section, !people.contains(where: { $0.id == id }) { section = .inbox }
        if section == .trash, trash.isEmpty { section = .inbox }
        fixSelection()
    }

    // MARK: Что показано

    public var isSearching: Bool { !normalizedQuery.isEmpty }
    private var normalizedQuery: String { RussianText.normalize(query.trimmingCharacters(in: .whitespaces)) }

    /// Сначала со звёздочкой — в порядке, который задал пользователь; потом люди с открытыми пунктами
    /// (по самой свежей заметке), потом остальные по имени.
    public var activePeople: [Person] {
        var latest: [UUID: Date] = [:]
        for n in notes where !n.isDone && !n.isDeleted {
            for id in n.personIds { latest[id] = max(latest[id] ?? .distantPast, n.createdAt) }
        }
        return people.filter { $0.archivedAt == nil }.sorted { a, b in
            switch (a.starOrder, b.starOrder) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: break
            }
            switch (latest[a.id], latest[b.id]) {
            case let (x?, y?) where x != y: return x > y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }
    public var archivedPeople: [Person] {
        people.filter { $0.archivedAt != nil }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private var trash: [Note] { notes.filter(\.isDeleted) }
    public var trashCount: Int { trash.count }
    public var inboxCount: Int { notes.filter { $0.personIds.isEmpty && !$0.isDone && !$0.isDeleted }.count }
    public func openCount(_ id: UUID) -> Int { notes.filter { $0.personIds.contains(id) && !$0.isDone && !$0.isDeleted }.count }

    /// Разделы слева сверху вниз — в этом порядке по ним ходят стрелки.
    public var sections: [Section] {
        [.inbox] + activePeople.map { .person($0.id) }
            + (showArchived ? archivedPeople.map { .person($0.id) } : [])
            + (trash.isEmpty ? [] : [.trash])
    }

    private var shownNotes: [Note] {
        let q = normalizedQuery
        if !q.isEmpty {
            return notes.filter { n in
                !n.isDeleted && ([n.text, n.rawText, n.comment.map { RichText(markdown: $0).plain } ?? ""] + n.statuses.map(\.text) + names(of: n)).contains { RussianText.normalize($0).contains(q) }
            }
        }
        switch section {
        case .inbox: return notes.filter { $0.personIds.isEmpty && !$0.isDeleted }
        case .person(let id): return notes.filter { $0.personIds.contains(id) && !$0.isDeleted }
        case .trash: return trash
        }
    }

    /// Открытые: со сроком (ближайшие выше), потом без срока (новые выше). В корзине — все удалённые, свежие выше.
    public var openNotes: [Note] {
        if section == .trash, !isSearching { return shownNotes.sorted { $0.deletedAt! > $1.deletedAt! } }
        return shownNotes.filter { !$0.isDone }.sorted { a, b in
            switch (a.due, b.due) {
            case let (x?, y?) where x != y: return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.createdAt > b.createdAt
            }
        }
    }
    /// Что сделать сегодня: срок сегодня или уже прошёл, самые просроченные выше. Людей из архива не показываем.
    public func dueNotes(today: Day) -> [Note] { Self.dueNotes(people: people, notes: notes, today: today) }

    public static func dueNotes(people: [Person], notes: [Note], today: Day) -> [Note] {
        let archived = Set(people.filter { $0.archivedAt != nil }.map(\.id))
        return notes.filter { n in
            guard let due = n.due, due <= today, !n.isDone, !n.isDeleted else { return false }
            return n.personIds.isEmpty || !n.personIds.allSatisfy(archived.contains)
        }
        .sorted { $0.due! != $1.due! ? $0.due! < $1.due! : $0.createdAt > $1.createdAt }
    }
    public var doneNotes: [Note] {
        if section == .trash, !isSearching { return [] }
        return shownNotes.filter(\.isDone).sorted { $0.doneAt! > $1.doneAt! }
    }
    public var doneExpanded: Bool { showDone || isSearching }
    private var visibleNotes: [Note] { openNotes + (doneExpanded ? doneNotes : []) }

    public func person(_ id: UUID) -> Person? { people.first { $0.id == id } }
    public func note(_ id: UUID) -> Note? { notes.first { $0.id == id } }
    public func names(of note: Note) -> [String] { note.personIds.compactMap { person($0)?.name } }
    public var title: String {
        if isSearching { return L("Поиск") }
        switch section {
        case .inbox: return Note.meTitle
        case .person(let id): return person(id)?.name ?? ""
        case .trash: return L("Корзина")
        }
    }

    // MARK: Выделение

    public func select(_ s: Section) {
        query = ""
        section = s
        selectedNote = nil
        fixSelection()
    }

    public func selectNote(_ id: UUID) {
        selectedNote = id
        pane = .notes
    }

    public func move(by step: Int) {
        if pane == .people, !isSearching {
            let all = sections
            let i = all.firstIndex(of: section) ?? 0
            select(all[min(max(i + step, 0), all.count - 1)])
        } else {
            let ids = visibleNotes.map(\.id)
            guard !ids.isEmpty else { return }
            let i = selectedNote.flatMap(ids.firstIndex) ?? (step > 0 ? -1 : ids.count)
            selectedNote = ids[min(max(i + step, 0), ids.count - 1)]
        }
    }

    /// Выше двигаться некуда.
    public var isAtTop: Bool {
        pane == .people && !isSearching ? section == sections.first : selectedNote == nil || selectedNote == visibleNotes.first?.id
    }

    /// Показать только что добавленную заметку: её раздел и выделение на ней.
    public func revealLastAdded() {
        refresh()
        if let n = notes.last { reveal(n.id) }
    }

    /// Показать заметку: её раздел и выделение на ней.
    public func reveal(_ id: UUID) {
        guard let n = note(id) else { return }
        select(n.personIds.first.map { .person($0) } ?? .inbox)
        selectNote(n.id)
    }

    public func focusNotes() {
        guard !visibleNotes.isEmpty else { return }
        pane = .notes
        fixSelection()
    }

    private func fixSelection() {
        let ids = visibleNotes.map(\.id)
        // Пока ходят по людям, выделен первый пункт: список мог пополниться, а окно — простоять закрытым.
        if let s = selectedNote, ids.contains(s), pane == .notes || isSearching { return }
        selectedNote = ids.first
        if ids.isEmpty, !isSearching { pane = .people }
    }

    // MARK: Команды

    /// Галочка: снять — сразу, поставить — спросив итог.
    public func askDone(_ id: UUID) {
        guard let n = note(id), !n.isDeleted else { return }
        if n.isDone { toggleDone(id) } else { sheet = .completeNote(id) }
    }

    /// Итог можно не писать.
    public func complete(_ id: UUID, status: String) {
        sheet = nil
        guard let n = note(id), !n.isDeleted, !n.isDone else { return }
        keepingPlace(id) { perform { try store.setDone(id, true, status: status) } }
    }

    /// false — пустой не сохраняем.
    @discardableResult
    public func addStatus(_ id: UUID, _ text: String) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard note(id) != nil, !clean.isEmpty else { return false }
        return perform { try store.addStatus(id, clean) }
    }

    public func deleteStatus(_ id: UUID, _ status: UUID) { perform { try store.deleteStatus(id, status) } }

    /// Отметить/снять. Выделение переходит на следующий пункт.
    public func toggleDone(_ id: UUID) {
        guard let n = note(id), !n.isDeleted else { return }
        keepingPlace(id) { perform { try store.setDone(id, !n.isDone) } }
    }

    /// В корзину; в самой корзине — вернуть.
    public func delete(_ id: UUID) {
        guard let n = note(id), !n.isDeleted else { return }
        keepingPlace(id) { perform { try store.delete(id) } }
    }

    /// Насовсем; ⌘Z вернёт.
    public func emptyTrash() {
        guard trashCount > 0 else { return }
        selectedNote = nil
        perform { try store.emptyTrash() }
    }

    public func restore(_ id: UUID) {
        guard note(id)?.isDeleted == true else { return }
        keepingPlace(id) { perform { try store.restore(id) } }
    }

    public func moveNote(_ id: UUID, to destination: NoteDestination) {
        var target = destination
        if case .newPerson(let name) = destination {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            // Такой уже есть — второго не заводим.
            target = people.first { RussianText.normalize($0.name) == RussianText.normalize(clean) && $0.archivedAt == nil }
                .map { .person($0.id) } ?? .newPerson(clean)
        }
        if case .person(let p) = target, note(id)?.personIds == [p] { return }
        keepingPlace(id) { perform { try store.move(id, to: target) } }
    }

    /// `comment` — Markdown. Пустой текст не сохраняется (false).
    /// `opened` — какой заметка была, когда открыли карточку: чего в ней не меняли, то остаётся как сейчас —
    /// пока карточка открыта, правка могла прийти с другого устройства.
    @discardableResult
    public func editNote(_ id: UUID, text: String, comment: String, due: Day?, opened: Note? = nil) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var n = note(id), !clean.isEmpty else { return false }
        let was = opened ?? n
        if text != was.text { n.text = clean }
        if comment != was.comment ?? "" { n.comment = RichText(markdown: comment).trimmed?.markdown }
        if due != was.due { n.due = due }
        return perform { try store.update(n) }
    }

    /// Прежнее имя остаётся псевдонимом, если его нет в новом: «Маша» → «Мария Иванова» не ломает поиск по «Маше».
    @discardableResult
    public func editPerson(_ id: UUID, name: String, aliases: [String]) -> Bool {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var p = person(id), !clean.isEmpty else { return false }
        let newWords = Set(RussianText.normalize(clean).split(separator: " "))
        let oldWords = Set(RussianText.normalize(p.name).split(separator: " "))
        p.aliases = Person.cleanAliases(aliases + (oldWords.isSubset(of: newWords) ? [] : [p.name]), name: clean)
        p.name = clean
        return perform { try store.updatePerson(p) }
    }

    public func toggleStar(_ id: UUID) {
        guard let p = person(id) else { return }
        perform { try store.setStarred(id, !p.isStarred) }
    }

    /// Перетащили имя со звёздочкой на другое имя. true — это была перестановка (даже если место не изменилось).
    @discardableResult
    public func moveStarred(_ id: UUID, onto target: UUID) -> Bool {
        guard person(id)?.isStarred == true, person(target)?.isStarred == true else { return false }
        if id != target { perform { try store.moveStarred(id, onto: target) } }
        return true
    }

    public func setArchived(_ id: UUID, _ archived: Bool) {
        perform { try store.setArchived(id, archived) }
        if archived, !showArchived, section == .person(id) { select(.inbox) }
    }
    public func deletePerson(_ id: UUID) { perform { try store.deletePerson(id) } }
    public func mergePerson(_ source: UUID, into target: UUID) {
        guard source != target else { return }
        if perform({ try store.mergePerson(source, into: target) }) { select(.person(target)) }
    }

    /// В «Я» есть заметка, в которой разбор находит человека. Разбор помним, пока не изменились люди.
    public var canSortInbox: Bool {
        guard let parser else { return false }
        if sortablePeople != people { sortable = [:]; sortablePeople = people }
        return notes.contains { n in
            guard n.personIds.isEmpty, !n.isDone, !n.isDeleted else { return false }
            if let known = sortable[n.id] { return known }
            let found = parser.parse(n.rawText, people: people, today: n.createdAt).defaultCandidate != nil
            sortable[n.id] = found
            return found
        }
    }
    @ObservationIgnored private var sortable: [UUID: Bool] = [:]
    @ObservationIgnored private var sortablePeople: [Person] = []

    /// Разложить «Я» по людям новым разбором.
    public func reparseInbox() {
        guard let parser else { return }
        perform { try store.reparseInbox(parser) }
    }

    /// Кем станет слово заметки (из дела или из исходной фразы), если назвать его человеком.
    public func person(fromWord word: String, in id: UUID) -> PersonCandidate.Kind? {
        guard let n = note(id), let parser else { return nil }
        return parser.person(fromWord: word, in: n.text, people: people) ?? parser.person(fromWord: word, in: n.rawText, people: people)
    }

    /// Слово — это человек: создать и пересмотреть весь список.
    public func declarePerson(_ kind: PersonCandidate.Kind, in id: UUID) {
        guard let parser else { return }
        keepingPlace(id) { perform { try store.declarePerson(kind, in: id, parser: parser) } }
    }

    /// Модель уточнила только что сохранённую заметку. ⌘Z вернёт то, что решили правила. true — применено.
    @discardableResult
    public func refine(_ saved: Note, with r: Refinement) -> Bool {
        if case .editNote(saved.id)? = sheet { return false }   // её сейчас правят
        let shown = selectedNote == saved.id && !isSearching
        do {
            // Не применилось — в отмену класть нечего: там оказалось бы прошлое действие.
            guard try store.refine(saved, with: r) else { return false }
        } catch {
            onError?(error)
            return false
        }
        if let change = store.lastChange { undoStack.append(change); redoStack = [] }
        refresh()
        if shown { reveal(saved.id) }
        return true
    }

    /// Загрузка с другого Mac. Отмена обнуляется: прежние шаги относятся к записям, которых больше нет.
    @discardableResult
    public func replaceAll(with t: Transfer) throws -> URL? {
        defer { refresh() }
        let copy = try store.replaceAll(with: t)
        undoStack = []
        redoStack = []
        sheet = nil
        selectedNote = nil
        query = ""
        return copy
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public func undo() { step(from: \.undoStack, to: \.redoStack) }
    public func redo() { step(from: \.redoStack, to: \.undoStack) }

    private func step(from: ReferenceWritableKeyPath<DashboardModel, [StoreChange]>,
                      to: ReferenceWritableKeyPath<DashboardModel, [StoreChange]>) {
        guard let change = self[keyPath: from].last else { return }
        do {
            try store.revert(change)
            self[keyPath: from].removeLast()
            if let inverse = store.lastChange { self[keyPath: to].append(inverse) }
        } catch { onError?(error) }
        refresh()
        // Показать, что вернулось.
        if let id = change.notes.keys.first, change.notes.count == 1, visibleNotes.contains(where: { $0.id == id }) { selectedNote = id }
    }

    @discardableResult
    private func perform(_ op: () throws -> Void) -> Bool {
        do {
            try op()
            if let change = store.lastChange, !change.isEmpty { undoStack.append(change); redoStack = [] }
            refresh()
            return true
        } catch {
            onError?(error)
            refresh()
            return false
        }
    }

    /// Пункт ушёл из списка — выделяем тот, что встал на его место.
    private func keepingPlace(_ id: UUID, _ op: () -> Void) {
        let before = visibleNotes.map(\.id)
        let wasSelected = selectedNote == id
        op()
        guard wasSelected, let i = before.firstIndex(of: id) else { return }
        let after = visibleNotes.map(\.id)
        let next = before[(i + 1)...].first(where: after.contains) ?? before[..<i].last(where: after.contains)
        selectedNote = next ?? after.first
    }
}
