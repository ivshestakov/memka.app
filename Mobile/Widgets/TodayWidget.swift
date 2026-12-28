import MemkaCore
import SwiftUI
import WidgetKit

/// Дела на сегодня и просроченные: отметить можно прямо здесь, рядом — кнопка голосовой заметки.
struct TodayWidget: Widget {
    struct Item: Identifiable { let id: UUID, text: String, owner: String, late: String? }
    struct Entry: TimelineEntry { let date: Date, items: [Item] }

    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Entry { Entry(date: .now, items: []) }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Self.entry(at: .now)) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
            // Наступил новый день — у списка свои сроки, даже если приложение не открывали.
            let calendar = Calendar.current
            let days = (1...3).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: .now)) }
            completion(Timeline(entries: [Self.entry(at: .now)] + days.map(Self.entry), policy: .atEnd))
        }

        static func entry(at date: Date) -> Entry {
            Language.current = SharedData.language()
            guard let data = NoteStore.peek(SharedData.directory) else { return Entry(date: date, items: []) }
            let names = Dictionary(data.people.map { ($0.id, $0.name) }) { a, _ in a }
            let today = Day(date)
            return Entry(date: date, items: DashboardModel.dueNotes(people: data.people, notes: data.notes, today: today).map { n in
                Item(id: n.id, text: n.text, owner: n.personIds.compactMap { names[$0] }.joined(separator: ", "),
                     late: n.due.flatMap { $0 < today ? $0.dueLabel(today: today) : nil })
            })
        }
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Provider()) { TodayWidgetView(entry: $0) }
            .configurationDisplayName("Today")
            .description("What is due today and overdue.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

private struct TodayWidgetView: View {
    let entry: TodayWidget.Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(entry.items.first.map { line($0) } ?? L("На сегодня дел нет"))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                if entry.items.isEmpty { Text(L("На сегодня дел нет")) }
                ForEach(entry.items.prefix(entry.items.count > 3 ? 2 : 3)) { Text(line($0)).lineLimit(1) }
                if entry.items.count > 3 { Text("+\(entry.items.count - 2)").foregroundStyle(.secondary) }
            }
            .font(.footnote).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(.clear, for: .widget)
        default:
            board.containerBackground(.background, for: .widget)
        }
    }

    private func line(_ i: TodayWidget.Item) -> String { i.owner.isEmpty ? i.text : "\(i.owner): \(i.text)" }
    private var rows: Int { family == .systemLarge ? 7 : family == .systemMedium ? 3 : 2 }

    private var board: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L("Сегодня")).font(.headline)
                if entry.items.count > rows { Text("\(entry.items.count)").foregroundStyle(.secondary) }
                Spacer()
                Button(intent: VoiceNoteIntent()) {
                    Image(systemName: "mic.fill").font(.body.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(Circle().fill(Color.accentColor))
                }
                .buttonStyle(.plain).accessibilityLabel(L("Записать заметку"))
            }
            if entry.items.isEmpty { Text(L("На сегодня дел нет")).font(.subheadline).foregroundStyle(.secondary) }
            ForEach(entry.items.prefix(rows)) { item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Button(intent: NoteActionIntent(note: item.id)) { Image(systemName: "circle").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel(L("Отметить сделанным"))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.text).font(.subheadline).lineLimit(family == .systemSmall ? 1 : 2)
                        Text([item.owner, item.late ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption2).foregroundStyle(item.late == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red)).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}
