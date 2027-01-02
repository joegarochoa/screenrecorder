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
        // The picker's glyph renders in the inherited tint (white in
        // this host -> invisible on light backgrounds, owner device
        // screenshot 2027-01-02) and the view needs an explicit frame
        // inside the SwiftUI container.
        picker.tintColor = .systemBlue
        picker.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Self.Context) {
        if uiView.bounds.width > 0, uiView.frame.width == 0 {
            uiView.frame = CGRect(origin: uiView.frame.origin, size: uiView.bounds.size)
        }
        uiView.tintColor = .systemBlue
    }
}

// Spec (2027-01-01): the picker is NEVER auto-tapped or touch-simulated.
// The user taps the round picker button and confirms in Apple's system
// UI exactly once per broadcast session; recording clips inside the
// session are driven by our own buttons/voice (Phase 3).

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
    @StateObject private var clipExporter = ClipExporter()
    @State private var showLibrary = false
    @State private var showInAppContent = false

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

                // Minimal Swift overlay (owner spec): session picker +
                // Library button only. All recording controls, voice
                // enable/phrases and other settings live in the Compose
                // UI / Helpers toggle as real Buttons. The two captions
                // are spec-required status displays (session, frame px),
                // not clickable elements.
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                    BroadcastPickerView()
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.white))
                        .overlay(Circle().stroke(Color.gray, lineWidth: 1))
                        .clipShape(Circle())
                    Text("v1.1")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Library") { showLibrary = true }
                    Text(screenRecorder.broadcastSessionText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(screenRecorder.framePixelText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    Spacer()
                }
                .padding(.horizontal, 16)

                if clipExporter.showGauge {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(clipExporter.label)
                            .font(.caption)
                        ProgressView(value: clipExporter.progress)
                        Text("\(clipExporter.originalName) → \(clipExporter.croppedName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            if clipExporter.isExporting {
                                Button("Cancel export") { clipExporter.cancelExport() }
                            }
                            if clipExporter.failedMessage != nil {
                                Button("Retry") { clipExporter.retryExport() }
                            }
                            Button("Dismiss") { clipExporter.dismissGauge() }
                            Spacer()
                        }
                        .font(.caption)
                    }
                    .padding(.horizontal, 16)
                }

                Spacer()
            }
            .sheet(isPresented: $showLibrary) {
                ClipLibraryView()
            }
            .onAppear {
                screenRecorder.onClipFinished = { [clipExporter] fileName in
                    clipExporter.export(originalFileName: fileName)
                }
                voiceListener.onCommand = { command in
                    // Route through the shared controller (timer/UI state stays
                    // in sync); it drives the selected source via notifications.
                    NotificationCenter.default.post(
                        name: NSNotification.Name("com.jogs.screenrecorder.command.\(command)"),
                        object: nil
                    )
                }
            }
        }
    }
}
