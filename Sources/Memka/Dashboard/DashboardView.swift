import MemkaCore
import SwiftUI

struct DashboardView: View {
    @Bindable var model: DashboardModel
    let ui: DashboardUI
    let newNote: () -> Void

    var body: some View {
        if ui.compact {
            panes
                .disabled(ui.isActive && model.sheet != nil)   // иначе фокус уходит в поиск под карточкой
                .onChange(of: model.sheet) { _, sheet in if ui.isActive, sheet == nil { ui.unfocus() } }
                .overlay {
                    if ui.isActive, let sheet = model.sheet {
                        ZStack {
                            Color.black.opacity(0.15).onTapGesture { model.sheet = nil }
                            card(sheet)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor)).shadow(radius: 12, y: 4))
                        }
                    }
                }
        } else {
            panes
                .background(Color(nsColor: .textBackgroundColor))
                .ignoresSafeArea()
                .sheet(item: Binding(get: { ui.isActive ? model.sheet : nil }, set: { model.sheet = $0 })) { card($0) }
        }
    }

    private var panes: some View {
        HStack(spacing: 0) {
            Sidebar(model: model, ui: ui).frame(width: ui.compact ? 170 : 220)
                .background(ui.compact ? AnyShapeStyle(Color.black.opacity(0.04)) : AnyShapeStyle(.regularMaterial))
            Color(nsColor: .separatorColor).frame(width: 1)
            NotesPane(model: model, ui: ui, newNote: newNote)
                .background(ui.compact ? .clear : Color(nsColor: .textBackgroundColor))
        }
    }

    private func card(_ sheet: DashboardModel.Sheet) -> some View {
        cardContent(sheet).environment(\.locale, Language.current.locale)   // выбор даты — на языке интерфейса
    }

    @ViewBuilder private func cardContent(_ sheet: DashboardModel.Sheet) -> some View {
        switch sheet {
        case .editNote(let id): if let n = model.note(id) { NoteEditor(model: model, note: n) }
        case .completeNote(let id): if let n = model.note(id) { CompleteNote(model: model, note: n) }
        case .editPerson(let id): if let p = model.person(id) { PersonEditor(model: model, person: p) }
        case .moveNote(let id): DestinationPicker(model: model, mode: .move(id))
        case .mergePerson(let id): DestinationPicker(model: model, mode: .merge(id))
        }
    }
}

// MARK: Слева

private struct Sidebar: View {
    @Bindable var model: DashboardModel
    let ui: DashboardUI

    var body: some View {
        VStack(spacing: 8) {
            CommandTextField(text: $model.query, placeholder: L("Поиск"), search: true, focusToken: ui.searchFocus) { command in
                switch command {
                case .down, .submit:
                    ui.unfocus()
                    model.focusNotes()
                case .cancel:
                    model.query = ""
                    ui.unfocus()
                case .up: break
                }
            }
            .padding(.horizontal, 10)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        row(.inbox, Note.meTitle, icon: "person.fill", count: model.inboxCount)
                        Spacer().frame(height: 8)
                        ForEach(model.activePeople) { p in personRow(p) }
                        if !model.archivedPeople.isEmpty {
                            Button { model.showArchived.toggle() } label: {
                                Label(L("Архив"), systemImage: model.showArchived ? "chevron.down" : "chevron.right")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).padding(.horizontal, 8).padding(.top, 10)
                            if model.showArchived { ForEach(model.archivedPeople) { p in personRow(p).opacity(0.6) } }
                        }
                        if model.trashCount > 0 {
                            Spacer().frame(height: 8)
                            row(.trash, L("Корзина"), icon: "trash", count: 0)
                                .contextMenu { Button(L("Очистить корзину")) { model.emptyTrash() } }
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 10)
                }
                .onChange(of: model.section) { _, s in proxy.scrollTo(s) }
            }
        }
        .padding(.top, ui.compact ? 10 : 38)   // в окне — под его кнопками
    }

    @ViewBuilder private func personRow(_ p: Person) -> some View {
        let r = row(.person(p.id), p.name, icon: p.isStarred ? "star.fill" : "person", count: model.openCount(p.id), starred: p.isStarred)
            .contextMenu { PersonMenu(model: model, person: p) }
        // Перетаскиваются только имена со звёздочкой: остальные стоят по свежести заметок.
        if p.isStarred, p.archivedAt == nil { r.draggable(PersonDrag.payload(p.id)) } else { r }
    }

    private func row(_ section: DashboardModel.Section, _ title: String, icon: String, count: Int, starred: Bool = false) -> some View {
        SidebarRow(title: title, icon: icon, count: count, starred: starred,
                   selected: !model.isSearching && model.section == section, active: model.pane == .people) { item in
            // Имя со звёздочкой — на другое такое же: встаёт на его место.
            if let dragged = PersonDrag.id(from: item) {
                guard case .person(let target) = section else { return false }
                return model.moveStarred(dragged, onto: target)
            }
            guard let id = UUID(uuidString: item) else { return false }
            switch section {
            case .inbox: model.moveNote(id, to: .inbox)
            case .person(let p): model.moveNote(id, to: .person(p))
            case .trash: model.delete(id)
            }
            return true
        }
        .id(section)
        .onTapGesture {
            ui.unfocus()
            model.select(section)
            model.pane = .people
            // Двойной клик по имени — его карточка.
            if case .person(let id) = section, (NSApp.currentEvent?.clickCount ?? 1) >= 2 { model.sheet = .editPerson(id) }
        }
        .accessibilityAddTraits(.isButton)
    }
}

