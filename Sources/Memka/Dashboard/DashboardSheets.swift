import MemkaCore
import SwiftUI

/// Правка заметки.
struct NoteEditor: View {
    let model: DashboardModel
    let note: Note
    @State private var text: String
    @State private var comment: String
    @State private var commentFocus = 0
    @State private var hasDue: Bool
    @State private var due: Date
    @FocusState private var focused: Bool

    init(model: DashboardModel, note: Note) {
        self.model = model
        self.note = note
        _text = State(initialValue: note.text)
        _comment = State(initialValue: note.comment ?? "")
        _hasDue = State(initialValue: note.due != nil)
        _due = State(initialValue: note.due?.date ?? Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Form {
                TextField(L("Что"), text: $text, axis: .vertical).lineLimit(1...5).focused($focused)
                    .onKeyPress(.tab) { commentFocus += 1; return .handled }
                LabeledContent(L("Комментарий")) {
                    CommentEditor(markdown: $comment, focusToken: commentFocus, onSubmit: { save() },
                                  onCancel: { model.sheet = nil }, onTab: { focused = true }).frame(height: 96)
                }
                Toggle(L("Срок"), isOn: $hasDue)
                if hasDue { DatePicker(L("Дата"), selection: $due, displayedComponents: .date) }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Записано — щёлкните по слову, если это человек:")).font(.caption).foregroundStyle(.secondary)
                // Правки в карточке сначала сохраняем: заметка сейчас уйдёт к другому человеку.
                WordsText(text: note.rawText, onWord: { WordMenu.ask(model, $0, note, before: save) }, click: true).font(.callout)
            }
            SheetButtons(model: model, title: L("Сохранить"), enabled: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, action: { save() })
        }
        .padding(20).frame(width: 440)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    @discardableResult
    private func save() -> Bool {
        guard model.editNote(note.id, text: text, comment: comment, due: hasDue ? Day(due) : nil) else { return false }
        model.sheet = nil
        return true
    }
}

/// Имя и псевдонимы человека.
struct PersonEditor: View {
    let model: DashboardModel
    let person: Person
    @State private var name: String
    @State private var aliases: String
    @FocusState private var focused: Bool

    init(model: DashboardModel, person: Person) {
        self.model = model
        self.person = person
        _name = State(initialValue: person.name)
        _aliases = State(initialValue: person.aliases.joined(separator: ", "))
    }

    var body: some View {
        let starred = model.person(person.id)?.isStarred == true
        VStack(alignment: .leading, spacing: 14) {
            // Сразу, без «Сохранить»: имя в полях при этом не трогается.
            Button { model.toggleStar(person.id) } label: {
                Label {
                    Text(starred ? L("Со звёздочкой — всегда сверху") : L("Отметить звёздочкой")).foregroundStyle(starred ? .primary : .secondary)
                } icon: {
                    Image(systemName: starred ? "star.fill" : "star").foregroundStyle(starred ? AnyShapeStyle(Color.yellow) : AnyShapeStyle(.secondary))
                }
                .font(.title3).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(starred ? L("Порядок таких имён меняется перетаскиванием") : "")
            Form {
                TextField(L("Имя"), text: $name).focused($focused)
                TextField(L("Псевдонимы"), text: $aliases, prompt: Text(L("Паша, папа")))
            }
            Text(L("Псевдонимы через запятую: по ним человек тоже находится во фразе.")).font(.callout).foregroundStyle(.secondary)
            SheetButtons(model: model, title: L("Сохранить"), enabled: !name.trimmingCharacters(in: .whitespaces).isEmpty) {
                if model.editPerson(person.id, name: name, aliases: aliases.components(separatedBy: ",")) { model.sheet = nil }
            }
        }
        .padding(20).frame(width: 400)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }
}

/// Выбор, куда перенести заметку (⌘M) или с кем объединить человека: печатаешь — список сужается, Enter.
struct DestinationPicker: View {
    enum Mode { case move(UUID), merge(UUID) }
    let model: DashboardModel
    let mode: Mode
    @State private var query = ""
    @State private var index = 0

    private struct Option: Identifiable { let id: NoteDestination; let title: String; let icon: String }

    private var options: [Option] {
        let q = query.trimmingCharacters(in: .whitespaces)
        func fits(_ names: [String]) -> Bool { q.isEmpty || names.contains { $0.localizedStandardContains(q) } }
        // Себя с собой не объединяем, а туда, где заметка уже лежит, не переносим.
        let exclude: [UUID]
        switch mode {
        case .merge(let id): exclude = [id]
        case .move(let id): exclude = model.note(id).map { $0.personIds.count == 1 ? $0.personIds : [] } ?? []
        }
        var list = model.activePeople.filter { !exclude.contains($0.id) && fits([$0.name] + $0.aliases) }
            .map { Option(id: .person($0.id), title: $0.name, icon: "person") }
        if case .move = mode {
            let isMe = RuleParser.isMe(q)
            if !exclude.isEmpty, isMe || fits([Note.meTitle]) {
                list.insert(Option(id: .inbox, title: Note.meTitle, icon: "person.fill"), at: isMe ? 0 : list.count)
            }
            if !q.isEmpty, !isMe, !model.activePeople.contains(where: { $0.name.localizedCaseInsensitiveCompare(q) == .orderedSame }) {
                list.append(Option(id: .newPerson(q), title: L("Новый человек: {0}", q), icon: "person.badge.plus"))
            }
        }
        return list
    }

    private var title: String {
        switch mode {
        case .move: return L("Перенести к…")
        case .merge(let id): return L("Объединить: {0} →", model.person(id)?.name ?? "")
        }
    }

    var body: some View {
        let options = self.options
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            CommandTextField(text: $query, placeholder: L("Имя"), autofocus: true) { command in
                switch command {
                case .up: index = max(index - 1, 0)
                case .down: index = min(index + 1, max(options.count - 1, 0))
                case .submit: if options.indices.contains(index) { choose(options[index].id) }
                case .cancel: model.sheet = nil
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(options.enumerated()), id: \.element.id) { i, option in
                            Label(option.title, systemImage: option.icon)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .foregroundStyle(i == index ? .white : .primary)
                                .background(RoundedRectangle(cornerRadius: 6).fill(i == index ? Color.accentColor : .clear))
                                .contentShape(Rectangle())
                                .onTapGesture { choose(option.id) }
                                .id(i)
                        }
                    }
                }
                .onChange(of: index) { _, i in proxy.scrollTo(i) }
            }
            .frame(height: 200)
            if case .merge = mode {
                Text(L("Заметки перейдут к выбранному человеку, прежнее имя станет его псевдонимом. ⌘Z отменит."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack { Spacer(); Button(L("Отмена")) { model.sheet = nil } }
        }
        .padding(20).frame(width: 340)
        .onChange(of: query) { index = 0 }
    }

    private func choose(_ destination: NoteDestination) {
        model.sheet = nil
        switch mode {
        case .move(let id): model.moveNote(id, to: destination)
        case .merge(let id): if case .person(let target) = destination { model.mergePerson(id, into: target) }
        }
    }
}

private struct SheetButtons: View {
    let model: DashboardModel
    let title: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button(L("Отмена"), role: .cancel) { model.sheet = nil }.keyboardShortcut(.cancelAction)
            Button(title, action: action).keyboardShortcut(.defaultAction).disabled(!enabled)
        }
    }
}
