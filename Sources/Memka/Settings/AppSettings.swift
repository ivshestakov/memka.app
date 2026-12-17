import Foundation
import MemkaCore
import Observation

/// Настройки приложения (UserDefaults). Каждое изменение сразу записывается и применяется через `onChange`.
@Observable final class AppSettings {
    static let veilRange = 0.4...0.95

    var clearGlass: Bool { didSet { defaults.set(clearGlass, forKey: "clearGlass"); onChange?() } }
    /// Белая пелена поверх стекла: 0.65 выбрано по снимкам на чёрном, белом и пёстром фоне.
    var veil: Double { didSet { defaults.set(veil, forKey: "veil"); onChange?() } }
    private(set) var shortcut: Shortcut
    var language: Language {
        didSet {
            defaults.set(language.rawValue, forKey: "language")
            Language.current = language
            useForSystemDialogs()
            onLanguage?()
        }
    }

    /// Язык фраз; nil — определять по каждой.
    var phraseLanguage: Language? {
        didSet { defaults.set(phraseLanguage?.rawValue, forKey: "phraseLanguage"); onChange?() }
    }

    @ObservationIgnored var onChange: (() -> Void)?
    /// Меню и поле ввода — не SwiftUI, их надо обновить самим.
    @ObservationIgnored var onLanguage: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults, systemLanguages: [String] = Locale.preferredLanguages) {
        self.defaults = defaults
        defaults.register(defaults: ["clearGlass": true, "veil": 0.65])
        clearGlass = defaults.bool(forKey: "clearGlass")
        veil = min(max(defaults.double(forKey: "veil"), Self.veilRange.lowerBound), Self.veilRange.upperBound)
        let saved = Shortcut(keyCode: UInt32(clamping: defaults.integer(forKey: "shortcutKey")),
                             modifiers: UInt32(clamping: defaults.integer(forKey: "shortcutModifiers")))
        shortcut = saved.isUsable ? saved : .standard
        phraseLanguage = defaults.string(forKey: "phraseLanguage").flatMap(Language.init(rawValue:))
        // Иначе — первый из языков системы, который мы знаем, или английский.
        let saidLanguage = defaults.string(forKey: "language").flatMap(Language.init(rawValue:))
            ?? systemLanguages.lazy.compactMap { Language(rawValue: String($0.prefix(2))) }.first ?? .en
        language = saidLanguage
        Language.current = saidLanguage
        useForSystemDialogs()
    }

    /// Окна системы и Sparkle берут язык отсюда — со следующего запуска.
    private func useForSystemDialogs() {
        defaults.set([language == .pt ? "pt-PT" : language.rawValue], forKey: "AppleLanguages")
    }

    /// Только после того, как сочетание удалось занять.
    func save(_ s: Shortcut) {
        shortcut = s
        defaults.set(Int(s.keyCode), forKey: "shortcutKey")
        defaults.set(Int(s.modifiers), forKey: "shortcutModifiers")
    }
}
