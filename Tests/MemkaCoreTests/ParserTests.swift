import Foundation
import Testing
@testable import MemkaCore

/// Известные люди для набора фраз.
private let people: [Person] = {
    let t = Date(timeIntervalSince1970: 0)
    func p(_ name: String, _ aliases: [String] = []) -> Person { Person(name: name, aliases: aliases, createdAt: t) }
    return [
        p("Иван Петров", ["Ваня"]), p("Маша"), p("Петя"), p("Аня"), p("Андрей"), p("Игорь"),
        p("Павел", ["Паша", "папа"]), p("Мария"), p("Лев"), p("Илья"), p("Саша"), p("Наталья", ["Наташа"]),
        p("Катя"), p("Ольга Сергеевна"), p("Дмитрий"), p("Ян"), p("Роман"), p("Вера"),
    ]
}()

private let moscow: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Moscow")!
    return c
}()

/// Вторник, 15 декабря 2026, полдень по Москве.
private let today = ISO8601DateFormatter().date(from: "2026-12-15T09:00:00Z")!

/// Ожидание: `person` — имя известного, «+Имя» — новый, nil — «Я»; nil в остальных полях — «не важно»,
/// кроме `due`/`comment`, где `""` значит «должно быть пусто».
struct Case: CustomTestStringConvertible, Sendable {
    let phrase: String
    let person: String?
    var due: String? = nil
    var comment: String? = nil
    var text: String? = nil
    var testDescription: String { phrase }
}

