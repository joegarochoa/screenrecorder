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

    func makeUIViewController(context: Self.Context) -> UIViewController {
        let picker = RPSystemBroadcastPickerView()
        picker.preferredExtension = preferredExtension
        picker.showsMicrophoneButton = false
        picker.showsTitleLabel = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Self.Context) {}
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
