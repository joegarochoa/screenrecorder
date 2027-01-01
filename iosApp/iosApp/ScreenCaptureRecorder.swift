import ActivityKit
import Foundation
import ReplayKit
import UserNotifications

/// "This App Only" debug mode via RPScreenRecorder.
///
/// IMPORTANT (verified on device 2026-12-31): RPScreenRecorder only
/// captures windows of THIS app — it cannot see other apps/games and
/// carries no device/game audio. Whole-screen + speaker-audio capture
/// is the Broadcast Upload Extension path (picker-started, cropped to
/// the defined frame by the extension); this class also bridges those
/// commands/status between the shared controller and the extension.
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
    /// True between the extension's started/finished Darwin echoes.
    private var broadcastActive = false
    /// Latest defined-frame crop (Darwin name), re-sent on broadcast start.
    private var pendingBroadcastCropName: String?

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
        // Broadcast bridge: shared-controller local commands are
        // forwarded to the extension over Darwin notifications.
        for name in [
            "com.jogs.screenrecorder.broadcast.pause",
            "com.jogs.screenrecorder.broadcast.resume",
            "com.jogs.screenrecorder.broadcast.stop",
        ] {
            let token = center.addObserver(forName: NSNotification.Name(name), object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                if name.hasSuffix(".pause") {
                    self.broadcastDidPause()
                } else if name.hasSuffix(".resume") {
                    self.broadcastDidResume()
                } else {
                    self.broadcastDidStop()
                }
            }
            observers.append(token)
        }
        // Defined-frame crop published by the shared controller:
        // remember it and publish it for the extension (pasteboard
        // payload + fixed Darwin signal — parameterized Darwin names
        // are not delivered cross-process).
        let cropToken = center.addObserver(forName: nil, object: nil, queue: .main) { [weak self] note in
            guard let self else { return }
            let name = note.name.rawValue
            guard name.hasPrefix("com.jogs.screenrecorder.crop.custom.") else { return }
            self.pendingBroadcastCropName = name
            self.publishCropToExtension(name)
        }
        observers.append(cropToken)
        registerBroadcastStatusObserver()
        startSessionPolling()
    }

    /// Polls the extension's session flag in App Group defaults.
    /// UserDefaults suites are not change-notified cross-process, so a
    /// short timer is the spec-sanctioned mechanism (Phase 1).
    private func startSessionPolling() {
        let suiteName = Self.appGroupIdentifier
        sessionPollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            let active = UserDefaults(suiteName: suiteName)?
                .bool(forKey: "broadcast.sessionActive") ?? false
            let text = active ? "Broadcast session: active" : "Broadcast session: inactive"
            DispatchQueue.main.async { [weak self] in
                if self?.broadcastSessionText != text {
                    self?.broadcastSessionText = text
                }
            }
        }
    }

    deinit {
        sessionPollTimer?.invalidate()
        CFNotificationCenterRemoveObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            nil,
            nil
        )
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: - Broadcast <-> extension bridge

    /// Writes the defined frame (thousandths from the local crop
    /// notification name) as JSON to the shared pasteboard and signals
    /// the extension to re-read it. The extension reads the same
    /// payload at broadcast start, so manual picker starts are covered.
    private func publishCropToExtension(_ cropNotificationName: String) {
        let prefix = "com.jogs.screenrecorder.crop.custom."
        let values = cropNotificationName.dropFirst(prefix.count)
            .split(separator: ".", omittingEmptySubsequences: false)
        guard values.count == 4,
              let x = Int(values[0]), let y = Int(values[1]),
              let w = Int(values[2]), let h = Int(values[3]) else { return }
        let json = "{\"x\":\(x),\"y\":\(y),\"width\":\(w),\"height\":\(h)}"
        UIPasteboard.general.setValue(json, forPasteboardType: BroadcastCommands.cropPasteboardType)
        BroadcastCommands.post(BroadcastCommands.cropUpdated)
    }

    private func broadcastDidPause() {
        BroadcastCommands.post(BroadcastCommands.pause)
        let wasRunning = liveRunStart != nil
        if let runStart = liveRunStart {
            liveAccumulated += Date().timeIntervalSince(runStart)
            liveRunStart = nil
        }
        if wasRunning || liveActivity != nil {
            startOrUpdateLiveActivity(phase: "Paused")
        }
    }

    private func broadcastDidResume() {
        BroadcastCommands.post(BroadcastCommands.resume)
        if liveRunStart == nil { liveRunStart = Date() }
        startOrUpdateLiveActivity(phase: "Recording")
    }

    private func broadcastDidStop() {
        BroadcastCommands.post(BroadcastCommands.stop)
        liveAccumulated = 0
        liveRunStart = nil
        endLiveActivity()
    }

    private func postLocalBroadcastStatus(_ suffix: String) {
        NotificationCenter.default.post(
            name: NSNotification.Name("com.jogs.screenrecorder.broadcast.status.\(suffix)"),
            object: nil
        )
    }

    private func registerBroadcastStatusObserver() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for name in [
            "com.jogs.screenrecorder.broadcast.status.started",
            "com.jogs.screenrecorder.broadcast.status.paused",
            "com.jogs.screenrecorder.broadcast.status.resumed",
            "com.jogs.screenrecorder.broadcast.status.finished",
        ] {
            CFNotificationCenterAddObserver(
                center,
                Unmanaged.passUnretained(self).toOpaque(),
                broadcastStatusCallback,
                name as CFString,
                nil,
                .deliverImmediately
            )
        }
    }

    /// Extension lifecycle echo (Darwin): drives the Live Activity and
    /// reposts a local status the shared Kotlin controller reconciles.
    func handleBroadcastStatus(_ event: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch event {
            case "started":
                self.broadcastActive = true
                if self.liveRunStart == nil { self.liveRunStart = Date() }
                self.startOrUpdateLiveActivity(phase: "Recording")
                if let crop = self.pendingBroadcastCropName {
                    self.publishCropToExtension(crop)
                }
                self.status = "Broadcast recording — whole screen + speaker audio, cropped to frame"
            case "paused":
                self.broadcastActive = true
                if let runStart = self.liveRunStart {
                    self.liveAccumulated += Date().timeIntervalSince(runStart)
                    self.liveRunStart = nil
                }
                self.startOrUpdateLiveActivity(phase: "Paused")
            case "resumed":
                self.broadcastActive = true
                if self.liveRunStart == nil { self.liveRunStart = Date() }
                self.startOrUpdateLiveActivity(phase: "Recording")
            case "finished":
                self.broadcastActive = false
                self.liveAccumulated = 0
                self.liveRunStart = nil
                self.endLiveActivity()
                self.status = "Broadcast finished — saved to Photos (check the Photos app)"
            default:
                return
            }
            self.postLocalBroadcastStatus(event)
        }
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

private func broadcastStatusCallback(
    center: CFNotificationCenter?,
    observer: UnsafeMutableRawPointer?,
    name: CFNotificationName?,
    object: UnsafeRawPointer?,
    userInfo: CFDictionary?
) {
    guard let observer, let name else { return }
    let recorder = Unmanaged<ScreenCaptureRecorder>.fromOpaque(observer).takeUnretainedValue()
    let fullName = name.rawValue as String
    let prefix = "com.jogs.screenrecorder.broadcast.status."
    guard fullName.hasPrefix(prefix) else { return }
    recorder.handleBroadcastStatus(String(fullName.dropFirst(prefix.count)))
}
