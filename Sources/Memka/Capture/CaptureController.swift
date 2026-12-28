import AppKit
import MemkaCore

/// Логика окошка захвата.
/// - Короткое нажатие хоткея → режим текста: Enter — сохранить, Esc или клик мимо — закрыть (текст → черновик).
/// - Удержание → по отпусканию: текст есть — сохранить; пусто — ждать вставку диктовки до 3 с, потом режим текста.
/// - Под полем — подсказка разбора; Tab/⇧Tab — другой человек или «Я»; после `@префикс` Tab дописывает имя.
final class CaptureController: NSObject, NSTextFieldDelegate {
    enum Mode: String { case idle, pressing, text, held, waitingAfterRelease }

    static let holdThreshold: TimeInterval = 0.35
    static let waitAfterRelease: TimeInterval = 3.0
    static let pasteSettle: TimeInterval = 0.4
    /// Закрыли окошко с текстом, не сохранив, — он вернётся при следующем открытии в течение 10 минут.
    static let draftLifetime: TimeInterval = 600

    static let parseDelay: TimeInterval = 0.1

    /// Сохранить заметку. `false` — не удалось: текст остаётся черновиком.
    var onSave: ((NoteDraft) -> Bool)?
    var parser: NoteParser?
    /// Известные люди — для разбора и автодополнения.
    var people: () -> [Person] = { [] }

    /// Список заметок, который раскрывается под полем.
    var dashboard: DashboardController? { didSet { attachList() } }
    /// Кнопка «Настройки» под «Сегодня».
    var onSettings: (() -> Void)?
    var onShow: (() -> Void)?
    private let listUI = DashboardUI(compact: true)

    var clearGlass: Bool { didSet { if oldValue != clearGlass { rebuildPanel() } } }
    var veil: CGFloat { didSet { panel.veil = veil; [list, today].forEach { $0?.veil = GlassPanel.listVeil(veil) } } }

    private var panel: CapturePanel!
    /// Под окошком ввода: слева люди и заметки, справа «Сегодня».
    private var list: ListPanel?
    private var today: TodayPanel?
    private(set) var isExpanded = false
    private var resignObserver: NSObjectProtocol?
    private var hasKeyboard: Bool { panel.isKeyWindow || list?.isKeyWindow == true }
    private(set) var mode: Mode = .idle { didSet { if oldValue != mode { Log.write("capture: \(oldValue.rawValue) → \(mode.rawValue)") } } }
    /// `expires == false` — текст не удалось сохранить: держим до перезапуска, а не 10 минут.
    private var draft: (text: String, at: Date, expires: Bool)?
    /// В окошке сейчас текст, который не удалось сохранить, — при закрытии он снова не должен истекать.
    private var showingUnsaved = false
    private var isDown = false
    private var pressTime: TimeInterval = 0
    private var lastLength = 0
    /// Подставлено дешбордом («@Маша»): само по себе — не заметка и не черновик.
    private var prefill = ""
    private var holdTimer: Timer?
    private var waitTimer: Timer?
    private var settleTimer: Timer?
    private var parseTimer: Timer?

    /// Кому отнести заметку: как решил разбор, «Я» (`inbox`) или конкретный кандидат (выбран Tab).
    private enum Choice: Equatable { case auto, inbox, person(PersonCandidate.Kind) }
    private var choice: Choice = .auto
    private var parsed: ParsedNote?

    init(clearGlass: Bool, veil: CGFloat) {
        self.clearGlass = clearGlass
        self.veil = veil
        super.init()
        shield.onClick = { [weak self] in
            // Пока держат хоткей, клик мимо не сбивает запись.
            guard let self, self.mode != .pressing, self.mode != .held else { return }
            Log.write("capture: dismissed by click outside")
            self.cancel()
        }
        rebuildPanel()
    }

    /// Сменили язык: поле и списки собираются заново.
    func languageChanged() { rebuildPanel() }

