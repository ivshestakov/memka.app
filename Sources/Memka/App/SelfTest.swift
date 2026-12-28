import AppKit
import MemkaCore

/// Самопроверка без системных разрешений: фазы хоткея подаются прямо в контроллер,
/// клавиши — через очередь событий приложения (та же маршрутизация до окна, что у настоящих),
/// правый ⌘ — синтетическими CGEvent прямо в детектор. Итог сверяется с хранилищем.
/// Запуск: `Memka --selftest` → выход с кодом 0 (всё прошло) или 1.
enum SelfTest {
    final class MemoryKeys: KeyStore {
        private var key: String?
        func read() -> String? { key }
        func write(_ k: String?) -> Bool { key = k; return true }
    }
    /// Вместо сети: фраза с «офлайн» — нет связи, остальное — Аня и дело.
    static let fakeHaiku: NoteRefiner.Transport = { request in
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        if body.contains("офлайн") { throw URLError(.notConnectedToInternet) }
        let answer = #"{\"person\":\"Аня\",\"task\":\"Сказать, чтобы спросила у Пети про визу\",\"comment\":null,\"due\":null}"#
        return (Data(#"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"\#(answer)"}],"stop_reason":"end_turn"}"#.utf8), 200)
    }

    static let defaultsName = "com.ivshestakov.memoryapp.selftest"

    static func run(capture: CaptureController, rightCommand: RightCommandTap, dashboard: DashboardController,
                    settings: AppSettings, settingsWindow: SettingsController, haiku: HaikuController, welcome: WelcomeController, transfer: TransferController, store: @escaping () -> NoteStore?) {
        if ProcessInfo.processInfo.environment["SELFTEST_ONLY"] == "today", let s = store() {
            return TodayProbe.run(store: s, model: dashboard.model)
        }
        if ProcessInfo.processInfo.environment["SELFTEST_ONLY"] == "cards", let s = store() {
            return CardsShot.run(store: s, model: dashboard.model)
        }
        if ProcessInfo.processInfo.environment["SELFTEST_ONLY"] == "demo", let s = store() {
            return DemoShot.run(capture: capture, settings: settings, store: s, model: dashboard.model)
        }
        let pb = NSPasteboard.general
        let savedClipboard: [NSPasteboardItem] = (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let d = item.data(forType: type) { copy.setData(d, forType: type) } }
            return copy
        }
        var failures: [String] = []

        // Шаги цепочкой: каждый ждёт свою паузу ПОСЛЕ предыдущего — задержки главного потока не сжимают интервалы.
        var steps: [(TimeInterval, () -> Void)] = []
        // SELFTEST_ONLY=panel — один сценарий: полная проверка на минуту перехватывает клавиатуру.
        let only = ProcessInfo.processInfo.environment["SELFTEST_ONLY"]
        var part = "main"
        func at(_ dt: TimeInterval, _ step: @escaping () -> Void) {
            if only == nil || part == only || part == "end" { steps.append((dt, step)) }
        }
        func runSteps(_ i: Int) {
            guard i < steps.count else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + steps[i].0) {
                steps[i].1()
                runSteps(i + 1)
            }
        }
        defer { runSteps(0) }

        var scenario = ""
        func mark(_ s: String) { scenario = s; Log.write("---- SELFTEST \(s)") }
        func check(_ ok: Bool, _ what: String) {
            Log.write("     \(ok ? "✓" : "✗ FAIL") \(what)")
            if !ok { failures.append("\(scenario): \(what)") }
        }
        func texts() -> [String] { store()?.notes.map(\.text) ?? [] }
        func lastNote() -> Note? { store()?.notes.last }
        func personName(_ n: Note?) -> String? {
            guard let id = n?.personIds.first else { return nil }
            return store()?.people.first { $0.id == id }?.name
        }
        /// `person` nil — «Я»; `text` nil — не проверяем.
        func expectSaved(_ raw: String, _ source: NoteSource, person: String? = nil, text: String? = nil) {
            let n = lastNote()
            check(n?.rawText == raw && n?.source == source, "сохранено «\(raw)» (\(source.rawValue)); последняя: «\(n?.rawText ?? "—")» \(n?.source.rawValue ?? "")")
            check(personName(n) == person, "кому: \(person ?? "Я"); получилось: \(personName(n) ?? "Я")")
            if let text { check(n?.text == text, "текст «\(text)»; получилось «\(n?.text ?? "—")»") }
            check(!capture.isVisible, "окошко закрыто")
        }
        var countBefore = 0
        func remember() { countBefore = texts().count }
        func expectNothingSaved() { check(texts().count == countBefore, "ничего не сохранено (было \(countBefore), стало \(texts().count))") }

        func clip(_ s: String) { pb.clearContents(); pb.setString(s, forType: .string) }
        func key(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = [], window: NSWindow? = nil) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: window?.windowNumber ?? capture.keyPanelForTest.windowNumber, context: nil, characters: chars,
                                         charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
                NSApp.postEvent(e, atStart: false)
            }
        }
        let enter = { key(0x24, "\r") }
        let esc = { key(0x35, "\u{1b}") }
        func rcmd(_ down: Bool) {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: 54, keyDown: down) else { return }
            e.type = .flagsChanged
            e.flags = down ? CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x10) : []
            rightCommand.handle(.flagsChanged, e)
        }
        func otherKey() {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: true) else { return }
            rightCommand.handle(.keyDown, e)
        }

        at(0.5) {
            mark("1 короткое нажатие → ввод → Enter (новый человек из фразы)")
            check(store() != nil, "хранилище загружено")
            _ = try? store()?.addPerson(name: "Иван")
            capture.hotKey(.pressed)
        }
        at(0.1) { capture.hotKey(.released) }
        at(0.3) { check(capture.isVisible && capture.mode == .text, "окошко открыто в режиме текста"); capture.typeForTest("купить лекарство Соне") }
        at(0.3) { check(capture.hintForTest.hasPrefix("→ новый: Соня"), "подсказка: «\(capture.hintForTest)»"); enter() }
        at(0.3) { expectSaved("купить лекарство Соне", .typed, person: "Соня", text: "Купить лекарство") }

        at(0.3) { mark("2 Esc → черновик → снова открыть → текст на месте → Enter"); remember(); capture.hotKey(.pressed) }
        at(0.1) { capture.hotKey(.released) }
        at(0.3) { capture.typeForTest("черновик про визу") }
        at(0.2) { esc() }
        at(0.3) { check(!capture.isVisible, "Esc закрыл окошко"); expectNothingSaved(); capture.hotKey(.pressed) }
        at(0.1) { capture.hotKey(.released) }
        at(0.3) { check(capture.currentText == "черновик про визу", "черновик восстановлен: «\(capture.currentText)»"); enter() }
        at(0.3) { expectSaved("черновик про визу", .typed) }

        at(0.3) { mark("3 удержание → ⌘V при зажатом → отпускание"); clip("Ивану про договор"); capture.hotKey(.pressed) }
        at(0.6) { check(capture.mode == .held, "режим удержания"); key(9, "v", [.command]) }
        at(0.3) { capture.hotKey(.released) }
        at(0.3) { expectSaved("Ивану про договор", .held, person: "Иван", text: "Про договор") }

        at(0.3) { mark("4 удержание → ⌃⌥⌘V при зажатом → отпускание"); clip("спросить у Маши как съездила"); capture.hotKey(.pressed) }
        at(0.6) { key(9, "v", [.command, .control, .option]) }
        at(0.3) { capture.hotKey(.released) }
        at(0.3) { expectSaved("спросить у Маши как съездила", .held, person: "Маша", text: "Спросить как съездила") }

        at(0.3) { mark("5 удержание + автоповтор → отпускание пустым → ⌘V через 1 с"); remember(); clip("Пете отчёт в пятницу"); capture.hotKey(.pressed) }
        for _ in 0..<4 { at(0.12) { capture.hotKey(.pressed) } }
        at(0.1) { capture.hotKey(.released) }
        at(0.3) { check(capture.mode == .waitingAfterRelease, "ждём вставку после отпускания") }
        at(0.7) { key(9, "v", [.command]) }
        at(0.7) { expectSaved("Пете отчёт в пятницу", .held, person: "Петя"); check(lastNote()?.due != nil, "срок распознан"); check(texts().count == countBefore + 1, "сохранено ровно один раз") }

        at(0.3) { mark("6 удержание → пусто → через 3 с остаётся открытым → Esc"); remember(); capture.hotKey(.pressed) }
        at(0.6) { capture.hotKey(.released) }
        at(3.4) { check(capture.isVisible && capture.mode == .text, "окошко открыто, режим текста"); esc() }
        at(0.3) { check(!capture.isVisible, "закрыто"); expectNothingSaved() }

        at(0.3) { mark("7 удержание → Esc при зажатом → отпускание игнорируется"); remember(); capture.hotKey(.pressed) }
        at(0.6) { esc() }
        at(0.3) { capture.hotKey(.released) }
        at(0.5) { check(!capture.isVisible && capture.mode == .idle, "окошко закрыто, ожидания нет"); expectNothingSaved() }

        at(0.3) { mark("8 правый ⌘ дважды → ввод → Enter"); rcmd(true) }
        at(0.08) { rcmd(false) }
        at(0.15) { rcmd(true) }
        at(0.08) { rcmd(false) }
        at(0.3) { check(capture.isVisible && capture.mode == .text, "окошко открыто в режиме текста"); capture.typeForTest("Донцу про буклет") }
        at(0.2) { enter() }
        at(0.3) { expectSaved("Донцу про буклет", .typed, person: "Донец", text: "Про буклет") }

        at(0.3) { mark("9 правый ⌘: тап + удержание → ⌘V → отпускание"); clip("Ане позвонить про визу"); rcmd(true) }
        at(0.08) { rcmd(false) }
        at(0.15) { rcmd(true) }
        at(0.5) { key(9, "v", [.command]) }
        at(0.3) { rcmd(false) }
        at(0.3) { expectSaved("Ане позвонить про визу", .held, person: "Аня") }

        at(0.3) { mark("10 ⌘ в сочетании (⌘C), потом тап → не срабатывает"); rcmd(true) }
        at(0.05) { otherKey() }
        at(0.05) { rcmd(false) }
        at(0.15) { rcmd(true) }
        at(0.08) { rcmd(false) }
        at(0.3) { check(!capture.isVisible, "окошко не открылось") }

        at(0.3) { mark("11 медленный двойной (пауза 0,6 с) → не срабатывает"); rcmd(true) }
        at(0.08) { rcmd(false) }
        at(0.6) { rcmd(true) }
        at(0.08) { rcmd(false) }
        at(0.3) { check(!capture.isVisible, "окошко не открылось") }

        at(0.3) { mark("12 долгое первое нажатие (0,5 с) → не срабатывает"); rcmd(true) }
        at(0.5) { rcmd(false) }
        at(0.15) { rcmd(true) }
        at(0.08) { rcmd(false) }
        at(0.3) { check(!capture.isVisible, "окошко не открылось") }

        // Сбой записи: на месте data.json папка — атомарное переименование не пройдёт.
        var dataURL: URL?
        at(0.3) {
            mark("13 сбой записи → заметка остаётся черновиком")
            remember()
            dataURL = store()?.dataURL
            if let u = dataURL {
                try? FileManager.default.removeItem(at: u)
                try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
            }
            capture.hotKey(.pressed)
        }
        at(0.1) { capture.hotKey(.released) }
        at(0.3) { capture.typeForTest("не должна потеряться") }
        at(0.2) { enter() }
        at(0.3) { check(!capture.isVisible, "окошко закрылось"); expectNothingSaved(); capture.hotKey(.pressed) }
        at(0.1) { capture.hotKey(.released) }
        at(0.3) {
            check(capture.currentText == "не должна потеряться", "текст вернулся черновиком: «\(capture.currentText)»")
            if let u = dataURL { try? FileManager.default.removeItem(at: u) }   // чиним диск
            enter()
        }
        at(0.3) { expectSaved("не должна потеряться", .typed) }

        at(0.3) { mark("14 Tab → «Я» вместо нового человека"); capture.hotKey(.pressed) }
        at(0.1) { capture.hotKey(.released) }
        at(0.3) { capture.typeForTest("позвонить Олегу") }
        at(0.3) { check(capture.hintForTest.hasPrefix("→ новый: Олег"), "подсказка: «\(capture.hintForTest)»"); key(0x30, "\t") }
        at(0.2) { check(capture.hintForTest.hasPrefix("→ Я"), "после Tab: «\(capture.hintForTest)»"); enter() }
        at(0.3) { expectSaved("позвонить Олегу", .typed, person: nil, text: "Позвонить Олегу") }

        at(0.3) { mark("15 @ + Tab дописывает имя"); capture.hotKey(.pressed) }
        at(0.1) { capture.hotKey(.released) }
        at(0.3) { capture.typeForTest("@Ив") }
        at(0.3) { check(capture.hintForTest.contains("Иван"), "подсказка @: «\(capture.hintForTest)»"); key(0x30, "\t") }
        at(0.2) { check(capture.currentText == "@Иван ", "дописано: «\(capture.currentText)»"); capture.typeForTest("про отчёт") }
        at(0.3) { enter() }
        at(0.3) { expectSaved("@Иван про отчёт", .typed, person: "Иван", text: "Про отчёт") }

        at(0.3) { mark("16 два человека → Tab → второй"); capture.hotKey(.pressed) }
        at(0.1) { capture.hotKey(.released) }
        at(0.3) { capture.typeForTest("обсудить с Иваном и Машей поездку") }
        at(0.3) { check(capture.hintForTest.hasPrefix("→ Иван"), "подсказка: «\(capture.hintForTest)»"); key(0x30, "\t") }
        at(0.2) { check(capture.hintForTest.hasPrefix("→ Маша"), "после Tab: «\(capture.hintForTest)»"); enter() }
        at(0.3) { expectSaved("обсудить с Иваном и Машей поездку", .typed, person: "Маша", text: "Обсудить с Иваном и поездку") }

        // Обработка запоздала (первое открытие после простоя), а само нажатие было коротким.
        var pressedAt: TimeInterval = 0
        at(0.3) {
            mark("17 короткий тап при медленной обработке → режим текста")
            remember()
            pressedAt = ProcessInfo.processInfo.systemUptime
            capture.hotKey(.pressed, at: pressedAt)
        }
        at(0.7) { capture.hotKey(.released, at: pressedAt + 0.1); check(capture.mode == .text, "режим: \(capture.mode.rawValue)"); esc() }
        at(0.3) { mark("18 ожидание вставки, но набирают руками → не сохраняем на паузе"); capture.hotKey(.pressed) }
        at(0.6) { capture.hotKey(.released); check(capture.mode == .waitingAfterRelease, "ждём вставку"); capture.typeForTest("к") }
        at(0.8) { check(capture.isVisible && capture.mode == .text, "окошко открыто, ждёт Enter"); expectNothingSaved(); capture.typeForTest("упить хлеб"); enter() }
        at(0.3) { expectSaved("купить хлеб", .typed, text: "Купить хлеб") }

        let m = dashboard.model
        func dkey(_ code: UInt16, _ chars: String = "", _ flags: NSEvent.ModifierFlags = []) {
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                     windowNumber: dashboard.window?.windowNumber ?? 0, context: nil, characters: chars,
                                     charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
            NSApp.postEvent(e, atStart: false)
        }
        /// Снимок окна (или карточки поверх него) в папку SNAPSHOT_DIR, если она задана.
        func snapshot(_ name: String) {
            guard let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"],
                  let view = (dashboard.window?.attachedSheet ?? dashboard.window)?.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
        func selectedText() -> String { m.selectedNote.flatMap { m.note($0)?.text } ?? "—" }

        at(0.3) {
            mark("19 дешборд: клавиши")
            if let s = store(), let ivan = s.people.first(where: { $0.name == "Иван" }) {
                _ = try? s.addNote(text: "Отдать долг", personIds: [ivan.id], comment: "обещал до Нового года", due: Day(Date().addingTimeInterval(-86400)), source: .typed)
                _ = try? s.addNote(text: "Созвониться", personIds: [ivan.id], due: Day(Date()), source: .typed)
            }
            dashboard.show()
        }
        at(0.8) {
            check(dashboard.window?.isKeyWindow == true, "окно открыто и принимает клавиши")
            check(m.people.count == 6 && m.section == .inbox, "людей \(m.people.count), раздел «\(m.title)»")
            snapshot("1-inbox"); dkey(125)
        }
        at(0.2) { check(m.title == "Иван", "↓ → «\(m.title)»"); dkey(124) }
        at(0.2) { check(m.pane == .notes && selectedText() == "Отдать долг", "→ в список, просроченная первой: «\(selectedText())»"); snapshot("2-person"); dkey(49, " ") }
        at(0.4) { check(m.sheet != nil && m.doneNotes.isEmpty, "пробел спросил, что сделано"); type("договорились"); key(36, "\r") }
        at(0.5) { check(m.doneNotes.first?.statuses.last?.text == "договорились", "итог записан") }
        at(0.1) { check(selectedText() == "Созвониться" && m.doneNotes.count == 1, "пробел отметил, выделение на «\(selectedText())»"); dkey(6, "я", .command) }
        at(0.3) { check(m.doneNotes.isEmpty && selectedText() == "Отдать долг", "⌘Z в русской раскладке вернул"); dkey(51) }
        at(0.3) { check(m.trashCount == 1, "⌫ → корзина"); m.select(.trash) }
        at(0.4) { snapshot("2b-trash"); m.emptyTrash() }
        at(0.3) {
            check(m.trashCount == 0 && !texts().contains("Отдать долг") && m.section == .inbox, "корзина очищена, раздел исчез")
            dkey(6, "z", .command)
        }
        at(0.3) { check(m.trashCount == 1, "⌘Z вернул очищенную корзину"); dkey(6, "z", .command) }
        at(0.3) {
            check(m.trashCount == 0, "⌘Z вернул из корзины")
            if let ivan = m.people.first(where: { $0.name == "Иван" }), let n = m.notes.first(where: { $0.text == "Отдать долг" }) {
                m.select(.person(ivan.id)); m.selectNote(n.id); m.pane = .notes
            }
            dkey(46, "ь", .command)
        }
        at(0.7) { check(dashboard.window?.attachedSheet != nil, "⌘M открыл выбор"); snapshot("3-move"); (NSApp.keyWindow?.firstResponder as? NSTextView)?.insertText("Маш", replacementRange: NSRange(location: 0, length: 0)) }
        at(0.4) { (NSApp.keyWindow?.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:))) }
        at(0.7) {
            let masha = m.people.first { $0.name == "Маша" }!
            check(m.notes.contains { $0.text == "Отдать долг" && $0.personIds == [masha.id] }, "«Маш» + Enter → перенесено к Маше")
            check(dashboard.window?.attachedSheet == nil, "карточка закрылась")
            dkey(36, "\r")
        }
        at(0.7) { check(dashboard.window?.attachedSheet != nil, "Enter открыл правку"); snapshot("4-edit")
            (NSApp.keyWindow?.firstResponder as? NSTextView)?.insertText("Созвониться вечером", replacementRange: NSRange(location: 0, length: 11))
        }
        at(0.3) {
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                     windowNumber: NSApp.keyWindow?.windowNumber ?? 0, context: nil, characters: "\r",
                                     charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
            NSApp.postEvent(e, atStart: false)
        }
        at(0.7) {
            check(dashboard.window?.attachedSheet == nil && m.notes.contains { $0.text == "Созвониться вечером" }, "Enter в карточке сохранил правку")
            m.sheet = nil
        }
        at(0.6) { if case .person(let id) = m.section { m.sheet = .editPerson(id) } }
        at(0.7) { snapshot("5-person-edit"); m.sheet = nil }
        at(0.6) { m.query = "долг" }
        at(0.3) { check(m.openNotes.count == 1 && m.title == "Поиск", "поиск нашёл \(m.openNotes.count)"); snapshot("6-search"); dkey(53, "\u{1b}") }
        at(0.3) { check(!m.isSearching, "Esc очистил поиск"); dashboard.window?.appearance = NSAppearance(named: .darkAqua) }
        at(0.5) { snapshot("7-dark"); dkey(45, "т", .command) }
        at(0.5) { check(capture.isVisible && capture.currentText.hasPrefix("@"), "⌘N: окошко с «\(capture.currentText)»"); esc() }
        at(0.3) { capture.hotKey(.pressed) }
        at(0.1) { capture.hotKey(.released) }
        at(0.3) { check(capture.currentText.isEmpty, "заготовка «@…» не осталась черновиком"); esc() }
        at(0.3) { dashboard.show() }
        at(0.3) { dkey(53, "\u{1b}") }
        at(0.3) { check(dashboard.window?.isVisible == false, "Esc закрыл окно") }

        part = "panel"
        let panel = { capture.panelForTest }
        let list = { capture.listForTest! }
        func pkey(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) { key(code, code == 36 ? "\r" : code == 53 ? "\u{1b}" : "", flags) }
        /// Жест трекпада: phase 1 — начало, 2 — продолжение.
        func scroll(_ dy: Int32, _ phase: Int64, dx: Int32 = 0, outside: Bool = false) {
            guard let c = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0) else { return }
            c.setIntegerValueField(CGEventField(rawValue: 99)!, value: phase)
            c.setIntegerValueField(CGEventField(rawValue: 88)!, value: 1)   // точная прокрутка
            if let e = NSEvent(cgEvent: c) { if outside { capture.scrollOutside(e) } else { panel().sendEvent(e) } }
        }
        func shieldClick() {
            guard let w = capture.shieldWindowsForTest.first,
                  let e = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 50, y: 50), modifierFlags: [], timestamp: 0,
                                             windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            else { return check(false, "подложка найдена") }
            w.sendEvent(e)
        }
        func snapshotWindow(_ w: NSWindow?, _ name: String) {
            guard let w, let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else { return }
            let t = Process()
            t.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            t.arguments = ["-x", "-o", "-l\(w.windowNumber)", dir + "/" + name + ".png"]
            try? t.run(); t.waitUntilExit()
        }
        /// Точка окна на первом слове строки.
        func rowY(_ text: String) -> NSPoint {
            guard let f = WordsText.framesForTest?[text] else { check(false, "строка «\(text)» найдена"); return .zero }
            return NSPoint(x: f.minX + 15, y: list().frame.height - f.midY)   // SwiftUI считает от верха окна
        }
        func shot(_ name: String) {
            guard let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else { return }
            let t = Process()
            t.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            t.arguments = ["-x", "-o", "-l\((capture.isExpanded ? list() : panel()).windowNumber)", dir + "/" + name + ".png"]
            try? t.run(); t.waitUntilExit()
        }
        at(0.3) {
            mark("30 клик по иконке: окошко сразу со списком и «Сегодня»")
            capture.forgetCloseForTest()
            capture.toggleFromStatusItem()
        }
        at(0.6) {
            check(capture.isVisible && capture.isExpanded, "окошко открыто и раскрыто")
            check(capture.todayForTest?.isVisible == true && capture.listForTest?.isVisible == true, "видны люди и «Сегодня»")
            check(capture.isFieldFocusedForTest && capture.mode == .text, "клавиатура у поля ввода")
            capture.toggleFromStatusItem()
        }
        at(0.4) {
            check(!capture.isVisible && capture.todayForTest?.isVisible != true, "второй клик закрыл всё")
            capture.toggleFromStatusItem()   // сразу после закрытия — это тот же клик, не открываем
        }
        at(0.3) { check(!capture.isVisible, "клик, который закрыл окошко, не открывает его снова") }

        var top: CGFloat = 0
        at(0.3) {
            mark("20 окошко: прокрутка раскрывает заметки")
            if let s = store() {
                let oleg = try? s.addPerson(name: "Ольга")
                for i in 1...16 { _ = try? s.addNote(text: "Пункт \(i)", personIds: oleg.map { [$0.id] } ?? [], due: i == 16 ? Day(Date()) : nil, source: .typed) }
                _ = try? s.addNote(text: "Без человека", source: .typed)
            }
            capture.hotKey(.pressed)
        }
        at(0.1) { capture.hotKey(.released) }
        at(0.4) { top = panel().frame.maxY; 
            scroll(40, 2); check(!capture.isExpanded, "жест, начатый до открытия, не раскрывает")
            scroll(-60, 1); check(!capture.isExpanded, "в другую сторону не раскрывает")
            scroll(30, 1, dx: 80, outside: true); check(!capture.isExpanded, "горизонтальный жест не раскрывает")
            scroll(10, 1); check(!capture.isExpanded, "лёгкое касание не раскрывает"); scroll(30, 2) }
        at(0.5) {
            check(capture.isExpanded && list().isVisible, "список показан")
            check(list().frame.maxY < panel().frame.minY && list().frame.height > 300, "список под вводом: \(list().frame) / \(panel().frame)")
            check(abs(panel().frame.maxY - top) < 1 && panel().frame.height == 82, "ввод стоит на месте")
            check(panel().isKeyWindow && panel().firstResponder is NSTextView, "курсор остался в поле")
            capture.typeForTest("Ольге новый пункт"); enter()
        }
        at(0.5) {
            check(capture.isVisible && capture.isExpanded && capture.currentText.isEmpty, "после Enter окошко открыто, поле пустое")
            check(m.title == "Ольга" && selectedText() == "Новый пункт", "заметка выделена: \(m.title) / \(selectedText())")
            shot("p1-list")
            pkey(125)
        }
        at(0.3) { check(list().isKeyWindow && capture.isVisible, "↓ перевёл в список, окошки не закрылись"); pkey(49) }
        at(0.4) { check(m.sheet != nil && list().firstResponder is NSTextView, "пробел спросил, что сделано; курсор в поле"); shot("p1-complete"); pkey(36) }
        at(0.4) { check(m.notes.contains { $0.text == "Новый пункт" && $0.isDone }, "пустой Enter отметил"); pkey(6, .command) }
        at(0.3) { check(!m.notes.contains { $0.isDone && $0.text == "Новый пункт" }, "⌘Z вернул"); pkey(36) }
        at(0.5) {
            check(m.sheet != nil && capture.isVisible, "Enter открыл правку внутри окошка"); shot("p2-card")
            (list().firstResponder as? NSTextView)?.insertText("Исправлено", replacementRange: NSRange(location: 0, length: 11))
        }
        at(0.3) { pkey(36) }
        at(0.4) { check(m.sheet == nil && m.notes.contains { $0.text == "Исправлено" }, "Enter сохранил правку"); pkey(46, .command) }
        at(0.4) { check(m.sheet != nil && list().firstResponder is NSTextView, "⌘M: выбор с курсором в поле"); shot("p3-move"); pkey(53) }
        at(0.4) { check(m.sheet == nil && capture.isExpanded, "Esc закрыл только карточку"); pkey(53) }
        at(0.4) {
            check(!capture.isVisible && capture.shieldWindowsForTest.isEmpty, "Esc из списка закрыл окошко, подложки нет")
            check(!list().isVisible && !capture.isExpanded, "список закрыт вместе с вводом")
            capture.hotKey(.pressed)
        }
        at(0.1) { capture.hotKey(.released) }
        at(0.4) { scroll(40, 1, outside: true) }
        at(0.5) {
            check(capture.isExpanded, "прокрутка мимо окошка раскрыла")
            scroll(-80, 2, outside: true); scroll(-80, 1, outside: true); scroll(-80, 1)
            check(capture.isExpanded, "жест обратно не сворачивает"); shot("p4-expanded")
            check(panel().isKeyWindow, "после жеста клавиатура в поле"); pkey(53)
        }
        at(0.3) {
            check(!capture.isVisible, "Esc из поля закрыл окошко вместе со списком")
            capture.hotKey(.pressed)
        }
        at(0.1) { shieldClick(); check(capture.isVisible, "хоткей держат: клик мимо не закрывает"); capture.hotKey(.released) }
        at(0.4) {
            // Настоящая проверка системы: какое окно получит мышь в этой точке.
            let shields = capture.shieldWindowsForTest
            check(shields.count == NSScreen.screens.count, "подложка на каждом экране: \(shields.count)")
            for s in shields {
                let p = NSPoint(x: s.frame.midX, y: s.frame.minY + s.frame.height * 0.2)
                check(NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: 0) == s.windowNumber, "мышь мимо окошка попадает в подложку")
            }
            let inside = NSPoint(x: panel().frame.midX, y: panel().frame.midY)
            check(NSWindow.windowNumber(at: inside, belowWindowWithWindowNumber: 0) == panel().windowNumber, "над окошком — в окошко")
            check(panel().isKeyWindow, "клавиатура у окошка")
            capture.typeForTest("черновик")
            shieldClick()
            check(!capture.isVisible && capture.shieldWindowsForTest.isEmpty, "клик мимо закрыл окошко и убрал подложку")
            capture.hotKey(.pressed)
        }
        at(0.1) { capture.hotKey(.released) }
        at(0.3) {
            check(capture.unsavedText == "черновик", "при выходе текст не потеряется")
            check(capture.currentText == "черновик", "текст остался черновиком: «\(capture.currentText)»")
            panel().field.stringValue = ""
            pkey(53)
        }
        at(0.3) { check(!capture.isVisible, "закрыто") }

        part = "new"
        func mouse(_ type: NSEvent.EventType, _ p: NSPoint) {
            guard let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: list().windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1) else { return }
            NSApp.postEvent(e, atStart: false)
        }
        func find<T: NSView>(_ type: T.Type, in v: NSView?) -> T? {
            guard let v else { return nil }
            return v as? T ?? v.subviews.lazy.compactMap { find(type, in: $0) }.first
        }
        func comment() -> CommentTextView? { find(CommentTextView.self, in: list().contentView) }
        func type(_ s: String) { for c in s { c == "\n" ? pkey(36) : key(0, String(c)) } }
        func find(_ text: String) -> Note? { m.notes.first { $0.text == text } }
        var asked: [String] = []
        at(0.3) {
            mark("22 комментарий с форматированием")
            dashboard.window?.contentView = nil   // те же строки в другом окне сбили бы координаты
            WordsText.framesForTest = [:]
            m.select(.inbox)
            if let s = store() {
                for t in ["Сосед обещал дрель", "Вернуть соседу стремянку", "Полить цветы"] {
                    _ = try? s.add(RuleParser().parse(t, people: s.people, today: Date()).draft(choosing: nil, source: .typed))
                }
            }
            capture.open()
        }
        at(0.3) { pkey(125) }
        at(0.5) { m.select(.inbox); find("Полить цветы").map { m.selectNote($0.id); m.sheet = .editNote($0.id) } }
        at(0.6) { check(comment() != nil, "в карточке есть комментарий"); key(48, "\t") }
        at(0.3) { check(list().firstResponder === comment(), "Tab из «Что» — в комментарий"); shot("n1-empty"); type("* роза\nфикус\n\nитог") }
        at(0.6) {
            check(comment()?.string == "• роза\n• фикус\nитог", "пункты: «\(comment()?.string ?? "")»")
            check(m.sheet != nil, "Enter в комментарии не закрыл карточку")
            comment()?.setSelectedRange(NSRange(location: 2, length: 4)); pkey(11, .command)
        }
        at(0.3) { comment()?.setSelectedRange(NSRange(location: 9, length: 5)); pkey(34, .command) }
        at(0.3) { comment()?.setSelectedRange(NSRange(location: 15, length: 4)); pkey(7, [.command, .shift]) }
        at(0.3) {
            check(comment()?.rich.markdown == "- **роза**\n- *фикус*\n~~итог~~", "⌘B ⌘I ⌘⇧X: «\(comment()?.rich.markdown ?? "")»")
            shot("n2-formatted"); key(6, "z", .command)
        }
        at(0.3) { check(comment()?.rich.markdown.hasSuffix("итог") == true && comment()?.rich.markdown.hasSuffix("~~") == false, "⌘Z вернул формат: «\(comment()?.rich.markdown ?? "")»"); pkey(36, .command) }
        at(0.5) {
            check(m.sheet == nil && find("Полить цветы")?.comment == "- **роза**\n- *фикус*\nитог", "⌘Enter сохранил: «\(find("Полить цветы")?.comment ?? "nil")»")
            shot("n3-list")
            find("Полить цветы").map { m.sheet = .editNote($0.id) }
        }
        at(0.5) { key(48, "\t") }
        at(0.3) { key(48, "\t") }
        at(0.3) { type("полил фикус"); key(36, "\r") }
        at(0.3) { check(m.sheet != nil && find("Полить цветы")?.statuses.count == 1, "Enter записал статус, карточка открыта"); type("осталась роза"); key(36, "\r") }
        at(0.3) { check(find("Полить цветы")?.statuses.map(\.text) == ["полил фикус", "осталась роза"], "второй статус подряд"); shot("n3b-statuses"); key(36, "\r") }
        at(0.4) {
            check(m.sheet == nil, "Enter в пустом статусе сохранил карточку"); shot("n3c-list")
            mark("23 слово — это человек")
            WordMenu.pickForTest = { asked.append($0) }
            // Список в «Я»: строки сверху вниз, первое слово — сразу за кружком.
            m.select(.inbox)
        }
        at(0.4) {
            let y = rowY("Сосед обещал дрель")
            mouse(.leftMouseDown, y)
        }
        at(0.15) { mouse(.leftMouseUp, rowY("Сосед обещал дрель")) }
        at(0.4) { check(asked.isEmpty && m.selectedNote == find("Сосед обещал дрель")?.id, "короткий клик только выделил"); mouse(.leftMouseDown, rowY("Сосед обещал дрель")) }
        at(0.7) { mouse(.leftMouseUp, rowY("Сосед обещал дрель")) }
        at(0.5) {
            check(asked == ["Сосед — новый человек"], "долгое нажатие спросило: \(asked)")
            let p = m.people.first { $0.name == "Сосед" }
            check(p != nil && m.openCount(p!.id) == 2, "у соседа обе заметки")
            check(m.inboxCount >= 1 && find("Полить цветы")?.personIds.isEmpty == true, "остальное осталось в «Я»")
            shot("n4-person")
            m.undo()
            check(m.people.allSatisfy { $0.name != "Сосед" }, "⌘Z вернул всё разом")
            asked = []
            WordsText.framesForTest = [:]
            find("Вернуть соседу стремянку").map { m.sheet = .editNote($0.id) }
        }
        at(0.6) {
            shot("n4b-card")
            let p = rowY("Вернуть соседу стремянку")
            let word = NSPoint(x: p.x + 55, y: p.y)   // второе слово
            mouse(.leftMouseDown, word); mouse(.leftMouseUp, word)
        }
        at(0.6) {
            check(asked == ["Сосед — новый человек"] && m.sheet == nil, "щелчок по слову в карточке: \(asked)")
            check(m.people.contains { $0.name == "Сосед" && m.openCount($0.id) == 2 }, "обе заметки у соседа")
            WordMenu.pickForTest = nil
            pkey(53)
        }
        at(0.4) {
            check(!capture.isVisible, "окошко закрыто")
            mark("24 настройки")
            check(settings.clearGlass && settings.veil == 0.65 && settings.shortcut == .standard, "значения по умолчанию")
            check(Shortcut.standard.label == "⌃⌥M", "подпись сочетания: \(Shortcut.standard.label)")
            check(!Shortcut(keyCode: 8, modifiers: 256).isUsable, "⌘C занять нельзя")
            settingsWindow.show()
        }
        at(0.8) {
            check(settingsWindow.window?.isKeyWindow == true, "окно настроек открыто")
            snapshotWindow(settingsWindow.window, "n5-settings")
            for language in Language.allCases where language != .ru {
                settings.language = language
                RunLoop.main.run(until: Date().addingTimeInterval(0.25))
                snapshotWindow(settingsWindow.window, "l-\(language.rawValue)")
            }
            check(panel().field.placeholderAttributedString?.string == "Quoi rappeler, et à qui…", "поле ввода по-французски: \(panel().field.placeholderAttributedString?.string ?? "")")
            check(NSApp.mainMenu?.items.first?.submenu?.items.last?.title == "Quitter" && settingsWindow.window?.title == "Réglages", "меню и заголовок по-французски")
            check(m.title == "Moi", "группа «Я»: \(m.title)")
            settings.language = .ru
            settings.phraseLanguage = .it
            check((m.parser as? RuleParser)?.language == .it, "язык фраз дошёл до разбора")
            settings.phraseLanguage = nil
            check((m.parser as? RuleParser)?.language == nil, "снова определяется сам")
            check(m.title == "Я" && UserDefaults(suiteName: defaultsName)?.string(forKey: "language") == "ru", "обратно русский, записано")
            settings.veil = 0.9
            check(capture.panelForTest.veil == 0.9 && UserDefaults(suiteName: defaultsName)?.double(forKey: "veil") == 0.9, "белизна применилась и записалась")
            key(13, "w", .command, window: settingsWindow.window)
        }
        at(0.5) { check(settingsWindow.window?.isVisible == false, "⌘W закрыл настройки") }
        func todayClick(_ p: NSPoint) {
            guard let w = capture.todayForTest else { return }
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
            }
        }
        at(0.3) {
            mark("25 виджет «Сегодня»")
            settings.veil = 0.65
            if let s = store() {
                let now = Date()
                let p = try? s.addPerson(name: "Вера")
                for (t, ago) in [("Оплатить счёт", 0), ("Отправить договор на подпись", 1), ("Забрать документы из офиса у метро до закрытия", 2), ("Продлить домен", 6)] {
                    _ = try? s.addNote(text: t, personIds: ago % 2 == 0 ? p.map { [$0.id] } ?? [] : [], due: Day(now.addingTimeInterval(-86400 * Double(ago))), source: .typed)
                }
            }
            capture.open()
        }
        at(0.3) { check(capture.todayForTest?.isVisible == false, "без списка виджета нет"); pkey(125) }
        at(0.7) {
            guard let w = capture.todayForTest else { return check(false, "виджет есть") }
            check(w.isVisible && w.frame.minX > list().frame.maxX && abs(w.frame.maxY - list().frame.maxY) < 1, "справа от списка, верх вровень: \(w.frame) / \(list().frame)")
            check(abs((list().frame.minX + w.frame.maxX) / 2 - panel().frame.midX) < 2, "ряд по центру под вводом")
            check(m.dueNotes(today: Day(Date())).prefix(1).map(\.text) == ["Продлить домен"], "самое просроченное сверху")
            snapshotWindow(w, "n6-today"); shot("n7-panel")
            todayClick(NSPoint(x: 120, y: w.frame.height - 52))   // текст первой строки
        }
        at(0.5) {
            check(capture.isVisible && list().isKeyWindow, "клик по виджету не закрыл окошко")
            check(selectedText() == "Продлить домен" && m.title == "Вера", "строка показала заметку: \(m.title) / \(selectedText())")
            todayClick(NSPoint(x: 21, y: (capture.todayForTest?.frame.height ?? 0) - 52))   // её кружок
        }
        at(0.5) {
            check(m.sheet != nil && list().firstResponder is NSTextView, "кружок спросил, что сделано; курсор в поле")
            type("оплатил"); key(36, "\r")
        }
        at(0.5) {
            check(find("Продлить домен")?.isDone == true && find("Продлить домен")?.statuses.last?.text == "оплатил", "Enter записал итог")
            m.undo()
            check(find("Продлить домен")?.isDone == false, "⌘Z вернул")
            key(126, ""); key(126, ""); key(126, ""); key(126, "")
        }
        at(0.4) {
            check(panel().isKeyWindow && capture.isVisible, "↑ с первой строки вернула в поле")
            key(3, "f", .command)
        }
        at(0.4) { check(list().isKeyWindow && list().firstResponder is NSTextView, "⌘F из поля — в поиск списка"); pkey(53) }
        at(0.4) { pkey(53) }
        at(0.4) { check(!capture.isVisible && !list().isVisible && capture.todayForTest?.isVisible == false, "виджет закрылся вместе с окошком") }

        for (phrase, hint) in [("Call Emma tomorrow", "Emma"), ("Chiamare Giulia domani", "Giulia"), ("Зателефонувати Оксані завтра", "Оксана")] {
            at(0.3) { if phrase.hasPrefix("Call") { mark("26 фразы на других языках") }; capture.open() }
            at(0.3) { capture.typeForTest(phrase) }
            at(0.4) { check(capture.hintForTest.contains(hint) , "\(phrase): «\(capture.hintForTest)»"); enter() }
            at(0.4) { check(personName(lastNote()) == hint && lastNote()?.due != nil, "записано: \(personName(lastNote()) ?? "Я"), срок \(lastNote()?.due?.description ?? "нет")") }
        }

        at(0.3) {
            mark("27 уточнение через Haiku (сеть — подставная)")
            check(!haiku.hasKey, "без ключа выключено")
            check(haiku.save(key: " test "), "ключ сохранён"); capture.open()
        }
        at(0.3) { capture.typeForTest("скажи чтобы аня спросила у Пети про визу завтра"); enter() }
        at(0.6) {
            check(personName(lastNote()) == "Аня" && lastNote()?.text == "Сказать, чтобы спросила у Пети про визу", "исправлено: \(personName(lastNote()) ?? "Я") / \(lastNote()?.text ?? "")")
            check(lastNote()?.due != nil, "срок правил сохранился")
            check(haiku.status == .works, "состояние: работает")
            m.undo()
            check(lastNote()?.text != "Сказать, чтобы спросила у Пети про визу" && lastNote()?.rawText.hasPrefix("скажи") == true, "⌘Z вернул решение правил, заметка на месте")
            capture.open()
        }
        at(0.3) { capture.typeForTest("Позвонить Вере офлайн"); enter() }
        at(0.6) {
            check(personName(lastNote()) == "Вера", "без сети — по правилам: \(personName(lastNote()) ?? "Я")")
            check(haiku.status == .failed(.offline), "состояние: нет связи")
            settingsWindow.show()
        }
        at(0.8) {
            snapshotWindow(settingsWindow.window, "n8-haiku")
            // Низ настроек: перенос на другой Mac и данные.
            func scrollViews(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? v.subviews.flatMap(scrollViews) }
            if let sv = settingsWindow.window?.contentView.flatMap(scrollViews)?.first, let doc = sv.documentView {
                doc.scroll(NSPoint(x: 0, y: doc.isFlipped ? doc.bounds.height : 0))
            }
        }
        at(0.5) { snapshotWindow(settingsWindow.window, "n8b-bottom"); haiku.removeKey(); settingsWindow.window?.close(); mark("28 первый запуск"); welcome.show() }
        at(0.8) {
            check(welcome.window?.isVisible == true, "окно показано"); snapshotWindow(welcome.window, "n9-welcome")
            settings.language = .de
        }
        at(0.5) { snapshotWindow(welcome.window, "n9-welcome-de"); settings.language = .ru; key(36, "\r", window: welcome.window) }
        at(0.6) { check(welcome.window?.isVisible == false && capture.isVisible, "«Попробовать» закрыло окно и открыло окошко"); pkey(53) }

        part = "stars"
        func click(_ w: NSWindow?, _ p: NSPoint, count: Int = 1) {
            guard let w else { return check(false, "окно для щелчка есть") }
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1) {
                    NSApp.postEvent(e, atStart: false)
                }
            }
        }
        var starIds: [UUID] = [], starNote: UUID?
        func order() -> [String] { m.activePeople.map(\.name).filter { ["Ясень", "Эльза", "Юлиан"].contains($0) } }
        at(0.3) {
            mark("31 имена со звёздочкой")
            guard let s = store() else { return check(false, "хранилище загружено") }
            starIds = ["Эльза", "Юлиан", "Ясень"].compactMap { try? s.addPerson(name: $0).id }
            starNote = (try? s.addNote(text: "Свежая заметка", personIds: [starIds[0]], source: .typed))?.id
            dashboard.show()
            m.select(.person(starIds[2]))
        }
        at(0.8) {
            let w = dashboard.window
            click(w, NSPoint(x: 262, y: (w?.contentView?.bounds.height ?? 0) - 27))   // имя в заголовке справа
        }
        at(0.8) {
            check(m.sheet == .editPerson(starIds[2]), "клик по имени открыл карточку: \(String(describing: m.sheet))")
            snapshot("s1-card")
            let sheet = dashboard.window?.attachedSheet
            click(sheet, NSPoint(x: 60, y: (sheet?.contentView?.bounds.height ?? 0) - 30))   // звёздочка
        }
        at(0.5) {
            check(m.person(starIds[2])?.isStarred == true, "звёздочка в карточке отметилась щелчком")
            check(order() == ["Ясень", "Эльза", "Юлиан"], "со звёздочкой — выше того, у кого свежая заметка: \(order())")
            snapshot("s2-card-starred")
            m.sheet = nil
            m.toggleStar(starIds[1])
        }
        at(0.6) {
            check(order() == ["Ясень", "Юлиан", "Эльза"], "вторая звёздочка — под первой: \(order())")
            check(m.moveStarred(starIds[1], onto: starIds[2]) && order() == ["Юлиан", "Ясень", "Эльза"], "перестановка: \(order())")
            m.undo()
            check(order() == ["Ясень", "Юлиан", "Эльза"], "⌘Z вернул порядок")
        }
        at(0.4) { snapshot("s3-list"); dashboard.window?.close(); capture.open() }
        at(0.3) { capture.expandForTest() }
        at(0.6) {
            shot("s4-panel")
            pkey(53)
            starIds.forEach { try? store()?.deletePerson($0) }
            if let starNote { try? store()?.delete(starNote); try? store()?.emptyTrash() }
        }

        part = "transfer"
        var exported: (people: [Person], notes: [Note])?
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("memka-selftest-\(UUID().uuidString).memka")
        at(0.3) {
            mark("29 перенос на другой Mac файлом")
            guard let s = store() else { return check(false, "хранилище загружено") }
            if s.notes.isEmpty {   // часть запущена отдельно
                let p = try? s.addPerson(name: "Лосев")
                _ = try? s.addNote(text: "вернуть зарядку", personIds: p.map { [$0.id] } ?? [], source: .typed)
            }
            settings.language = .de; settings.phraseLanguage = .it; settings.clearGlass = false; settings.veil = 0.8
            do { try transfer.write(to: file) } catch { check(false, "выгружено: \(error)") }
            exported = (s.people, s.notes)
            settings.language = .ru; settings.phraseLanguage = nil; settings.clearGlass = true; settings.veil = 0.65
            _ = try? s.addNote(text: "появилась после выгрузки", source: .typed)
            m.refresh()
        }
        at(0.3) {
            guard let s = store(), let exported, let data = try? Data(contentsOf: file), let t = try? Transfer.read(data) else {
                return check(false, "файл выгрузки читается")
            }
            check(!data.isEmpty && String(decoding: data, as: UTF8.self).contains("\"memka-transfer\""), "файл — выгрузка Memka")
            let q = TransferController.question(for: t, replacing: s.notes.filter { !$0.isDeleted }.count)
            check(q.contains("заметок — \(t.noteCount)") && q.contains("будут заменены"), "вопрос называет числа и предупреждает о замене: \(q)")
            do { try transfer.load(t, withSettings: true) } catch { check(false, "загружено: \(error)") }
            // Время в файле — до миллисекунд, как и в data.json; остальное должно совпасть точно.
            func same(_ a: Date?, _ b: Date?) -> Bool { a == nil ? b == nil : b.map { abs($0.timeIntervalSince(a!)) < 0.001 } ?? false }
            let notesMatch = s.notes.count == exported.notes.count && zip(s.notes, exported.notes).allSatisfy { x, y in
                x.id == y.id && x.text == y.text && x.rawText == y.rawText && x.personIds == y.personIds && x.comment == y.comment
                    && x.due == y.due && same(x.createdAt, y.createdAt) && same(x.doneAt, y.doneAt) && same(x.deletedAt, y.deletedAt)
            }
            let peopleMatch = s.people.map(\.id) == exported.people.map(\.id) && s.people.map(\.name) == exported.people.map(\.name)
            check(notesMatch && peopleMatch, "данные как в файле (\(s.notes.count) заметок, \(s.people.count) людей)")
            check(!texts().contains("появилась после выгрузки"), "лишняя заметка заменена")
            check(!m.canUndo, "отмена обнулена")
            let copies = (try? FileManager.default.contentsOfDirectory(atPath: s.backupsURL.path))?.filter { $0.hasPrefix("before-import-") } ?? []
            check(copies.count == 1, "копия прежних данных в backups: \(copies)")
            check(settings.language == .de && settings.phraseLanguage == .it && !settings.clearGlass && settings.veil == 0.8,
                  "настройки из файла: \(settings.language) \(String(describing: settings.phraseLanguage)) \(settings.clearGlass) \(settings.veil)")
            settings.language = .ru; settings.phraseLanguage = nil; settings.clearGlass = true; settings.veil = 0.65
            try? FileManager.default.removeItem(at: file)
        }

        part = "end"
        at(0.3) {
            mark("21 файл на диске")
            if let dir = store()?.directory {
                let reloaded = NoteStore(directory: dir)
                try? reloaded.load()
                check(reloaded.notes.map(\.text) == texts(), "перечитанный data.json совпадает с памятью (\(reloaded.notes.count) заметок)")
                if only == nil { check(reloaded.notes.count == 44, "всего 44 заметки") }
                if only == nil { check(reloaded.people.map(\.name).sorted() == ["Emma", "Giulia", "Аня", "Вера", "Донец", "Иван", "Маша", "Оксана", "Ольга", "Петя", "Соня", "Сосед"],
                      "люди: \(reloaded.people.map(\.name))") }
                try? FileManager.default.removeItem(at: dir)
            }
            pb.clearContents()
            if !savedClipboard.isEmpty { pb.writeObjects(savedClipboard) }

            if failures.isEmpty {
                Log.write("==== SELFTEST PASSED")
            } else {
                Log.write("==== SELFTEST FAILED (\(failures.count)):\n" + failures.map { "  - \($0)" }.joined(separator: "\n"))
            }
            exit(failures.isEmpty ? 0 : 1)
        }
    }
}
