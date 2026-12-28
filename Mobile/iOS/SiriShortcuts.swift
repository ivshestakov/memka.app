import AppIntents
import MemkaCore

/// «Привет, Siri, запиши в Memka» — «Что записать?» — «Позвонить Маше завтра». Приложение не открывается.
struct AddNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Note"
    static let description = IntentDescription("Say what to remember. Memka works out who it is about and when.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Text", requestValueDialog: "What should I write down?") var text: String

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let app = AppModel.shared
        guard let note = app.add(text, source: .held) else {
            return .result(dialog: IntentDialog(stringLiteral: app.message ?? L("Данные не загрузились")))
        }
        let due = note.due.map { ", " + $0.label(today: Day(Date()), locale: app.language.locale) } ?? ""
        return .result(dialog: IntentDialog(stringLiteral: "\(app.names(of: note))\(due): \(note.text)"))
    }
}

struct MemkaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddNoteIntent(), phrases: [
            "Write down in \(.applicationName)",
            "Remember in \(.applicationName)",
            "Add a note to \(.applicationName)",
        ], shortTitle: "Add Note", systemImageName: "square.and.pencil")
        AppShortcut(intent: VoiceNoteIntent(), phrases: ["Listen in \(.applicationName)"], shortTitle: "Voice Note", systemImageName: "mic.fill")
    }
}
