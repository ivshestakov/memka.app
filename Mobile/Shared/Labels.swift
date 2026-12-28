import Foundation
import MemkaCore

extension Day {
    /// «сегодня», «вчера» или дата; год — если не этот.
    func label(today: Day, locale: Locale) -> String {
        if let s = dueLabel(today: today) { return s }
        guard let date else { return description }
        let style = Date.FormatStyle(locale: locale).weekday(.abbreviated).day().month(.abbreviated)
        return date.formatted(year == today.year ? style : style.year())
    }
}
