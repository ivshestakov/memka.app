import MemkaCloud
import MemkaCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            Form {
                Section {
                    if let cloud = app.cloud {
                        Toggle(L("Общий список через iCloud"), isOn: Bindable(cloud).isOn)
                        if let text = cloud.status.text { Label(text, systemImage: cloud.status.icon).font(.callout).foregroundStyle(.secondary) }
                        if cloud.stopReason != nil { Button(L("Объединить с этим iCloud")) { app.restartSync() } }
                        if cloud.sync?.needsUpdate == true {
                            Label(L("Часть заметок записана более новой версией. Обновите Memka."), systemImage: "arrow.down.circle").font(.callout)
                        }
                    } else {
                        Text(L("Эта сборка — без iCloud: заметки только на этом устройстве.")).font(.callout).foregroundStyle(.secondary)
                    }
                } footer: {
                    if app.cloud != nil { Text(L("Входить никуда не нужно: устройства с одним Apple ID видят один список. Заметки лежат в вашем личном iCloud.")) }
                }
                Section {
                    Label(L("Экран блокировки: подержите палец на обоях → «Настроить» → замените фонарик или камеру на Memka."), systemImage: "lock.iphone")
                    Label(L("Siri: «Запиши в Memka». Она спросит, что записать."), systemImage: "waveform")
                    if !VoiceRecorder.isAllowed { Button(L("Разрешить микрофон")) { Task { await VoiceRecorder.shared.askPermission() } } }
                } header: { Text(L("Голосом, не открывая Memka")) } footer: {
                    Text(L("Скажите фразу и замолчите — запишется само. Говорите на языке фраз, а если он определяется автоматически — на языке интерфейса."))
                }
                Section {
                    Picker(L("Язык интерфейса"), selection: $app.language) { ForEach(Language.allCases) { Text($0.title).tag($0) } }
                    Picker(L("Язык фраз"), selection: $app.phraseLanguage) {
                        Text(L("Определять автоматически")).tag(Language?.none)
                        ForEach(Language.allCases) { Text($0.title).tag(Language?.some($0)) }
                    }
                }
                Section {} footer: { Text(L("Версия {0}", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")) }
            }
            .navigationTitle(L("Настройки")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Готово")) { dismiss() } } }
        }
        .environment(\.locale, app.language.locale)
    }
}
