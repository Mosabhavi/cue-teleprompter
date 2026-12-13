import AVFoundation
import Speech

/// Reads the microphone. Reports loudness (dBFS) on the main thread and hands raw
/// audio to `sink` (used for speech recognition) on the audio thread.
/// Deliberately not main-actor isolated: the tap block runs on an audio thread.
final class VoiceListener: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private(set) var running = false

    static var micStatus: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }

    func start(sink: @escaping @Sendable (AVAudioPCMBuffer) -> Void,
               onLevel: @escaping @MainActor (Float) -> Void,
               onDenied: @escaping @MainActor () -> Void,
               onFailure: @escaping @MainActor (String) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            begin(sink: sink, onLevel: onLevel, onFailure: onFailure)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async {
                    if granted {
                        self.begin(sink: sink, onLevel: onLevel, onFailure: onFailure)
                    } else {
                        MainActor.assumeIsolated { onDenied() }
                    }
                }
            }
        default:
            DispatchQueue.main.async { MainActor.assumeIsolated { onDenied() } }
        }
    }

    private func begin(sink: @escaping @Sendable (AVAudioPCMBuffer) -> Void,
                       onLevel: @escaping @MainActor (Float) -> Void,
                       onFailure: @escaping @MainActor (String) -> Void) {
        guard !running else { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            DispatchQueue.main.async { MainActor.assumeIsolated { onFailure("No microphone found.") } }
            return
        }

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            sink(buffer)
            guard let samples = buffer.floatChannelData?[0] else { return }
            let n = Int(buffer.frameLength)
            guard n > 0 else { return }
            var sum: Float = 0
            for i in 0..<n { sum += samples[i] * samples[i] }
            let rms = (sum / Float(n)).squareRoot()
            let db = 20 * log10(max(rms, 0.000_001))
            DispatchQueue.main.async { MainActor.assumeIsolated { onLevel(db) } }
        }

        do {
            engine.prepare()
            try engine.start()
            running = true
        } catch {
            input.removeTap(onBus: 0)
            let msg = "Couldn't start the microphone: \(error.localizedDescription)"
            DispatchQueue.main.async { MainActor.assumeIsolated { onFailure(msg) } }
        }
    }

    func stop() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
    }
}

struct SpeechLanguage: Identifiable, Hashable {
    let id: String
    let name: String
}

/// Turns microphone audio into text with Apple's speech recognizer (on-device when
/// the language supports it). Restarts itself, since recognition tasks end after
/// a pause or about a minute.
final class SpeechFollower: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var active = false
    private var generation = 0
    private var recentFailures: [Date] = []
    private var lastResult = Date.distantPast

    /// Full transcript of the current recognition task, as it grows.
    var onTranscript: (@MainActor (String) -> Void)?
    /// Recognition can't run (permission, language, Siri/Dictation off...).
    var onProblem: (@MainActor (String) -> Void)?
    /// A new recognition task started (transcript starts from empty again).
    var onRestart: (@MainActor () -> Void)?

    static var status: SFSpeechRecognizerAuthorizationStatus { SFSpeechRecognizer.authorizationStatus() }

    static func requestAccess(_ done: @escaping @MainActor (Bool) -> Void) {
        if SFSpeechRecognizer.authorizationStatus() == .authorized {
            DispatchQueue.main.async { MainActor.assumeIsolated { done(true) } }
            return
        }
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async { MainActor.assumeIsolated { done(status == .authorized) } }
        }
    }

    /// The supported recognition language closest to `id` (e.g. "en_SA" → "en-US").
    static func bestLanguage(for id: String) -> String {
        let ids = SFSpeechRecognizer.supportedLocales().map(\.identifier)
        let want = id.replacingOccurrences(of: "_", with: "-")
        if ids.contains(want) { return want }
        let lang = String(want.prefix { $0 != "-" && $0 != "@" })
        return ids.first { $0.hasPrefix(lang + "-") } ?? ids.first { $0 == "en-US" } ?? want
    }

    static func supportedLanguages() -> [SpeechLanguage] {
        SFSpeechRecognizer.supportedLocales()
            .map { SpeechLanguage(id: $0.identifier,
                                  name: Locale.current.localizedString(forIdentifier: $0.identifier) ?? $0.identifier) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Returns a problem description, or nil when recognition started.
    func start(localeID: String) -> String? {
        stop()
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: localeID)) else {
            return "Speech recognition doesn't support this language. Pick another one in Settings."
        }
        guard r.isAvailable else {
            return "Speech recognition isn't available right now. Check your internet connection, or turn on Dictation in System Settings › Keyboard."
        }
        recognizer = r
        active = true
        recentFailures = []
        beginTask()
        return nil
    }

    var isOnDevice: Bool { recognizer?.supportsOnDeviceRecognition ?? false }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let r = request
        lock.unlock()
        r?.append(buffer)
    }

    func stop() {
        active = false
        generation += 1
        lock.lock()
        request?.endAudio()
        request = nil
        lock.unlock()
        task?.cancel()
        task = nil
    }

    private func beginTask() {
        guard active, let recognizer else { return }
        generation += 1
        let gen = generation

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        req.addsPunctuation = false
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        lock.lock()
        request = req
        lock.unlock()

        let onRestart = self.onRestart
        DispatchQueue.main.async { MainActor.assumeIsolated { onRestart?() } }

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            DispatchQueue.main.async { self.handle(result: result, error: error, generation: gen) }
        }
    }

    // Always on the main queue.
    private func handle(result: SFSpeechRecognitionResult?, error: Error?, generation gen: Int) {
        guard active, gen == generation else { return }
        if let result {
            lastResult = Date()
            let text = result.bestTranscription.formattedString
            let cb = onTranscript
            MainActor.assumeIsolated { cb?(text) }
            if result.isFinal { restartSoon() }
            return
        }
        if error != nil {
            // "No speech detected" and timeouts are normal: just start again.
            // But if it keeps failing without ever hearing anything, give up.
            let now = Date()
            recentFailures = recentFailures.filter { now.timeIntervalSince($0) < 8 } + [now]
            if recentFailures.count >= 4 && now.timeIntervalSince(lastResult) > 8 {
                active = false
                let cb = onProblem
                let msg = "Speech recognition isn't working. Turn on Dictation in System Settings › Keyboard, then try again. Using voice detection instead."
                MainActor.assumeIsolated { cb?(msg) }
                return
            }
            restartSoon()
        }
    }

    private func restartSoon() {
        lock.lock()
        request?.endAudio()
        request = nil
        lock.unlock()
        task = nil
        let gen = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, self.active, gen == self.generation else { return }
            self.beginTask()
        }
    }
}
