import AVFoundation
import Combine
import Foundation
import Speech
import UIKit

/// On-device voice commands (owner spec 2026-12-31).
/// Input is the microphone only (AVAudioEngine input node via Speech);
/// device/game audio is never fed to the recognizer directly. Custom
/// exact phrases (UserDefaults keys below, edited in-app) plus
/// longest-match guard against background speech. True speaker-identity
/// verification is not provided by Speech — deferred.
final class VoiceCommandListener: ObservableObject {
    @Published var status = "Voice idle" {
        didSet { postVoiceState() }
    }
    @Published var isListening = false {
        didSet { postVoiceState() }
    }

    /// Mirrors listener state to the shared controller (Helpers button
    /// label) via local notifications with typed objects.
    private func postVoiceState() {
        NotificationCenter.default.post(
            name: NSNotification.Name("com.jogs.screenrecorder.voice.state.listening"),
            object: NSNumber(value: isListening)
        )
        NotificationCenter.default.post(
            name: NSNotification.Name("com.jogs.screenrecorder.voice.state.status"),
            object: status
        )
    }

    var onCommand: ((String) -> Void)?

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var lastCommandKey = ""
    private var lastCommandTime = Date.distantPast
    // Intent vs. live state: `isListening` stays true (UI shows
    // "Stop Listen") across interruptions; these drive recovery.
    // (Owner device finding 2027-01-01: after the broadcast picker /
    // switching to another app, the audio session interruption killed
    // the recognizer silently and voice commands stopped working.)
    private var wantsListening = false
    private var sessionInterrupted = false
    private var tapInstalled = false
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        let queue = OperationQueue.main
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: queue
        ) { [weak self] note in self?.handleInterruption(note) })
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: queue
        ) { [weak self] _ in
            guard let self, self.wantsListening else { return }
            self.resumeListening()
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereLostNotification, object: nil, queue: queue
        ) { [weak self] _ in
            guard let self else { return }
            self.sessionInterrupted = true
            if self.wantsListening { self.status = "Voice interrupted (media services) — will resume" }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: queue
        ) { [weak self] _ in self?.resumeListening() })
        observers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: queue
        ) { [weak self] _ in
            guard let self, self.wantsListening else { return }
            self.resumeListening()
        })
        // Helpers toggle in the Compose UI drives the listener from here.
        observers.append(center.addObserver(
            forName: NSNotification.Name("com.jogs.screenrecorder.voice.toggle"), object: nil, queue: queue
        ) { [weak self] _ in self?.toggle() })
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            sessionInterrupted = true
            if wantsListening { status = "Voice interrupted — will resume" }
        case .ended:
            resumeListening()
        @unknown default:
            break
        }
    }

    /// Reactivate the session and restart engine + recognition after
    /// an interruption, route change, or foreground return. No-op
    /// unless the user enabled listening.
    func resumeListening() {
        guard wantsListening else { return }
        sessionInterrupted = false
        guard activateSession() else { return }
        isListening = true
        // Route/format may have changed: rebuild tap and engine cleanly.
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        if audioEngine.isRunning { audioEngine.stop() }
        status = "Voice listening…"
        startRecognition()
    }

    private func activateSession() -> Bool {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            return true
        } catch {
            status = "Audio session failed: \(error.localizedDescription)"
            return false
        }
    }

    static let defaults: [String: String] = [
        "start": "start recording",
        "stop": "stop recording",
        "pause": "pause recording",
        "resume": "resume recording",
    ]

    static func phrases() -> [String: String] {
        var result: [String: String] = [:]
        for (key, fallback) in defaults {
            let stored = UserDefaults.standard.string(forKey: "voice.\(key)")?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            result[key] = (stored?.isEmpty == false) ? stored! : fallback
        }
        return result
    }

    static func normalize(_ text: String) -> String {
        let lowered = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = lowered.trimmingCharacters(in: CharacterSet(charactersIn: ".!?\"'"))
        return trimmed.split(separator: " ").joined(separator: " ")
    }

    /// Longest custom phrase contained in the transcript wins.
    static func match(transcript: String, phrases: [String: String]) -> String? {
        let normalized = normalize(transcript)
        guard !normalized.isEmpty else { return nil }
        return phrases
            .map { (command: $0.key, phrase: normalize($0.value)) }
            .filter { !$0.phrase.isEmpty && normalized.contains($0.phrase) }
            .max(by: { $0.phrase.count < $1.phrase.count })?.command
    }

    func toggle() {
        isListening ? stop() : start()
    }

    func start() {
        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            guard let self else { return }
            guard authStatus == .authorized else {
                DispatchQueue.main.async { self.status = "Speech permission denied" }
                return
            }
            AVAudioApplication.requestRecordPermission { [weak self] granted in
                guard let self else { return }
                guard granted else {
                    DispatchQueue.main.async { self.status = "Mic permission denied" }
                    return
                }
                DispatchQueue.main.async { self.beginListening() }
            }
        }
    }

    private func beginListening() {
        guard !wantsListening else { return }
        wantsListening = true
        sessionInterrupted = false
        guard activateSession() else {
            wantsListening = false
            isListening = false
            return
        }
        isListening = true
        status = "Voice listening…"
        startRecognition()
    }

    private func startRecognition() {
        guard wantsListening, !sessionInterrupted else { return }
        // Clean restart: on-device tasks end after ~1 min / on final
        // results; never leave the previous task/request dangling.
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            status = "Speech recognizer unavailable"
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        if format.sampleRate > 0, !tapInstalled {
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                self?.recognitionRequest?.append(buffer)
            }
            tapInstalled = true
        }
        audioEngine.prepare()
        if audioEngine.isRunning == false {
            do {
                try audioEngine.start()
            } catch {
                DispatchQueue.main.async { self.status = "Audio engine failed: \(error.localizedDescription)" }
                return
            }
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                let transcript = result.bestTranscription.formattedString
                if let command = Self.match(transcript: transcript, phrases: Self.phrases()) {
                    self.fire(command: command, transcript: transcript)
                } else {
                    DispatchQueue.main.async {
                        if self.isListening { self.status = "Heard: \(transcript.prefix(60))" }
                    }
                }
                if result.isFinal {
                    DispatchQueue.main.async { [weak self] in self?.restartRecognitionIfNeeded() }
                }
            }
            if error != nil {
                DispatchQueue.main.async { [weak self] in self?.restartRecognitionIfNeeded() }
            }
        }
    }

    /// Restart after a final result / task error unless an
    /// interruption is in progress (recovery runs when it ends).
    private func restartRecognitionIfNeeded() {
        guard wantsListening, !sessionInterrupted else { return }
        startRecognition()
    }

    private func fire(command: String, transcript: String) {
        let key = "\(command)|\(Self.normalize(transcript))"
        let now = Date()
        guard key != lastCommandKey || now.timeIntervalSince(lastCommandTime) > 2 else { return }
        lastCommandKey = key
        lastCommandTime = now
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.status = "Voice: \(command)"
            self.onCommand?(command)
        }
    }

    func stop() {
        wantsListening = false
        sessionInterrupted = false
        isListening = false
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        if audioEngine.isRunning { audioEngine.stop() }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        status = "Voice idle"
    }
}
