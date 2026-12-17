import Foundation

/// Английский, итальянский, испанский, португальский, немецкий, французский. Имена не склоняются,
/// новых людей узнаём по `NLTagger` (тип имени, лемма с заглавной) и списку имён.
struct WesternGrammar: Grammar {
    let lexicon: WesternLexicon
    init(_ lexicon: WesternLexicon) { self.lexicon = lexicon }

    var language: Language { lexicon.language }
    var personPrepositions: Set<String> { lexicon.personPrepositions }
    var beforeName: Set<String> { lexicon.beforeName }
    var personVerbs: Set<String> { lexicon.personVerbs }
    var blockingPrepositions: Set<String> { lexicon.blocking }
    var conjunctions: Set<String> { lexicon.conjunctions }
    var speechVerbs: Set<String> { lexicon.speechVerbs }
    var notNames: Set<String> { lexicon.notNames }
    var asksWhy: Set<String> { lexicon.asksWhy }
    var reasonRegex: NSRegularExpression { lexicon.reason }

    func isDateWord(_ norm: String) -> Bool { lexicon.due.dateWords.contains(norm) }
    func reminderPrefix(_ raw: String, words: [Word]) -> Range<String.Index>? { Self.prefix(lexicon.reminder, raw) }
    func findDue(in raw: String, words: [Word], within limit: Range<String.Index>, today: Date, calendar: Calendar) -> DueRules.Match? {
        lexicon.due.find(in: raw, within: limit, today: today, calendar: calendar)
    }

