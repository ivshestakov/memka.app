import Foundation

/// Догадка разбора в момент записи: к кому отнёс бы заметку сам. `person == nil` — к «Я».
public struct ParseGuess: Codable, Equatable, Sendable {
    /// Версия правил (`RuleParser.version`).
    public let parser: Int
    public let person: String?
    public init(parser: Int, person: String?) { (self.parser, self.person) = (parser, person) }
}

/// Насколько хорошо правила угадывают человека: догадка против того, у кого заметка сейчас.
/// Так учитываются и Tab в окошке, и перенос позже, и отмена.
public struct ParseStats: Equatable, Sendable {
    public struct Miss: Equatable, Sendable {
        public let phrase: String
        /// nil — «Я».
        public let guessed: String?
        public let actual: String?
    }

    public private(set) var total = 0
    /// Свежие первыми.
    public private(set) var misses: [Miss] = []
    public var correct: Int { total - misses.count }

    public init(notes: [Note], people: [Person], since: Date) {
        for n in notes.sorted(by: { $0.createdAt > $1.createdAt }) where n.createdAt >= since && !n.isDeleted {
            guard let guess = n.guess else { continue }
            total += 1
            let owners = people.filter { n.personIds.contains($0.id) }
            if !Self.isCorrect(guess.person, owners: owners, people: people) {
                misses.append(Miss(phrase: n.rawText, guessed: guess.person, actual: owners.first?.name))
            }
        }
    }

    /// Заметка лежит там, куда её положили правила, а не там, куда указал пользователь (`@`, Tab).
    public static func placedByRules(_ n: Note, people: [Person]) -> Bool {
        guard let guess = n.guess else { return false }
        return isCorrect(guess.person, owners: people.filter { n.personIds.contains($0.id) }, people: people)
    }

    private static func isCorrect(_ guess: String?, owners: [Person], people: [Person]) -> Bool {
        guard let guess else { return owners.isEmpty }
        let wanted = RussianText.normalize(guess)
        func isNamed(_ p: Person) -> Bool { ([p.name] + p.aliases).contains { RussianText.normalize($0) == wanted } }
        if owners.contains(where: isNamed) { return true }
        // Человека переименовали полнее: «Дима» → «Дима Загорский». Но если «Дима» есть отдельно — это промах.
        guard !people.contains(where: isNamed) else { return false }
        let words = Set(wanted.split(separator: " "))
        return owners.contains { words.isSubset(of: Set(RussianText.normalize($0.name).split(separator: " "))) }
    }
}
