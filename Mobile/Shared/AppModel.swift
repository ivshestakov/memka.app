import Foundation
import MemkaCloud
import MemkaCore
import Observation
import WidgetKit

/// Всё, что нужно экранам: список, разбор фраз, обмен через iCloud, настройки.
@MainActor @Observable final class AppModel {
    /// Один на процесс: кнопки виджетов и Siri выполняются в этом же приложении, даже когда его экрана нет.
    static let shared = AppModel()

    enum Choice: Equatable { case auto, me, person(PersonCandidate.Kind) }

    /// nil — данные не прочитались: показываем ошибку и ничего не пишем.
    let list: DashboardModel?
    /// nil — у сборки нет права на iCloud.
    private(set) var cloud: CloudSwitch?
    var message: String?

    var language: Language {
        didSet {
            Language.current = language
            defaults.set(language.rawValue, forKey: "language")
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
    /// nil — определять по каждой фразе.
    var phraseLanguage: Language? {
        didSet { parser.language = phraseLanguage; defaults.set(phraseLanguage?.rawValue, forKey: "phraseLanguage") }
    }

    @ObservationIgnored private let store: NoteStore
    @ObservationIgnored private let parser = RuleParser()
    @ObservationIgnored private let defaults: UserDefaults

    init(directory: URL = SharedData.directory, defaults: UserDefaults = SharedData.defaults, bundle: Bundle = .main) {
        self.defaults = defaults
        language = SharedData.language(defaults)
        phraseLanguage = defaults.string(forKey: "phraseLanguage").flatMap(Language.init(rawValue:))
        let store = NoteStore(directory: directory)
        self.store = store
        let loaded = Result { try store.load() }
        if case .success = loaded { list = DashboardModel(store: store) } else { list = nil }
        Language.current = language
        parser.language = phraseLanguage

        if case .failure(let error) = loaded { message = L("Не удалось прочитать данные: {0}", error.localizedDescription); return }
        message = store.loadIssue.map(Self.describe)
        list?.parser = parser
        list?.onError = { [weak self] error in
            MainActor.assumeIsolated { self?.message = L("Изменение не сохранено: {0}", error.localizedDescription) }
        }
        store.onChange = { [weak self] in MainActor.assumeIsolated { self?.changed() } }
        #if DEBUG
        // Посмотреть сообщения об iCloud в симуляторе: MEMKA_SYNC_STATUS=full|offline|account|down.
        let samples: [String: CloudSync.Status] = ["full": .full, "offline": .waiting, "account": .noAccount, "down": .unavailable]
        if let s = ProcessInfo.processInfo.environment["MEMKA_SYNC_STATUS"].flatMap({ samples[$0] }) { cloud = CloudSwitch(shown: s, defaults: defaults) }
        #endif
        guard let container = CloudSwitch.container(bundle), !store.isReadOnly else { return }
        cloud = CloudSwitch(store: store, container: container, defaults: defaults, onByDefault: true, bundle: bundle)
        cloud?.start()
    }

    private func changed() {
        list?.refresh()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Приложение снова на экране.
    func becameActive() {
        list?.refresh()
        cloud?.refresh()
    }

    /// Свой список объединить с тем, что в нынешнем iCloud, после остановки обмена.
    func restartSync() {
        do {
            try cloud?.startOver()
        } catch { message = L("Не получилось: {0}", error.localizedDescription) }
    }

    // MARK: Запись

    func parse(_ text: String) -> ParsedNote? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : parser.parse(clean, people: store.people, today: Date())
    }

    /// Кому уйдёт заметка: выбор руками, потом имя во фразе, потом человек, чья карточка открыта.
    func owner(of parsed: ParsedNote, choice: Choice, open person: UUID?) -> PersonCandidate.Kind? {
        switch choice {
        case .me: return nil
        case .person(let kind): return kind
        case .auto:
            if parsed.explicitMe { return nil }
            return parsed.defaultCandidate?.kind ?? person.map(PersonCandidate.Kind.known)
        }
    }

    /// nil — не записано: текст остаётся у того, кто его прислал.
    func add(_ text: String, choice: Choice = .auto, open person: UUID? = nil, source: NoteSource = .typed) -> Note? {
        guard let parsed = parse(text), list != nil else { return nil }
        let kind = owner(of: parsed, choice: choice, open: person)
        var draft = parsed.draft(choosing: parsed.candidates.first { $0.kind == kind }, source: source)
        // Человека выбрали не из найденных во фразе.
        switch kind {
        case .known(let id)?: (draft.personIds, draft.newPersonName) = ([id], nil)
        case .new(let name)?: (draft.personIds, draft.newPersonName) = ([], name)
        case nil: break
        }
        do {
            return try store.add(draft)
        } catch {
            message = L("Заметка не сохранена: {0}", error.localizedDescription)
            return nil
        }
    }

    func names(of note: Note) -> String {
        note.personIds.isEmpty ? Note.meTitle : list?.names(of: note).joined(separator: ", ") ?? ""
    }

    private static func describe(_ issue: LoadIssue) -> String {
        switch issue {
        case .recoveredFromBackup(let file, let backup):
            L("Файл данных повреждён. Данные восстановлены из резервной копии {0}; повреждённый файл сохранён как {1}.", backup.lastPathComponent, file.lastPathComponent)
        case .corruptWithoutBackup(let file):
            L("Файл данных повреждён, резервных копий нет. Начинаем с пустого списка; повреждённый файл сохранён как {0}.", file.lastPathComponent)
        case .newerSchema(let v):
            L("Данные записаны более новой версией приложения (схема {0}). Эта версия только показывает их — обновите приложение.", v)
        }
    }
}
