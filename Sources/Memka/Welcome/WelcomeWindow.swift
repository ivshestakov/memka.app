import AppKit
import MemkaCore
import SwiftUI

/// Первый запуск: как открыть окошко, что в нём писать и зачем разрешение. Показывается один раз.
final class WelcomeController: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    private let settings: AppSettings
    private let actions: SettingsActions
    private let onClose: () -> Void

    init(settings: AppSettings, actions: SettingsActions, onClose: @escaping () -> Void) {
        self.settings = settings
        self.actions = actions
        self.onClose = onClose
    }

    func show() {
        let view = WelcomeView(settings: settings, actions: actions) { [weak self] in
            self?.window?.close()
            self?.actions.preview()
        }
        let w = NSWindow(contentViewController: NSHostingController(rootView: view))
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.title = "Memka"
        w.delegate = self
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { onClose() }
}

struct WelcomeView: View {
    @Bindable var settings: AppSettings
    let actions: SettingsActions
    let start: () -> Void
    @State private var doubleTapWorks = false
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                Text(verbatim: "Memka").font(.largeTitle.bold())
                Text(L("Помнит, кому и что напомнить.")).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 16) {
                step("command", L("Нажмите правый ⌘ дважды"), L("Откроется окошко поверх любых программ. То же делает {0}.", settings.shortcut.label))
                step("text.bubble", L("Напишите или надиктуйте: «Позвонить Маше завтра»"), L("Memka поймёт, о ком речь и когда. Enter — записать."))
                step("person.2", L("Потяните пальцами вниз или нажмите ↓"), L("Откроются все люди, их заметки и дела на сегодня."))
            }
            permission
            HStack(spacing: 4) {
                Text(L("Переезжаете с другого Mac?")).foregroundStyle(.secondary)
                Button(L("Загрузить из файла…"), action: actions.importData).buttonStyle(.link)
            }
            .font(.callout)
            HStack {
                Picker("", selection: $settings.language) { ForEach(Language.allCases) { Text($0.title).tag($0) } }
                    .labelsHidden().fixedSize()
                Spacer()
                Button(L("Попробовать"), action: start).keyboardShortcut(.defaultAction).controlSize(.large)
            }
        }
        .padding(.horizontal, 32).padding(.top, 36).padding(.bottom, 24)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { doubleTapWorks = actions.doubleTapWorks() }
        .onReceive(tick) { _ in doubleTapWorks = actions.doubleTapWorks() }   // разрешение выдают в другом окне
    }

    private func step(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title2).foregroundStyle(Color.accentColor).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var permission: some View {
        HStack(spacing: 12) {
            if doubleTapWorks {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(L("Двойной ⌘ работает")).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(L("Чтобы замечать двойной ⌘, нужен «Мониторинг ввода». Что вы печатаете, Memka не читает и не хранит."))
                    .font(.callout).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Button(L("Разрешить…"), action: actions.requestInputMonitoring)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }
}
