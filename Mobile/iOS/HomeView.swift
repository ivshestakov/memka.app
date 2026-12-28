import MemkaCore
import SwiftUI

/// Первый экран: сегодня, «Я» и люди. Внизу всегда поле ввода.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Bindable var list: DashboardModel
    @State private var path: [DashboardModel.Section] = []
    @State private var showSettings = false
    @State private var today = Day(Date())
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if list.isSearching { found } else { sections }
            }
            .listStyle(.insetGrouped)
            // Внутри NavigationStack: снаружи его невидимая нижняя панель перехватывает нажатия (iOS 26).
            .safeAreaInset(edge: .bottom, spacing: 0) { CaptureBar(list: list, person: nil) }
            .navigationTitle("Memka")
            .searchable(text: $list.query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: L("Поиск"))
            .refreshable { await app.cloud?.sync?.refreshNow() }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if list.canUndo { Button(L("Отменить"), systemImage: "arrow.uturn.backward") { withAnimation { list.undo() } } }
                    Button(L("Настройки"), systemImage: "gearshape") { showSettings = true }
                }
            }
            .navigationDestination(for: DashboardModel.Section.self) { NotesView(list: list, section: $0) }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .modifier(CompleteQuestion(list: list))
        .sheet(item: Binding { completing == nil ? list.sheet : nil } set: { if completing == nil { list.sheet = $0 } }) { sheet in
            switch sheet {
            case .editNote(let id): NoteEditView(list: list, id: id)
            case .moveNote(let id): MoveNoteView(list: list, id: id)
            case .editPerson(let id): PersonEditView(list: list, id: id)
            case .mergePerson(let id): MergePersonView(list: list, id: id)
            case .completeNote: EmptyView()
            }
        }
        // Раздел исчез (человека удалили здесь или на другом устройстве) — возвращаемся.
        .onChange(of: list.section) { _, now in if let shown = path.last, shown != now { path = [] } }
        .onChange(of: phase) { _, new in if new == .active { today = Day(Date()) } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in today = Day(Date()) }
    }

    private var completing: UUID? { if case .completeNote(let id)? = list.sheet { id } else { nil } }

    private func open(_ s: DashboardModel.Section) {
        list.select(s)
        path = [s]
    }

    @ViewBuilder private var sections: some View {
        let due = list.dueNotes(today: today)
        Section(L("Сегодня")) {
            if due.isEmpty { Text(L("На сегодня дел нет")).foregroundStyle(.secondary) }
            ForEach(due) { NoteRow(list: list, note: $0, today: today, showsOwner: true) }
        }
        let voice = VoiceRecorder.shared
        if !voice.leftovers.isEmpty {
            Section(L("Не распознано")) {
                ForEach(voice.leftovers, id: \.self) { file in
                    Button { voice.play(file) } label: {
                        Label(((try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date())
                            .formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: app.language.locale)), systemImage: "play.circle")
                    }
                    .swipeActions { Button(L("Удалить"), systemImage: "trash", role: .destructive) { withAnimation { voice.delete(file) } } }
                }
            }
        }
        Section {
            row(.inbox, Note.meTitle, "tray", count: list.inboxCount)
            ForEach(list.activePeople) { person($0) }
        }
        if !list.archivedPeople.isEmpty || list.trashCount > 0 {
            Section {
                if !list.archivedPeople.isEmpty {
                    DisclosureGroup(L("Архив"), isExpanded: $list.showArchived) { ForEach(list.archivedPeople) { person($0) } }
                }
                if list.trashCount > 0 { row(.trash, L("Корзина"), "trash", count: list.trashCount) }
            }
        }
    }

    @ViewBuilder private var found: some View {
        ForEach(list.openNotes + list.doneNotes) { NoteRow(list: list, note: $0, today: today, showsOwner: true) }
        if list.openNotes.isEmpty, list.doneNotes.isEmpty { Text(L("Ничего не нашлось")).foregroundStyle(.secondary) }
    }

    private func person(_ p: Person) -> some View {
        row(.person(p.id), p.name, p.isStarred ? "star.fill" : "person", count: list.openCount(p.id), starred: p.isStarred)
            .swipeActions(edge: .leading) {
                Button(p.isStarred ? L("Снять звёздочку") : L("Отметить звёздочкой"), systemImage: p.isStarred ? "star.slash" : "star") {
                    withAnimation { list.toggleStar(p.id) }
                }.tint(.yellow)
            }
            .contextMenu { PersonActions(list: list, person: p) }
    }

    private func row(_ s: DashboardModel.Section, _ title: String, _ icon: String, count: Int, starred: Bool = false) -> some View {
        Button { open(s) } label: {
            HStack {
                Label { Text(title).foregroundStyle(Color.primary) } icon: {
                    Image(systemName: icon).foregroundStyle(starred ? Color.yellow : Color.accentColor)
                }
                Spacer()
                if count > 0 { Text("\(count)").foregroundStyle(.secondary).monospacedDigit() }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel(count > 0 ? "\(title), \(count)" : title)
    }
}

/// Поставили галочку: чем закончилось. Можно не отвечать — просто «Выполнено».
private struct CompleteQuestion: ViewModifier {
    let list: DashboardModel
    @State private var status = ""

    func body(content: Content) -> some View {
        let id: UUID? = if case .completeNote(let id)? = list.sheet { id } else { nil }
        content.alert(id.flatMap(list.note)?.text ?? "", isPresented: Binding { id != nil } set: { if !$0 { list.sheet = nil } }, presenting: id) { id in
            TextField(L("Что сделано?"), text: $status)
            Button(L("Выполнено")) { withAnimation { list.complete(id, status: status) }; status = "" }
            Button(L("Отмена"), role: .cancel) { status = "" }
        }
    }
}

/// Действия с человеком: одинаковые в списке и на его экране.
struct PersonActions: View {
    let list: DashboardModel
    let person: Person

    var body: some View {
        Button(L("Имя и псевдонимы…"), systemImage: "pencil") { list.sheet = .editPerson(person.id) }
        Button(person.isStarred ? L("Снять звёздочку") : L("Отметить звёздочкой"), systemImage: person.isStarred ? "star.slash" : "star") { list.toggleStar(person.id) }
        Button(L("Объединить с…"), systemImage: "arrow.triangle.merge") { list.sheet = .mergePerson(person.id) }
        Button(person.archivedAt == nil ? L("В архив") : L("Вернуть из архива"), systemImage: "archivebox") {
            list.setArchived(person.id, person.archivedAt == nil)
        }
        Button(L("Удалить (заметки — в «{0}»)", Note.meTitle), systemImage: "trash", role: .destructive) { list.deletePerson(person.id) }
    }
}
