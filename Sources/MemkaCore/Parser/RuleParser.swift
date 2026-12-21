import Foundation

/// Разбор без моделей: `@`, известные люди по формам слова, новые — по сигнальным словам;
/// «потому что…» — в комментарий; срок — по `DueRules`.
public final class RuleParser: NoteParser {
    /// Увеличивать, когда меняются правила выбора человека: по ней в данных видно, кто ошибся.
    public static let version = 4

    /// Язык фраз; nil — определять по каждой фразе.
    public var language: Language?

    /// Языки, для которых есть данные macOS; по умолчанию — все (`LanguageData`).
    public var taggedLanguages: Set<Language> {
        get { lemmatizer.languages }
        set { lemmatizer.languages = newValue }
    }

    private let lemmatizer = Lemmatizer()
    private let calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// Прогрев NLTagger: первый вызов грузит языковые данные.
    public func warmUp() { _ = lemmatizer.tags(in: "Напомнить Маше", .ru) }

    /// «я», «мне» после `@` или в поле выбора человека — группа «Я», а не новый человек.
    public static func isMe(_ s: String) -> Bool { meWords.contains(RussianText.normalize(s)) }
    private static let meWords: Set<String> = ["я", "мне", "меня", "себе", "мені", "me", "io", "yo", "eu", "ich", "mich", "mir", "moi"]

    // MARK: Разбор

    public func parse(_ raw: String, people: [Person], today: Date) -> ParsedNote {
        let g = grammar(for: raw)
        let words = Tokenizer.words(in: raw, tags: lemmatizer.tags(in: raw, g.language), language: g.language)
        var base: [Range<String.Index>] = []

        // «Потому что…» — в комментарий вместе с маркером. Остальное ищем только до него.
        var main = raw.startIndex..<raw.endIndex
        var comment: String?
        if let m = g.reasonRegex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let r = Range(m.range, in: raw),
           !words.contains(where: { $0.range.upperBound <= r.lowerBound && g.asksWhy.contains($0.lemma) }) {
            let tail = TextCleanup.tidy(String(raw[r.upperBound...]))
            if !tail.isEmpty {
                let whole = TextCleanup.tidy(String(raw[r.lowerBound...]))
                comment = whole.prefix(1).lowercased() + whole.dropFirst()
                main = raw.startIndex..<r.lowerBound
                base.append(r.lowerBound..<raw.endIndex)
            }
        }
        let mainWords = words.filter { main.contains($0.range.lowerBound) }

        // Срок.
        let due = g.findDue(in: raw, words: mainWords, within: main, today: today, calendar: calendar)
        if let due { base.append(due.range) }
        func isDue(_ w: Word) -> Bool { due.map { $0.range.overlaps(w.range) } ?? false }

        // «Напомни мне (что)…» в начале.
        if let prefix = g.reminderPrefix(raw, words: mainWords) { base.append(prefix) }

        // Знак @ убираем всегда; имя после него — только если выбран этот человек.
        for w in mainWords where w.afterAt { base.append(raw.index(before: w.range.lowerBound)..<w.range.lowerBound) }
        // `@я` — не имя, а указание «это мне»: убираем целиком.
        let me = mainWords.filter { $0.afterAt && Self.isMe($0.norm) }
        base += me.map(\.range)

        let candidates = findPeople(mainWords, raw: raw, people: people, g: g, excluded: isDue)
        var guess: ParseGuess?
        if !mainWords.contains(where: \.afterAt) {
            let name: String? = switch candidates.first?.kind {
            case .known(let id)?: people.first { $0.id == id }?.name
            case .new(let name)?: name
            case nil: nil
            }
            guess = ParseGuess(parser: Self.version, person: name)
        }
        return ParsedNote(rawText: raw, candidates: candidates, explicitMe: !me.isEmpty, guess: guess, comment: comment, due: due?.day, baseRemoval: base)
    }

    // MARK: Люди

    private struct Hit {
        let kind: PersonCandidate.Kind
        let start: Int
        /// Сколько слов убрать из текста: имя и фамилия, даже если человек известен только по имени.
        var length: Int
        let score: Int
        let explicit: Bool
        let signalled: Bool
        /// Фраза начинается с человека: «Донец буклет», «Ане позвонить» — он и главный.
        var leading = false
    }

