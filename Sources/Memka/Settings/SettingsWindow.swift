import AppKit
import MemkaCloud
import MemkaCore
import ServiceManagement
import SwiftUI

/// То, что окну настроек нужно от приложения.
struct SettingsActions {
    var doubleTapWorks: () -> Bool
    var requestInputMonitoring: () -> Void
    /// nil — выключить сочетание на время записи нового. false — занять не удалось.
    var useShortcut: (Shortcut?) -> Bool
    var preview: () -> Void
    var revealData: () -> Void
    var openLog: () -> Void
    var stats: () -> ParseStats
    /// nil — эта сборка не обновляется.
    var updater: Updater?
    var exportData: () -> Void = {}
    var importData: () -> Void = {}
    /// nil — эта сборка без iCloud.
    var cloud: CloudSwitch?
    var mergeCloud: () -> Void = {}
}

final class SettingsController {
    private let settings: AppSettings
    private let haiku: HaikuController
    private let actions: SettingsActions
    private(set) var window: NSWindow?

    init(settings: AppSettings, haiku: HaikuController, actions: SettingsActions) {
        self.settings = settings
        self.haiku = haiku
        self.actions = actions
    }

    func show() {
        // Каждый раз заново: статистика и состояние разрешений свежие.
        let view = NSHostingController(rootView: SettingsView(settings: settings, haiku: haiku, actions: actions))
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window = w
        }
        guard let window else { return }
        window.title = L("Настройки")
        let wasVisible = window.isVisible
        if !wasVisible {
            window.contentViewController = view
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let haiku: HaikuController
    let actions: SettingsActions
    @State private var doubleTapWorks = true
    @State private var stats: ParseStats?

    var body: some View {
        Form {
            Section {
                Picker(L("Язык интерфейса"), selection: $settings.language) {
                    ForEach(Language.allCases) { Text($0.title).tag($0) }
                }
                Picker(L("Язык фраз"), selection: $settings.phraseLanguage) {
                    Text(L("Определять автоматически")).tag(Language?.none)
                    Divider()
                    ForEach(Language.allCases) { Text($0.title).tag(Language?.some($0)) }
                }
            }
            if let cloud = actions.cloud { CloudSection(cloud: cloud, merge: actions.mergeCloud) }
            LoginItemSection()
            Section(L("Открыть окошко")) {
                LabeledContent(L("Правый ⌘ дважды")) {
                    if doubleTapWorks {
                        Text(L("работает")).foregroundStyle(.secondary)
                    } else {
                        Button(L("Разрешить «Мониторинг ввода»…"), action: actions.requestInputMonitoring)
                    }
                }
                ShortcutRow(settings: settings, use: actions.useShortcut)
            }
            Section(L("Вид окошка")) {
                Toggle(L("Прозрачное стекло"), isOn: $settings.clearGlass)
                Slider(value: $settings.veil, in: AppSettings.veilRange) { Text(L("Белизна")) }
                    minimumValueLabel: { Image(systemName: "circle.dotted") } maximumValueLabel: { Image(systemName: "circle.fill") }
                Button(L("Посмотреть"), action: actions.preview)
            }
            HaikuSection(haiku: haiku)
            Section(L("Разбор фраз за 14 дней")) {
                if let stats, stats.total > 0 {
                    LabeledContent(L("Человек угадан"), value: L("{0} из {1} · {2} %", stats.correct, stats.total, stats.correct * 100 / stats.total))
                    ForEach(Array(stats.misses.prefix(5).enumerated()), id: \.offset) { _, miss in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("«\(miss.phrase)»").lineLimit(2)
                            Text(L("решил: {0} → оказалось: {1}", miss.guessed ?? Note.meTitle, miss.actual ?? Note.meTitle))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text(L("Пока нет данных: считаются новые заметки, кроме тех, где человек указан через @.")).foregroundStyle(.secondary)
                }
            }
            Section {
                HStack {
                    Button(L("Выгрузить в файл…"), action: actions.exportData)
                    Button(L("Загрузить из файла…"), action: actions.importData)
                }
            } header: {
                Text(L("Перенос на другой Mac"))
            } footer: {
                Text(L("Всё в одном файле: откройте его на другом Mac.")).foregroundStyle(.secondary)
            }
            Section(L("Данные")) {
                HStack {
                    Button(L("Показать в Finder"), action: actions.revealData)
                    Button(L("Открыть журнал"), action: actions.openLog)
                    Spacer()
                    Text(L("Версия {0}", Bundle.main.shortVersion)).foregroundStyle(.secondary)
                }
                if let updater = actions.updater {
                    Toggle(L("Проверять обновления раз в день"), isOn: Binding(get: { updater.automatic }, set: { updater.automatic = $0 }))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 660)
        .environment(\.locale, settings.language.locale)
        .onChange(of: settings.language) { NSApp.keyWindow?.title = L("Настройки") }
        .onExitCommand { NSApp.keyWindow?.performClose(nil) }
        .onAppear(perform: refresh)
        // Вернулись из системных настроек — состояние могло измениться.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        doubleTapWorks = actions.doubleTapWorks()
        stats = actions.stats()
    }
}

/// Один список на всех устройствах с этим Apple ID.
private struct CloudSection: View {
    @Bindable var cloud: CloudSwitch
    let merge: () -> Void

    var body: some View {
        Section {
            Toggle(L("Общий список через iCloud"), isOn: $cloud.isOn)
            if let text = cloud.status.text { Label(text, systemImage: cloud.status.icon).font(.callout).foregroundStyle(.secondary) }
            if cloud.stopReason != nil { Button(L("Объединить с этим iCloud"), action: merge) }
            if cloud.sync?.needsUpdate == true {
                Label(L("Часть заметок записана более новой версией. Обновите Memka."), systemImage: "arrow.down.circle").font(.callout)
            }
        } footer: {
            Text(L("Входить никуда не нужно: устройства с одним Apple ID видят один список. Заметки лежат в вашем личном iCloud.")).foregroundStyle(.secondary)
        }
    }
}

/// Ключ Claude и что с ним происходит.
private struct HaikuSection: View {
    @Bindable var haiku: HaikuController
    @State private var key = ""
    @State private var notSaved = false

    var body: some View {
        Section(L("Claude Haiku — необязательно")) {
            if haiku.hasKey {
                Toggle(L("Уточнять новые заметки"), isOn: $haiku.enabled)
                LabeledContent(L("Ключ сохранён")) {
                    HStack {
                        statusText
                        Button(L("Проверить")) { Task { await haiku.check() } }.disabled(haiku.status == .checking)
                        Button(L("Удалить ключ")) { haiku.removeKey() }
                    }
                }
            } else {
                HStack {
                    SecureField(L("Ключ API"), text: $key, prompt: Text(verbatim: "sk-ant-…")).onSubmit(save)
                    Button(L("Сохранить"), action: save).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Link(L("Получить ключ в Claude Console"), destination: URL(string: "https://platform.claude.com/settings/keys")!)
                if notSaved { Text(L("Связка ключей не приняла ключ.")).font(.callout).foregroundStyle(.red) }
            }
            Text(L("Лучше понимает свободную речь. Текст новой заметки и имена людей отправляются в Anthropic, запросы оплачиваются по вашему ключу. Без интернета работают обычные правила."))
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func save() {
        notSaved = !haiku.save(key: key)
        key = ""
    }

    @ViewBuilder private var statusText: some View {
        switch haiku.status {
        case .unknown: EmptyView()
        case .checking: ProgressView().controlSize(.small)
        case .works: Text(L("работает")).foregroundStyle(.secondary)
        case .failed(let e): Text(message(e)).foregroundStyle(.red)
        }
    }

    private func message(_ e: RefineError) -> String {
        switch e {
        case .offline, .timeout: L("нет связи")
        case .invalidKey: L("ключ не подходит")
        case .noMoney: L("на счёте нет денег")
        case .rateLimited: L("слишком много запросов")
        case .server, .badAnswer: L("сбой на стороне Claude")
        }
    }
}

enum LoginItem {
    private static let pathKey = "loginItemPath"

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        UserDefaults.standard.set(on ? Bundle.main.bundlePath : nil, forKey: pathKey)
    }

    /// Приложение переехало (например, в «Программы»), а автозапуск включён — переписываем его на новое место.
    static func followMove() {
        let path = Bundle.main.bundlePath
        guard SMAppService.mainApp.status == .enabled, UserDefaults.standard.string(forKey: pathKey) != path else { return }
        do {
            try SMAppService.mainApp.unregister()
            try set(true)
            Log.write("login item: moved to \(path), status \(SMAppService.mainApp.status.rawValue)")
        } catch {
            Log.write("login item: move FAILED \(error)")
        }
    }
}

private struct LoginItemSection: View {
    @State private var status = SMAppService.mainApp.status
    @State private var error: String?

    var body: some View {
        Section {
            Toggle(L("Запускать при входе в систему"), isOn: Binding(get: { status == .enabled || status == .requiresApproval }, set: set))
            if status == .requiresApproval {
                LabeledContent(L("macOS ждёт подтверждения")) {
                    Button(L("Открыть настройки входа…")) { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }

    private func set(_ on: Bool) {
        error = nil
        do {
            try LoginItem.set(on)
        } catch {
            Log.write("login item: \(on ? "register" : "unregister") FAILED \(error)")
            self.error = L("Не получилось: {0}", error.localizedDescription)
        }
        status = SMAppService.mainApp.status
        Log.write("login item: status \(status.rawValue)")
    }
}

/// Запасное сочетание: «Изменить» → следующее нажатие клавиш становится новым.
private struct ShortcutRow: View {
    let settings: AppSettings
    let use: (Shortcut?) -> Bool
    @State private var monitor: Any?
    @State private var message: String?

    var body: some View {
        LabeledContent(L("Или сочетание")) {
            HStack {
                Text(monitor == nil ? settings.shortcut.label : L("нажмите клавиши…"))
                    .foregroundStyle(monitor == nil ? .primary : .secondary)
                Button(monitor == nil ? L("Изменить") : L("Отмена")) { monitor == nil ? start() : stop() }
            }
        }
        .onDisappear { if monitor != nil { stop() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in if monitor != nil { stop() } }
        if let message { Text(message).font(.callout).foregroundStyle(.red) }
    }

    private func start() {
        message = nil
        _ = use(nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            record(event)
            return nil
        }
    }

    private func record(_ event: NSEvent) {
        let new = Shortcut(event)
        if event.keyCode == 53, new.modifiers == 0 { return stop() }   // Esc
        guard new.isUsable else {
            message = L("Добавьте ⌃ или ⌥ — иначе сочетание помешает другим программам.")
            return
        }
        removeMonitor()
        if use(new) {
            message = nil
            settings.save(new)
        } else {
            message = L("{0} занято другой программой, осталось {1}.", new.label, settings.shortcut.label)
            _ = use(settings.shortcut)
        }
    }

    /// Без нового сочетания — вернуть прежнее.
    private func stop() {
        removeMonitor()
        message = nil
        _ = use(settings.shortcut)
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
