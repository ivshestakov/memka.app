import AppKit
import CoreGraphics

/// Двойное нажатие правого ⌘. Второе нажатие = «хоткей нажат», его отпускание = «хоткей отпущен»,
/// так что короткий второй тап → режим текста, а тап + удержание → режим удержания.
///
/// Модификатор в одиночку Carbon-хоткеем не поймать, поэтому слушаем поток событий
/// (CGEventTap только на чтение). Нужно разрешение «Мониторинг ввода» — одно, узкое.
/// Содержимое нажатых клавиш не читаем и не логируем: keyDown нужен только чтобы
/// понять, что ⌘ использовали для сочетания (⌘C и т.п.), а не тапнули.
final class RightCommandTap {
    static let tapMaxDuration: TimeInterval = 0.30   // первое нажатие короче — это тап
    static let doubleTapWindow: TimeInterval = 0.40  // между отпусканием первого и вторым нажатием

    private static let rightCommandKeyCode: Int64 = 54
    private static let deviceRightCommandMask: UInt64 = 0x10   // NX_DEVICERCMDKEYMASK
    private static let otherModifiers: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskSecondaryFn]
    private static let deviceLeftCommandMask: UInt64 = 0x08    // NX_DEVICELCMDKEYMASK

    private let callback: HotKey.Callback
    private var tap: CFMachPort?
    private var retryTimer: Timer?
    private var runLoopSource: CFRunLoopSource?

    private var firstDownAt: TimeInterval?
    private var firstClean = false
    private var lastTapUpAt: TimeInterval?
    private var secondPhase = false

    /// Перехват работает: установлен и разрешение «Мониторинг ввода» выдано
    /// (без разрешения macOS может создать перехват, но не присылать в него события).
    var isActive: Bool { tap != nil && CGPreflightListenEventAccess() }

    init(callback: @escaping HotKey.Callback) {
        self.callback = callback
    }

    /// Создаёт перехват. Без разрешения просит его и каждые 2 с проверяет, не выдали ли;
    /// как только выдали — пересоздаёт перехват (старый мог быть создан «глухим»).
    func start() {
        retryTimer?.invalidate()
        retryTimer = nil
        if CGPreflightListenEventAccess() {
            if !install() { scheduleRetry() }
            return
        }
        Log.write("input monitoring: not granted — requesting")
        CGRequestListenEventAccess()
        scheduleRetry()
    }

    private func scheduleRetry() {
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard let self, CGPreflightListenEventAccess() else { return }
            self.uninstall()
            if self.install() {
                Log.write("input monitoring: granted")
                timer.invalidate()
            }
        }
    }

    private func uninstall() {
        guard let port = tap else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let source = runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(port)
        tap = nil
        runLoopSource = nil
    }

    private func install() -> Bool {
        guard tap == nil else { return true }
        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, userData in
                if let userData {
                    Unmanaged<RightCommandTap>.fromOpaque(userData).takeUnretainedValue().handle(type, event)
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: selfPtr
        ) else { return false }
        tap = port
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        Log.write("right ⌘ double-tap listener installed")
        return true
    }

    private func reset() {
        firstDownAt = nil
        firstClean = false
        lastTapUpAt = nil
    }

    /// internal — самопроверка подаёт сюда события напрямую (со своим временем `at`).
    func handle(_ type: CGEventType, _ event: CGEvent, at time: TimeInterval? = nil) {
        // Время самого события, а не обработки: после простоя обработка может запоздать на доли секунды.
        let now = time ?? HotKey.eventTime(NSEvent(cgEvent: event)?.timestamp)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            Log.write("event tap disabled (\(type.rawValue)) — re-enabling")
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }

        case .keyDown:
            // ⌘ использовали для сочетания или просто печатают — это не двойной тап.
            if !secondPhase { reset() }

        case .flagsChanged:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            guard keyCode == Self.rightCommandKeyCode else {
                if !secondPhase { reset() }   // зажали другой модификатор
                return
            }
            let raw = event.flags.rawValue
            let isDown = raw & Self.deviceRightCommandMask != 0
            let othersHeld = !event.flags.intersection(Self.otherModifiers).isEmpty
                || raw & Self.deviceLeftCommandMask != 0

            if isDown {
                if othersHeld { reset(); return }
                if let up = lastTapUpAt, now - up <= Self.doubleTapWindow {
                    secondPhase = true
                    reset()
                    callback(.pressed, now)
                } else {
                    firstDownAt = now
                    firstClean = true
                    lastTapUpAt = nil
                }
            } else {
                if secondPhase {
                    secondPhase = false
                    callback(.released, now)
                } else if firstClean, let down = firstDownAt, now - down <= Self.tapMaxDuration {
                    lastTapUpAt = now
                    firstDownAt = nil
                } else {
                    reset()
                }
            }

        default:
            break
        }
    }
}
