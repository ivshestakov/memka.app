import MemkaCore
import SwiftUI

/// Статус под делом: плашка цвета акцента, чтобы не путать с серым комментарием.
struct StatusBadge: View {
    let headline: Note.Headline
    let isDone: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: isDone ? "checkmark" : "flag.fill").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isDone ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentColor))
                .accessibilityLabel(L("Статус"))
            Text(headline.text).font(.system(size: 13, weight: .semibold)).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if let date = headline.date { Text(date).font(.caption).foregroundStyle(.secondary).fixedSize() }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(isDone ? Color.primary.opacity(0.06) : Color.accentColor.opacity(0.14)))
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
