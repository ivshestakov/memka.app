import AppKit
import MemkaCore

/// Снимок для сайта и README: выдуманные люди, английский интерфейс, свой фон вместо рабочего стола.
/// `SELFTEST_ONLY=demo SNAPSHOT_DIR=… Memka --selftest`
enum DemoShot {
    private static var backdrop: NSWindow?

    static func run(capture: CaptureController, settings: AppSettings, store: NoteStore, model: DashboardModel) {
        settings.language = .en
        let today = Date()
        func day(_ n: Int) -> Day { Day(today.addingTimeInterval(86400 * Double(n))) }
        func add(_ person: Person?, _ text: String, _ due: Int? = nil, comment: String? = nil) {
            _ = try? store.addNote(text: text, personIds: person.map { [$0.id] } ?? [], comment: comment, due: due.map(day), source: .typed)
        }
        let luca = try? store.addPerson(name: "Luca"), sofia = try? store.addPerson(name: "Sofia"), emma = try? store.addPerson(name: "Emma")
        add(nil, "Renew passport", 12)
        add(nil, "Water the plants", 0)
        add(luca, "Give back the drill", -2)
        add(luca, "Ask for the name of that bakery")
        add(sofia, "Congratulate on the new job", -1)
        add(emma, "Book a table for her birthday", 3, comment: "- **window seat**\n- no mushrooms, *she is allergic*")
        add(emma, "Send the photos from the lake", 0)
        add(emma, "Ask about the moving boxes")

        let frame = (NSScreen.main ?? NSScreen.screens[0]).frame
        let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)   // выше обычных окон, ниже наших
        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        let gradient = CAGradientLayer()
        gradient.frame = view.bounds
        gradient.colors = [NSColor(srgbRed: 0.98, green: 0.72, blue: 0.55, alpha: 1), NSColor(srgbRed: 0.80, green: 0.52, blue: 0.78, alpha: 1),
                           NSColor(srgbRed: 0.33, green: 0.42, blue: 0.86, alpha: 1)].map(\.cgColor)
        gradient.startPoint = CGPoint(x: 0, y: 1)
        gradient.endPoint = CGPoint(x: 1, y: 0)
        view.layer = gradient
        view.wantsLayer = true
        w.contentView = view
        w.orderFrontRegardless()
        backdrop = w

        capture.open()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            capture.typeForTest("Call Luca tomorrow because it's his birthday")
            capture.expandForTest()
            if let emma { model.select(.person(emma.id)) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            let panels = [capture.panelForTest, capture.listForTest, capture.todayForTest].compactMap { $0?.frame }
            let area = panels.dropFirst().reduce(panels[0]) { $0.union($1) }.insetBy(dx: -70, dy: -50)
            let t = Process()
            t.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            // У screencapture начало координат сверху.
            t.arguments = ["-x", "-R\(Int(area.minX)),\(Int(frame.maxY - area.maxY)),\(Int(area.width)),\(Int(area.height))",
                           (ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] ?? NSTemporaryDirectory()) + "/demo.png"]
            try? t.run(); t.waitUntilExit()
            exit(t.terminationStatus)
        }
    }
}