private let cases: [Case] = [
    // Известные люди, письменно
    Case(phrase: "Напомнить Ивану про договор", person: "Иван Петров", due: "", text: "Про договор"),
    Case(phrase: "Спросить у Маши, как съездила", person: "Маша", text: "Спросить, как съездила"),
    Case(phrase: "Позвонить Пете завтра", person: "Петя", due: "2026-12-16", text: "Позвонить"),
    Case(phrase: "Отдать Андрею книгу в пятницу", person: "Андрей", due: "2026-12-18", text: "Отдать книгу"),
    Case(phrase: "Встретиться с Игорем в понедельник", person: "Игорь", due: "2026-12-21", text: "Встретиться"),
    Case(phrase: "Купить папе подарок", person: "Павел", text: "Купить подарок"),
    Case(phrase: "Паше вернуть дрель", person: "Павел", text: "Вернуть дрель"),
    Case(phrase: "Поздравить Марию с днём рождения 19 декабря", person: "Мария", due: "2026-12-19", text: "Поздравить с днём рождения"),
    Case(phrase: "Написать Льву про билеты", person: "Лев", text: "Написать про билеты"),
    Case(phrase: "Обсудить с Ильёй отпуск", person: "Илья", text: "Обсудить отпуск"),
    Case(phrase: "Саше скинуть фотки", person: "Саша", text: "Скинуть фотки"),
    Case(phrase: "Передать Наташе ключи", person: "Наталья", text: "Передать ключи"),
    Case(phrase: "Передать Наталье документы", person: "Наталья"),
    Case(phrase: "Кате купить краски", person: "Катя", text: "Купить краски"),
    Case(phrase: "Ане позвонить про визу", person: "Аня", text: "Позвонить про визу"),
    Case(phrase: "Спросить у Ани про визу", person: "Аня", text: "Спросить про визу"),
    Case(phrase: "Попросить Аню забрать посылку", person: "Аня", text: "Попросить забрать посылку"),
    Case(phrase: "Ивану Петрову отправить счёт", person: "Иван Петров", text: "Отправить счёт"),
    Case(phrase: "Отправить Петрову счёт", person: "Иван Петров", text: "Отправить счёт"),
    Case(phrase: "Ваня просил напомнить про шины", person: "Иван Петров"),
    Case(phrase: "Обсудить с Ольгой Сергеевной бюджет", person: "Ольга Сергеевна", text: "Обсудить бюджет"),
    Case(phrase: "Дмитрию прислать презентацию", person: "Дмитрий", text: "Прислать презентацию"),
    Case(phrase: "Обсудить с Дмитрием план", person: "Дмитрий", text: "Обсудить план"),
    Case(phrase: "Подарок для Маши", person: "Маша", text: "Подарок"),
    Case(phrase: "Машей заняться отчётом", person: "Маша"),
    Case(phrase: "Маша просила напомнить про врача", person: "Маша"),
    Case(phrase: "@Петя забрать ключи", person: "Петя", text: "Забрать ключи"),
    Case(phrase: "Забрать у @Маши зарядку", person: "Маша", text: "Забрать зарядку"),
    Case(phrase: "Написать Яну", person: "Ян"),

    // Как диктует Spokenly: без запятых, известные — строчными
    Case(phrase: "напомнить ивану про договор", person: "Иван Петров", text: "Про договор"),
    Case(phrase: "спросить у маши как съездила", person: "Маша", text: "Спросить как съездила"),
    Case(phrase: "позвонить пете завтра", person: "Петя", due: "2026-12-16"),
    Case(phrase: "напомни мне купить папе лекарство в среду", person: "Павел", due: "2026-12-16", text: "Купить лекарство"),
    Case(phrase: "Напомни мне что нужно отдать Андрею долг", person: "Андрей", text: "Нужно отдать долг"),

    // Несколько людей: владелец — первый после сигнального слова
    Case(phrase: "Скажи Ане, чтобы она напомнила Пете про ключи", person: "Аня", text: "Скажи, чтобы она напомнила Пете про ключи"),
    Case(phrase: "Маша сказала позвонить Игорю", person: "Игорь"),
    Case(phrase: "Обсудить с Аней и Петей поездку", person: "Аня"),

    // Новые люди
    Case(phrase: "Напомни мне купить завтра лекарство для Сони.", person: "+Соня", due: "2026-12-16", text: "Купить лекарство"),
    Case(phrase: "Позвонить Донцу про буклет", person: "+Донец", text: "Позвонить про буклет"),
    Case(phrase: "Спросить у Вероники рецепт", person: "+Вероника", text: "Спросить рецепт"),
    Case(phrase: "Написать Кириллу про собеседование", person: "+Кирилл"),
    Case(phrase: "Встретиться с Ириной в четверг", person: "+Ирина", due: "2026-12-17"),
    Case(phrase: "Поздравить Олю", person: "+Оля"),
    Case(phrase: "купить лекарство Соне", person: "+Соня", text: "Купить лекарство"),
    Case(phrase: "Передать Даше документы", person: "+Даша"),
    Case(phrase: "Позвонить завтра Сергею", person: "+Сергей", due: "2026-12-16", text: "Позвонить"),
    Case(phrase: "@Зоя Космодемьянская вернуть книгу", person: "+Зоя Космодемьянская", text: "Вернуть книгу"),
    Case(phrase: "Обсудить с @Тимуром дизайн", person: "+Тимуром", text: "Обсудить дизайн"),

    // Живая речь: фамилия строчной буквой, имя без слова-сигнала
    Case(phrase: "про людей узнать у Димы загорского.", person: "+Дима Загорский", text: "Про людей узнать"),
    Case(phrase: "Узнать про парковку у Димы загорского.", person: "+Дима Загорский", text: "Узнать про парковку"),
    Case(phrase: "Кристина Заполнение анкет гостями.", person: "+Кристина", text: "Заполнение анкет гостями"),
    Case(phrase: "Донец Буклет, где можно посмотреть?", person: "+Донец", text: "Буклет, где можно посмотреть?"),
    Case(phrase: "Донец двусторонний буклет. Как посмотреть?", person: "+Донец", text: "Двусторонний буклет. Как посмотреть?"),
    Case(phrase: "Лосев все, что осталось на складе. Срочно", person: "+Лосев", text: "Все, что осталось на складе. Срочно"),
    Case(phrase: "Загорский отчет по билетам.", person: "+Загорский", text: "Отчет по билетам"),
    Case(phrase: "Загорский три коробки яблок на дачу.", person: "+Загорский", text: "Три коробки яблок на дачу"),
    Case(phrase: "Ткаченко встретится сегодня.", person: "+Ткаченко", due: "2026-12-15", text: "Встретится"),
    Case(phrase: "Синичкин статус.", person: "+Синичкин", text: "Статус"),
    Case(phrase: "Педро Кардозу афиши других концертов в клуб.", person: "+Педро Кардозу", text: "Афиши других концертов в клуб"),
    // То же по схеме «Фамилия + дело»
    Case(phrase: "Козлова договор в пятницу", person: "+Козлова", due: "2026-12-18", text: "Договор"),
    Case(phrase: "Волков бюджет", person: "+Волков", text: "Бюджет"),
    Case(phrase: "Донцу про буклет", person: "+Донец", text: "Про буклет"),
    Case(phrase: "Донец обсудить с Аней буклет", person: "+Донец", text: "Обсудить с Аней буклет"),
    Case(phrase: "Петров бюджет", person: "Иван Петров", text: "Бюджет"),
    Case(phrase: "Ваня просил позвонить Игорю", person: "Игорь"),
    // Начинаются с заглавной, но это не люди
    Case(phrase: "Роадмап на квартал", person: nil),
    Case(phrase: "Сбер договор", person: nil),
    Case(phrase: "Буклет проверить", person: nil),
    Case(phrase: "Абтесты посмотреть", person: nil),
    Case(phrase: "Оффер кандидату", person: nil),
    Case(phrase: "Созвон с юристами", person: nil),
    Case(phrase: "Апрувнуть макет", person: nil),
    Case(phrase: "Москва билеты", person: nil),
    Case(phrase: "Магазин закрыт", person: nil),
    Case(phrase: "Статус проекта", person: nil),
    Case(phrase: "Срочно оплатить", person: nil),
    Case(phrase: "Тесла сервис", person: nil),
    Case(phrase: "позвонить кристине про файлы", person: "+Кристина", text: "Позвонить про файлы"),
    Case(phrase: "Позвонить Диме Загорскому завтра", person: "+Дима Загорский", due: "2026-12-16", text: "Позвонить"),
    Case(phrase: "Написать Тане Смирновой про отпуск", person: "+Таня Смирнова", text: "Написать про отпуск"),
    Case(phrase: "Отдать Кристине новую книгу", person: "+Кристина", text: "Отдать новую книгу"),
    Case(phrase: "Узнать у Димы нового адреса", person: "+Дима"),
    Case(phrase: "Написать Кириллу Сергеевичу", person: "+Кирилл Сергеевич"),
    Case(phrase: "Позвонить Андрею Кузнецову", person: "Андрей", text: "Позвонить"),
    Case(phrase: "Позвонить Ивану Сидорову", person: "+Иван Сидоров", text: "Позвонить"),
    Case(phrase: "Жене купить цветы", person: nil),
    Case(phrase: "купить жене цветы", person: nil),
    Case(phrase: "Надежда на лучшее", person: nil),

    // Никого → «Я»
    Case(phrase: "Купить хлеб", person: nil, text: "Купить хлеб"),
    Case(phrase: "Напомни мне, нужно зайти в банк, оплатить страховку Теслы.", person: nil),
    Case(phrase: "Записаться к врачу в пятницу", person: nil, due: "2026-12-18", text: "Записаться к врачу"),
    Case(phrase: "Встреча в Москве в понедельник", person: nil, due: "2026-12-21"),
    Case(phrase: "Я обещал позвонить", person: nil),
    Case(phrase: "Купить подарок к Новому году", person: nil),

    // Почему
    Case(phrase: "Позвонить Пете, потому что он просил", person: "Петя", comment: "потому что он просил", text: "Позвонить"),
    Case(phrase: "Отдать Андрею книгу так как обещал", person: "Андрей", comment: "так как обещал", text: "Отдать книгу"),
    Case(phrase: "Напомнить Ивану про договор т.к. дедлайн в пятницу", person: "Иван Петров", due: "", comment: "т.к. дедлайн в пятницу"),
    Case(phrase: "Написать Маше, ведь она ждёт", person: "Маша", comment: "ведь она ждёт"),
    Case(phrase: "Спросить Игоря, чтобы прислал отчёт", person: "Игорь", comment: "", text: "Спросить, чтобы прислал отчёт"),

    // Сроки (сегодня вторник 15.12.2026)
    Case(phrase: "Сегодня позвонить Маше", person: "Маша", due: "2026-12-15", text: "Позвонить"),
    Case(phrase: "Послезавтра отдать Пете зарядку", person: "Петя", due: "2026-12-17"),
    Case(phrase: "Во вторник встретиться с Игорем", person: "Игорь", due: "2026-12-22"),
    Case(phrase: "В следующую пятницу позвонить Пете", person: "Петя", due: "2026-12-25"),
    Case(phrase: "Через 3 дня написать Маше", person: "Маша", due: "2026-12-18", text: "Написать"),
    Case(phrase: "через два дня написать маше", person: "Маша", due: "2026-12-17"),
    Case(phrase: "Через неделю спросить Андрея", person: "Андрей", due: "2026-12-22"),
    Case(phrase: "Через 2 недели проверить анализы", person: nil, due: "2026-12-29", text: "Проверить анализы"),
    Case(phrase: "Через месяц продлить страховку", person: nil, due: "2027-01-15"),
    Case(phrase: "На следующей неделе встретиться с Аней", person: "Аня", due: "2026-12-21", text: "Встретиться"),
    Case(phrase: "На выходных помочь папе с гаражом", person: "Павел", due: "2026-12-19"),
    Case(phrase: "Отдать Пете долг до пятницы", person: "Петя", due: "2026-12-18", text: "Отдать долг"),
    Case(phrase: "Сдать отчёт к 20.12", person: nil, due: "2026-12-20", text: "Сдать отчёт"),
    Case(phrase: "Оплатить налог 10.01", person: nil, due: "2027-01-10", text: "Оплатить налог"),
    Case(phrase: "Продлить паспорт до 01.03.2027", person: nil, due: "2027-03-01"),
    Case(phrase: "Купить билеты к 5 января", person: nil, due: "2027-01-05", text: "Купить билеты"),
    Case(phrase: "Встреча 15 декабря", person: nil, due: "2026-12-15"),

    // Найдено самопроверкой: ложные срабатывания
    Case(phrase: "Встреча в 12.05 с командой", person: nil, due: ""),
    Case(phrase: "Это ведь важно сделать", person: nil, comment: "", text: "Это ведь важно сделать"),
    Case(phrase: "Позвонить в Сбер", person: nil, text: "Позвонить в Сбер"),
    Case(phrase: "Прочитать роман", person: nil, text: "Прочитать роман"),
    Case(phrase: "Позвонить Роману", person: "Роман", text: "Позвонить"),
    Case(phrase: "Купить Вере цветы к 8 марта", person: "Вера", due: "2027-03-08", text: "Купить цветы"),
]

