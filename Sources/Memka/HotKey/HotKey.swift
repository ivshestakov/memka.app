import Carbon.HIToolbox
import Foundation

/// Глобальный хоткей через Carbon RegisterEventHotKey (без разрешения Accessibility).
/// В отличие от версии в Vaqlo, сообщает и нажатие, и отпускание.
final class HotKey {
    enum Phase { case pressed, released }

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    /// Фаза и время самого события (секунды с загрузки системы): обработка может запоздать,
    /// и по времени обработки короткий тап выглядел бы удержанием.
    typealias Callback = (Phase, TimeInterval) -> Void

    /// Время события, если оно правдоподобно (недавнее прошлое); иначе — сейчас.
    static func eventTime(_ t: TimeInterval?) -> TimeInterval {
        let now = ProcessInfo.processInfo.systemUptime
        guard let t, t <= now + 0.05, now - t < 10 else { return now }
        return t
    }

    private let callback: Callback

    init?(keyCode: UInt32, modifiers: UInt32, callback: @escaping Callback) {
        self.callback = callback

        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return noErr }
                let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
                let kind = GetEventKind(event)
                hotKey.callback(kind == UInt32(kEventHotKeyReleased) ? .released : .pressed, HotKey.eventTime(GetEventTime(event)))
                return noErr
            },
            eventTypes.count, &eventTypes, selfPtr, &handlerRef
        )
        guard installStatus == noErr else { return nil }

        let hotKeyID = EventHotKeyID(signature: OSType(0x4D_45_4D_41) /* 'MEMA' */, id: 1)
        let registerStatus = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard registerStatus == noErr else {
            if let handlerRef { RemoveEventHandler(handlerRef) }
            return nil
        }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
