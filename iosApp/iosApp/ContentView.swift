import Combine
import ReplayKit
import SwiftUI
import UIKit
import Shared

struct ComposeView: UIViewControllerRepresentable {
    func makeUIViewController(context: Self.Context) -> UIViewController {
        MainViewControllerKt.MainViewController()
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Self.Context) {}
}

/// System broadcast picker (Phase 2A). Tapping the round button opens the
/// system broadcast UI; the actual broadcast starts in the
/// BroadcastUploadExtension after the (template) setup UI finishes.
/// Recording on a real device additionally needs the Phase 2B signed
/// App Group provisioning — in the simulator the picker cannot broadcast.
struct BroadcastPickerView: UIViewRepresentable {
    /// Bundle identifier of the BroadcastUploadExtension target, derived
    /// from the running app's bundle ID so it stays correct after
    /// AltStore/free-team re-signing prefixes the app ID with the team ID.
    var preferredExtension: String {
        let appBundleID = Bundle.main.bundleIdentifier ?? "com.jogs.screenrecorder.ScreenRecorder"
        // AltStore/free-team resigning appends ".<TEAMID>" to bundle IDs
        // (verified on device: ...ScreenRecorder.3X7Y747STH), so the
        // extension ID is appID + ".BroadcastUploadExtension" with the
        // team suffix kept at the very end.
        let parts = appBundleID.split(separator: ".")
        if let last = parts.last, last.count == 10, last.allSatisfy({ $0.isLetter || $0.isNumber }) {
            let base = parts.dropLast().joined(separator: ".")
            return base + ".BroadcastUploadExtension." + last
        }
        return appBundleID + ".BroadcastUploadExtension"
    }

    // RPSystemBroadcastPickerView is a UIView (not a UIViewController),
    // and its only configuration is preferredExtension/showsMicrophoneButton.
    func makeUIView(context: Self.Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView()
        picker.preferredExtension = preferredExtension
        picker.showsMicrophoneButton = false
        BroadcastPickerHolder.view = picker
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Self.Context) {}
}

/// Weak reference to the live picker so a shared-controller Start
/// (button/countdown/voice) can present the system broadcast UI.
/// The system still requires the user's confirmation in that UI —
/// iOS forbids silently starting a broadcast.
enum BroadcastPickerHolder {
    static weak var view: RPSystemBroadcastPickerView?
}

func tapBroadcastPicker() {
    guard let picker = BroadcastPickerHolder.view else { return }
    _ = tapBroadcastPicker(in: picker)
}

private func tapBroadcastPicker(in view: UIView) -> Bool {
    if let button = view as? UIButton {
        button.sendActions(for: .touchUpInside)
        return true
    }
    return view.subviews.contains { tapBroadcastPicker(in: $0) }
}

/// App -> extension command channel (Phase 3): Darwin notifications.
/// The extension drops samples while paused and shifts timestamps on
/// resume, so pause is excluded from the output with no gap. Broadcast
/// start remains the system picker's job (no silent auto-start); Stop
/// ends the broadcast from inside the extension, which then saves the
/// finished segment to Photos.
enum BroadcastCommands {
    static let pause = "com.jogs.screenrecorder.broadcast.pause"
    static let resume = "com.jogs.screenrecorder.broadcast.resume"
    static let stop = "com.jogs.screenrecorder.broadcast.stop"
    /// Fixed signal: "re-read the crop payload from the pasteboard".
    /// Darwin notifications carry no payload and wildcard/parameterized
    /// names are not delivered cross-process (owner device finding:
    /// crop.custom.* never reached the extension, so recordings stayed
    /// full-frame). The crop JSON rides the shared pasteboard instead.
    static let cropUpdated = "com.jogs.screenrecorder.broadcast.crop.updated"
    static let cropPasteboardType = "com.jogs.screenrecorder.crop"
    static let cropFull = "com.jogs.screenrecorder.broadcast.crop.full"
    static let cropHalf = "com.jogs.screenrecorder.broadcast.crop.half"
    static let cutPreview = "com.jogs.screenrecorder.broadcast.cut.preview"
    static let cutPreviewStart = "com.jogs.screenrecorder.broadcast.cut.previewStart"
    static let cutConfirm = "com.jogs.screenrecorder.broadcast.cut.confirm"
    static let watermarkOff = "com.jogs.screenrecorder.broadcast.watermark.off"
    static let watermarkText = "com.jogs.screenrecorder.broadcast.watermark.text"

    static func post(_ name: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(name as CFString),
            nil,
            nil,
            true
        )
    }
}

struct BroadcastCommandBar: View {
    @State private var lastCommand = "no command yet"

