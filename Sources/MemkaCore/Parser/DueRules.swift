import Foundation

/// Срок из фразы: «завтра», «в пятницу», «через 2 недели», «19.12», «19 декабря»… Время суток не нужно.
enum DueRules {
    struct Match {
        let day: Day
        /// Что убрать из текста (вместе с предлогом).
        let range: Range<String.Index>
    }

    private static let relativeDays = ["сегодня": 0, "завтра": 1, "послезавтра": 2]

    /// Формы дней недели → номер дня в `Calendar` (1 — воскресенье … 7 — суббота).
    private static let weekdays: [String: Int] = {
        let forms: [(Int, [String])] = [
            (2, ["понедельник", "понедельника", "понедельнику"]),
            (3, ["вторник", "вторника", "вторнику"]),
            (4, ["среда", "среду", "среды", "среде"]),
            (5, ["четверг", "четверга", "четвергу"]),
            (6, ["пятница", "пятницу", "пятницы", "пятнице"]),
            (7, ["суббота", "субботу", "субботы", "субботе"]),
            (1, ["воскресенье", "воскресенья", "воскресенью"]),
        ]
        var map: [String: Int] = [:]
        for (n, list) in forms { for f in list { map[f] = n } }
        return map
    }()

    static let months = ["января", "февраля", "марта", "апреля", "мая", "июня",
                         "июля", "августа", "сентября", "октября", "ноября", "декабря"]

    private static let numberWords = ["один": 1, "одну": 1, "одна": 1, "два": 2, "две": 2, "пару": 2, "три": 3, "четыре": 4,
                                      "пять": 5, "шесть": 6, "семь": 7, "восемь": 8, "девять": 9, "десять": 10]
    private static let prepositions: Set<String> = ["в", "во", "к", "ко", "до", "на"]
    private static let nextWords: Set<String> = ["следующий", "следующую", "следующей", "следующего", "следующая"]
    private static let thisWords: Set<String> = ["эту", "этот", "этой", "ближайший", "ближайшую", "ближайшей", "ближайшего"]

    /// Все слова, похожие на срок (дни недели, месяцы) — не имена людей, даже с заглавной.
    static func isDateWord(_ norm: String) -> Bool {
        weekdays[norm] != nil || months.contains(norm) || relativeDays[norm] != nil
    }

    /// Первый по положению срок во фразе.
    static func find(in raw: String, words: [Word], within limit: Range<String.Index>,
                     today: Date, calendar: Calendar) -> Match? {
        let todayDay = Day(today, calendar: calendar)
        var found: [Match] = []
        if let m = numericDate(raw, words: words, limit: limit, today: todayDay) { found.append(m) }
        if let m = wordDate(raw, words: words, limit: limit, today: todayDay) { found.append(m) }
        if let m = relative(raw, words: words, limit: limit, today: today, calendar: calendar) { found.append(m) }
        return found.min { $0.range.lowerBound < $1.range.lowerBound }
    }

    // MARK: Слова: сегодня/завтра, дни недели, «через N …», «на следующей неделе»

    private static func relative(_ raw: String, words: [Word], limit: Range<String.Index>,
                                 today: Date, calendar: Calendar) -> Match? {
        let w = words.filter { limit.contains($0.range.lowerBound) }
        func day(plus days: Int) -> Day { Day(calendar.date(byAdding: .day, value: days, to: today)!, calendar: calendar) }
        let todayWeekday = calendar.component(.weekday, from: today)
        func untilWeekday(_ target: Int) -> Int { (target - todayWeekday + 7) % 7 }

        for i in w.indices {
            let n = w[i].norm
            var start = i
            func withPreposition(_ s: Int) -> Int { s > 0 && prepositions.contains(w[s - 1].norm) ? s - 1 : s }

            if let offset = relativeDays[n] {
                start = withPreposition(i)
                return Match(day: day(plus: offset), range: w[start].range.lowerBound..<w[i].range.upperBound)
            }
            if let target = weekdays[n] {
                var delta = untilWeekday(target)
                if delta == 0 { delta = 7 }   // «в пятницу», сказанное в пятницу, — следующая
                if i > 0, nextWords.contains(w[i - 1].norm) {
                    delta += delta < 7 ? 7 : 0
                    start = i - 1
                } else if i > 0, thisWords.contains(w[i - 1].norm) {
                    start = i - 1
                }
                start = withPreposition(start)
                return Match(day: day(plus: delta), range: w[start].range.lowerBound..<w[i].range.upperBound)
            }
            if n == "через", i + 1 < w.count {
                var j = i + 1
                var count = 1
                if let v = Int(w[j].norm) ?? numberWords[w[j].norm] { count = v; j += 1 }
                guard j < w.count else { continue }
                let unit = w[j].norm
                var target: Date?
                if ["день", "дня", "дней"].contains(unit) {
                    target = calendar.date(byAdding: .day, value: count, to: today)
                } else if ["неделю", "недели", "недель", "неделя"].contains(unit) {
                    target = calendar.date(byAdding: .day, value: 7 * count, to: today)
                } else if ["месяц", "месяца", "месяцев"].contains(unit) {
                    target = calendar.date(byAdding: .month, value: count, to: today)
                }
                if let target {
                    return Match(day: Day(target, calendar: calendar), range: w[i].range.lowerBound..<w[j].range.upperBound)
                }
            }
            if n == "на", i + 2 < w.count, nextWords.contains(w[i + 1].norm), w[i + 2].norm == "неделе" {
                let delta = untilWeekday(2)   // понедельник
                return Match(day: day(plus: delta == 0 ? 7 : delta), range: w[i].range.lowerBound..<w[i + 2].range.upperBound)
            }
            if n == "на", i + 1 < w.count, w[i + 1].norm == "выходных" {
                let delta = todayWeekday == 1 ? 0 : untilWeekday(7)   // в воскресенье — сегодня
                return Match(day: day(plus: delta), range: w[i].range.lowerBound..<w[i + 1].range.upperBound)
            }
        }
        return nil
    }