    /// Совпадение в начале фразы, если после него что-то осталось.
    static func prefix(_ regex: NSRegularExpression, _ raw: String) -> Range<String.Index>? {
        guard let m = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)), let r = Range(m.range, in: raw),
              raw[r.upperBound...].contains(where: \.isLetter) else { return nil }
        return r
    }

    /// «Mike's» → «mike», «Annas» → «anna».
    static func withoutPossessive(_ norm: String, _ language: Language) -> String? {
        if language == .en, norm.hasSuffix("'s") { return String(norm.dropLast(2)) }
        if language == .en, norm.hasSuffix("s'") { return String(norm.dropLast()) }
        if language == .de, norm.hasSuffix("s"), norm.count > 3 { return String(norm.dropLast()) }
        return nil
    }

    // MARK: Имена

    private static let names: [String: String] = {
        let list = """
        Adam Alan Albert Alberto Alejandra Alejandro Alessandra Alessandro Alessia Alex Alexander Alexandra Alexandre Alice Alicia Amanda Amelia Amélie Ana André \
        Andrea Andreas Andrew Angela Anita Anke Anna Anne Annette Anthony Antoine Antonella Antonio António Arthur Aurélie Barbara Beatrice Beatriz Ben \
        Benjamin Bernd Birgit Brian Bruno Camila Camille Carla Carlo Carlos Carmen Carolina Caroline Catarina Catherine Cécile Céline Charles Charlotte Chiara \
        Chloé Chris Christian Christina Christine Christoph Christophe Christopher Claire Clara Claudia Claudio Clément Cristina Daniel Daniela Daniele \
        David Davide Deborah Diana Diego Dieter Dominique Duarte Edoardo Eduardo Elena Elisa Elisabetta Elizabeth Emily Emma Émilie Enrico Eric Eva Fabian Fabio \
        Federica Federico Felix Fernanda Fernando Filipa Filipe Francesca Francesco Francisco François Françoise Frank Franz Fritz Gabriel Gabriela Gabriele \
        George Georg Gianluca Gianni Giorgia Giorgio Giovanna Giovanni Giulia Giulio Giuseppe Gonçalo Guillaume Günter Hannah Hans Harry Heike Heinz Helen Helena \
        Henri Henry Hugo Ian Ignacio Inês Ingrid Irene Isabel Isabella Isabelle Jack Jacques James Jan Jane Javier Jean Jennifer Jens Jérôme Jessica Jim Joana João Joe \
        Johann Johannes John Jonas Jonathan Jorge José Josef Joseph Juan Julia Julian Julie Julien Jürgen Karen Karin Karl Kate Katharina Katie Kevin Klaus Kristina \
        Lars Laura Laurent Léa Lena Leon Leonor Lisa Lorenzo Louis Louise Luca Lucas Lucia Lucía Luis Luís Luisa Lukas Madalena Manon Manuel Marcel Marco Marcos Margaret \
        Margarida Maria María Marie Marina Mario Mário Mark Markus Marta Martin Martina Mary Mathieu Matteo Matthew Matthias Max Melanie Michael Michaela Michel Michele \
        Miguel Mike Monica Monika Monique Natalia Natalie Nathalie Nicholas Nick Nico Nicola Nicolas Nina Nuno Oliver Olivia Olivier Pablo Paola Paolo Pascal Patricia Patrick \
        Paul Paula Paulo Pedro Peter Petra Philipp Philippe Pierre Pietro Rachel Rafael Ralf Raquel Rebecca Ricardo Riccardo Richard Robert Roberta Roberto Rodrigo Roger Rui \
        Sabine Salvatore Sam Samuel Sandra Sara Sarah Sébastien Sebastian Sergio Silvia Simon Simone Sofia Sofía Sophia Sophie Stefan Stefania Stefano Stefanie Stephanie \
        Stéphane Stephen Steve Steven Susan Susana Susanne Sven Teresa Thierry Thomas Tiago Tim Tom Tobias Uwe Valentina Valeria Valérie Vanessa Vera Vincent Vincenzo \
        Virginie Walter Wolfgang Yves Zoe Masha Sasha Ivan Oksana Olga Igor Dmitry Andriy Andrii Taras Oleg Natasha Svetlana Yulia Katya Sergey Serhii Anton Artem
        """
        return Dictionary(list.split(whereSeparator: \.isWhitespace).map { (RussianText.normalize(String($0)), String($0)) }, uniquingKeysWith: { a, _ in a })
    }()
    /// Совпадают с обычными словами: без сигнала — только если так решила система.
    private static let ambiguous: Set<String> = ["mark", "frank", "max", "pierre", "jean", "marina", "sole", "franc", "jan", "marco", "joe", "jack", "jens", "walter", "ana", "anne"]
    private static let places: Set<String> = [
        "london", "paris", "rome", "roma", "berlin", "munich", "munchen", "milan", "milano", "madrid", "barcelona", "lisbon", "lisboa", "porto", "kyiv", "kiev", "moscow",
        "new", "york", "europe", "europa", "italy", "italia", "spain", "espana", "portugal", "france", "germany", "deutschland", "ukraine", "russia", "america", "england",
        "tesla", "google", "apple", "amazon", "netflix", "spotify", "microsoft", "facebook", "meta", "zoom", "slack", "telegram", "whatsapp", "uber", "airbnb", "ikea",
        "christmas", "easter", "natale", "pasqua", "navidad", "natal", "pascoa", "weihnachten", "ostern", "noel", "paques", "silvester",
    ]
    private static let surnameEnding = #"(?:ov|ova|ev|eva|in|sky|ski|ska|skyi|skiy|skyy|enko|chuk|ets|yan|dze|shvili|son|sen|mann|berg|stein|ez|eira|ini|oni|elli|etti|ucci|ault|eau)$"#

    /// Аббревиатуры («API», «PDF») — не имена.
    private static func isAcronym(_ w: Word) -> Bool { w.text.count > 1 && w.text == w.text.uppercased() }
    private func excluded(_ w: Word) -> Bool { w.isPlace && Self.names[w.norm] == nil || Self.places.contains(w.norm) || Self.isAcronym(w) }

    private func dictionaryName(_ w: Word) -> String? {
        // Как написано: «Lucía» и «Lucia» — оба верны.
        if Self.names[w.norm] != nil { return Self.capitalized(w.text) }
        return Self.withoutPossessive(w.norm, language).flatMap { Self.names[$0] }   // «Annas», «Mike's»
    }

    func firstName(_ w: Word) -> String? { dictionaryName(w) }

    func firstNameWithoutSignal(_ w: Word) -> String? {
        guard w.isCapitalized, let n = dictionaryName(w) else { return nil }
        return Self.ambiguous.contains(RussianText.normalize(n)) && !w.isPersonal && !(language != .de && w.lemmaIsProper) ? nil : n
    }

    func firstNameLowercase(_ w: Word) -> String? {
        Self.ambiguous.contains(w.norm) ? nil : dictionaryName(w)
    }

    func leadingSurname(_ w: Word) -> String? {
        guard w.isCapitalized, !w.isNumber, w.norm.count >= 3, !excluded(w), !lexicon.common.contains(w.norm) else { return nil }
        let ending = w.norm.range(of: Self.surnameEnding, options: .regularExpression) != nil
        // «Chiamare» система тоже зовёт человеком, но лемма у него строчная. В немецком с заглавной все существительные.
        let proper = language == .de ? w.isPersonal && (w.lemmaIsProper || w.isUnknown)
            : w.lemmaIsProper || (w.isUnknown && w.isPersonal)
        guard proper || (w.isUnknown && w.norm.count >= 5 && ending) else { return nil }
        return nominative(w)
    }

    func mayBeName(_ w: Word) -> Bool {
        guard !excluded(w), !lexicon.common.contains(w.norm) else { return false }
        return language != .de ? w.isPersonal || w.lemmaIsProper || w.isUnknown : w.isPersonal || w.isUnknown
    }

    func surname(_ w: Word, after first: Word) -> String? {
        guard w.isCapitalized, !excluded(w), !lexicon.common.contains(w.norm) else { return nil }
        guard w.isPersonal || w.isUnknown || (language != .de && w.lemmaIsProper) else { return nil }
        return nominative(w)
    }

    func nominative(_ w: Word) -> String {
        var s = w.text
        for end in ["'s", "’s"] where language == .en && s.hasSuffix(end) { s = String(s.dropLast(2)) }
        return Self.capitalized(s)
    }
}
