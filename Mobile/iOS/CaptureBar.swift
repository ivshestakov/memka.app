import MemkaCore
import SwiftUI

/// Поле ввода: фраза, под ней — кому и когда. Enter записывает и оставляет клавиатуру для следующей.
struct CaptureBar: View {
    @Environment(AppModel.self) private var app
    let list: DashboardModel
    /// Чья карточка открыта: заметка без имени уйдёт этому человеку.
    let person: UUID?

    /// Переживает закрытие приложения: ненабранное до конца не теряется.
    @AppStorage("draft") private var text = ""
    @State private var parsed: ParsedNote?
    @State private var choice = AppModel.Choice.auto
    @State private var saved = 0
    @FocusState private var focused: Bool
    @Environment(\.locale) private var locale
    private var voice: VoiceRecorder { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if voice.phase != .idle { listening }
            if let parsed { hint(parsed) }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(L("Что кому напомнить…"), text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focused)
                    .submitLabel(.done)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemGroupedBackground)))
                    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.quaternary))
                    // В многострочном поле Enter приходит переводом строки.
                    .onChange(of: text) { old, new in
                        if new.count == old.count + 1, new.last == "\n", !old.hasSuffix("\n") { text = old; save() }
                    }
                Group {
                    if text.isEmpty {
                        Button(voice.phase == .idle ? L("Голосовая заметка") : L("Готово"),
                               systemImage: voice.phase == .idle ? "mic.circle.fill" : "stop.circle.fill") { Task { await voice.startFromScreen(person: person) } }
                            .tint(voice.phase == .idle ? .accentColor : .red)
                            .disabled(voice.phase == .saving)
                    } else {
                        Button(L("Записать заметку"), systemImage: "arrow.up.circle.fill", action: save).disabled(parsed == nil)
                    }
                }
                .labelStyle(.iconOnly).font(.system(size: 34)).symbolRenderingMode(.hierarchical).frame(height: 42)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
        .sensoryFeedback(.success, trigger: saved)
        .task(id: Query(text: text, person: person, people: list.people)) {
            if parsed != nil { try? await Task.sleep(for: .milliseconds(80)) }
            if !Task.isCancelled { update() }
        }
    }

    private var listening: some View {
        HStack {
            Image(systemName: "waveform").symbolEffect(.variableColor.iterative).foregroundStyle(.red)
            Text(voice.text.isEmpty ? L("Слушаю…") : voice.text).lineLimit(3)
            Spacer(minLength: 0)
            Button(L("Отмена"), systemImage: "xmark") { Task { await voice.cancel() } }.labelStyle(.iconOnly).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
    }

    private struct Query: Equatable { let text: String, person: UUID?, people: [Person] }

    private func update() {
        parsed = app.parse(text)
        guard let parsed else { choice = .auto; return }
        // Имя, которое выбрали, из фразы стёрли.
        if case .person(.new(let name)) = choice, !parsed.candidates.contains(where: { $0.kind == .new(name) }) { choice = .auto }
    }

    private func save() {
        update()
        guard app.add(text, choice: choice, open: person) != nil else { return }
        (text, choice, parsed) = ("", .auto, nil)
        saved += 1
    }

    private func hint(_ p: ParsedNote) -> some View {
        let owner = app.owner(of: p, choice: choice, open: person)
        return HStack(spacing: 8) {
            Menu {
                ForEach(p.candidates.map(\.kind), id: \.self) { kind in pick(name(kind), .person(kind), owner == kind) }
                pick(Note.meTitle, .me, owner == nil)
                Divider()
                ForEach(list.activePeople.filter { q in !p.candidates.contains { $0.kind == .known(q.id) } }) { q in
                    pick(q.name, .person(.known(q.id)), owner == .known(q.id))
                }
            } label: {
                Label(owner.map(name) ?? Note.meTitle, systemImage: owner == nil ? "tray" : "person.fill").font(.subheadline.weight(.medium))
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            if let due = p.due { Label(due.label(today: Day(Date()), locale: locale), systemImage: "calendar").font(.subheadline).foregroundStyle(.secondary) }
            if let comment = p.comment { Text(L("комментарий: {0}", comment)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
    }

    private func pick(_ title: String, _ value: AppModel.Choice, _ selected: Bool) -> some View {
        Button { choice = value } label: { if selected { Label(title, systemImage: "checkmark") } else { Text(title) } }
    }

    private func name(_ kind: PersonCandidate.Kind) -> String {
        switch kind {
        case .known(let id): list.person(id)?.name ?? ""
        case .new(let name): L("новый: {0}", name)
        }
    }
}
