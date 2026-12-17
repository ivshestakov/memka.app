import AppKit
import MemkaCore
import Carbon.HIToolbox

/// Сочетание клавиш для Carbon-хоткея: код клавиши и модификаторы в масках Carbon.
struct Shortcut: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let standard = Shortcut(keyCode: UInt32(kVK_ANSI_M), modifiers: UInt32(controlKey | optionKey))

    /// Одна ⌘ или одна ⇧ не годятся: сочетание отобрало бы ⌘C или заглавные буквы у всех программ.
    var isUsable: Bool { modifiers & UInt32(controlKey | optionKey) != 0 || modifiers == UInt32(cmdKey | shiftKey) }

    init(keyCode: UInt32, modifiers: UInt32) { (self.keyCode, self.modifiers) = (keyCode, modifiers) }

    init(_ event: NSEvent) {
        keyCode = UInt32(event.keyCode)
        modifiers = 0
        let f = event.modifierFlags
        if f.contains(.control) { modifiers |= UInt32(controlKey) }
        if f.contains(.option) { modifiers |= UInt32(optionKey) }
        if f.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if f.contains(.command) { modifiers |= UInt32(cmdKey) }
    }

    var label: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + (Int(keyCode) == kVK_Space ? L("Пробел") : Self.names[Int(keyCode)] ?? L("клавиша {0}", keyCode))
    }

    /// Имена по месту клавиши (латиница) — одинаково при любой раскладке.
    private static let names: [Int: String] = {
        var n: [Int: String] = [
            kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "Esc",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
            kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",",
            kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`", kVK_ISO_Section: "§",
        ]
        let letters = [kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I,
                       kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R,
                       kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z]
        for (code, c) in zip(letters, "ABCDEFGHIJKLMNOPQRSTUVWXYZ") { n[code] = String(c) }
        let digits = [kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (i, code) in digits.enumerated() { n[code] = String(i) }
        let fKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
        for (i, code) in fKeys.enumerated() { n[code] = "F\(i + 1)" }
        return n
    }()
}
