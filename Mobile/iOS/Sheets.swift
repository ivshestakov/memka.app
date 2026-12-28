import MemkaCore
import SwiftUI

struct NoteEditView: View {
    let list: DashboardModel
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var comment = ""
    @State private var hasDue = false
    @State private var due = Date()
    @State private var opened: Note?
    @State private var status = ""
    @FocusState private var statusFocused: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationStack {
            Form {
                Section(L("Что")) { TextField(L("Что"), text: $text, axis: .vertical) }
                Section {
                    Toggle(L("Срок"), isOn: $hasDue.animation())
                    if hasDue { DatePicker(L("Дата"), selection: $due, displayedComponents: .date) }
                }
                // Разметка Markdown как есть: **жирный**, «- » — пункт.
                Section(L("Комментарий")) { TextField(L("Комментарий"), text: $comment, axis: .vertical).lineLimit(2...12) }
                Section(L("Статус")) {
                    let statuses = list.note(id)?.statuses ?? []
                    ForEach(statuses) { s in
                        VStack(alignment: .leading, spacing: 2) {
                            // Последний — нынешний: он и есть главное.
                            Text(s.text).font(s.id == statuses.last?.id ? .title3.weight(.semibold) : .body)
                            Text(s.at.statusLabel(locale: locale)).font(.footnote).foregroundStyle(.secondary)
                        }
                        .swipeActions { Button(L("Удалить"), systemImage: "trash", role: .destructive) { list.deleteStatus(id, s.id) } }
                    }
                    // Enter — записан, поле снова пустое: можно сразу следующий.
                    TextField(L("Как идёт дело?"), text: $status).submitLabel(.done).focused($statusFocused)
                        .onSubmit { if list.addStatus(id, status) { status = ""; statusFocused = true } }
                }
                if let raw = list.note(id)?.rawText, raw != text { Section { Text(raw).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) } }
                Section {
                    Button(L("Удалить"), systemImage: "trash", role: .destructive) { dismiss(); withAnimation { list.delete(id) } }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { SheetButtons(canSave: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, save: save) }
        }
        .onAppear(perform: load)
        .onChange(of: list.note(id) == nil) { _, gone in if gone { dismiss() } }
    }

    private func load() {
        guard opened == nil, let n = list.note(id) else { return }
        opened = n
        (text, comment, hasDue, due) = (n.text, n.comment ?? "", n.due != nil, n.due?.date ?? Date())
    }

    private func save() {
        if list.addStatus(id, status) { status = "" }   // набрали, но Enter не нажали
        if list.editNote(id, text: text, comment: comment, due: hasDue ? Day(due) : nil, opened: opened) { dismiss() }
    }
}

struct MoveNoteView: View {
    let list: DashboardModel
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        PersonPicker(list: list, title: L("Перенести к…"), query: $query) {
            Button(Note.meTitle, systemImage: "tray") { go(.inbox) }
            let name = query.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { Button(L("Новый человек: {0}", name), systemImage: "person.badge.plus") { go(.newPerson(name)) } }
        } onPick: { go(.person($0)) }
    }

    private func go(_ d: NoteDestination) {
        dismiss()
        withAnimation { list.moveNote(id, to: d) }
    }
}

struct MergePersonView: View {
    let list: DashboardModel
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        PersonPicker(list: list, title: L("Объединить: {0} →", list.person(id)?.name ?? ""), query: $query, except: id) {
            Text(L("Заметки перейдут к выбранному человеку, прежнее имя станет его псевдонимом. ⌘Z отменит.").replacingOccurrences(of: " ⌘Z", with: "\n⌘Z").components(separatedBy: "\n")[0])
                .font(.footnote).foregroundStyle(.secondary)
        } onPick: { target in
            dismiss()
            withAnimation { list.mergePerson(id, into: target) }
        }
    }
}

private struct PersonPicker<Top: View>: View {
    let list: DashboardModel
    let title: String
    @Binding var query: String
    var except: UUID?
    @ViewBuilder let top: () -> Top
    let onPick: (UUID) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section { top() }
                Section {
                    ForEach(list.activePeople.filter { $0.id != except && (query.isEmpty || ([$0.name] + $0.aliases).contains { $0.localizedStandardContains(query) }) }) { p in
                        Button { onPick(p.id) } label: { Label(p.name, systemImage: p.isStarred ? "star.fill" : "person").foregroundStyle(.primary) }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("Имя"))
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { SheetButtons() }
        }
    }
}

struct PersonEditView: View {
    let list: DashboardModel
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var aliases = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section(L("Имя")) { TextField(L("Имя"), text: $name) }
                Section { TextField(L("Паша, папа"), text: $aliases) } header: { Text(L("Псевдонимы")) } footer: {
                    Text(L("Псевдонимы через запятую: по ним человек тоже находится во фразе."))
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SheetButtons(canSave: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    if list.editPerson(id, name: name, aliases: aliases.components(separatedBy: ",")) { dismiss() }
                }
            }
        }
        .onAppear {
            guard !loaded, let p = list.person(id) else { return }
            loaded = true
            (name, aliases) = (p.name, p.aliases.joined(separator: ", "))
        }
        .onChange(of: list.person(id) == nil) { _, gone in if gone { dismiss() } }
    }
}

struct SheetButtons: ToolbarContent {
    var canSave = true
    var save: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button(L("Отмена")) { dismiss() } }
        if let save { ToolbarItem(placement: .confirmationAction) { Button(L("Сохранить"), action: save).disabled(!canSave) } }
    }
}
