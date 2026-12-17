import Foundation
import MemkaCore
import Observation
import Security

/// Где лежит ключ API: связка ключей macOS; в самопроверке — память.
protocol KeyStore { func read() -> String?; func write(_ key: String?) -> Bool }

struct KeychainKeyStore: KeyStore {
    private let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.ivshestakov.memoryapp.anthropic",
        kSecAttrAccount as String: "api-key",
    ]

    func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ key: String?) -> Bool {
        let deleted = SecItemDelete(query as CFDictionary)
        guard let key else { return deleted == errSecSuccess || deleted == errSecItemNotFound }
        var q = query
        q[kSecValueData as String] = Data(key.utf8)
        q[kSecAttrLabel as String] = "Memka — Claude API"
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

/// Уточнение сохранённых заметок через Haiku. Без ключа, выключено или нет сети — остаётся то, что решили правила.
/// Как и остальные контроллеры, живёт на главном потоке.
@Observable final class HaikuController {
    enum Status: Equatable { case unknown, checking, works, failed(RefineError) }

    private(set) var hasKey: Bool
    var enabled: Bool { didSet { defaults.set(enabled, forKey: "haikuEnabled") } }
    private(set) var status = Status.unknown

    @ObservationIgnored private let keys: KeyStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let transport: NoteRefiner.Transport

    init(keys: KeyStore, defaults: UserDefaults, transport: @escaping NoteRefiner.Transport = NoteRefiner.network) {
        self.keys = keys
        self.defaults = defaults
        self.transport = transport
        defaults.register(defaults: ["haikuEnabled": true])
        enabled = defaults.bool(forKey: "haikuEnabled")
        // Сам ключ читаем, только когда он нужен.
        hasKey = defaults.bool(forKey: "haikuHasKey")
    }

    /// false — связка ключей не приняла.
    func save(key: String) -> Bool {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, keys.write(clean) else { return false }
        setHasKey(true)
        enabled = true
        Log.write("haiku: key saved")
        Task { @MainActor in await check() }
        return true
    }

    func removeKey() {
        guard keys.write(nil) else { return }
        setHasKey(false)
        status = .unknown
        Log.write("haiku: key removed")
    }

    private func setHasKey(_ has: Bool) {
        hasKey = has
        defaults.set(has, forKey: "haikuHasKey")
    }

    /// Пробный запрос с выдуманной фразой: проверяет ключ и сеть, заметок не отправляет.
    @MainActor func check() async {
        status = .checking
        _ = await ask("Call Anna tomorrow", people: [])
    }

    /// Заметка только что сохранена; `apply` вызывается, если модель ответила.
    func refine(_ note: Note, people: [Person], apply: @escaping @MainActor (Refinement) -> Void) {
        guard hasKey, enabled else { return }
        Task { @MainActor in
            if let r = await ask(note.rawText, people: people) { apply(r) }
        }
    }

    @MainActor private func ask(_ text: String, people: [Person]) async -> Refinement? {
        guard let key = keys.read() else {
            status = .failed(.invalidKey)
            Log.write("haiku: no key in keychain")
            return nil
        }
        let started = Date()
        do {
            let r = try await NoteRefiner(key: key, transport: transport).refine(text, people: people, today: Day(Date()))
            status = .works
            Log.write(String(format: "haiku: ok %.1fs", Date().timeIntervalSince(started)))
            return r
        } catch {
            let e = error as? RefineError ?? .badAnswer
            status = .failed(e)
            Log.write(String(format: "haiku: \(e) after %.1fs, rules kept", Date().timeIntervalSince(started)))
            return nil
        }
    }
}
