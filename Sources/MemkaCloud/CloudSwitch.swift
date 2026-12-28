import Foundation
import MemkaCore
import Observation

/// Выключатель «Общий список через iCloud»: помнит выбор пользователя и почему обмен остановился сам. Один на Mac и iPhone.
@MainActor @Observable public final class CloudSwitch {
    public private(set) var sync: CloudSync?
    public var isOn: Bool {
        didSet {
            guard isOn != oldValue else { return }
            defaults.set(isOn, forKey: Self.key)
            if isOn { stopReason = nil; start() } else { setupProblem = nil; sync?.stop() }
        }
    }
    /// Почему обмен остановился сам; снова включить может только пользователь.
    public private(set) var stopReason: CloudSync.Status?
    public var status: CloudSync.Status { shown ?? stopReason ?? setupProblem ?? sync?.status ?? .off }
    /// Посмотреть, как выглядит состояние, без iCloud (отладка, самопроверка).
    public var shown: CloudSync.Status?
    /// Сказать пользователю, что обмен остановился.
    @ObservationIgnored public var onStopped: ((CloudSync.Status) -> Void)?

    /// Для журнала; текстов заметок здесь нет.
    @ObservationIgnored public var log: ((String) -> Void)?
    /// Обмен не смог даже начаться (например, не пишется `sync.json`). Memka работает как без него.
    private var setupProblem: CloudSync.Status?

    @ObservationIgnored private var makeSync: (() throws -> CloudSync)?
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "sync"

    /// Есть ли у этой сборки право на iCloud. Без него CloudKit завершил бы программу.
    public static func container(_ bundle: Bundle = .main) -> String? {
        let id = bundle.object(forInfoDictionaryKey: "MemkaCloudContainer") as? String ?? ""
        return id.isEmpty ? nil : id
    }

    /// Обмен начинается со `start()`: сначала — подписаться на события. Пока обмен ни разу не включали, не создаём ничего.
    public init(store: NoteStore, container: String, defaults: UserDefaults, onByDefault: Bool, bundle: Bundle = .main) {
        self.defaults = defaults
        isOn = defaults.object(forKey: Self.key) as? Bool ?? onByDefault
        let version = ["CFBundleShortVersionString", "CFBundleVersion"]
            .map { bundle.object(forInfoDictionaryKey: $0) as? String ?? "" }.joined(separator: "-")
        makeSync = { CloudSync(store: store, book: try SyncBook(store: store, appVersion: version), container: container) }
        // Обмен раньше включали: даже выключенному нужно сейчас узнать, не подняты ли данные из бэкапа, —
        // иначе после включения пропавшее сочли бы удалённым на всех устройствах.
        if SyncBook.exists(for: store) { prepare() }
    }

    private func prepare() {
        guard sync == nil, let makeSync else { return }
        do {
            let sync = try makeSync()
            sync.log = { [weak self] in self?.log?($0) }
            sync.onStopped = { [weak self] status in
                self?.isOn = false
                self?.stopReason = status
                self?.onStopped?(status)
            }
            self.sync = sync
            setupProblem = nil
        } catch {
            log?("icloud: setup FAILED \(error)")
            setupProblem = isOn ? .failed(error.localizedDescription) : nil
        }
    }

    /// Только вид: обмена нет.
    public init(shown: CloudSync.Status, defaults: UserDefaults) {
        self.defaults = defaults
        self.shown = shown
        isOn = true
    }

    public func start() {
        guard isOn else { return }
        prepare()
        sync?.start()
    }

    /// Проверить новое; обмен не смог начаться — попробовать ещё раз.
    public func refresh() {
        guard isOn else { return }
        if let sync, sync.isRunning { sync.refresh() } else { start() }
    }

    /// Свой список объединить с тем, что в нынешнем iCloud, после остановки обмена.
    public func startOver() throws {
        try sync?.startOver()
        isOn = true
        stopReason = nil
    }
}

extension CloudSync.Status {
    /// Строка для настроек; nil — сказать нечего.
    public var text: String? {
        switch self {
        case .off: nil
        case .syncing: L("Обновляется…")
        case .upToDate(let at): L("Обновлено: {0}", at.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Language.current.locale)))
        case .waiting: L("Нет связи. Правки отправятся сами.")
        case .noAccount: L("Нет доступа к iCloud. Проверьте в настройках устройства, что вы вошли и что Memka разрешено им пользоваться.")
        case .full: L("В iCloud закончилось место. Заметки сохранены здесь и отправятся, когда место появится.")
        case .unavailable: L("iCloud сейчас не отвечает. Заметки сохранены здесь, попробуем позже.")
        case .otherAccount: L("На устройстве другой Apple ID. Списки не смешаны, обмен остановлен.")
        case .removedFromCloud: L("Данные Memka удалены из iCloud. На этом устройстве заметки остались.")
        case .failed(let error): L("Не получилось: {0}", error)
        }
    }

    public var icon: String {
        switch self {
        case .off, .waiting: "icloud.slash"
        case .syncing: "arrow.triangle.2.circlepath.icloud"
        case .upToDate: "checkmark.icloud"
        case .noAccount: "person.icloud"
        case .otherAccount, .full, .unavailable, .failed: "exclamationmark.icloud"
        case .removedFromCloud: "xmark.icloud"
        }
    }
}
