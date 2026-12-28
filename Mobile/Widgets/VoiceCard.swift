import ActivityKit
import AppIntents
import MemkaCore
import SwiftUI
import WidgetKit

/// Карточка записи на экране блокировки и в Dynamic Island.
struct VoiceCard: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: VoiceActivity.self) { context in
            VoiceCardView(state: context.state).padding(16)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { VoiceCardView(state: context.state) }
            } compactLeading: {
                Image(systemName: context.state.icon).foregroundStyle(context.state.tint)
            } compactTrailing: {
                if case .listening = context.state { Image(systemName: "waveform").foregroundStyle(.red) }
            } minimal: {
                Image(systemName: context.state.icon).foregroundStyle(context.state.tint)
            }
        }
    }
}

private extension VoiceActivity.ContentState {
    var icon: String {
        switch self {
        case .listening, .saving: "mic.fill"
        case .saved: "checkmark.circle.fill"
        case .nothingHeard: "mic.slash"
        case .later: "clock"
        case .failed: "exclamationmark.triangle.fill"
        }
    }
    var tint: Color {
        switch self {
        case .listening: .red
        case .saving, .nothingHeard, .later: .secondary
        case .saved: .green
        case .failed: .orange
        }
    }
}

private struct VoiceCardView: View {
    let state: VoiceActivity.ContentState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: state.icon).font(.title2).foregroundStyle(state.tint)
            VStack(alignment: .leading, spacing: 2) {
                if let title { Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Text(text).font(.body).lineLimit(3)
            }
            Spacer(minLength: 0)
            switch state {
            case .listening:
                button("xmark", L("Отмена"), .secondary, CancelVoiceIntent())
                button("checkmark", L("Готово"), .green, VoiceNoteIntent())
            case .saved(let note, _, _, _):
                button("arrow.uturn.backward", L("Отменить"), .secondary, NoteActionIntent(note: note, delete: true))
            default:
                EmptyView()
            }
        }
    }

    private func button(_ icon: String, _ label: String, _ tint: Color, _ intent: some LiveActivityIntent) -> some View {
        Button(intent: intent) { Image(systemName: icon).font(.body.weight(.semibold)).frame(width: 26, height: 26) }
            .buttonBorderShape(.circle).tint(tint).accessibilityLabel(label)
    }

    private var title: String? {
        switch state {
        case .listening(let s): s.isEmpty ? nil : L("Слушаю…")
        case .saved(_, let owner, _, let due): [owner, due].compactMap { $0 }.joined(separator: " · ")
        default: nil
        }
    }
    private var text: String {
        switch state {
        case .listening(let s): s.isEmpty ? L("Слушаю…") : s
        case .saving(let s): s.isEmpty ? L("Записываю…") : s
        case .saved(_, _, let text, _): text
        case .nothingHeard: L("Ничего не услышал")
        case .later: L("Речь сохранена. Распознаю, когда откроете Memka.")
        case .failed(let error): error
        }
    }
}
