import AppKit
import MemkaCloud
import MemkaCore
import ServiceManagement

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let options: LaunchOptions
    /// nil — хранилище не загрузилось: ничего не пишем, чтобы не затереть файл, который не смогли прочитать.
    private var store: NoteStore?
    private var capture: CaptureController!
    private var hotKey: HotKey?
    private var rightCommand: RightCommandTap?
    private var statusItem: NSStatusItem!
    private let parser = RuleParser()
    private var dashboard: DashboardController?
    private var statusMenu: NSMenu!
    private let settings: AppSettings
    private var settingsWindow: SettingsController!
    private let haiku: HaikuController
    private var welcome: WelcomeController!
    private var updater: Updater?
    private var languageData: LanguageDataLoader?
    private var transfer: TransferController!
    /// nil — у сборки нет права на iCloud или данные не загрузились.
    private var cloud: CloudSwitch?
    /// Файлы `.memka`, открытые до того, как приложение собралось (двойной щелчок при закрытой Memka).
    private var pendingFiles: [URL] = []
    private var launched = false

    init(options: LaunchOptions) {
        self.options = options
        // Самопроверка не трогает настоящие настройки.
        if options.selfTest {
            UserDefaults.standard.removePersistentDomain(forName: SelfTest.defaultsName)
            let defaults = UserDefaults(suiteName: SelfTest.defaultsName)!
            settings = AppSettings(defaults: defaults, systemLanguages: ["ru"])
            haiku = HaikuController(keys: SelfTest.MemoryKeys(), defaults: defaults, transport: SelfTest.fakeHaiku)
        } else {
            settings = AppSettings(defaults: .standard)
            haiku = HaikuController(keys: KeychainKeyStore(), defaults: .standard)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.write("===== Memka \(Bundle.main.shortVersion) started (pid \(getpid()))\(options.selfTest ? " SELFTEST" : "") =====")
        NSApp.mainMenu = mainMenu()   // без меню «Правка» ⌘V/⌘C/⌘Z в поле ввода не работают

        loadStore()

        capture = CaptureController(clearGlass: settings.clearGlass, veil: settings.veil)
        settings.onChange = { [weak self] in
            guard let self else { return }
            self.capture.clearGlass = self.settings.clearGlass
            self.capture.veil = self.settings.veil
            if self.parser.language != self.settings.phraseLanguage {
                self.parser.language = self.settings.phraseLanguage
                self.dashboard?.model.parser = self.parser   // «Разложить по людям» зависит от разбора
                self.refreshLanguageData()
            }
        }
        settings.onLanguage = { [weak self] in
            guard let self else { return }
            NSApp.mainMenu = self.mainMenu()
            self.statusItem.button?.toolTip = Self.toolTip
            self.capture.languageChanged()
            self.refreshLanguageData()
        }
        capture.onSave = { [weak self] note in self?.saveNote(note) ?? false }
        capture.parser = parser
        capture.people = { [weak self] in self?.store?.people ?? [] }
        restoreDraft()
        parser.language = settings.phraseLanguage
        if options.selfTest {
            parser.warmUp()
        } else {
            parser.taggedLanguages = []   // до ответа помощника, доли секунды
            let loader = LanguageDataLoader(defaults: .standard)
            loader.onAvailable = { [weak self] new in
                self?.parser.taggedLanguages.formUnion(new)
                self?.parser.warmUp()
            }
            languageData = loader
            refreshLanguageData()
            // Memka работает неделями: не было сети или данных — попробовать завтра.
            Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshLanguageData() }
            }
        }

        if let store {
            let d = DashboardController(store: store)
            d.model.parser = parser
            d.model.onError = { [weak self] error in
                Log.write("dashboard: change FAILED \(error)")
                self?.report(L("Изменение не сохранено: {0}", error.localizedDescription))
            }
            d.onNewNote = { [weak self] person in self?.capture.open(prefill: person.map { "@\($0.name) " } ?? "") }
            dashboard = d
            capture.dashboard = d
        }

        setupCloud()

        rightCommand = RightCommandTap { [weak self] phase, time in self?.capture.hotKey(phase, at: time) }
        setupStatusItem()
        updater = options.selfTest ? nil : Updater.make()
        updater?.onAvailable = { [weak self] in self?.refreshStatusIcon() }
        let actions = SettingsActions(
            doubleTapWorks: { [weak self] in self?.rightCommand?.isActive == true },
            requestInputMonitoring: { [weak self] in self?.openInputMonitoringSettings() },
            useShortcut: { [weak self] in self?.useShortcut($0) ?? false },
            preview: { [weak self] in self?.capture.open() },
            revealData: { [weak self] in self?.revealData() },
            openLog: { [weak self] in self?.openLog() },
            stats: { [weak self] in
                ParseStats(notes: self?.store?.notes ?? [], people: self?.store?.people ?? [],
                           since: Date().addingTimeInterval(-14 * 86400))
            },
            updater: updater,
            exportData: { [weak self] in self?.transfer.export() },
            importData: { [weak self] in self?.transfer.chooseAndImport() },
            cloud: cloud, mergeCloud: { [weak self] in self?.mergeCloud() })
        transfer = TransferController(settings: settings, store: { [weak self] in self?.store }, dashboard: { [weak self] in self?.dashboard },
                                      useShortcut: { [weak self] in self?.useShortcut($0) ?? false }, report: { [weak self] in self?.report($0) })
        transfer.isShared = { [weak self] in self?.cloud?.isOn == true }
        settingsWindow = SettingsController(settings: settings, haiku: haiku, actions: actions)
        welcome = WelcomeController(settings: settings, actions: actions) { UserDefaults.standard.set(true, forKey: "welcomed") }

        if options.selfTest {
            // Без системных хоткеев: рядом может работать обычная копия приложения.
            SelfTest.run(capture: capture, rightCommand: rightCommand!, dashboard: dashboard!, settings: settings, settingsWindow: settingsWindow, haiku: haiku, welcome: welcome, transfer: transfer, store: { [weak self] in self?.store })
            return
        }
        _ = useShortcut(settings.shortcut)
        // В первый раз разрешение просим не сразу, а из окна, где объяснено, зачем оно.
        let isNew = !UserDefaults.standard.bool(forKey: "welcomed") && store?.notes.isEmpty == true
        if isNew { welcome.show() }
        if !isNew || CGPreflightListenEventAccess() { rightCommand?.start() }
        Log.write("login item: status \(SMAppService.mainApp.status.rawValue), bundle \(Bundle.main.bundlePath)")
        LoginItem.followMove()
        transfer.onImported = { [weak self] in self?.welcome.window?.close() }
        capture.onSettings = { [weak self] in self?.settingsWindow.show() }
        cloud?.start()
        launched = true
        // Окно приветствия уже на экране — вопрос о загрузке появится поверх.
        DispatchQueue.main.async { [weak self] in self?.openPending() }
    }

    /// Двойной щелчок по файлу `.memka`.
    func application(_ application: NSApplication, open urls: [URL]) {
        pendingFiles += urls.filter { $0.pathExtension.lowercased() == Transfer.fileExtension }
        if launched { openPending() }
    }

    private func openPending() {
        // Несколько файлов сразу — загружаем последний: каждый заменил бы предыдущий.
        guard let url = pendingFiles.last else { return }
        pendingFiles = []
        Log.write("transfer: opening a file")
        transfer.open(url)
    }

    /// Занять сочетание вместо прежнего; nil — только освободить прежнее.
    private func useShortcut(_ s: Shortcut?) -> Bool {
        hotKey = nil
        guard let s else { return true }
        hotKey = HotKey(keyCode: s.keyCode, modifiers: s.modifiers) { [weak self] phase, time in self?.capture.hotKey(phase, at: time) }
        Log.write(hotKey == nil ? "hotkey \(s.label): registration FAILED" : "hotkey \(s.label) registered")
        return hotKey != nil
    }

    // MARK: Хранилище

    private func loadStore() {
        if options.dataDirectory == nil {
            do {
                if try NoteStore.adoptOldDirectory() { Log.write("store: folder Memory-app → Memka") }
            } catch {
                // Не переехали — ничего не пишем: иначе началась бы пустая папка рядом с настоящей.
                Log.write("store: move FAILED \(error)")
                return report(L("Не удалось прочитать данные: {0}", error.localizedDescription))
            }
        }
        let s = NoteStore(directory: options.dataDirectory ?? NoteStore.defaultDirectory)
        do {
            try s.load()
            store = s
            Log.write("store: \(s.notes.count) notes, \(s.people.count) people at \(s.directory.path)")
            if let issue = s.loadIssue {
                Log.write("store: load issue \(issue)")
                report(Self.describe(issue))
            }
        } catch {
            Log.write("store: LOAD FAILED \(error)")
            report(L("Не удалось прочитать данные: {0}", error.localizedDescription) + "\n\n"
                + L("Заметки не сохраняются, файл не тронут. Папка: {0}", s.directory.path))
        }
    }

    // MARK: Общий список

    private func setupCloud() {
        if options.selfTest {   // только вид раздела: обмена в самопроверке нет
            cloud = CloudSwitch(shown: .full, defaults: UserDefaults(suiteName: SelfTest.defaultsName)!)
            return
        }
        guard let store, !store.isReadOnly, let container = CloudSwitch.container() else { return }
        let cloud = CloudSwitch(store: store, container: container, defaults: .standard, onByDefault: false)
        cloud.log = { Log.write($0) }
        // Memka неделями живёт без окон: в настройках остановку никто не заметит.
        cloud.onStopped = { [weak self] in if let text = $0.text { self?.report(text) } }
        self.cloud = cloud
        // О новом сообщает push; если он не дошёл — проверим сами: открыли Memka, Mac проснулся, прошёл час.
        dashboard?.onShow = { [weak self] in self?.refreshCloud() }
        capture.onShow = { [weak self] in self?.refreshCloud() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshCloud() }
        }
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refreshCloud() } }
    }

    private func refreshCloud() {
        cloud?.refresh()
    }

    private func mergeCloud() {
        do {
            try cloud?.startOver()
        } catch {
            Log.write("icloud: merge FAILED \(error)")
            report(L("Не получилось: {0}", error.localizedDescription))
        }
    }

    private func refreshLanguageData() {
        languageData?.refresh(wanted: LanguageData.wanted(phraseLanguage: settings.phraseLanguage, interface: settings.language,
                                                          notes: store?.notes ?? []))
    }

    private func saveNote(_ note: NoteDraft) -> Bool {
        guard let store else {
            report(L("Данные не загрузились — заметка не сохранена и осталась в окошке."))
            return false
        }
        do {
            let before = store.people
            let saved = try store.add(note)
            if let e = store.lastBackupError { Log.write("store: backup failed \(e)") }
            // Человека указал сам пользователь (`@`, Tab) — уточнять нечего.
            if ParseStats.placedByRules(saved, people: store.people) {
                haiku.refine(saved, people: before) { [weak self] r in
                    let applied = self?.dashboard?.model.refine(saved, with: r) ?? false
                    Log.write("haiku: note \(applied ? "corrected" : "left as is")")
                }
            }
            return true
        } catch {
            Log.write("store: SAVE FAILED \(error)")
            report(L("Заметка не сохранена: {0}", error.localizedDescription) + "\n\n" + L("Текст остался в окошке — откройте его снова."))
            return false
        }
    }

    private static func describe(_ issue: LoadIssue) -> String {
        switch issue {
        case .recoveredFromBackup(let corrupt, let backup):
            return L("Файл данных повреждён. Данные восстановлены из резервной копии {0}; повреждённый файл сохранён как {1}.", backup.lastPathComponent, corrupt.lastPathComponent)
        case .corruptWithoutBackup(let corrupt):
            return L("Файл данных повреждён, резервных копий нет. Начинаем с пустого списка; повреждённый файл сохранён как {0}.", corrupt.lastPathComponent)
        case .newerSchema(let v):
            return L("Данные записаны более новой версией приложения (схема {0}). Эта версия только показывает их — обновите приложение.", v)
        }
    }

    /// Сообщение пользователю. В самопроверке — только в журнал.
    private func report(_ message: String) {
        guard !options.selfTest else { Log.write("REPORT (selftest, not shown): \(message)"); return }
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Memka"
            alert.informativeText = message
            alert.runModal()
        }
    }

    // MARK: Строка меню

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        refreshStatusIcon()
        statusMenu = NSMenu()
        statusMenu.delegate = self
        // Левый клик — дешборд, правый (или ⌃клик) — меню.
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem.button?.toolTip = Self.toolTip
    }

    private func refreshStatusIcon() {
        statusItem.button?.image = StatusIcon.image(dot: updater?.available != nil)
    }

    private static var toolTip: String { L("Memka — клик: окошко со списком, правый клик: меню") }

    @objc private func statusClicked() {
        let e = NSApp.currentEvent
        let wantsMenu = e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true
        guard dashboard != nil, !wantsMenu else {
            // Меню, назначенное постоянно, перехватывало бы и левый клик — назначаем на один показ.
            statusItem.menu = statusMenu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }
        capture.toggleFromStatusItem()
    }

    @objc private func openDashboard() { dashboard?.show() }

    /// Меню собирается при каждом открытии — счётчики и состояние разрешений всегда свежие.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if dashboard != nil { menu.addItem(item(L("Открыть список"), #selector(openDashboard))) }
        menu.addItem(item(L("Записать заметку"), #selector(openCapture)))
        menu.addItem(disabled("   " + L("правый ⌘ дважды · {0}", settings.shortcut.label)))
        if rightCommand?.isActive != true, !options.selfTest {
            menu.addItem(item(L("⚠︎ Двойной ⌘ выключен: разрешите «Мониторинг ввода»…"), #selector(openInputMonitoringSettings)))
        }
        menu.addItem(.separator())
        if let store {
            menu.addItem(disabled("\(Note.meTitle): \(store.inbox.filter { !$0.isDone }.count)"))
        } else {
            menu.addItem(disabled(L("⚠︎ Данные не загрузились")))
        }
        menu.addItem(.separator())
        let prefs = item(L("Настройки…"), #selector(openSettings))
        prefs.keyEquivalent = ","
        menu.addItem(prefs)
        if let updater {
            let title = updater.available.map { L("Обновить до {0}…", $0) } ?? L("Проверить обновления…")
            menu.addItem(item(title, #selector(checkForUpdates)))
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L("Выход"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    @objc private func openCapture() { capture.open() }

    @objc private func revealData() {
        let url = store?.dataURL ?? options.dataDirectory ?? NoteStore.defaultDirectory
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }

    @objc private func openSettings() { settingsWindow.show() }
    @objc private func checkForUpdates() { updater?.check() }

    // MARK: Черновик между запусками

    private var draftURL: URL? { store?.directory.appendingPathComponent("draft.txt") }

    /// Выходим (например, ради обновления), а в окошке остался набранный текст — вернём его после запуска.
    func applicationWillTerminate(_ notification: Notification) {
        guard let draftURL, let text = capture?.unsavedText else { return }
        try? Data(text.utf8).write(to: draftURL, options: .atomic)
    }

    private func restoreDraft() {
        guard let draftURL, let data = try? Data(contentsOf: draftURL) else { return }
        let written = (try? draftURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        try? FileManager.default.removeItem(at: draftURL)
        capture.restoreDraft(String(decoding: data, as: UTF8.self), at: written)
    }

    @objc private func openLog() { NSWorkspace.shared.open(Log.url) }

    @objc private func openInputMonitoringSettings() {
        rightCommand?.start()   // повторный запрос; если система уже спрашивала — откроем настройки
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    private func mainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let prefs = item(L("Настройки…"), #selector(openSettings))
        prefs.keyEquivalent = ","
        appMenu.addItem(prefs)
        appMenu.addItem(NSMenuItem(title: L("Закрыть окно"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        appMenu.addItem(NSMenuItem(title: L("Выход"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: L("Правка"))
        edit.addItem(NSMenuItem(title: L("Отменить"), action: Selector(("undo:")), keyEquivalent: "z"))
        edit.addItem(NSMenuItem(title: L("Повторить"), action: Selector(("redo:")), keyEquivalent: "Z"))
        edit.addItem(NSMenuItem(title: L("Вырезать"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: L("Копировать"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: L("Вставить"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: L("Выбрать всё"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }
}

extension Bundle {
    var shortVersion: String { object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
}
