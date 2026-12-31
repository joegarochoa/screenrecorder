import AVFoundation
import Combine
import Foundation
import Speech

/// On-device voice commands (owner spec 2026-12-31).
/// Input is the microphone only (AVAudioEngine input node via Speech);
/// device/game audio is never fed to the recognizer directly. Custom
/// exact phrases (UserDefaults keys below, edited in-app) plus
/// longest-match guard against background speech. True speaker-identity
/// verification is not provided by Speech — deferred.
final class VoiceCommandListener: ObservableObject {
    @Published var status = "Voice idle"
    @Published var isListening = false

    var onCommand: ((String) -> Void)?

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var lastCommandKey = ""
    private var lastCommandTime = Date.distantPast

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
        guard !isListening else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            status = "Audio session failed: \(error.localizedDescription)"
            return
        }
        isListening = true
        status = "Voice listening…"
        startRecognition()
    }

    private func startRecognition() {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            status = "Speech recognizer unavailable"
            stop()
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
        if audioEngine.isRunning == false {
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                self?.recognitionRequest?.append(buffer)
            }
            audioEngine.prepare()
            do {
                try audioEngine.start()
            } catch {
                DispatchQueue.main.async { self.status = "Audio engine failed: \(error.localizedDescription)" }
                stop()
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
                    DispatchQueue.main.async { if self.isListening { self.startRecognition() } }
                }
            }
            if error != nil {
                DispatchQueue.main.async { if self.isListening { self.startRecognition() } }
            }
        }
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
        isListening = false
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        audioEngine.inputNode.removeTap(onBus: 0)
        if audioEngine.isRunning { audioEngine.stop() }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        status = "Voice idle"
    }
}
