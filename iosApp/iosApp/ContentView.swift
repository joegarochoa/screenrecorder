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
        return appBundleID + ".BroadcastUploadExtension"
    }

    // RPSystemBroadcastPickerView is a UIView (not a UIViewController),
    // and its only configuration is preferredExtension/showsMicrophoneButton.
    func makeUIView(context: Self.Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView()
        picker.preferredExtension = preferredExtension
        picker.showsMicrophoneButton = false
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Self.Context) {}
}

/// App -> extension command channel (Phase 3): Darwin notifications.
/// The extension drops samples while paused and shifts timestamps on
/// resume, so pause is excluded from the output with no gap. These
/// buttons deliver commands only; broadcast start/stop itself remains
/// the system picker's job (no silent auto-start).
enum BroadcastCommands {
    static let pause = "com.jogs.screenrecorder.broadcast.pause"
    static let resume = "com.jogs.screenrecorder.broadcast.resume"
    static let stop = "com.jogs.screenrecorder.broadcast.stop"
    static let cropFull = "com.jogs.screenrecorder.broadcast.crop.full"
    static let cropHalf = "com.jogs.screenrecorder.broadcast.crop.half"
    static let cutPreview = "com.jogs.screenrecorder.broadcast.cut.preview"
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

    var body: some View {
        ZStack {
            ComposeView()
                .ignoresSafeArea()

            VStack {
                InAppContentHost(recorder: inAppRecorder)
                    .frame(height: 150)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                Spacer()
                HStack(alignment: .bottom) {
                    BroadcastCommandBar()
                        .padding(.leading, 16)
                    Spacer()
                    BroadcastPickerView()
                        .frame(width: 44, height: 44)
                }
                .padding(.bottom, 84)
                .padding(.trailing, 16)

                HStack(spacing: 8) {
                    Button("InApp Rec") { inAppRecorder.start() }
                    Button("InApp Stop") { inAppRecorder.stop() }
                    Text(inAppRecorder.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.leading, 16)
                .padding(.bottom, 8)
            }
        }
    }
}