    /// Варианты написания человека: полное имя, каждое слово имени отдельно, псевдонимы.
    private struct Entry { let personId: UUID; let words: [String]; let score: Int }

    private func entries(_ people: [Person]) -> [Entry] {
        people.filter { $0.archivedAt == nil }.flatMap { p -> [Entry] in
            func split(_ s: String) -> [String] { RussianText.normalize(s).split(whereSeparator: \.isWhitespace).map(String.init) }
            let name = split(p.name)
            var list = [Entry(personId: p.id, words: name, score: name.count * 2)]
            if name.count > 1 { list += name.map { Entry(personId: p.id, words: [$0], score: 1) } }
            list += p.aliases.map(split).filter { !$0.isEmpty }.map { Entry(personId: p.id, words: $0, score: $0.count * 2) }
            return list
        }
    }

    private static func matches(_ w: Word, _ nameWord: String) -> Bool {
        // Короткие имена («Ян», «Ли»): строчное слово — только точно, иначе догадки по окончаниям
        // дают слишком много совпадений с обычными словами; с заглавной — и склонения («Яну»).
        nameWord.count < 3 && !w.isCapitalized ? w.norm == nameWord : sameName(w, nameWord)
    }

    /// Та же форма имени — или то же имя в другой записи: «Masha» и «Маша», «Донець» и «Донец».
    private static func sameName(_ w: Word, _ nameWord: String) -> Bool {
        if w.forms.contains(nameWord) { return true }
        if w.isLatin { return RussianText.isCyrillic(nameWord) && RussianText.latinSpellings(nameWord).contains { w.forms.contains($0) } }
        guard w.forms.count < 40, w.isUkrainian || RussianText.hasUkrainianLetters(nameWord) else { return false }
        let wanted = RussianText.foldUkrainian(nameWord)
        return w.forms.contains { RussianText.foldUkrainian($0) == wanted }
    }