private struct SidebarRow: View {
    let title: String, icon: String
    let count: Int
    let starred: Bool
    let selected: Bool, active: Bool
    /// true — принято.
    let onDrop: (String) -> Bool
    @State private var targeted = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(starred ? .system(size: 11) : .body).frame(width: 16)
                .foregroundStyle(selected && active ? AnyShapeStyle(.white) : starred ? AnyShapeStyle(Color.yellow) : AnyShapeStyle(.secondary))
            Text(title).lineLimit(1)
            Spacer(minLength: 4)
            if count > 0 {
                Text("\(count)").font(.callout).monospacedDigit().foregroundStyle(selected && active ? .white : .secondary)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .foregroundStyle(selected && active ? .white : .primary)
        .background(RoundedRectangle(cornerRadius: 7).fill(
            targeted ? Color.accentColor.opacity(0.35) : selected ? (active ? Color.accentColor : Color.primary.opacity(0.1)) : .clear))
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            items.map(onDrop).contains(true)
        } isTargeted: { targeted = $0 }
    }
}

/// Что лежит в перетаскивании имени (у заметки — просто её id).
private enum PersonDrag {
    static func payload(_ id: UUID) -> String { "star:" + id.uuidString }
    static func id(from s: String) -> UUID? { s.hasPrefix("star:") ? UUID(uuidString: String(s.dropFirst(5))) : nil }
}

private struct PersonMenu: View {
    let model: DashboardModel
    let person: Person

    var body: some View {
        Button(person.isStarred ? L("Снять звёздочку") : L("Отметить звёздочкой")) { model.toggleStar(person.id) }
        Button(L("Имя и псевдонимы…")) { model.sheet = .editPerson(person.id) }
        Button(L("Объединить с…")) { model.sheet = .mergePerson(person.id) }.disabled(model.people.count < 2)
        Divider()
        Button(person.archivedAt == nil ? L("В архив") : L("Вернуть из архива")) { model.setArchived(person.id, person.archivedAt == nil) }
        Button(L("Удалить (заметки — в «{0}»)", Note.meTitle)) { model.deletePerson(person.id) }
    }
}

// MARK: Справа