    private func rebuildPanel() {
        if panel?.isVisible == true { cancel() }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        panel = CapturePanel(clearGlass: clearGlass, veil: veil)
        panel.field.delegate = self
        panel.onListKey = { [weak self] in self?.listKey($0) ?? false }
        panel.onScroll = { [weak self] in self?.scroll($0) ?? false }
        attachList()
        // Клик мимо окошка (другое приложение, рабочий стол, строка меню) → окошко теряет ключевой статус → закрываем.
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, let window = note.object as? NSWindow, window === self.panel || window === self.list else { return }
            DispatchQueue.main.async { [weak self] in
                // Клавиатура перешла между вводом и списком — это не клик мимо.
                guard let self, self.panel.isVisible, !self.hasKeyboard else { return }
                // Во время удержания не закрываем: оверлей диктовки может на миг забрать фокус.
                guard self.mode == .text else {
                    Log.write("capture: lost key during \(self.mode.rawValue) — kept open")
                    return
                }
                Log.write("capture: dismissed by click outside")
                self.cancel()
            }
        }
    }

    // MARK: Хоткей

    /// `time` — время самого события (секунды с загрузки системы), не его обработки.
    func hotKey(_ phase: HotKey.Phase, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        switch phase {
        case .pressed:
            guard !isDown else { return }   // автоповтор Carbon-хоткея
            isDown = true
            pressTime = time
            if !panel.isVisible { show() }
            mode = .pressing
            holdTimer?.invalidate()
            holdTimer = Timer.scheduledTimer(withTimeInterval: Self.holdThreshold, repeats: false) { [weak self] _ in
                guard let self, self.isDown else { return }
                self.mode = .held
            }
        case .released:
            guard isDown else { return }
            isDown = false
            holdTimer?.invalidate()
            Log.write(String(format: "capture: key held %.2fs", time - pressTime))
            // Окошко уже закрыли (Esc/Enter), пока хоткей был зажат — отпускание ничего не делает.
            guard mode != .idle, panel.isVisible else { return }
            if time - pressTime < Self.holdThreshold {
                mode = .text
            } else if !trimmedText.isEmpty {
                save(source: .held)
            } else {
                mode = .waitingAfterRelease
                waitTimer?.invalidate()
                waitTimer = Timer.scheduledTimer(withTimeInterval: Self.waitAfterRelease, repeats: false) { [weak self] _ in
                    guard let self, self.mode == .waitingAfterRelease else { return }
                    self.mode = .text
                }
            }
        }
    }

    /// Открыть в режиме текста (пункт меню).
    func open(prefill: String = "") {
        guard !panel.isVisible else { return }
        show()
        // Черновик важнее заготовки.
        if panel.field.stringValue.isEmpty, !prefill.isEmpty {
            self.prefill = prefill.trimmingCharacters(in: .whitespaces)
            panel.field.currentEditor()?.insertText(prefill)
        }
        mode = .text
    }

    /// Клик по иконке: окошко сразу с людьми и «Сегодня», клавиатура у поля. Открыто — закрыть.
    func toggleFromStatusItem() {
        // Клик по строке меню сначала снимает с окошка клавиатуру, и оно закрывается само — это и было закрытие.
        if panel.isVisible || Date().timeIntervalSince(closedAt) < 0.5 {
            if panel.isVisible { Log.write("capture: closed by status item"); cancel() }
            return
        }
        open()
        setExpanded(true)
        panel.makeKey()
        panel.makeFirstResponder(panel.field)
    }

    // MARK: Окошко

    private var trimmedText: String { panel.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func show() {
        onShow?()
        if let d = draft, !d.expires || Date().timeIntervalSince(d.at) < Self.draftLifetime {
            panel.field.stringValue = d.text
            showingUnsaved = !d.expires
        } else {
            panel.field.stringValue = ""
            showingUnsaved = false
        }
        draft = nil
        choice = .auto
        lastLength = (panel.field.stringValue as NSString).length
        reparse()
        panel.placeOnActiveScreen()
        watchScrollOutside(true)
        shield.show()
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(panel.field)
        if let editor = panel.field.currentEditor() {   // курсор в конец восстановленного черновика
            editor.selectedRange = NSRange(location: (panel.field.stringValue as NSString).length, length: 0)
        }
    }

    private func hide() {
        prefill = ""
        if isExpanded { setExpanded(false) }
        [holdTimer, waitTimer, settleTimer, parseTimer].forEach { $0?.invalidate() }
        watchScrollOutside(false)
        shield.hide()
        panel.orderOut(nil)
        mode = .idle
        closedAt = Date()
    }
    private var closedAt = Date.distantPast

    private func save(source: NoteSource) {
        let value = trimmedText
        guard !value.isEmpty, value != prefill else { hide(); return }
        // Разбираем заново: подсказка могла не успеть обновиться (вставка диктовки прямо перед сохранением).
        let note: NoteDraft
        if let p = parser?.parse(value, people: people(), today: Date()) {
            note = p.draft(choosing: chosen(in: p), source: source)
        } else {
            note = NoteDraft(rawText: value, text: value, source: source)
        }
        let ok = onSave?(note) ?? false
        let target = note.newPersonName != nil ? "new person" : note.personIds.isEmpty ? "me" : "person"
        Log.write("capture: save \(source.rawValue) len=\(value.count) → \(target)\(note.due != nil ? " +due" : "")\(note.comment != nil ? " +comment" : "") \(ok ? "ok" : "FAILED, kept as draft")")
        draft = ok ? nil : (value, Date(), false)
        // Раскрыт список — остаёмся: новая заметка появляется в нём выделенной, можно писать следующую.
        if ok, isExpanded, source == .typed, let dashboard {
            draft = nil
            prefill = ""
            showingUnsaved = false
            choice = .auto
            panel.field.stringValue = ""
            lastLength = 0
            dashboard.model.revealLastAdded()
            reparse()
            return
        }
        hide()
    }

    private func cancel() {
        let value = trimmedText
        // Пустое поле — пользователь сам стёр текст, черновик не нужен.
        draft = value.isEmpty || value == prefill ? nil : (value, Date(), !showingUnsaved)
        // По журналу видно, можно ли перезапускать приложение, не потеряв черновик.
        Log.write("capture: closed, draft \(draft == nil ? "none" : "len=\(value.count)")")
        hide()
    }

    /// Набранный, но не сохранённый текст: в открытом окошке или в черновике, который ещё не истёк.
    var unsavedText: String? {
        if panel.isVisible { return trimmedText.isEmpty || trimmedText == prefill ? nil : trimmedText }
        guard let d = draft, !d.expires || Date().timeIntervalSince(d.at) < Self.draftLifetime else { return nil }
        return d.text
    }

    func restoreDraft(_ text: String, at: Date) { draft = (text, at, true) }

    // MARK: NSTextFieldDelegate

    func controlTextDidChange(_ obj: Notification) {
        parseTimer?.invalidate()
        parseTimer = Timer.scheduledTimer(withTimeInterval: Self.parseDelay, repeats: false) { [weak self] _ in self?.reparse() }
        let length = (panel.field.stringValue as NSString).length
        let typedByHand = abs(length - lastLength) <= 1
        lastLength = length
        guard mode == .waitingAfterRelease else { return }
        // Набирают руками — не сохраняем на паузе, ждём Enter.
        if typedByHand {
            settleTimer?.invalidate()
            mode = .text
            return
        }
        // Диктовка вставила текст после отпускания — даём ей закончить и сохраняем.
        settleTimer?.invalidate()
        settleTimer = Timer.scheduledTimer(withTimeInterval: Self.pasteSettle, repeats: false) { [weak self] _ in
            guard let self, self.mode == .waitingAfterRelease else { return }
            self.save(source: .held)
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            save(source: .typed)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            cancel()
            return true
        case #selector(NSResponder.moveDown(_:)):
            setExpanded(true)
            focusList()
            return true
        case #selector(NSResponder.insertTab(_:)):
            if !completeMention() { cycle(+1) }
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            cycle(-1)
            return true
        default:
            return false
        }
    }

    // MARK: Список заметок под полем

    /// Сколько прокручено за текущий жест.
    private var scrollTotal = CGVector.zero
    /// Жест начался при открытом окошке. Прокрутку, начатую раньше, не считаем.
    private var gestureLive = false
    /// Жест, который раскрыл список: его остаток не должен прокрутить сам список.
    private var swallowingGesture = false
    private var lastWheelTime: TimeInterval = 0
    private var scrollMonitors: [Any] = []
    private let shield = ScrollShield()

    private func attachList() {
        guard let dashboard else { return }
        listUI.unfocus = { [weak self] in self?.focusList() }
        today?.hide()
        list?.hide()
        let listVeil = GlassPanel.listVeil(veil)
        today = TodayPanel(model: dashboard.model, ui: listUI, clearGlass: clearGlass, veil: listVeil) { [weak self] in
            Log.write("capture: settings from Today")
            self?.cancel()   // как Esc: набранное остаётся черновиком
            self?.onSettings?()
        }
        let list = ListPanel(clearGlass: clearGlass, veil: listVeil)
        list.fill(with: dashboard.makeView(ui: listUI, newNote: { [weak self] in self?.focusField() }))
        list.onKey = { [weak self] in self?.listKey($0) ?? false }
        self.list = list
    }

    private func setExpanded(_ expanded: Bool) {
        guard let dashboard, let list, let today, expanded != isExpanded else { return }
        isExpanded = expanded
        if expanded {
            // Удерживают хоткей и листают — это уже работа со списком, по отпусканию не закрываем.
            [holdTimer, waitTimer, settleTimer].forEach { $0?.invalidate() }
            isDown = false
            mode = .text
            listUI.today = Day(Date())
            dashboard.model.refresh()
        } else {
            dashboard.model.sheet = nil
            dashboard.model.query = ""
        }
        dashboard.setActive(expanded ? listUI : nil)
        if expanded {
            placeRow(list, today)
            let animated = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            list.show(with: panel, animated: animated)
            today.show(with: panel, animated: animated)
        } else {
            list.makeFirstResponder(nil)
            list.hide()
            today.hide()
        }
        updateHint()
        Log.write("capture: list \(expanded ? "opened" : "closed")")
    }

    /// Ряд из двух окошек по центру под вводом; на узком экране — сдвинут, чтобы поместиться.
    private func placeRow(_ list: ListPanel, _ today: TodayPanel) {
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame
        let gap = GlassPanel.gap
        let width = ListPanel.size.width + gap + TodayPanel.width
        let x = max(min(panel.frame.midX - width / 2, visible.maxX - gap - width), visible.minX + gap).rounded()
        let top = panel.frame.minY - gap
        let height = min(ListPanel.size.height, top - visible.minY - gap)
        list.setFrame(NSRect(x: x, y: top - height, width: ListPanel.size.width, height: height), display: true)
        today.place(x: x + ListPanel.size.width + gap, top: top, maxHeight: height)
    }

    /// Клавиатуру — списку, без курсора в его полях.
    private func focusList() {
        guard isExpanded, let list else { return }
        if !list.isKeyWindow { list.makeKey() }
        list.makeFirstResponder(nil)
    }

    private func focusField() {
        if !panel.isKeyWindow { panel.makeKey() }
        panel.makeFirstResponder(panel.field)
        moveCursorToEnd()
    }

    private func moveCursorToEnd() {
        panel.field.currentEditor()?.selectedRange = NSRange(location: (panel.field.stringValue as NSString).length, length: 0)
    }

    private func listKey(_ e: NSEvent) -> Bool {
        guard let dashboard, let list, isExpanded else { return false }
        if dashboard.model.sheet != nil { return false }
        if !e.modifierFlags.contains(.command) {
            switch e.keyCode {
            case 126 where dashboard.model.isAtTop: focusField(); return true          // ↑ с первой строки — в поле
            case 53 where !dashboard.model.isSearching: cancel(); return true   // Esc
            default: break
            }
        }
        let fromField = panel.isKeyWindow
        defer {
            // ⌘F и ⌘M нажали в поле ввода: поиск и карточка — в списке, клавиатура нужна ему.
            if fromField, dashboard.model.sheet != nil || e.keyCode == 3 { list.makeKey() }
        }
        return dashboard.handle(e, typing: fromField || list.firstResponder is NSTextView, searchUI: listUI,
                                newNote: { [weak self] in self?.focusField() }, close: { [weak self] in self?.cancel() })
    }

    /// Прокрутка мимо окошка: над подложкой (`ScrollShield`) — локальный монитор, над плавающими окнами
    /// других приложений, которые выше неё, — глобальный. Разрешений для прокрутки не нужно.
    private func watchScrollOutside(_ on: Bool) {
        scrollMonitors.forEach(NSEvent.removeMonitor)
        scrollMonitors = []
        guard on else { return }
        gestureLive = false
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] in self?.scrollOutside($0) }) {
            scrollMonitors.append(m)
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in
            if let self, e.window !== self.panel { self.scrollOutside(e) }
            return e
        }) { scrollMonitors.append(m) }
    }

    func scrollOutside(_ e: NSEvent) {
        // Держат хоткей и диктуют — прокрутка чужого окна не должна сбивать запись.
        guard panel.isVisible, mode == .text else { return }
        _ = scroll(e)
    }

    /// Пальцы вниз — список «вытягивается» из-под поля. Обратно жестом не сворачивается: только закрыть окошко (Esc, клик мимо).
    /// true — жест наш, дальше не пускать.
    private func scroll(_ e: NSEvent) -> Bool {
        guard dashboard != nil else { return false }
        // У колеса мыши и некоторых драйверов фаз нет: новый жест — после паузы.
        let phaseless = e.phase.isEmpty && e.momentumPhase.isEmpty
        if e.phase == .began || (phaseless && (!gestureLive || abs(e.timestamp - lastWheelTime) > 0.25)) {
            gestureLive = true
            swallowingGesture = false
            scrollTotal = .zero
        }
        if phaseless { lastWheelTime = e.timestamp }
        if swallowingGesture { return true }
        if isExpanded { return false }   // дальше листается сам список
        guard gestureLive, e.momentumPhase.isEmpty else { return true }
        scrollTotal.dx += e.scrollingDeltaX
        scrollTotal.dy += e.scrollingDeltaY
        let threshold: CGFloat = e.hasPreciseScrollingDeltas ? 24 : 0.1
        let vertical = abs(scrollTotal.dy) > abs(scrollTotal.dx)   // жесты «назад/вперёд» не наши
        if vertical, scrollTotal.dy > threshold { swallowingGesture = true; setExpanded(true) }
        return true
    }

    // MARK: Разбор и подсказка

    private func reparse() {
        parseTimer?.invalidate()
        parsed = parser?.parse(panel.field.stringValue, people: people(), today: Date())
        updateHint()
    }

    private func chosen(in p: ParsedNote) -> PersonCandidate? {
        switch choice {
        case .auto: return p.defaultCandidate
        case .inbox: return nil
        // Выбранный кандидат пропал после правки текста — снова как решил разбор.
        case .person(let kind): return p.candidates.first { $0.kind == kind } ?? p.defaultCandidate
        }
    }

    /// Tab: следующий кандидат, после последнего — «Я», потом снова первый.
    private func cycle(_ step: Int) {
        reparse()
        guard let p = parsed, !p.candidates.isEmpty else { return }
        let options: [Choice] = p.candidates.map { .person($0.kind) } + [.inbox]
        let current: Choice = chosen(in: p).map { .person($0.kind) } ?? .inbox
        let index = options.firstIndex(of: current) ?? 0
        choice = options[(index + step + options.count) % options.count]
        updateHint()
    }

    /// `@префикс` прямо перед курсором.
    private func mentionPrefix() -> (range: NSRange, prefix: String)? {
        guard let editor = panel.field.currentEditor() else { return nil }
        let sel = editor.selectedRange
        guard sel.length == 0 else { return nil }
        let before = (panel.field.stringValue as NSString).substring(to: sel.location)
        guard let at = before.lastIndex(of: "@") else { return nil }
        let prefix = before[before.index(after: at)...]
        guard prefix.allSatisfy({ $0.isLetter || $0 == "-" }) else { return nil }
        let start = (String(before[..<before.index(after: at)]) as NSString).length
        return (NSRange(location: start, length: sel.location - start), String(prefix))
    }

    private func mentionCompletions() -> [Person] {
        guard let m = mentionPrefix() else { return [] }
        return RuleParser.completions(for: m.prefix, people: people())
    }

    /// Дописывает имя первого подходящего человека после `@`.
    private func completeMention() -> Bool {
        guard let m = mentionPrefix(), let person = mentionCompletions().first,
              let editor = panel.field.currentEditor() as? NSTextView else { return false }
        editor.insertText(person.name + " ", replacementRange: m.range)
        choice = .auto
        reparse()
        return true
    }

    private func updateHint() {
        panel.hint.stringValue = hintText()
    }

    private func hintText() -> String {
        let completions = mentionCompletions()
        if let m = mentionPrefix(), !(completions.isEmpty && RuleParser.isMe(m.prefix)) {
            return completions.isEmpty ? L("@ — новый человек: допишите имя")
                : "@ " + completions.map(\.name).joined(separator: " · ") + "   ⇥ " + L("дописать")
        }
        guard let p = parsed, !trimmedText.isEmpty else { return isExpanded ? L("Enter — записать · Esc — закрыть") : L("@имя — указать человека · ↓ или прокрутка — все заметки") }
        let candidate = chosen(in: p)
        var parts: [String]
        switch candidate?.kind {
        case .known(let id)?: parts = ["→ " + (people().first { $0.id == id }?.name ?? "?")]
        case .new(let name)?: parts = ["→ " + L("новый: {0}", name) + (candidate!.confidence == .low ? "?" : "")]
        case nil: parts = ["→ " + Note.meTitle]
        }
        if let due = p.due { parts.append(Self.format(due)) }
        if let comment = p.comment { parts.append(L("комментарий: {0}", comment)) }
        var line = parts.joined(separator: " · ")
        if !p.candidates.isEmpty { line += p.candidates.count > 1 || candidate == nil ? "   ⇥ " + L("другой") : "   ⇥ " + L("в «{0}»", Note.meTitle) }
        return line
    }

    private static var dueFormatters: [Language: DateFormatter] = [:]

    static func format(_ day: Day) -> String {
        guard let date = day.date else { return day.description }
        let language = Language.current
        let f = dueFormatters[language] ?? {
            let f = DateFormatter()
            f.locale = language.locale
            f.setLocalizedDateFormatFromTemplate("EEEEEE d MMM")
            dueFormatters[language] = f
            return f
        }()
        let s = f.string(from: date).replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "")
        // По-немецки и по-английски дни и месяцы пишут с заглавной.
        return language == .de || language == .en ? s : s.lowercased()
    }

    // MARK: Для самопроверки

    var hintForTest: String { panel.hint.stringValue }

    var isVisible: Bool { panel.isVisible }
    var isFieldFocusedForTest: Bool { panel.isKeyWindow && panel.field.currentEditor() != nil }
    func forgetCloseForTest() { closedAt = .distantPast }
    var panelForTest: CapturePanel { panel }
    var todayForTest: TodayPanel? { today }
    var shieldWindowsForTest: [NSWindow] { shield.windows }
    var currentText: String { panel.field.stringValue }
    var listForTest: ListPanel? { list }
    func expandForTest() { setExpanded(true) }
    /// Окошко, у которого клавиатура.
    var keyPanelForTest: GlassPanel { list?.isKeyWindow == true ? list! : panel }
    func typeForTest(_ s: String) { panel.field.currentEditor()?.insertText(s) }
}
