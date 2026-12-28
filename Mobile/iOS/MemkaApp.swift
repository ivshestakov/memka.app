import MemkaCore
import SwiftUI

@main struct MemkaApp: App {
    @State private var app = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if let list = app.list { HomeView(list: list) } else {
                    ContentUnavailableView(L("Данные не загрузились"), systemImage: "exclamationmark.triangle")
                }
            }
            .environment(app)
            .environment(\.locale, app.language.locale)
            .alert("Memka", isPresented: Binding { app.message != nil } set: { if !$0 { app.message = nil } }) {
                Button("OK") {}
            } message: { Text(app.message ?? "") }
        }
        .onChange(of: phase) { _, new in if new == .active { app.becameActive(); VoiceRecorder.shared.becameActive() } }
    }
}
