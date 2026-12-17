import Foundation

/// Сроки для всех языков, кроме русского (у него свои правила — `DueRules`). Слова — без диакритики, строчными.
struct DuePatterns: @unchecked Sendable {   // NSRegularExpression потокобезопасен
    struct Words {
        /// Предлоги и указатели перед сроком — убираются вместе с ним.
        var before: String
        /// Выражение → через сколько дней.
        var offsets: [(String, Int)]
        /// То же, но слово остаётся в тексте: «tonight» говорит и о времени.
        var keptOffsets: [(String, Int)] = []
        /// С воскресенья.
        var weekdays: [String]
        /// «Следующая пятница»: слово до дня недели, после него; через неделю или ближайшая.
        var nextBefore: String
        var nextAfter: String = "(?!)"
        var nextSkipsWeek = false
        var months: [String]
        /// «Через N дней»: начало, единицы, числа словами. Можно ли без числа («через тиждень»).
        var inWord: String
        var dayUnit: String, weekUnit: String, monthUnit: String
        var numbers: [String: Int]
        var numberOptional = false
        var nextWeek: String, weekend: String
        /// «19(th) of December»: после числа и перед месяцем.
        var ordinal: String
        var link: String
        var monthFirst = false
        /// 19.12 и 19/12 без года — только после предлога («1.5 l»); иначе — если перед ними не время («о 10.12»).
        var numericNeedsPreposition = true
        var timeWords = "(?!)"
    }

    private enum Rule {
        case day(Int), kept(Int), weekday, after, nextWeek, weekend, date, monthFirst, numeric
        var isMonthFirst: Bool { if case .monthFirst = self { true } else { false } }
    }
    private let rules: [(Rule, NSRegularExpression)]
    private let w: Words
    let dateWords: Set<String>

