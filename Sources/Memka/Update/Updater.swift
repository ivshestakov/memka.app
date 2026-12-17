import Foundation
import Sparkle

/// Обновления через Sparkle: раз в день и по просьбе. Лента и открытый ключ — в Info.plist (`scripts/build_app.sh`).
/// Плановая проверка окон не открывает: у приложения без Dock окно всплыло бы позади чужих и осталось незамеченным.
/// О находке говорит `onAvailable`, окно Sparkle появляется по просьбе. Устанавливает только после согласия пользователя.
final class Updater: NSObject, SPUStandardUserDriverDelegate {
    private var controller: SPUStandardUpdaterController!
    /// Версия, которая ждёт решения пользователя; nil — новых нет.
    private(set) var available: String? {
        didSet {
            guard available != oldValue else { return }
            Log.write("update: \(available.map { "\($0) available" } ?? "nothing pending")")
            onAvailable?()
        }
    }
    var onAvailable: (() -> Void)?

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
    }

    /// nil — в сборке нет ленты (проверочная).
    static func make() -> Updater? {
        Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") == nil ? nil : Updater()
    }

    var automatic: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    /// Проверить сейчас — или показать уже найденное обновление.
    func check() { controller.checkForUpdates(nil) }

    // MARK: SPUStandardUserDriverDelegate

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { false }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !handleShowingUpdate { available = update.displayVersionString }
    }

    func standardUserDriverWillFinishUpdateSession() { available = nil }
}