    private func findPeople(_ words: [Word], raw: String, people: [Person], g: any Grammar, excluded: (Word) -> Bool) -> [PersonCandidate] {
        let entries = entries(people)

        func isSignal(_ w: Word) -> Bool {
            g.personPrepositions.contains(w.norm) || g.personVerbs.contains(w.lemma) || (g.beforeName.contains(w.norm) && w.norm.count > 2)
        }
        /// Сигнальное слово прямо перед словом или через одно строчное («позвонить завтра Донцу»).
        func signalled(_ i: Int) -> Bool {
            if i >= 1, isSignal(words[i - 1]) { return true }
            if i >= 2, isSignal(words[i - 2]), !words[i - 1].isCapitalized,
               !g.blockingPrepositions.contains(words[i - 1].norm) { return true }
            return false
        }
        func knownHits(at i: Int, afterName: Bool = false) -> [Hit] {
            var best: [Hit] = []
            for e in entries where i + e.words.count <= words.count {
                let span = words[i..<(i + e.words.count)]
                guard zip(span, e.words).allSatisfy({ Self.matches($0, $1) }), !span.contains(where: excluded) else { continue }
                // Строчное слово — человек, только если перед ним сигнал: «позвонить пете», но не «прочитать роман».
                // Сразу после имени — фамилия, даже строчная: «у Димы загорского».
                // Слово, которого нет в словаре («буклет горобец»), с обычным не спутать — узнаём и так.
                guard words[i].isCapitalized || words[i].afterAt || signalled(i) || words[i].isUnknown || (afterName && words[i].lemmaIsProper) else { continue }
                let hit = Hit(kind: .known(e.personId), start: i, length: e.words.count, score: e.score,
                              explicit: words[i].afterAt, signalled: signalled(i))
                if let top = best.first, top.score > hit.score { continue }
                if let top = best.first, top.score < hit.score { best.removeAll() }
                if !best.contains(where: { $0.kind == hit.kind }) { best.append(hit) }
            }
            return best
        }

        var hits: [Hit] = []
        var i = 0
        while i < words.count {
            let w = words[i]
            var known = knownHits(at: i)
            if !known.isEmpty {
                // Известен только по имени, а во фразе есть фамилия: «у Димы Загорского».
                if !w.afterAt, known.allSatisfy({ $0.length == 1 && $0.start == i }), let first = g.firstName(w),
                   let surname = surname(after: i, words, raw: raw, entries: entries, g: g, excluded: excluded) {
                    // У известного уже другая фамилия — скорее новый человек; иначе, скорее всего, он и есть.
                    let otherSurname = known.allSatisfy { $0.score == 1 }
                    known = known.map { var h = $0; h.length = 2; return h }
                    hits.append(Hit(kind: .new(first + " " + surname), start: i, length: 2, score: otherSurname ? 3 : 0,
                                    explicit: false, signalled: signalled(i)))
                }
                hits += known
                i += known.map(\.length).max()!
                continue
            }
            let looksLikeName = w.isCapitalized && !w.isNumber && !excluded(w)
                && !g.notNames.contains(w.norm) && !g.notNames.contains(w.lemma) && !g.isDateWord(w.norm)
            if w.afterAt, Self.isMe(w.norm) { i += 1; continue }
            if w.afterAt, !w.isNumber {
                // @Имя [Фамилия] — неизвестный человек, имя как написано.
                var length = 1
                if i + 1 < words.count, words[i + 1].isCapitalized, !words[i + 1].atSentenceStart,
                   raw[w.range.upperBound..<words[i + 1].range.lowerBound].allSatisfy({ $0 == " " }) { length = 2 }
                let name = words[i..<(i + length)].map { $0.text.prefix(1).uppercased() + $0.text.dropFirst() }.joined(separator: " ")
                hits.append(Hit(kind: .new(name), start: i, length: length, score: 0, explicit: true, signalled: true))
                i += length
                continue
            }
            let hasSignal = signalled(i)
            let dictionaryName = excluded(w) ? nil : looksLikeName
                ? (hasSignal ? g.firstName(w) : g.firstNameWithoutSignal(w))
                : (hasSignal && !w.isCapitalized ? g.firstNameLowercase(w) : nil)
            if let first = dictionaryName {
                // «Дима Загорский», а известен просто «Загорский» — это он.
                if i + 1 < words.count, g.firstName(words[i + 1]) == nil,
                   raw[w.range.upperBound..<words[i + 1].range.lowerBound].allSatisfy({ $0 == " " }) {
                    let bySurname = knownHits(at: i + 1, afterName: true).filter { $0.length == 1 }
                    if !bySurname.isEmpty {
                        hits += bySurname.map {
                            Hit(kind: $0.kind, start: i, length: 2, score: $0.score, explicit: false, signalled: hasSignal)
                        }
                        i += 2
                        continue
                    }
                }
                let last = surname(after: i, words, raw: raw, entries: entries, g: g, excluded: excluded)
                let length = last == nil ? 1 : 2
                hits.append(Hit(kind: .new([first, last].compactMap { $0 }.joined(separator: " ")), start: i, length: length,
                                score: 0, explicit: false, signalled: hasSignal))
                i += length
                continue
            }
            if i == 0, looksLikeName, let name = g.leadingSurname(w) {
                hits.append(Hit(kind: .new(name), start: 0, length: 1, score: 0, explicit: false, signalled: false))
                i += 1
                continue
            }
            if looksLikeName, !w.atSentenceStart, hasSignal, g.mayBeName(w) {
                hits.append(Hit(kind: .new(g.nominative(w)), start: i, length: 1, score: 0, explicit: false, signalled: true))
            }
            i += 1
        }

        // С человека фраза начинается, и дальше не «сказал/просил».
        for k in hits.indices where hits[k].start == 0 && words[0].isCapitalized {
            let next = hits[k].length
            hits[k].leading = next >= words.count || !g.speechVerbs.contains(words[next].lemma)
        }
        // Порядок: явные @ → начало фразы → после сигнального слова → остальные; внутри — по положению, потом по силе совпадения.
        let ordered = hits.sorted {
            if $0.explicit != $1.explicit { return $0.explicit }
            if $0.leading != $1.leading { return $0.leading }
            if $0.signalled != $1.signalled { return $0.signalled }
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.score > $1.score
        }
        let knownCount = Set(hits.compactMap { if case .known(let id) = $0.kind { id } else { nil } }).count
        var seen: Set<PersonCandidate.Kind> = []
        return ordered.compactMap { hit in
            guard seen.insert(hit.kind).inserted else { return nil }
            let confidence: Confidence
            switch hit.kind {
            case .known: confidence = hit.explicit || hit.signalled || knownCount == 1 ? .high : .medium
            case .new: confidence = hit.explicit ? .high : .low
            }
            return PersonCandidate(kind: hit.kind, confidence: confidence, removal: [removalRange(hit, words, g)])
        }
    }