    init(_ w: Words) {
        self.w = w
        func regex(_ body: String) -> NSRegularExpression {
            try! NSRegularExpression(pattern: #"(?<![\p{L}\d'])(?:"# + body + #")(?![\p{L}\d])"#)
        }
        let before = #"((?:(?:"# + w.before + #")\s+){0,3})"#
        let month = "(" + w.months.map { "(?:\($0))" }.joined(separator: "|") + ")"
        let year = #"(?:,?\s+(?:"# + w.link + #")?(\d{4}))?"#
        var rules: [(Rule, NSRegularExpression)] = w.offsets.map { (.day($0.1), regex(before + "(?:" + $0.0 + ")")) }
        rules += w.keptOffsets.map { (.kept($0.1), regex("(?:" + $0.0 + ")")) }
        rules.append((.weekday, regex(before + "((?:" + w.nextBefore + #")\s+)?("# + w.weekdays.map { "(?:\($0))" }.joined(separator: "|") + ")"
            + #"(\s+(?:"# + w.nextAfter + "))?")))
        let number = #"(\d{1,3}|"# + w.numbers.keys.sorted { $0.count > $1.count }.joined(separator: "|") + #")\s+"#
        rules.append((.after, regex("(?:" + w.inWord + #")\s+(?:"# + number + ")" + (w.numberOptional ? "?" : "")
            + "(?:(" + w.dayUnit + ")|(" + w.weekUnit + ")|(" + w.monthUnit + "))")))
        rules.append((.nextWeek, regex(before + "(?:" + w.nextWeek + ")")))
        rules.append((.weekend, regex("(?:" + w.weekend + ")")))
        rules.append((.date, regex(before + #"(\d{1,2})(?:"# + w.ordinal + #")?\s+(?:"# + w.link + ")?" + month + year)))
        if w.monthFirst { rules.append((.monthFirst, regex(before + month + #"\s+(\d{1,2})(?:"# + w.ordinal + ")?" + year))) }
        rules.append((.numeric, regex(before + #"(?<![\d./])(\d{1,2})[./](\d{1,2})(?:[./](\d{4}|\d{2}))?\.?(?![./]?\d)"#)))
        self.rules = rules
        let single = (w.offsets.map(\.0) + w.weekdays + w.months).flatMap { $0.split(separator: "|").map(String.init) }
        dateWords = Set(single.filter { $0.allSatisfy { $0.isLetter || $0 == "'" || $0 == "-" } })
    }

    func find(in raw: String, within limit: Range<String.Index>, today: Date, calendar: Calendar) -> DueRules.Match? {
        let text = RussianText.normalize(raw)
        // Позиции переносим по счёту символов: замены — один к одному.
        guard text.count == raw.count else { return nil }
        let end = raw.distance(from: raw.startIndex, to: limit.upperBound)
        let area = text.startIndex..<text.index(text.startIndex, offsetBy: end)
        let todayDay = Day(today, calendar: calendar)
        let weekdayNow = calendar.component(.weekday, from: today)
        func plus(_ days: Int) -> Day { Day(calendar.date(byAdding: .day, value: days, to: today)!, calendar: calendar) }
        func until(_ weekday: Int) -> Int { let d = (weekday - weekdayNow + 7) % 7; return d == 0 ? 7 : d }

        var best: (range: Range<String.Index>, day: Day, kept: Bool)?
        for (rule, regex) in rules {
            for m in regex.matches(in: text, range: NSRange(area, in: text)) {
                guard let range = Range(m.range, in: text) else { continue }
                func group(_ i: Int) -> String? {
                    i < m.numberOfRanges ? Range(m.range(at: i), in: text).map { String(text[$0]) } : nil
                }
                var day: Day?
                var kept = false
                switch rule {
                case .day(let n): day = plus(n)
                case .kept(let n): (day, kept) = (plus(n), true)
                case .weekday:
                    guard let name = group(3), let i = Self.index(of: name, in: w.weekdays) else { continue }
                    let delta = until(i + 1)
                    let next = group(2) != nil || group(4) != nil
                    day = plus(delta + (next && w.nextSkipsWeek && delta < 7 ? 7 : 0))
                case .after:
                    let n = group(1).flatMap { Int($0) ?? w.numbers[$0] } ?? 1
                    let unit: Calendar.Component = group(4) != nil ? .month : .day
                    day = calendar.date(byAdding: unit, value: group(3) != nil ? n * 7 : n, to: today).map { Day($0, calendar: calendar) }
                case .nextWeek: day = plus(until(2))
                case .weekend: day = plus(weekdayNow == 1 ? 0 : until(7) % 7)
                case .date, .monthFirst:
                    let (d, name) = rule.isMonthFirst ? (group(3), group(2)) : (group(2), group(3))
                    guard let d = d.flatMap({ Int($0) }), let name, let i = Self.index(of: name, in: w.months) else { continue }
                    day = DueRules.resolve(day: d, month: i + 1, year: group(4).flatMap { Int($0) }, today: todayDay)
                case .numeric:
                    guard let d = group(2).flatMap({ Int($0) }), let mo = group(3).flatMap({ Int($0) }) else { continue }
                    var y = group(4).flatMap { Int($0) }
                    if y == nil {
                        if w.numericNeedsPreposition, (group(1) ?? "").isEmpty { continue }
                        let head = text[..<range.lowerBound].split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
                        if head.range(of: "^(?:" + w.timeWords + ")$", options: .regularExpression) != nil { continue }
                    }
                    if let yy = y, yy < 100 { y = 2000 + yy }
                    day = DueRules.resolve(day: d, month: mo, year: y, today: todayDay)
                }
                guard let day else { continue }
                // Раньше по фразе, а при равном начале — длиннее («venerdì prossimo»).
                if let b = best, b.range.lowerBound < range.lowerBound
                    || (b.range.lowerBound == range.lowerBound && b.range.upperBound >= range.upperBound) { break }
                best = (range, day, kept)
                break
            }
        }
        guard let best else { return nil }
        func original(_ i: String.Index) -> String.Index { raw.index(raw.startIndex, offsetBy: text.distance(from: text.startIndex, to: i)) }
        let range = original(best.range.lowerBound)..<original(best.range.upperBound)
        return .init(day: best.day, range: best.kept ? range.lowerBound..<range.lowerBound : range)
    }

    private static func index(of s: String, in list: [String]) -> Int? {
        // Условия «что стоит перед словом» проверены в самой фразе, а здесь слово уже отдельно.
        list.firstIndex {
            let plain = $0.replacingOccurrences(of: #"\(\?<[=!][^)]*\)"#, with: "", options: .regularExpression)
            return s.range(of: "^(?:" + plain + ")$", options: .regularExpression) != nil
        }
    }
}
