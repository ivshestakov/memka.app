import ActivityKit
import AVFoundation
import MemkaCore
import Observation
import OSLog
import Speech
import UIKit

/// Голосовая заметка: слушаем, распознаём, по тишине записываем. Работает и без экрана — с кнопки на заблокированном телефоне.
@MainActor @Observable final class VoiceRecorder {
    static let shared = VoiceRecorder()

    /// Без текстов заметок.
    private nonisolated static let log = Logger(subsystem: "com.panic-kit.memka", category: "voice")

    struct Failure: Error { let text: String }
    enum Phase { case idle, listening, saving }

    /// Договорил: столько секунд без новых слов.
    static let silenceAfterSpeech: Duration = .seconds(2)
    /// Ничего не сказал.
    static let silenceAtStart: Duration = .seconds(7)
    static let longest: Duration = .seconds(90)
    /// Сколько ждём последних слов от распознавателя.
    static let finalWait: Duration = .seconds(4)

    private(set) var phase = Phase.idle
    private(set) var text = ""
    /// Записи, которые распознать пока не вышло: показываем, чтобы можно было послушать и переписать самому.
    private(set) var leftovers: [URL] = []

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var sink: Sink?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var card: String?
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var limit: Task<Void, Never>?
    @ObservationIgnored private var session = 0
    /// На чьём экране нажали микрофон: заметка без имени уйдёт ему.
    @ObservationIgnored private var person: UUID?
    @ObservationIgnored private var broken = false
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var pendingStart = false
    @ObservationIgnored private var lastCardUpdate = Date.distantPast

