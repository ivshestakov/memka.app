import AppKit
import MemkaCore
import SwiftUI

/// Окно дешборда. Клавиши разбирает само, по кодам — поэтому работают и в русской раскладке.
/// Пока идёт ввод текста (поиск), обычные клавиши достаются полю; карточки — отдельные окна, сюда не попадают.
final class DashboardWindow: NSWindow {
    var onKey: ((NSEvent) -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !event.modifierFlags.contains(.command), !(firstResponder is NSTextView),
           attachedSheet == nil, onKey?(event) == true { return }
        super.sendEvent(event)
    }

    /// ⌘-сочетания приходят сюда раньше главного меню.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.modifierFlags.contains(.command), attachedSheet == nil, onKey?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

final class DashboardController: NSObject {
    let model: DashboardModel
    private let ui = DashboardUI(compact: false)
    private(set) var window: DashboardWindow?
    /// Новая заметка: открыть окошко захвата, nil — без человека.
    var onNewNote: ((Person?) -> Void)?

    init(store: NoteStore) {
        model = DashboardModel(store: store)
        super.init()
        store.onChange = { [weak self] in self?.model.refresh() }
    }

    /// Тот же список для окошка ввода.
    func makeView(ui: DashboardUI, newNote: @escaping () -> Void) -> NSView {
        let root = DashboardView(model: model, ui: ui, newNote: newNote)
        let view = ui.compact ? FirstClickHostingView(rootView: root) : NSHostingView(rootView: root)
        view.sizingOptions = []   // размером управляет окошко
        return view
    }

    /// Модель одна, а показать карточку должен только один: окошко (`other`) или окно (nil).
    func setActive(_ other: DashboardUI?) {
        if let other, other !== current { model.sheet = nil }
        current.isActive = false
        current = other ?? ui
        current.isActive = true
    }
    private lazy var current: DashboardUI = ui

    /// Список показали — пора проверить, нет ли нового с других устройств.
    var onShow: (() -> Void)?

    func show() {
        onShow?()
        if window == nil { build() }
        setActive(nil)
        model.refresh()
        ui.today = Day(Date())
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        // SwiftUI отдаёт фокус первому полю (поиску) — а нужны стрелки.
        DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(nil) }
    }

    /// Клик по иконке: открыть, а если окно уже впереди — закрыть.
    func toggle() {
        if let window, window.isVisible, window.isKeyWindow { window.close() } else { show() }
    }

    private func build() {
        let w = DashboardWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 540),
                                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                backing: .buffered, defer: false)
        w.title = "Memka"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 560, height: 360)
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        w.contentView = makeView(ui: ui, newNote: { [weak self] in self?.newNote() })
        ui.unfocus = { [weak w] in w?.makeFirstResponder(nil) }
        w.onKey = { [weak self, weak w] e in
            guard let self, let w else { return false }
            return self.handle(e, typing: w.firstResponder is NSTextView, searchUI: self.ui,
                               newNote: { self.newNote() }, close: { w.close() })
        }
        w.center()
        w.setFrameAutosaveName("Dashboard")
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: w, queue: .main) { [weak self] _ in
            self?.ui.today = Day(Date())   // окно могло простоять открытым до завтра
        }
        window = w
    }

    private func newNote() {
        var person: Person?
        if !model.isSearching, case .person(let id) = model.section, let p = model.person(id), p.archivedAt == nil { person = p }
        onNewNote?(person)
    }

    // MARK: Клавиши

    /// Общие клавиши окна и окошка. `typing` — фокус в текстовом поле.
    func handle(_ e: NSEvent, typing: Bool, searchUI: DashboardUI, newNote: () -> Void, close: () -> Void) -> Bool {
        let shift = e.modifierFlags.contains(.shift)
        let note = model.selectedNote
        if e.modifierFlags.contains(.command) {
            // Пока печатают в поиске, ⌘Z и ⌘⌫ относятся к тексту.
            switch e.keyCode {
            case 6 where !typing: shift ? model.redo() : model.undo()     // Z
            case 3: searchUI.searchFocus += 1                                  // F
            case 46: if let note, model.note(note)?.isDeleted == false { model.sheet = .moveNote(note) }   // M
            case 45: newNote()                                             // N
            case 13: close()                                      // W
            default: return false
            }
            return true
        }
        guard e.modifierFlags.intersection([.control, .option]).isEmpty else { return false }
        let inNotes = model.pane == .notes || model.isSearching
        switch e.keyCode {
        case 126: model.move(by: -1)                                       // ↑
        case 125: model.move(by: 1)                                        // ↓
        case 124: model.focusNotes()                                       // →
        case 123: model.pane = .people                                     // ←
        case 48: if inNotes || shift { model.pane = .people } else { model.focusNotes() }   // Tab
        case 49:                                                           // пробел
            guard inNotes, let note else { return true }
            model.note(note)?.isDeleted == true ? model.restore(note) : model.askDone(note)
        case 36, 76:                                                       // Enter
            if inNotes {
                if let note, model.note(note)?.isDeleted == false { model.sheet = .editNote(note) }
            } else if case .person(let id) = model.section { model.sheet = .editPerson(id) }
        case 51, 117: if inNotes, let note { model.delete(note) }          // ⌫
        case 53: if model.isSearching { model.query = "" } else { close() }   // Esc
        default: return false
        }
        return true
    }
}

/// Мелочи окна, которым не место в модели.
@Observable final class DashboardUI {
    /// В окошке ввода: прозрачный фон, уже, карточки — слоем внутри.
    let compact: Bool
    var isActive: Bool
    @ObservationIgnored var unfocus: () -> Void = {}
    init(compact: Bool) {
        self.compact = compact
        isActive = !compact
    }
    var searchFocus = 0
    var today = Day(Date())
}
