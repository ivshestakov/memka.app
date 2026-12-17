import AppKit
import MemkaCore

/// Самопроверка вида «Сегодня» при смене числа дел. Клавиатуру не забирает: `SELFTEST_ONLY=today`.
enum TodayProbe {
    static func run(store: NoteStore, model: DashboardModel) {
        let base = NSPanel(contentRect: NSRect(x: 500, y: 600, width: 200, height: 82), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        base.level = .statusBar
        base.orderFrontRegardless()
        let ui = DashboardUI(compact: true)
        var settingsAsked = false
        let panel = TodayPanel(model: model, ui: ui, clearGlass: true, veil: 0.65) { settingsAsked = true }
        var bad = 0
        /// Щелчок по строке «Настройки» внизу окошка.
        func clickSettings() {
            let p = NSPoint(x: 50, y: 16)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    NSApp.postEvent(e, atStart: false)
                }
            }
        }
        func show() {
            panel.place(x: base.frame.maxX + 12, top: base.frame.maxY, maxHeight: 430)
            panel.show(with: base)
        }
        func report(_ what: String) {
            // Содержимое ровно в размер окна и верх на месте — иначе край обрезан.
            let inner = panel.content.subviews.first?.frame.height ?? 0
            let ok = abs(inner - panel.frame.height) < 1 && abs(panel.content.frame.height - panel.frame.height) < 1
                && abs(panel.frame.maxY - base.frame.maxY) < 1
            if !ok { bad += 1 }
            Log.write("     \(ok ? "✓" : "✗ FAIL") \(what): окно \(Int(panel.frame.height)), содержимое \(Int(inner))")
            if let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] {
                let t = Process()
                t.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                t.arguments = ["-x", "-o", "-l\(panel.windowNumber)", "\(dir)/t-\(what).png"]
                try? t.run(); t.waitUntilExit()
            }
        }
        func add(_ n: Int) { for i in 0..<n { _ = try? store.addNote(text: "Дело \(i) с довольно длинным текстом на две строки", due: Day(Date().addingTimeInterval(-86400 * Double(i % 4))), source: .typed) } }
        let steps: [(String, () -> Void)] = [
            ("0empty", { show() }),
            ("1three", { add(3) }),
            ("2reopen", { panel.hide(); show() }),
            ("3hidden-more", { panel.hide(); add(2); show() }),
            ("4less", { model.dueNotes(today: ui.today).prefix(3).forEach { model.toggleDone($0.id) } }),
            ("5hidden-less", { panel.hide(); model.dueNotes(today: ui.today).prefix(1).forEach { model.toggleDone($0.id) }; show() }),
            ("6many", { add(14) }),
            ("7reopen-many", { panel.hide(); show() }),
            ("8settings", { clickSettings() }),
        ]
        func next(_ i: Int) {
            guard i < steps.count else { Log.write(bad == 0 ? "==== SELFTEST PASSED" : "==== SELFTEST FAILED (\(bad))"); exit(bad == 0 ? 0 : 1) }
            steps[i].1()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                report(steps[i].0)
                if steps[i].0 == "8settings" {
                    if !settingsAsked { bad += 1 }
                    Log.write("     \(settingsAsked ? "✓" : "✗ FAIL") «Настройки» под «Сегодня» нажимаются")
                }
                next(i + 1)
            }
        }
        next(0)
    }
}