    private init() {
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            // Звонок: записываем, что успели сказать.
            if began { MainActor.assumeIsolated { VoiceRecorder.shared.finish() } }
        }
    }

    // MARK: Управление

    func toggle() async throws {
        switch phase {
        case .idle: try await start()
        case .listening: finish()
        case .saving: break
        }
    }

    /// Просили начать, пока приложение открывается.
    func startWhenActive() {
        pendingStart = true
        if UIApplication.shared.applicationState == .active { becameActive() }
    }

    func becameActive() {
        if pendingStart {
            pendingStart = false
            Task { await startFromScreen() }
        } else if phase == .idle {
            Task { await recognizeLeftovers() }
        }
    }

    /// Кнопка с микрофоном в самом приложении: здесь можно спросить разрешения.
    func startFromScreen(person: UUID? = nil) async {
        guard await askPermission() else { return }
        self.person = person
        do { try await toggle() } catch { AppModel.shared.message = (error as? Failure)?.text ?? error.localizedDescription }
    }

    @discardableResult
    func askPermission() async -> Bool {
        let speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { @Sendable in c.resume(returning: $0 == .authorized) } }
        let microphone = await AVAudioApplication.requestRecordPermission()
        guard speech, microphone else {
            AppModel.shared.message = L("Разрешите Memka микрофон и распознавание речи: Настройки → Приложения → Memka.")
            return false
        }
        return true
    }

    static var isAllowed: Bool {
        AVAudioApplication.shared.recordPermission == .granted && SFSpeechRecognizer.authorizationStatus() == .authorized
    }

    private func start() async throws {
        guard Self.isAllowed else { throw Failure(text: L("Разрешите Memka микрофон — один раз, в приложении.")) }
        session += 1
        let current = session
        (text, broken, phase) = ("", false, .listening)
        Self.log.notice("start, on screen \(UIApplication.shared.applicationState == .active)")
        stayAwake(current)
        await endCards()
        do {
            // Карточка — раньше микрофона: без неё запись в фоне запрещена.
            card = try Activity.request(attributes: VoiceActivity(), content: .init(state: .listening(""), staleDate: nil)).id
        } catch where UIApplication.shared.applicationState != .active {
            phase = .idle
            endBackground()
            throw Failure(text: L("Включите «Эфир активности» для Memka в настройках iPhone."))
        } catch {}   // на экране приложения обойдёмся без карточки
        do {
            if !Self.isRehearsal { try await Self.microphone(on: true) }
            guard current == session, phase == .listening else { return }   // пока включался микрофон, отменили
            try listen(current)
        } catch {
            guard current == session else { return }
            stopAudio()
            sink?.discard()
            await endCards()
            phase = .idle
            endBackground()
            throw Failure(text: L("Микрофон сейчас недоступен. Продолжим в Memka."))
        }
        waitForSilence(Self.silenceAtStart)
        limit = Task { try? await Task.sleep(for: Self.longest); if !Task.isCancelled { self.finish() } }
    }

    #if DEBUG
    private static let rehearsalFile = ProcessInfo.processInfo.environment["MEMKA_VOICE_FILE"]
    /// Проверка всего, что после распознавателя: SIMCTL_CHILD_MEMKA_VOICE_TEXT="фраза" — слова приходят по одному.
    private static let rehearsalText = ProcessInfo.processInfo.environment["MEMKA_VOICE_TEXT"]
    private static var isRehearsal: Bool { rehearsalFile != nil || rehearsalText != nil }
    #else
    private static let isRehearsal = false
    #endif

    /// Включение микрофона может занять секунды — экран в это время жить должен.
    private nonisolated static func microphone(on: Bool) async throws {
        try await Task.detached(priority: .userInitiated) {
            let audio = AVAudioSession.sharedInstance()
            if on { try audio.setCategory(.record, mode: .measurement, options: .duckOthers) }
            try audio.setActive(on, options: on ? [] : .notifyOthersOnDeactivation)
        }.value
    }

    private func listen(_ current: Int) throws {
        #if DEBUG
        if let phrase = Self.rehearsalText {
            let words = phrase.split(separator: " ")
            Task {
                for i in words.indices {
                    try? await Task.sleep(for: .milliseconds(400))
                    heard(words[...i].joined(separator: " "), isLast: false, error: nil, current)
                }
            }
            return
        }
        // Проверка без микрофона: SIMCTL_CHILD_MEMKA_VOICE_FILE=/путь/к/фразе.caf
        if let path = Self.rehearsalFile {
            let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
            let sink = try Sink(format: file.processingFormat)
            self.sink = sink
            recognize(sink.request, current)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
            try file.read(into: buffer)
            sink.take(buffer)
            return
        }
        #endif
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Failure(text: "") }
        let sink = try Sink(format: format)
        self.sink = sink
        recognize(sink.request, current)
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable buffer, _ in sink.take(buffer) }
        engine.prepare()
        try engine.start()
    }

    static var recognizer: SFSpeechRecognizer? {
        let app = AppModel.shared
        return SFSpeechRecognizer(locale: Locale(identifier: Self.region(app.phraseLanguage ?? app.language)))
    }

    private static func region(_ language: Language) -> String {
        // Диалект — как на телефоне, если язык совпал: en-US, а не всегда en-GB.
        if let own = Locale.preferredLanguages.first(where: { $0.hasPrefix(language.rawValue + "-") }) { return own }
        return switch language {
        case .ru: "ru-RU"
        case .uk: "uk-UA"
        case .en: "en-US"
        case .it: "it-IT"
        case .es: "es-ES"
        case .pt: "pt-PT"
        case .de: "de-DE"
        case .fr: "fr-FR"
        }
    }

    private func recognize(_ request: SFSpeechAudioBufferRecognitionRequest, _ current: Int) {
        guard let recognizer = Self.recognizer, recognizer.isAvailable else { broken = true; return }
        request.shouldReportPartialResults = true
        request.addsPunctuation = false
        request.taskHint = .dictation
        request.contextualStrings = AppModel.shared.list?.activePeople.prefix(100).flatMap { [$0.name] + $0.aliases } ?? []
        // Где можно — на самом телефоне; иначе распознаёт сервер Apple.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        task = recognizer.recognitionTask(with: request) { @Sendable result, error in
            let heard = result?.bestTranscription.formattedString
            let isLast = result?.isFinal ?? false
            let code = (error as NSError?)?.code
            Task { @MainActor in VoiceRecorder.shared.heard(heard, isLast: isLast, error: code, current) }
        }
    }

    private func heard(_ words: String?, isLast: Bool, error: Int?, _ current: Int) {
        guard current == session, phase != .idle else { return }
        if isLast || error != nil { Self.log.notice("recognizer: final \(isLast), error \(error ?? 0), words \((words ?? "").count)") }
        if let words, !words.isEmpty, words != text {
            text = words
            if phase == .listening { waitForSilence(Self.silenceAfterSpeech); updateCard(.listening(words)) }
        }
        if let error, error != 1110, error != 301 { broken = true }   // 1110 — речи не было, 301 — отменили сами
        if isLast || error != nil {
            if broken { return }   // звук пишем дальше: распознаем по записи
            if phase == .listening { finish() }
            complete(current)
        }
    }

    private func waitForSilence(_ time: Duration) {
        silence?.cancel()
        silence = Task { try? await Task.sleep(for: time); if !Task.isCancelled { self.finish() } }
    }

    /// Договорили: микрофон выключаем сразу, последние слова дождёмся.
    func finish() {
        guard phase == .listening else { return }
        phase = .saving
        let current = session
        stayAwake(current)   // после выключения микрофона держаться больше не на чем
        stopAudio()
        updateCard(.saving(text), now: true)
        Task {
            if !broken { try? await Task.sleep(for: Self.finalWait) }
            // Живое распознавание отказало (без экрана так бывает) — пробуем по записанному звуку.
            if broken, current == session, phase == .saving, let sink {
                sink.close()
                switch await Self.recognize(sink.url) {
                case .words(let words): if current == session { text = words }
                case .silence: if current == session { broken = false }
                case .failed: break
                }
            }
            complete(current)
        }
    }

    func cancel() async {
        guard phase != .idle else { return }
        session += 1
        phase = .idle
        stopAudio()
        task?.cancel()
        sink?.discard()
        person = nil
        text = ""
        await endCards()
        endBackground()
    }

    private func stopAudio() {
        silence?.cancel()
        limit?.cancel()
        if !Self.isRehearsal {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            Task { if self.phase != .listening { try? await Self.microphone(on: false) } }
        }
        sink?.request.endAudio()
    }

    private func complete(_ current: Int) {
        guard current == session, phase == .saving else { return }
        session += 1
        phase = .idle
        task?.cancel()
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { person = nil }
        text = ""
        Self.log.notice("complete: \(words.count) chars, broken \(self.broken)")
        let state: VoiceActivity.ContentState
        if !words.isEmpty {
            if let note = AppModel.shared.add(words, open: person, source: .held) {
                sink?.discard()
                state = Self.saved(note)
            } else {
                sink?.keep()
                state = .failed(AppModel.shared.message ?? L("Данные не загрузились"))
            }
        } else if broken {
            sink?.keep()
            state = .later
        } else {
            sink?.discard()
            state = .nothingHeard
        }
        sink = nil
        let id = card, alert = Self.alert(state)
        card = nil
        Task {
            // Уведомление на карточке даёт звук и вибрацию: на заблокированном экране понятно, что записалось.
            await Self.show(state, on: id, alert: alert)
            // Законченная карточка сразу уходит из Dynamic Island — дадим прочитать.
            try? await Task.sleep(for: .seconds(4))
            await Self.end(id, showing: state, dismissalPolicy: .after(.now + 8))
            if phase == .idle { endBackground() }   // за это время могли начать новую
        }
    }

    private static func saved(_ note: Note) -> VoiceActivity.ContentState {
        let app = AppModel.shared
        return .saved(note: note.id, owner: app.names(of: note), text: note.text, due: note.due?.label(today: Day(Date()), locale: app.language.locale))
    }

    private static func alert(_ state: VoiceActivity.ContentState) -> AlertConfiguration? {
        guard UIApplication.shared.applicationState != .active, case .saved(_, let owner, let text, _) = state else { return nil }
        return AlertConfiguration(title: "\(owner)", body: "\(text)", sound: .default)
    }

    /// Без этого iOS усыпит приложение без экрана раньше, чем включится микрофон или дослушаются последние слова.
    private func stayAwake(_ current: Int) {
        endBackground()
        background = UIApplication.shared.beginBackgroundTask {
            MainActor.assumeIsolated {
                // Время вышло: пока идёт запись, приложению не даёт уснуть микрофон; иначе — сохраняем, что есть.
                VoiceRecorder.shared.complete(current)
                VoiceRecorder.shared.endBackground()
            }
        }
    }

    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    // MARK: Карточка

    private func updateCard(_ state: VoiceActivity.ContentState, now: Bool = false) {
        // iOS ограничивает частоту обновлений.
        guard now || Date().timeIntervalSince(lastCardUpdate) > 0.5 else { return }
        lastCardUpdate = Date()
        let id = card
        Task { await Self.show(state, on: id) }
    }

    private func endCards() async {
        card = nil
        await Self.endAll()
    }

    private nonisolated static func show(_ state: VoiceActivity.ContentState, on id: String?, alert: AlertConfiguration? = nil) async {
        for a in Activity<VoiceActivity>.activities where a.id == id {
            await a.update(.init(state: state, staleDate: nil), alertConfiguration: alert)
        }
    }

    private nonisolated static func end(_ id: String?, showing state: VoiceActivity.ContentState, dismissalPolicy: ActivityUIDismissalPolicy) async {
        for a in Activity<VoiceActivity>.activities where a.id == id {
            await a.end(.init(state: state, staleDate: nil), dismissalPolicy: dismissalPolicy)
        }
    }

    private nonisolated static func endAll() async {
        for a in Activity<VoiceActivity>.activities { await a.end(nil, dismissalPolicy: .immediate) }
    }

    func dismissCard() async { if phase == .idle { await endCards() } }

    // MARK: Нераспознанное

    /// Записи, которые не распознались сразу (не было сети, приложение закрыли посреди фразы): пробуем, когда оно открыто.
    private func recognizeLeftovers() async {
        guard Self.isAllowed else { return }
        defer { leftovers = phase == .idle ? Sink.kept() : [] }
        for file in Sink.kept() {
            guard phase == .idle else { return }   // начали новую запись: её файл лежит там же
            switch await Self.recognize(file) {
            case .words(let words): if AppModel.shared.add(words, source: .held) != nil { try? FileManager.default.removeItem(at: file) }
            case .silence: try? FileManager.default.removeItem(at: file)
            case .failed: break
            }
        }
    }

    func play(_ file: URL) {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        player = try? AVAudioPlayer(contentsOf: file)
        player?.play()
    }

    func delete(_ file: URL) {
        player = nil
        try? FileManager.default.removeItem(at: file)
        leftovers.removeAll { $0 == file }
    }

    private enum Heard: Sendable { case words(String), silence, failed }

    /// Распознать файл: сначала на телефоне, если он умеет этот язык, потом — на сервере Apple.
    private static func recognize(_ file: URL) async -> Heard {
        guard let recognizer, recognizer.isAvailable else { return .failed }
        for onDevice in recognizer.supportsOnDeviceRecognition ? [true, false] : [false] {
            let request = SFSpeechURLRecognitionRequest(url: file)
            request.shouldReportPartialResults = false
            request.requiresOnDeviceRecognition = onDevice
            let once = Once()
            let heard: Heard = await withCheckedContinuation { c in
                recognizer.recognitionTask(with: request) { @Sendable result, error in
                    if let result, result.isFinal {
                        let words = result.bestTranscription.formattedString
                        if once.first() { c.resume(returning: words.isEmpty ? .silence : .words(words)) }
                    } else if let error, once.first() {
                        log.notice("file, on device \(onDevice): \(String(describing: error as NSError), privacy: .public)")
                        c.resume(returning: (error as NSError).code == 1110 ? .silence : .failed)
                    }
                }
            }
            if case .failed = heard { continue }
            return heard
        }
        return .failed
    }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func first() -> Bool { lock.withLock { defer { done = true }; return !done } }
}

