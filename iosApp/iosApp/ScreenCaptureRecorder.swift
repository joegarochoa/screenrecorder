import Foundation
import ReplayKit
import UserNotifications

/// Actual screen recording via RPScreenRecorder (system capture service).
/// The system records the whole screen — including other apps/games and
/// device audio — while the user switches away from this app, which is
/// the closest legal equivalent to the built-in recorder workflow (iOS
/// gives third-party apps no floating overlay over other apps).
///
/// Pause/resume have no system API, so pause = finish the current
/// segment file and resume = start a new segment file. Segments land in
/// Documents/ScreenRecordings (visible in the Files app because
/// UIFileSharingEnabled is set) so the cut/export step can read them.
final class ScreenCaptureRecorder: ObservableObject {
    @Published var status = "Screen idle"
    @Published var isRecording = false
    @Published var isPaused = false
    @Published private(set) var segmentURLs: [URL] = []

    private var segmentIndex = 0
    private var currentSegmentURL: URL?
    private var observers: [NSObjectProtocol] = []

    init() {
        // Shared-controller bridge (IosNotificationRecorderEngine posts
        // these in-process notifications for Compose Start/Pause/Stop).
        let center = NotificationCenter.default
        let names = [
            "com.jogs.screenrecorder.screencapture.start",
            "com.jogs.screenrecorder.screencapture.pause",
            "com.jogs.screenrecorder.screencapture.stop",
        ]
        for name in names {
            let token = center.addObserver(forName: NSNotification.Name(name), object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                if name.hasSuffix(".start") {
                    self.startSegment()
                } else if name.hasSuffix(".pause") {
                    self.pauseSegment()
                } else {
                    self.stopAll()
                }
            }
            observers.append(token)
        }
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    static func recordingsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("ScreenRecordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func startSegment() {
        guard !isRecording else { return }
        segmentIndex += 1
        let url = Self.recordingsDirectory()
            .appendingPathComponent("segment-\(segmentIndex)-\(Int(Date().timeIntervalSince1970)).mp4")
        currentSegmentURL = url
        let recorder = RPScreenRecorder.shared()
        recorder.isMicrophoneEnabled = false
        // Status notifications are how state stays visible while the user
        // is in another app (iOS shows no in-app UI there); optional if denied.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        status = "Starting screen capture…"
        recorder.startRecording(handler: { [weak self] error in
            DispatchQueue.main.async {
                if let error {
                    self?.status = "Start failed: \(error.localizedDescription)"
                } else {
                    self?.isRecording = true
                    self?.isPaused = false
                    self?.status = "Recording segment \(self?.segmentIndex ?? 0) — switch to other apps freely"
                    self?.postStatusNotification(title: "Recording", body: "Screen recording in progress")
                }
            }
        })
    }

    func pauseSegment() {
        isPaused = true
        stopSegment(reason: "Paused")
    }

    /// Banner + Notification Center entry mirroring recording state,
    /// visible while the user is in another app.
    private func postStatusNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = "ScreenRecorder: \(title)"
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "screenrecorder-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func stopAll() {
        isPaused = false
        stopSegment(reason: "Stopped")
    }

    private func stopSegment(reason: String) {
        guard isRecording, let url = currentSegmentURL else {
            status = "Screen idle"
            return
        }
        isRecording = false
        status = "\(reason) — finishing segment…"
        RPScreenRecorder.shared().stopRecording(withOutput: url) { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    self.status = "Stop failed: \(error.localizedDescription)"
                } else if FileManager.default.fileExists(atPath: url.path) {
                    self.segmentURLs.append(url)
                    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                    self.status = "\(reason): saved \(url.lastPathComponent) (\(size) B), segments=\(self.segmentURLs.count)"
                    self.postStatusNotification(
                        title: reason,
                        body: "Saved \(url.lastPathComponent) (\(size) B). Cut is now available."
                    )
                } else {
                    self.status = "\(reason) but no file was written"
                }
                self.currentSegmentURL = nil
            }
        }
    }
}
