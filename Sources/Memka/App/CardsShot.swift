import AppKit
import MemkaCore
import SwiftUI

/// Снимки списка и карточки со статусами: рисуем сами, окон на экране нет, клавиатуру не забираем.
/// `SELFTEST_ONLY=cards SNAPSHOT_DIR=… Memka --selftest`
enum CardsShot {
    static func run(store: NoteStore, model: DashboardModel) {
        guard let emma = try? store.addPerson(name: "Emma"),
              let wall = try? store.addNote(text: "Book a table for her birthday", personIds: [emma.id], comment: "- **window seat**\n- no mushrooms, *she is allergic*", due: Day(Date()), source: .typed),
              let photos = try? store.addNote(text: "Send the photos from the lake", personIds: [emma.id], comment: "The ones with the boat", source: .typed),
              let boxes = try? store.addNote(text: "Ask about the moving boxes", personIds: [emma.id], source: .typed) else { exit(1) }
        for s in ["called, line is busy", "left a message", "they will call back on Tuesday, asked for a quiet table by the window and a late start"] { _ = try? store.addStatus(wall.id, s) }
        _ = try? store.setDone(photos.id, true, status: "sent all twelve")
        _ = try? store.setDone(boxes.id, true)
        model.select(.person(emma.id))
        model.showDone = true
        let views: [(String, AnyView, NSSize)] = [
            ("list", AnyView(DashboardView(model: model, ui: DashboardUI(compact: false), newNote: {})), NSSize(width: 760, height: 460)),
            ("card", AnyView(NoteEditor(model: model, note: store.notes[0]).fixedSize(horizontal: false, vertical: true)), NSSize(width: 440, height: 560)),
            ("card-panel", AnyView(Color.gray.opacity(0.3).overlay { NoteEditor(model: model, note: store.notes[0]).background(Color.white) }), ListPanel.size),
        ]
        var windows: [NSWindow] = []
        for (_, view, size) in views {
            let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            w.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Color(nsColor: .windowBackgroundColor)))
            w.orderBack(nil)
            windows.append(w)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
            for (i, w) in windows.enumerated() {
                guard let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { exit(1) }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/cards-\(views[i].0).png"))
            }
            exit(0)
        }
    }
}