/// Звук идёт сразу в распознаватель и в файл — на случай, если распознать не выйдет. Вызывается из звукового потока.
private final class Sink: @unchecked Sendable {
    let request = SFSpeechAudioBufferRecognitionRequest()
    let url: URL
    private let lock = NSLock()
    private var file: AVAudioFile?

    /// Пишем сразу сюда: если приложение закроют посреди фразы, она найдётся при следующем открытии.
    private static var keptFolder: URL { SharedData.directory.appendingPathComponent("voice", isDirectory: true) }

    init(format: AVAudioFormat) throws {
        try FileManager.default.createDirectory(at: Self.keptFolder, withIntermediateDirectories: true)
        url = Self.keptFolder.appendingPathComponent("\(UUID().uuidString).caf")
        file = try AVAudioFile(forWriting: url, settings: format.settings)
    }

    func take(_ buffer: AVAudioPCMBuffer) {
        request.append(buffer)
        lock.withLock { try? file?.write(from: buffer) }
    }

    func close() { lock.withLock { file = nil } }

    func discard() {
        close()
        try? FileManager.default.removeItem(at: url)
    }

    func keep() { close() }

    static func kept() -> [URL] { (try? FileManager.default.contentsOfDirectory(at: keptFolder, includingPropertiesForKeys: nil)) ?? [] }
}