    /// Имя (и @ перед ним) вместе с предлогом перед ним: «у Маши», «для Сони».
    private func removalRange(_ hit: Hit, _ words: [Word], _ g: any Grammar) -> Range<String.Index> {
        var k = hit.start
        while k > 0, g.beforeName.contains(words[k - 1].norm) { k -= 1 }
        // «Спросить про Машу»: без имени остался бы обрывок «спросить про».
        if k > 0, g.blockingPrepositions.contains(words[k - 1].norm), !g.conjunctions.contains(words[k - 1].norm) {
            return words[k].range.lowerBound..<words[k].range.lowerBound
        }
        if k > 0, g.personPrepositions.contains(words[k - 1].norm) { k -= 1 }
        return words[k].range.lowerBound..<words[hit.start + hit.length - 1].range.upperBound
    }

    /// Фамилия или отчество сразу после имени (через пробел), в именительном падеже.
    private func surname(after i: Int, _ words: [Word], raw: String, entries: [Entry], g: any Grammar, excluded: (Word) -> Bool) -> String? {
        guard i + 1 < words.count else { return nil }
        let w = words[i + 1]
        guard raw[words[i].range.upperBound..<w.range.lowerBound].allSatisfy({ $0 == " " }),
              w.norm.count >= 3, !w.isNumber, !excluded(w), !g.isDateWord(w.norm), !g.notNames.contains(w.norm),
              !g.personVerbs.contains(w.lemma),
              !entries.contains(where: { $0.words.count == 1 && Self.matches(w, $0.words[0]) && $0.score > 1 }) else { return nil }
        return g.surname(w, after: words[i])
    }

    // MARK: Слово назвали человеком

    public func person(fromWord word: String, in text: String, people: [Person]) -> PersonCandidate.Kind? {
        let wanted = RussianText.normalize(word)
        let g = grammar(for: text)
        guard let w = Tokenizer.words(in: text, tags: lemmatizer.tags(in: text, g.language), language: g.language)
            .first(where: { $0.norm == wanted }) else { return nil }
        let known = entries(people).filter { $0.words.count == 1 && Self.sameName(w, $0.words[0]) }
        if let best = known.max(by: { $0.score < $1.score }) { return .known(best.personId) }
        if !RussianNames.ambiguousForms.contains(w.norm), let name = g.firstName(w) { return .new(name) }
        // Женские фамилии лемматизатор сводит к мужским («Козлова» → «Козлов») — оставляем как написано.
        if g.language == .ru, w.lemmaIsProper, w.norm.range(of: "(ова|ева|ина|ая)$", options: .regularExpression) != nil {
            return .new(w.text.prefix(1).uppercased() + w.text.dropFirst())
        }
        return .new(g.nominative(w))
    }

    private func grammar(for text: String) -> any Grammar {
        Grammars.of(language ?? LanguageDetector.detect(text, preferred: Language.current))
    }

    // MARK: Автодополнение @

    /// Люди, чьё имя или псевдоним начинается с `prefix` (без учёта регистра); пустой префикс — все.
    public static func completions(for prefix: String, people: [Person], limit: Int = 5) -> [Person] {
        let p = RussianText.normalize(prefix)
        return people.filter { person in
            person.archivedAt == nil && ([person.name] + person.aliases).contains { RussianText.normalize($0).hasPrefix(p) }
        }
        .prefix(limit).map { $0 }
    }
}