    var body: some View {
        HStack(spacing: 8) {
            Button("Pause") { send(BroadcastCommands.pause, "pause") }
            Button("Resume") { send(BroadcastCommands.resume, "resume") }
            Button("Stop") { send(BroadcastCommands.stop, "stop") }
            Button("Crop Full") { send(BroadcastCommands.cropFull, "crop full") }
            Button("Crop Half") { send(BroadcastCommands.cropHalf, "crop half") }
            Button("Cut Preview") { send(BroadcastCommands.cutPreview, "cut preview") }
            Button("Cut Start") { send(BroadcastCommands.cutPreviewStart, "cut start preview") }
            Button("Cut Confirm") { send(BroadcastCommands.cutConfirm, "cut confirm") }
            Button("WM Off") { send(BroadcastCommands.watermarkOff, "watermark off") }
            Button("WM Text") { send(BroadcastCommands.watermarkText, "watermark text") }
            Text(lastCommand)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private func send(_ name: String, _ label: String) {
        BroadcastCommands.post(name)
        lastCommand = "sent: \(label)"
    }
}

struct InAppContentHost: UIViewRepresentable {
    let recorder: InAppRecorder

    func makeUIView(context: Self.Context) -> InAppContentView {
        let view = InAppContentView()
        recorder.attach(contentView: view)
        return view
    }

    func updateUIView(_ uiView: InAppContentView, context: Self.Context) {}
}

struct ContentView: View {
    @StateObject private var inAppRecorder = InAppRecorder()
    @StateObject private var screenRecorder = ScreenCaptureRecorder()
    @StateObject private var voiceListener = VoiceCommandListener()
    @StateObject private var previewStore = SegmentPreviewStore()
    @State private var showPreview = false
    @State private var showInAppContent = false
    @State private var showVoiceSettings = false
    @AppStorage("voice.start") private var voiceStart = "start recording"
    @AppStorage("voice.stop") private var voiceStop = "stop recording"
    @AppStorage("voice.pause") private var voicePause = "pause recording"
    @AppStorage("voice.resume") private var voiceResume = "resume recording"

    var body: some View {
        ZStack {
            ComposeView()
                .ignoresSafeArea()

            // Swift overlay layout: reserve the top zone for the Compose
            // control bar, stack content + command bars below it, and
            // leave the bottom area to the Compose timer/status panel.
            VStack(spacing: 8) {
                Spacer()
                    .frame(height: 84)

                if showInAppContent || inAppRecorder.isRecording {
                    InAppContentHost(recorder: inAppRecorder)
                        .frame(height: 120)
                        .padding(.horizontal, 16)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                BroadcastCommandBar()
                    .padding(.horizontal, 16)

                HStack(spacing: 8) {
                    Button("● Rec") {
                        NotificationCenter.default.post(
                            name: NSNotification.Name("com.jogs.screenrecorder.command.start"), object: nil)
                    }
                    Button("❚❚ Pause") {
                        NotificationCenter.default.post(
                            name: NSNotification.Name("com.jogs.screenrecorder.command.pause"), object: nil)
                    }
                    Button("■ Stop") {
                        NotificationCenter.default.post(
                            name: NSNotification.Name("com.jogs.screenrecorder.command.stop"), object: nil)
                    }
                    Text(screenRecorder.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)

                HStack(spacing: 8) {
                    Button("InApp Rec") { showInAppContent = true; inAppRecorder.start() }
                    Button("InApp Stop") { inAppRecorder.stop() }
                    Button(showInAppContent ? "Hide Content" : "Show Content") { showInAppContent.toggle() }
                    Text(inAppRecorder.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    BroadcastPickerView()
                        .frame(width: 44, height: 44)
                }
                .padding(.horizontal, 16)

                HStack(spacing: 8) {
                    Button("Preview End") { showPreview = true; previewStore.load(beginning: false) }
                    Button("Preview Start") { showPreview = true; previewStore.load(beginning: true) }
                    if showPreview {
                        Button("Hide") { showPreview = false }
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)

                if showPreview {
                    CutPreviewStripView(store: previewStore)
                }

                HStack(spacing: 8) {
                    Button(voiceListener.isListening ? "🎙 Stop Listen" : "🎙 Listen") { voiceListener.toggle() }
                    Button("Voice Words") { showVoiceSettings.toggle() }
                    Text(voiceListener.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)

                if showVoiceSettings {
                    VStack(spacing: 4) {
                        TextField("Start phrase", text: $voiceStart).textFieldStyle(.roundedBorder)
                        TextField("Stop phrase", text: $voiceStop).textFieldStyle(.roundedBorder)
                        TextField("Pause phrase", text: $voicePause).textFieldStyle(.roundedBorder)
                        TextField("Resume phrase", text: $voiceResume).textFieldStyle(.roundedBorder)
                    }
                    .font(.caption)
                    .padding(.horizontal, 16)
                }

                Spacer()
            }
            .onAppear {
                voiceListener.onCommand = { command in
                    // Route through the shared controller (timer/UI state stays
                    // in sync); it drives the selected source via notifications.
                    NotificationCenter.default.post(
                        name: NSNotification.Name("com.jogs.screenrecorder.command.\(command)"),
                        object: nil
                    )
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: NSNotification.Name("com.jogs.screenrecorder.broadcast.requestStart")
                )
            ) { _ in
                tapBroadcastPicker()
            }
        }
    }
}
