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
    /// Bundle identifier of the BroadcastUploadExtension target.
    let preferredExtension = "com.jogs.screenrecorder.ScreenRecorder.BroadcastUploadExtension"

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

struct ContentView: View {
    var body: some View {
        ZStack {
            ComposeView()
                .ignoresSafeArea()

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    BroadcastPickerView()
                        .frame(width: 44, height: 44)
                        .padding(.trailing, 16)
                        .padding(.bottom, 84)
                }
            }
        }
    }
}
