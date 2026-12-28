import AppIntents
import Foundation

// Эти действия вызывают кнопки виджетов. Файл входит и в приложение, и в виджеты, но выполняет их всегда приложение:
// так устроены AudioRecordingIntent и LiveActivityIntent. Поэтому данные пишет один процесс.

/// Начать голосовую заметку; ещё раз — закончить.
struct VoiceNoteIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Voice Note"
    static let description = IntentDescription("Say what to remember. Memka works out who it is about and when.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGETS
        do { try await VoiceRecorder.shared.toggle() } catch let error as VoiceRecorder.Failure {
            // Без экрана начать нельзя (нет разрешения или iOS не дала микрофон) — открываем приложение и слушаем там.
            throw needsToContinueInForegroundError(IntentDialog(stringLiteral: error.text)) { VoiceRecorder.shared.startWhenActive() }
        }
        #endif
        return .result()
    }
}

#if !WIDGETS
extension VoiceNoteIntent: ForegroundContinuableIntent {}
#endif

struct CancelVoiceIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Cancel Voice Note"
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGETS
        await VoiceRecorder.shared.cancel()
        #endif
        return .result()
    }
}

/// Отметить заметку сделанной или убрать в корзину — с виджета и с карточки записи.
struct NoteActionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Change Note"
    static let isDiscoverable = false

    @Parameter(title: "Note") var note: String
    @Parameter(title: "Delete") var delete: Bool

    init() {}
    init(note: UUID, delete: Bool = false) { (self.note, self.delete) = (note.uuidString, delete) }

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGETS
        if let id = UUID(uuidString: note), let list = AppModel.shared.list {
            if delete { list.delete(id) } else { list.toggleDone(id) }
            if delete { await VoiceRecorder.shared.dismissCard() }
        }
        #endif
        return .result()
    }
}
