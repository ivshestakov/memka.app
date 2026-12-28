import AppKit
import MemkaCore
import UniformTypeIdentifiers

/// Перенос на другой Mac: выгрузить всё в файл `.memka` и загрузить такой файл (`plans/transfer.md`).
final class TransferController {
    private let settings: AppSettings
    private let store: () -> NoteStore?
    private let dashboard: () -> DashboardController?
    /// Занять сочетание вместо прежнего; false — не удалось, прежнее при этом освобождено.
    private let useShortcut: (Shortcut?) -> Bool
    private let report: (String) -> Void
    /// Загрузка прошла (закрыть окно приветствия).
    var onImported: (() -> Void)?
    /// Список общий с другими устройствами: загрузка заменит его и там.
    var isShared: () -> Bool = { false }

    init(settings: AppSettings, store: @escaping () -> NoteStore?, dashboard: @escaping () -> DashboardController?,
         useShortcut: @escaping (Shortcut?) -> Bool, report: @escaping (String) -> Void) {
        self.settings = settings
        self.store = store
        self.dashboard = dashboard
        self.useShortcut = useShortcut
        self.report = report
    }

    /// Объявлен в Info.plist выпускной сборки; в проверочной — тот же тип по расширению.
    static var fileType: UTType {
        UTType("com.ivshestakov.memka.transfer") ?? UTType(filenameExtension: Transfer.fileExtension, conformingTo: .json) ?? .json
    }

    // MARK: Выгрузить

    func export() {
        guard store() != nil else { return report(L("Данные не загрузились — выгружать нечего.")) }
        let panel = NSSavePanel()
        panel.title = L("Выгрузить в файл")
        panel.message = L("В файле все заметки открытым текстом. Ключ Claude не выгружается.")
        panel.allowedContentTypes = [Self.fileType]
        panel.nameFieldStringValue = "Memka-\(Day(Date())).\(Transfer.fileExtension)"
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try write(to: url)
            NSWorkspace.shared.activateFileViewerSelecting([url])   // рядом — AirDrop и почта
        } catch {
            Log.write("transfer: export FAILED \(error)")
            report(L("Не удалось сохранить файл: {0}", error.localizedDescription))
        }
    }

    func write(to url: URL) throws {
        guard let store = store() else { return }
        let t = store.transfer(settings: settings.transferable, appVersion: Bundle.main.shortVersion)
        try t.encoded().write(to: url, options: .atomic)
        Log.write("transfer: exported \(t.notes.count) notes, \(t.people.count) people")
    }

    // MARK: Загрузить

    func chooseAndImport() {
        let panel = NSOpenPanel()
        panel.title = L("Загрузить из файла")
        panel.allowedContentTypes = [Self.fileType]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url)
    }

    /// Файл открыли двойным щелчком или выбрали: прочитать, спросить, заменить.
    func open(_ url: URL) {
        let t: Transfer
        do {
            t = try Transfer.read(Data(contentsOf: url))
        } catch Transfer.ReadError.newer {
            return report(L("Файл выгружен более новой версией Memka. Обновите Memka и откройте его снова."))
        } catch Transfer.ReadError.notTransfer {
            return report(L("Это не выгрузка Memka, или файл повреждён."))
        } catch {
            return report(L("Не удалось прочитать файл: {0}", error.localizedDescription))
        }
        guard let store = store(), dashboard() != nil else {
            return report(L("Данные на этом Mac не загрузились, поэтому загрузка отменена. Файл данных не тронут."))
        }
        let alert = NSAlert()
        alert.messageText = L("Загрузить данные из файла?")
        alert.informativeText = Self.question(for: t, replacing: store.notes.filter { !$0.isDeleted }.count, shared: isShared())
        alert.addButton(withTitle: L("Загрузить"))
        alert.addButton(withTitle: L("Отмена"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = L("И настройки: язык, сочетание клавиш, вид окошка")
        alert.suppressionButton?.state = .on
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try load(t, withSettings: alert.suppressionButton?.state == .on)
            dashboard()?.show()
            onImported?()
        } catch StoreError.readOnly(let v) {
            report(L("Данные записаны более новой версией приложения (схема {0}). Эта версия только показывает их — обновите приложение.", v))
        } catch {
            Log.write("transfer: import FAILED \(error)")
            report(L("Загрузить не получилось: {0}", error.localizedDescription))
        }
    }

    static func question(for t: Transfer, replacing current: Int, shared: Bool = false) -> String {
        let date = t.exportedAt.formatted(Date.FormatStyle(date: .long, time: .shortened).locale(Language.current.locale))
        var text = L("В файле: заметок — {0}, людей — {1}. Выгружено {2}.", t.noteCount, t.people.count, date)
        if current > 0 {
            text += "\n\n" + L("Заметки на этом Mac (их {0}) будут заменены. Их копия останется в папке данных, в «backups».", current)
        }
        if shared { text += "\n\n" + L("Список общий через iCloud: на других устройствах он тоже заменится.") }
        return text
    }

    func load(_ t: Transfer, withSettings: Bool) throws {
        guard let model = dashboard()?.model else { return }
        let copy = try model.replaceAll(with: t)
        Log.write("transfer: imported \(t.notes.count) notes, \(t.people.count) people\(copy.map { ", previous kept as backups/\($0.lastPathComponent)" } ?? "")")
        if withSettings { applySettings(t.settings) }
    }

    private func applySettings(_ s: Transfer.Settings) {
        settings.apply(s)
        guard let key = s.shortcutKey, let mods = s.shortcutModifiers else { return }
        let new = Shortcut(keyCode: UInt32(clamping: key), modifiers: UInt32(clamping: mods))
        let old = settings.shortcut
        guard new.isUsable, new != old else { return }
        if useShortcut(new) {
            settings.save(new)
        } else {
            Log.write("transfer: shortcut \(new.label) busy, kept \(old.label)")
            _ = useShortcut(old)
        }
    }
}
