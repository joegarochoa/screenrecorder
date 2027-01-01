import ActivityKit
import Foundation
import ReplayKit
import UIKit
import UserNotifications

/// "This App Only" debug mode via RPScreenRecorder.
///
/// IMPORTANT (verified on device 2026-12-31): RPScreenRecorder only
/// captures windows of THIS app — it cannot see other apps/games and
/// carries no device/game audio. Whole-screen + speaker-audio capture
/// is the Broadcast Upload Extension path (picker-started session;
/// clips record the ORIGINAL full screen in the extension and are
/// cropped to the defined frame by an export in this app). This class
/// handles only the debug mode plus App Group session/clip polling.
///
/// Pause/resume have no system API, so pause = finish the current
/// segment file and resume = start a new segment file. Segments land in
/// Documents/ScreenRecordings (visible in the Files app because
/// UIFileSharingEnabled is set) so the cut/export step can read them.
final class ScreenCaptureRecorder: ObservableObject {
    /// Shared App Group suite (written by the Broadcast Extension).
    static let appGroupIdentifier = "group.com.jogs.screenrecorder"
    @Published var status = "Screen idle"
    /// "Broadcast session: active/inactive" — polled from App Group
    /// defaults written by the extension (spec Phase 1 smoke test).
    @Published var broadcastSessionText = "Broadcast session: inactive"
    private var sessionPollTimer: Timer?
    @Published var isRecording = false
    @Published var isPaused = false
    @Published private(set) var segmentURLs: [URL] = []

    private var segmentIndex = 0
    private var currentSegmentURL: URL?
    private var observers: [NSObjectProtocol] = []
    private var liveActivity: Activity<RecordingActivityAttributes>?
    private var liveAccumulated: Double = 0
    private var liveRunStart: Date?
    /// Defined-frame pixel size on this device, from the suite frame.
    @Published var framePixelText = ""
    /// Set by ContentView: called with the finished clip's file name so
    /// the exporter can produce the cropped file (spec Phase 4).
    var onClipFinished: ((String) -> Void)?
    private var lastPostedSessionActive: Bool?
    private var lastClipStateSeq = -1
    private var lastClipState = "" 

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
        startSessionPolling()
    }

    /// Polls the extension's session flag in App Group defaults.
    /// UserDefaults suites are not change-notified cross-process, so a
    /// short timer is the spec-sanctioned mechanism (Phase 1).
    private func startSessionPolling() {
        sessionPollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                self?.pollAppGroupState()
            }
        }
    }

    deinit {
        sessionPollTimer?.invalidate()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: - App Group session/clip polling (spec architecture)

    private func postLocalBroadcastStatus(_ suffix: String) {
        NotificationCenter.default.post(
            name: NSNotification.Name("com.jogs.screenrecorder.broadcast.status.\(suffix)"),
            object: nil
        )
    }

    /// Reads session + clip state + defined frame from the shared
    /// suite. Called from the poll timer on the main queue.
    func pollAppGroupState() {
        guard let suite = UserDefaults(suiteName: Self.appGroupIdentifier) else { return }
        let active = suite.bool(forKey: "broadcast.sessionActive")
        broadcastSessionText = active ? "Broadcast session: active" : "Broadcast session: inactive"
        if lastPostedSessionActive != active {
            lastPostedSessionActive = active
            NotificationCenter.default.post(
                name: NSNotification.Name("com.jogs.screenrecorder.broadcast.session"),
                object: NSNumber(value: active)
            )
        }

        if suite.object(forKey: "frame.x") != nil {
            let scale = UIScreen.main.scale
            let bounds = UIScreen.main.bounds.size
            let w = Int((suite.double(forKey: "frame.width") * Double(bounds.width) * Double(scale)).rounded())
            let h = Int((suite.double(forKey: "frame.height") * Double(bounds.height) * Double(scale)).rounded())
            let text = "Frame: \(w)×\(h) px"
            if framePixelText != text { framePixelText = text }
        }

        let seq = suite.integer(forKey: "clip.stateSeq")
        guard seq != lastClipStateSeq else { return }
        // First poll after launch: adopt current seq without replaying
        // a stale finished event.
        let firstPoll = lastClipStateSeq == -1
        lastClipStateSeq = seq
        let state = suite.string(forKey: "clip.state") ?? "idle"
        if firstPoll {
            lastClipState = state
            return
        }
        let fileName = suite.string(forKey: "clip.fileName") ?? ""
        switch state {
        case "recording":
            let resumed = lastClipState == "paused"
            if liveRunStart == nil { liveRunStart = Date() }
            startOrUpdateLiveActivity(phase: "Recording")
            status = resumed ? "Broadcast clip resumed" : "Broadcast recording — original (full screen) in extension"
            postLocalBroadcastStatus(resumed ? "resumed" : "started")
        case "paused":
            if let runStart = liveRunStart {
                liveAccumulated += Date().timeIntervalSince(runStart)
                liveRunStart = nil
            }
            startOrUpdateLiveActivity(phase: "Paused")
            status = "Broadcast clip paused — video + speaker audio excluded"
            postLocalBroadcastStatus("paused")
        case "finished":
            liveAccumulated = 0
            liveRunStart = nil
            endLiveActivity()
            status = "Clip finished: \(fileName) — exporting cropped frame…"
            postLocalBroadcastStatus("finished")
            if !fileName.isEmpty {
                onClipFinished?(fileName)
            }
        default:
            break
        }
        lastClipState = state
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
                    if self?.liveRunStart == nil { self?.liveRunStart = Date() }
                    self?.status = "Recording segment \(self?.segmentIndex ?? 0) — switch to other apps freely"
                    self?.postStatusNotification(title: "Recording", body: "Screen recording in progress")
                    self?.startOrUpdateLiveActivity(phase: "Recording")
                }
            }
        })
    }

    func pauseSegment() {
        isPaused = true
        let wasRunning = liveRunStart != nil
        if let runStart = liveRunStart {
            liveAccumulated += Date().timeIntervalSince(runStart)
            liveRunStart = nil
        }
        // Only touch the Live Activity if a run was actually in
        // progress (or an activity already exists); a Pause while
        // idle must not spawn an orphan "Paused" card.
        if wasRunning || liveActivity != nil {
            startOrUpdateLiveActivity(phase: "Paused")
        }
        stopSegment(reason: "Paused")
    }

    private func startOrUpdateLiveActivity(phase: String) {
        let runningElapsed = phase == "Recording"
            ? (liveRunStart.map { Date().timeIntervalSince($0) } ?? 0)
            : 0
        let state = RecordingActivityAttributes.ContentState(
            phase: phase,
            elapsedAtUpdate: liveAccumulated + runningElapsed,
            updatedAtEpoch: Date().timeIntervalSince1970
        )
        // Adopt a still-active activity after an app relaunch instead
        // of requesting a duplicate card.
        if liveActivity == nil {
            liveActivity = Activity<RecordingActivityAttributes>.activities.first
        }
        if let activity = liveActivity {
            Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
        } else {
            do {
                liveActivity = try Activity.request(
                    attributes: RecordingActivityAttributes(),
                    content: ActivityContent(state: state, staleDate: nil)
                )
            } catch {
                NSLog("LiveActivity request failed: \(error)")
            }
        }
    }

    private func endLiveActivity() {
        guard let activity = liveActivity else { return }
        liveActivity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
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
        liveAccumulated = 0
        liveRunStart = nil
        endLiveActivity()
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

