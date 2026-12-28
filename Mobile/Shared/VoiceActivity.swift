import ActivityKit
import Foundation

/// Что видно на экране блокировки и в Dynamic Island во время записи. Без такой карточки iOS запись останавливает.
struct VoiceActivity: ActivityAttributes {
    enum ContentState: Codable, Hashable {
        /// Слушаем; уже распознанный текст.
        case listening(String)
        case saving(String)
        /// Записано: чья заметка, что и когда; `note` — чтобы отменить.
        case saved(note: UUID, owner: String, text: String, due: String?)
        case nothingHeard
        /// Речь сохранена, но распознать не вышло: разберём, когда откроют приложение.
        case later
        case failed(String)
    }
}