private struct NotesPane: View {
    @Bindable var model: DashboardModel
    let ui: DashboardUI
    let newNote: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, ui.compact ? 14 : 20).padding(.top, ui.compact ? 10 : 14).padding(.bottom, ui.compact ? 6 : 10)
            if model.openNotes.isEmpty, model.doneNotes.isEmpty { empty } else { list }
            if !ui.compact { Divider() }
            if !ui.compact { Text(model.section == .trash && !model.isSearching ? L("Пробел — вернуть · ⌘Z — отменить")
                 : L("Пробел — отметить · Enter — править · ⌘M — перенести · ⌫ — удалить · ⌘Z — отменить · ⌘N — новая"))
                .font(.caption).foregroundStyle(.tertiary).lineLimit(1)
                .padding(.horizontal, 20).padding(.vertical, 7) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if !model.isSearching, case .person(let id) = model.section {
                Button { ui.unfocus(); model.sheet = .editPerson(id) } label: {
                    Text(model.title).font(ui.compact ? .headline : .title2.bold()).lineLimit(1).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(L("Имя, псевдонимы и звёздочка"))
            } else {
                Text(model.title).font(ui.compact ? .headline : .title2.bold()).lineLimit(1)
            }
            if !model.isSearching, case .person(let id) = model.section, let p = model.person(id) {
                if !p.aliases.isEmpty { Text(p.aliases.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(1) }
                Menu { PersonMenu(model: model, person: p) } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(L("Действия с человеком"))
            }
            Spacer()
            if !model.isSearching, model.section == .trash {
                Button(L("Очистить корзину")) { model.emptyTrash() }
                    .help(L("Удалить насовсем · ⌘Z — вернуть"))
            }
            if !model.isSearching, model.section == .inbox, model.canSortInbox {
                Button(L("Разложить по людям")) { model.reparseInbox() }
                    .help(L("В части заметок есть имя. ⌘Z отменит."))
            }
            if !ui.compact {   // в окошке поле ввода и так сверху
                Button(action: newNote) { Image(systemName: "plus") }.buttonStyle(.borderless).help(L("Новая заметка") + " ⌘N")
                    .accessibilityLabel(L("Новая заметка"))
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Text(model.isSearching ? L("Ничего не нашлось") : L("Пока пусто")).foregroundStyle(.secondary)
            if !model.isSearching { Text(L("Правый ⌘ дважды — записать")).font(.callout).foregroundStyle(.tertiary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.openNotes) { row($0) }
                    if !model.doneNotes.isEmpty {
                        Button { model.showDone.toggle() } label: {
                            Label(L("Сделано: {0}", model.doneNotes.count), systemImage: model.doneExpanded ? "chevron.down" : "chevron.right")
                                .font(.callout).foregroundStyle(.secondary).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 4)
                        if model.doneExpanded { ForEach(model.doneNotes) { row($0) } }
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
                .animation(.snappy(duration: 0.2), value: model.openNotes.map(\.id))
            }
            .onChange(of: model.selectedNote) { _, id in if let id { proxy.scrollTo(id) } }
        }
    }

    private func row(_ n: Note) -> some View {
        NoteRow(note: n, context: context(n), today: ui.today,
                selected: model.selectedNote == n.id, active: model.pane == .notes || model.isSearching,
                check: { n.isDeleted ? model.restore(n.id) : model.askDone(n.id) },
                onWord: n.isDeleted ? nil : { WordMenu.ask(model, $0, n) })
            .id(n.id)
            .onTapGesture {
                ui.unfocus()
                model.selectNote(n.id)
                if (NSApp.currentEvent?.clickCount ?? 1) >= 2, !n.isDeleted { model.sheet = .editNote(n.id) }
            }
            .draggable(n.id.uuidString)
            .contextMenu {
                if n.isDeleted {
                    Button(L("Вернуть")) { model.restore(n.id) }
                } else {
                    Button(L("Править…")) { model.sheet = .editNote(n.id) }
                    Button(L("Перенести…")) { model.sheet = .moveNote(n.id) }
                    Menu(L("Это человек")) {
                        ForEach(WordsText.words(n.text), id: \.self) { word in
                            Button(word) { if let kind = model.person(fromWord: word, in: n.id) { model.declarePerson(kind, in: n.id) } }
                        }
                    }
                    Divider()
                    Button(L("Удалить")) { model.delete(n.id) }
                }
            }
    }

    /// Вторая строка: в поиске и корзине — чья заметка; без человека — исходная фраза, если имя из текста убрано.
    private func context(_ n: Note) -> String? {
        var parts: [String] = []
        let names = model.names(of: n)
        if model.isSearching || n.isDeleted { parts.append(names.isEmpty ? Note.meTitle : names.joined(separator: ", ")) }
        if names.isEmpty, letters(n.rawText) != letters(n.text) { parts.append("«\(n.rawText)»") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func letters(_ s: String) -> String { s.lowercased().filter(\.isLetter) }
}

private struct NoteRow: View {
    let note: Note
    let context: String?
    let today: Day
    let selected: Bool, active: Bool
    let check: () -> Void
    let onWord: ((String) -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button(action: check) {
                Image(systemName: note.isDeleted ? "arrow.uturn.backward.circle" : note.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16)).foregroundStyle(note.isDone ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(note.isDeleted ? L("Вернуть") : note.isDone ? L("Снять отметку") : L("Отметить сделанным"))
            VStack(alignment: .leading, spacing: 2) {
                WordsText(text: note.text, onWord: onWord).font(.system(size: 14)).strikethrough(note.isDone)
                    .foregroundStyle(note.isDone || note.isDeleted ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let headline = note.headline(locale: Language.current.locale) {
                    if note.isDone, headline.date == nil { Text(headline.text).font(.callout).foregroundStyle(.secondary) }   // итога не написали
                    else { StatusBadge(headline: headline, isDone: note.isDone) }
                }
                if let comment = note.comment { Text(RichText(markdown: comment).attributed).font(.callout).foregroundStyle(.secondary).lineLimit(4) }
                if let context { Text(context).font(.callout).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            if let due = note.due {
                Text(dueText(due)).font(.callout).foregroundStyle(dueColor(due)).fixedSize()
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(
            selected ? (active ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05)) : .clear))
        .contentShape(Rectangle())
        .help(L("Записано: «{0}»", note.rawText))
    }

    private func dueText(_ d: Day) -> String { d == today ? L("сегодня") : CaptureController.format(d) }
    private func dueColor(_ d: Day) -> Color {
        if note.isDone || note.isDeleted { return .secondary }
        return d < today ? .red : d == today ? .orange : .secondary
    }
}