    // MARK: Даты: 19.12, 19.12.2026, 19 декабря

    private static let numericRegex = try! NSRegularExpression(
        pattern: #"(?<![\d.])(\d{1,2})\.(\d{1,2})(?:\.(\d{4}|\d{2}))?(?![\d]|\.\d)"#)
    private static let wordRegex = try! NSRegularExpression(
        pattern: #"(?<!\d)(\d{1,2})(?:-?го)?\s+(\#(months.joined(separator: "|")))(?:\s+(\d{4}))?(?!\p{L})"#,
        options: [.caseInsensitive])

    private static func numericDate(_ raw: String, words: [Word], limit: Range<String.Index>, today: Day) -> Match? {
        firstMatch(numericRegex, raw, limit: limit, skip: { r in
            // «в 12.05» без года — это время, а не 12 мая.
            guard let i = words.lastIndex(where: { $0.range.upperBound <= r.lowerBound }) else { return false }
            return ["в", "во"].contains(words[i].norm) && raw[r].filter({ $0 == "." }).count == 1
        }) { groups in
            guard let d = Int(groups[1] ?? ""), let m = Int(groups[2] ?? "") else { return nil }
            var y = groups[3].flatMap { Int($0) }
            if let yy = y, yy < 100 { y = 2000 + yy }
            return resolve(day: d, month: m, year: y, today: today)
        }.map { extendWithPreposition($0, raw: raw, words: words) }
    }

    private static func wordDate(_ raw: String, words: [Word], limit: Range<String.Index>, today: Day) -> Match? {
        firstMatch(wordRegex, raw, limit: limit) { groups in
            guard let d = Int(groups[1] ?? ""), let monthName = groups[2],
                  let m = months.firstIndex(of: RussianText.normalize(monthName)) else { return nil }
            return resolve(day: d, month: m + 1, year: groups[3].flatMap { Int($0) }, today: today)
        }.map { extendWithPreposition($0, raw: raw, words: words) }
    }

    /// Без года — ближайшая такая дата не раньше сегодня.
    static func resolve(day d: Int, month m: Int, year: Int?, today: Day) -> Day? {
        if let year { return Day(year: year, month: m, day: d) }
        guard let thisYear = Day(year: today.year, month: m, day: d) else {
            return Day(year: today.year + 1, month: m, day: d)   // 29.02 в невисокосный год
        }
        return thisYear < today ? Day(year: today.year + 1, month: m, day: d) : thisYear
    }

    private static func firstMatch(_ regex: NSRegularExpression, _ raw: String, limit: Range<String.Index>,
                                   skip: (Range<String.Index>) -> Bool = { _ in false },
                                   _ make: ([String?]) -> Day?) -> Match? {
        let ns = NSRange(limit, in: raw)
        for m in regex.matches(in: raw, range: ns) {
            if let r = Range(m.range, in: raw), skip(r) { continue }
            let groups: [String?] = (0..<m.numberOfRanges).map { i in
                Range(m.range(at: i), in: raw).map { String(raw[$0]) }
            }
            if let day = make(groups), let r = Range(m.range, in: raw) { return Match(day: day, range: r) }
        }
        return nil
    }

    private static func extendWithPreposition(_ m: Match, raw: String, words: [Word]) -> Match {
        guard let i = words.lastIndex(where: { $0.range.upperBound <= m.range.lowerBound }),
              prepositions.contains(words[i].norm),
              raw[words[i].range.upperBound..<m.range.lowerBound].allSatisfy(\.isWhitespace) else { return m }
        return Match(day: m.day, range: words[i].range.lowerBound..<m.range.upperBound)
    }
}