@Suite struct ParserTests {
    let parser = RuleParser(calendar: moscow)

    @Test(arguments: cases)
    func phrase(_ c: Case) throws {
        let r = parser.parse(c.phrase, people: people, today: today)
        let chosen = r.defaultCandidate

        let got: String?
        switch chosen?.kind {
        case .known(let id)?: got = people.first { $0.id == id }?.name
        case .new(let name)?: got = "+" + name
        case nil: got = nil
        }
        #expect(got == c.person, "человек")
        if let due = c.due { #expect((r.due?.description ?? "") == due, "срок") }
        if let comment = c.comment { #expect((r.comment ?? "") == comment, "комментарий") }
        if let text = c.text { #expect(r.text(for: chosen) == text, "текст") }
    }

    @Test func caseCount() { #expect(cases.count >= 60) }

    @Test func inboxKeepsNameInText() {
        let r = parser.parse("Спросить у Маши как съездила", people: people, today: today)
        #expect(r.text(for: nil) == "Спросить у Маши как съездила")
        #expect(r.draft(choosing: nil, source: .typed).personIds.isEmpty)
    }

    @Test func explicitMe() {
        for (phrase, text) in [("@я купить хлеб", "Купить хлеб"), ("Позвонить Маше @я", "Позвонить Маше"), ("@Мне Донец буклет", "Донец буклет")] {
            let r = parser.parse(phrase, people: people, today: today)
            #expect(r.defaultCandidate == nil && r.explicitMe, "\(phrase)")
            #expect(r.text(for: nil) == text, "\(phrase)")
            #expect(!r.candidates.contains { if case .new(let n) = $0.kind { RuleParser.isMe(n) } else { false } }, "\(phrase)")
        }
        // Маша остаётся под Tab.
        #expect(!parser.parse("Позвонить Маше @я", people: people, today: today).candidates.isEmpty)
        #expect(!parser.parse("@Яна купить хлеб", people: people, today: today).explicitMe)
    }

    @Test func alternativesForTab() {
        let r = parser.parse("Обсудить с Аней и Петей поездку", people: people, today: today)
        let names = r.candidates.compactMap { c -> String? in
            if case .known(let id) = c.kind { return people.first { $0.id == id }?.name } else { return nil }
        }
        #expect(names == ["Аня", "Петя"])
        #expect(r.text(for: r.candidates[1]) == "Обсудить с Аней и поездку")
    }

    @Test func confidence() {
        #expect(parser.parse("Позвонить Донцу", people: people, today: today).defaultCandidate?.confidence == .low)
        #expect(parser.parse("@Донец позвонить", people: people, today: today).defaultCandidate?.confidence == .high)
        #expect(parser.parse("Позвонить Пете", people: people, today: today).defaultCandidate?.confidence == .high)
    }

    @Test func namesakesSurnameWins() {
        let t = Date(timeIntervalSince1970: 0)
        let a = Person(name: "Иван Петров", createdAt: t), b = Person(name: "Иван Сидоров", createdAt: t)
        let r = parser.parse("Позвонить Ивану Сидорову", people: [a, b], today: today)
        #expect(r.defaultCandidate?.kind == .known(b.id))
        let ambiguous = parser.parse("Позвонить Ивану", people: [a, b], today: today)
        #expect(Set(ambiguous.candidates.map(\.kind)) == [.known(a.id), .known(b.id)])
    }

    @Test func surnameFindsPersonInEitherForm() {
        let t = Date(timeIntervalSince1970: 0)
        let bySurname = Person(name: "Загорский", createdAt: t)
        let full = Person(name: "Дима Загорский", createdAt: t)
        for p in [bySurname, full] {
            for phrase in ["Загорский отчет", "Узнать отчет у Димы загорского.", "Диме Загорскому отчет"] {
                let r = parser.parse(phrase, people: [p], today: today)
                #expect(r.defaultCandidate?.kind == .known(p.id), "\(p.name): \(phrase)")
                #expect(!r.text(for: r.defaultCandidate).lowercased().contains("загорск"))
            }
        }
    }

    @Test func archivedPeopleIgnored() {
        let t = Date(timeIntervalSince1970: 0)
        let gone = Person(name: "Маша", createdAt: t, archivedAt: t)
        #expect(parser.parse("Спросить у Маши", people: [gone], today: today).defaultCandidate?.kind == .new("Маша"))
    }

    @Test func draftForNewPerson() {
        let r = parser.parse("Позвонить Донцу завтра", people: people, today: today)
        let d = r.draft(choosing: r.defaultCandidate, source: .held)
        #expect(d.newPersonName == "Донец" && d.personIds.isEmpty && d.text == "Позвонить")
        #expect(d.due?.description == "2026-12-16" && d.rawText == "Позвонить Донцу завтра" && d.source == .held)
    }

    @Test func emptyTextFallsBackToRaw() {
        let r = parser.parse("Пете завтра", people: people, today: today)
        #expect(r.draft(choosing: r.defaultCandidate, source: .typed).text == "Пете завтра")
    }

    @Test func completions() {
        #expect(RuleParser.completions(for: "ма", people: people).map(\.name) == ["Маша", "Мария"])
        #expect(RuleParser.completions(for: "па", people: people).map(\.name) == ["Павел"])
        #expect(RuleParser.completions(for: "", people: people).count == 5)
    }

    @Test func emptyAndOddInput() {
        #expect(parser.parse("", people: people, today: today).candidates.isEmpty)
        #expect(parser.parse("   ", people: people, today: today).text(for: nil) == "")
        #expect(parser.parse("@", people: people, today: today).candidates.isEmpty)
        #expect(parser.parse("31.02 позвонить", people: people, today: today).due == nil)
    }
}
