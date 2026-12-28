import MemkaCore
import SwiftUI
import WidgetKit

@main struct MemkaWidgets: WidgetBundle {
    init() { Language.current = SharedData.language() }

    var body: some Widget {
        VoiceControl()
        VoiceButtonWidget()
        TodayWidget()
        VoiceCard()
    }
}

/// Главная кнопка: внизу экрана блокировки, в Пункте управления или на кнопке действия. Работает без разблокировки.
struct VoiceControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.panic-kit.memka.voice") {
            ControlWidgetButton(action: VoiceNoteIntent()) { Label("Voice Note", systemImage: "mic.fill") }
        }
        .displayName("Voice Note")
        .description("Say what to remember. Memka works out who it is about and when.")
    }
}

/// Кружок под часами. iOS выполнит нажатие, только когда узнает владельца, — поэтому главный способ всё же `VoiceControl`.
struct VoiceButtonWidget: Widget {
    struct Entry: TimelineEntry { let date: Date }
    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Entry { Entry(date: .now) }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
            completion(Timeline(entries: [Entry(date: .now)], policy: .never))
        }
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "voice", provider: Provider()) { _ in
            Button(intent: VoiceNoteIntent()) {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "mic.fill").font(.title2)
                }
            }
            .buttonStyle(.plain)
            .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Voice Note")
        .description("Say what to remember. Memka works out who it is about and when.")
        .supportedFamilies([.accessoryCircular])
    }
}
