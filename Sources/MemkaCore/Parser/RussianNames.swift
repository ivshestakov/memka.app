import Foundation

/// Частые русские имена, в т.ч. уменьшительные. Нужны, чтобы узнать нового человека без слова-сигнала
/// («Кристина Заполнение анкет») и верно угадать именительный («Ане» → «Аня», а не «Ана»).
enum RussianNames {
    private static let list = """
    Александр Александра Алексей Алёна Алёша Алина Алиса Алла Альбина Анастасия Анатолий Ангелина Андрей Анна Антон Аня \
    Арина Аркадий Арсений Артём Артур Ася Богдан Борис Боря Вадим Валентин Валентина Валера Валерий Валерия Валя Варвара \
    Варя Василий Василиса Вася Вероника Вика Виктор Виктория Виталий Витя Влад Владимир Владислав Вова Володя Всеволод \
    Вячеслав Галина Галя Геннадий Георгий Герман Глеб Гоша Григорий Гриша Даниил Данила Даня Дарья Даша Денис Диана Дима \
    Дмитрий Ева Евгений Евгения Егор Екатерина Елена Елизавета Женя Захар Зина Зинаида Зоя Иван Ваня Игорь Илья Инга Инна \
    Ира Ирина Камилла Карина Катя Кирилл Кира Климент Коля Константин Костя Кристина Ксения Ксюша Лара Лариса Лена Леонид \
    Лёва Лёня Лёша Лида Лидия Лиза Лиля Люба Людмила Люда Люся Макс Максим Маргарита Марина Мария Маша Матвей Милана Митя \
    Михаил Миша Надя Настя Наталия Наталья Наташа Никита Николай Нина Оксана Олег Олеся Оля Ольга Павел Паша Петя Пётр \
    Полина Рита Роберт Родион Рома Руслан Рустам Саша Светлана Света Семён Серафима Сергей Серёжа Соня София Софья Станислав \
    Стас Степан Стёпа Таисия Тамара Таня Татьяна Тимофей Тимур Толя Ульяна Фёдор Федя Филипп Эдуард Элина Эльвира Эмма Юлия \
    Юля Юра Юрий Яков Ян Яна Ярослав Ярослава Роман Вера Надежда Любовь Лев Слава Роза Гена Марк Майя Мила Злата
    """
    /// Иностранные имена: фамилия после них лемматизатору обычно неизвестна («Педро Кардозу»).
    private static let foreign = """
    Алекс Андре Бруно Винсент Гонсалу Даниэль Джеймс Джек Джон Диогу Дэвид Жоао Жозе Жуан Карлос Крис Лукас Луиш Майкл Мануэл \
    Марко Мартин Мигел Мигель Ник Нуну Патрик Паулу Педро Педру Питер Рикарду Рикардо Руй Стив Том Томас Тьягу Фернандо Филипе Франсишку Хосе
    """
    static let foreignNorms = Set(foreign.split(whereSeparator: \.isWhitespace).map { RussianText.normalize(String($0)) })
    /// Имена собственные, но не люди: с них тоже начинают фразу («Москва билеты»).
    static let places: Set<String> = [
        "москва", "петербург", "питер", "казань", "сочи", "екатеринбург", "новосибирск", "минск", "киев", "лондон", "париж", "берлин",
        "дубай", "лиссабон", "порту", "стамбул", "тбилиси", "ереван", "белград", "барселона", "мадрид", "рим", "милан", "токио", "пекин",
        "россия", "португалия", "испания", "италия", "франция", "германия", "турция", "грузия", "армения", "сербия", "англия", "америка",
        "китай", "индия", "япония", "европа", "азия", "африка", "тесла", "яндекс", "гугл", "эппл", "сбербанк", "тинькофф", "авито", "озон",
        "рождество", "пасха",
    ]
    private static let surnameEnding = #"(?:ов|ев|ин|ын|ова|ева|ина|ына|ский|цкий|ская|цкая|енко|чук|щук|юк|ян|дзе|швили)$"#

    /// Первое слово фразы — фамилия («Донец буклет», «Синичкин статус»): имя собственное по лемме
    /// или неизвестное слово с фамильным окончанием. Возвращает именительный падеж.
    static func leadingSurname(_ w: Word) -> String? {
        guard w.isCapitalized, !w.isNumber, w.norm.count >= 3, match(w) == nil, !places.contains(w.norm), !places.contains(w.lemma) else { return nil }
        let looksLikeSurname = w.norm.range(of: surnameEnding, options: .regularExpression) != nil
        guard w.lemmaIsProper || (w.isUnknown && looksLikeSurname) else { return nil }
        // Обычно пишут в именительном — как есть («Козлова», не «Козлов»); «Донцу» — по лемме.
        if w.lemmaIsProper, w.norm.hasSuffix("у") || w.norm.hasSuffix("ю") { return capitalized(w.lemma) }
        return w.text
    }

    static func isSurnameLike(_ w: Word) -> Bool { w.norm.range(of: surnameEnding, options: .regularExpression) != nil }
    private static func capitalized(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    private static let byNorm: [String: String] = {
        var map: [String: String] = [:]
        for name in (foreign + " " + list).split(whereSeparator: \.isWhitespace) { map[RussianText.normalize(String(name))] = String(name) }
        return map
    }()
    /// Совпадают с обычными словами: без слова-сигнала именем не считаем («Роман дочитать», «Вера в себя»).
    private static let ambiguous: Set<String> = [
        "роман", "вера", "надежда", "любовь", "лев", "слава", "роза", "гена", "марк", "майя", "мила", "злата", "ян",
    ]
    /// «Жене купить цветы» — скорее жене, чем Жене.
    static let ambiguousForms: Set<String> = ["жене", "жены", "жена", "света", "свете"]

    static func contains(_ norm: String) -> Bool { byNorm[norm] != nil }

    /// Именительный падеж с верным написанием, если слово — форма имени из словаря.
    static func match(_ w: Word) -> String? {
        if let name = byNorm[w.norm] ?? byNorm[w.lemma] { return name }
        return RussianText.nominativeGuesses(w.norm).lazy.compactMap { byNorm[$0] }.first
    }

    /// Имя без слова-сигнала рядом: только с заглавной и только однозначное.
    static func matchWithoutSignal(_ w: Word) -> String? {
        guard w.isCapitalized, !ambiguousForms.contains(w.norm), let name = match(w),
              !ambiguous.contains(RussianText.normalize(name)) else { return nil }
        return name
    }

    /// Строчное слово после сигнала («позвонить кристине»): только если и лемматизатор считает его именем собственным.
    static func matchLowercase(_ w: Word) -> String? {
        guard w.lemmaIsProper, let name = byNorm[w.lemma], !ambiguous.contains(w.lemma) else { return nil }
        return name
    }
}
