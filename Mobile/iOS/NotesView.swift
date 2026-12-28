import MemkaCore
import SwiftUI

/// Заметки человека, «Я» или корзина. Раздел выбирает тот, кто открывает экран.
struct NotesView: View {
    @Bindable var list: DashboardModel
    let section: DashboardModel.Section
    private let today = Day(Date())

    var body: some View {
        List {
            // Пока экран уезжает, раздел уже может быть другим — чужие заметки не показываем.
            if list.section == section {
                ForEach(list.openNotes) { NoteRow(list: list, note: $0, today: today) }
                if list.openNotes.isEmpty { Text(L("Пока пусто")).foregroundStyle(.secondary) }
                if !list.doneNotes.isEmpty {
                    DisclosureGroup(L("Сделано: {0}", list.doneNotes.count), isExpanded: $list.showDone) {
                        ForEach(list.doneNotes) { NoteRow(list: list, note: $0, today: today) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .bottom, spacing: 0) { if section != .trash { CaptureBar(list: list, person: person) } }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if list.canUndo { Button(L("Отменить"), systemImage: "arrow.uturn.backward") { withAnimation { list.undo() } } }
                switch section {
                case .person(let id):
                    if let p = list.person(id) {
                        Menu(L("Действия с человеком"), systemImage: "ellipsis.circle") { PersonActions(list: list, person: p) }
                    }
                case .trash:
                    Button(L("Очистить корзину"), systemImage: "trash.slash") { withAnimation { list.emptyTrash() } }
                case .inbox:
                    if list.canSortInbox { Button(L("Разложить по людям"), systemImage: "person.2.badge.gearshape") { withAnimation { list.reparseInbox() } } }
                }
            }
        }
    }

    private var person: UUID? { if case .person(let id) = section { id } else { nil } }

    private var title: String {
        switch section {
        case .inbox: Note.meTitle
        case .person(let id): list.person(id)?.name ?? ""
        case .trash: L("Корзина")
        }
    }
}

/// Статус под делом: плашка цвета акцента, чтобы не путать с серым комментарием.
struct StatusBadge: View {
    let headline: Note.Headline
    let isDone: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: isDone ? "checkmark" : "flag.fill").font(.caption.weight(.semibold))
                .foregroundStyle(isDone ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentColor))
                .accessibilityLabel(L("Статус"))
            VStack(alignment: .leading, spacing: 1) {
                Text(headline.text).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(3)
                if let date = headline.date { Text(date).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(isDone ? Color.primary.opacity(0.06) : Color.accentColor.opacity(0.14)))
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct NoteRow: View {
    let list: DashboardModel
    let note: Note
    let today: Day
    var showsOwner = false
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if note.isDeleted {
                Image(systemName: "trash").foregroundStyle(.secondary)
            } else {
                Button { withAnimation { list.askDone(note.id) } } label: {
                    Image(systemName: note.isDone ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(note.isDone ? Color.accentColor : .secondary)
                        .frame(minWidth: 32, minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(note.isDone ? L("Снять отметку") : L("Отметить сделанным"))
                .sensoryFeedback(.success, trigger: note.isDone) { _, done in done }
            }
            Button { if !note.isDeleted { list.sheet = .editNote(note.id) } } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(note.text).strikethrough(note.isDone).foregroundStyle(note.isDone ? .secondary : .primary)
                    if let headline = note.headline(locale: locale) {
                        if note.isDone, headline.date == nil { Text(headline.text).font(.subheadline).foregroundStyle(.secondary) }   // итога не написали
                        else { StatusBadge(headline: headline, isDone: note.isDone) }
                    }
                    if let comment = note.comment {
                        Text(RichText(markdown: comment).attributed).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
                    }
                    if !caption.isEmpty { caption.map(text).reduce(nil) { a, b in a.map { $0 + Text("  ·  ").foregroundStyle(.tertiary) + b } ?? b }.font(.footnote) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .swipeActions(edge: .trailing) {
            if note.isDeleted {
                Button(L("Вернуть"), systemImage: "arrow.uturn.backward") { list.restore(note.id) }.tint(.blue)
            } else {
                Button(L("Удалить"), systemImage: "trash", role: .destructive) { list.delete(note.id) }
                Button(L("Перенести…"), systemImage: "person") { list.sheet = .moveNote(note.id) }.tint(.indigo)
            }
        }
        .contextMenu {
            if note.isDeleted {
                Button(L("Вернуть"), systemImage: "arrow.uturn.backward") { list.restore(note.id) }
            } else {
                Button(L("Править…"), systemImage: "pencil") { list.sheet = .editNote(note.id) }
                Button(L("Перенести…"), systemImage: "person") { list.sheet = .moveNote(note.id) }
                Menu(L("Это человек"), systemImage: "person.badge.plus") {
                    ForEach(words, id: \.self) { word in
                        Button(word) { if let kind = list.person(fromWord: word, in: note.id) { withAnimation { list.declarePerson(kind, in: note.id) } } }
                    }
                }
                Button(L("Удалить"), systemImage: "trash", role: .destructive) { list.delete(note.id) }
            }
        }
    }

    /// Слова исходной фразы, без повторов.
    private var words: [String] {
        var seen: Set<String> = []
        return note.rawText.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .alphanumerics.inverted) }
            .filter { $0.count > 1 && $0.contains(where: \.isLetter) && seen.insert($0).inserted }
    }

    private enum Part { case owner(String), due(Day) }
    private var caption: [Part] {
        var out: [Part] = []
        if showsOwner { out.append(.owner(note.personIds.isEmpty ? Note.meTitle : list.names(of: note).joined(separator: ", "))) }
        if let due = note.due { out.append(.due(due)) }
        return out
    }
    private func text(_ part: Part) -> Text {
        switch part {
        case .owner(let name): Text(name).foregroundStyle(.secondary)
        case .due(let day):
            Text(day.label(today: today, locale: locale))
                .foregroundStyle(note.isDone ? Color.secondary : day < today ? .red : day == today ? .orange : .secondary)
        }
    }
}

extension RichText {
    var attributed: AttributedString {
        var out = AttributedString()
        for (i, line) in lines.enumerated() {
            if i > 0 { out += AttributedString("\n") }
            if line.bullet { out += AttributedString(Self.bulletPrefix) }
            for run in line.runs {
                var s = AttributedString(run.text)
                var intent: InlinePresentationIntent = []
                if run.style.contains(.bold) { intent.insert(.stronglyEmphasized) }
                if run.style.contains(.italic) { intent.insert(.emphasized) }
                if run.style.contains(.strike) { intent.insert(.strikethrough) }
                if !intent.isEmpty { s.inlinePresentationIntent = intent }
                out += s
            }
        }
        return out
    }
}
