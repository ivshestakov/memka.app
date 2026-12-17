import AppKit
import MemkaCore
import SwiftUI

/// Дела на сегодня и просроченные — справа от списка.
/// Клавиатуру не забирает — иначе окошко ввода решило бы, что кликнули мимо, и закрылось.
final class TodayPanel: GlassPanel {
    static let width: CGFloat = 240
    private var contentHeight: CGFloat = 60

    init(model: DashboardModel, ui: DashboardUI, clearGlass: Bool, veil: CGFloat, openSettings: @escaping () -> Void) {
        super.init(size: NSSize(width: Self.width, height: 60), clearGlass: clearGlass, veil: veil)
        let host = FirstClickHostingView(rootView: TodayView(model: model, ui: ui, openSettings: openSettings) { [weak self] height in
            // Высоту меняем после раскладки: во время неё прибавка применилась бы к содержимому дважды, и верх обрезало бы.
            DispatchQueue.main.async { self?.contentHeight = height; self?.fit() }
        })
        host.sizingOptions = []
        fill(with: host)
    }

    override var canBecomeKey: Bool { false }

    /// Где верх окошка и сколько места вниз.
    func place(x: CGFloat, top: CGFloat, maxHeight: CGFloat) {
        self.top = top
        self.maxHeight = maxHeight
        setFrameOrigin(NSPoint(x: x, y: frame.minY))
        fit()
    }
    private var top: CGFloat = 0
    private var maxHeight: CGFloat = ListPanel.size.height

    private func fit() {
        let h = min(max(contentHeight, 60), maxHeight).rounded(.up)
        let target = NSRect(x: frame.minX, y: top - h, width: Self.width, height: h)
        guard target != frame else { return }
        setFrame(target, display: true)
        invalidateShadow()
    }
}

struct TodayView: View {
    let model: DashboardModel
    let ui: DashboardUI
    let openSettings: () -> Void
    let onHeight: (CGFloat) -> Void
    @State private var headerHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0

    var body: some View {
        let notes = model.dueNotes(today: ui.today)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("Сегодня")).font(.headline)
                Spacer()
                if !notes.isEmpty { Text("\(notes.count)").font(.callout).monospacedDigit().foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { headerHeight = $0; report() }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if notes.isEmpty {
                        Text(L("На сегодня дел нет")).font(.callout).foregroundStyle(.secondary).padding(.horizontal, 8)
                    }
                    ForEach(notes) { row($0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6).padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { listHeight = $0; report() }
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 0) {
                Divider().opacity(0.6)
                Button(action: openSettings) {
                    Label(L("Настройки"), systemImage: "gearshape")
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14).padding(.vertical, 9)
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { footerHeight = $0; report() }
        }
        .disabled(model.sheet != nil)   // открыта карточка: уйти к другой заметке значило бы потерять правки
    }

    private func report() { onHeight(headerHeight + listHeight + footerHeight) }

    private func row(_ n: Note) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button { model.toggleDone(n.id) } label: {
                Image(systemName: "circle").font(.system(size: 14)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain).accessibilityLabel(L("Отметить сделанным"))
            VStack(alignment: .leading, spacing: 1) {
                Text(n.text).font(.system(size: 13)).lineLimit(2)
                HStack(spacing: 4) {
                    Text(n.due?.dueLabel(today: ui.today) ?? "").foregroundStyle(n.due == ui.today ? .orange : .red)
                    let names = model.names(of: n).joined(separator: ", ")
                    if !names.isEmpty { Text("· " + names).foregroundStyle(.secondary).lineLimit(1) }
                }
                .font(.caption)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture { ui.unfocus(); model.reveal(n.id) }
        .help(n.text)
    }
}
