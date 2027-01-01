import AVFoundation
import AVKit
import Photos
import SwiftUI
import UIKit

/// Spec Phase 5: library of clip pairs (original + cropped) in the
/// App Group container, with per-file actions. Deleting one file never
/// deletes the other.
struct ClipPair: Identifiable {
    let base: String // e.g. 20270101_120000 (shared suffix)
    var id: String { base }
    var originalURL: URL?
    var croppedURL: URL?
}

final class ClipLibraryStore: ObservableObject {
    @Published var pairs: [ClipPair] = []

    func refresh() {
        let dir = ClipExporter.clipsDirectory
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil
        )) ?? []
        var byBase: [String: ClipPair] = [:]
        for url in files where url.pathExtension == "mp4" {
            let name = url.lastPathComponent
            let base: String
            let isOriginal: Bool
            if name.hasPrefix("original_") {
                base = String(name.dropFirst("original_".count).dropLast(4))
                isOriginal = true
            } else if name.hasPrefix("cropped_") {
                base = String(name.dropFirst("cropped_".count).dropLast(4))
                isOriginal = false
            } else {
                continue
            }
            var pair = byBase[base] ?? ClipPair(base: base)
            if isOriginal { pair.originalURL = url } else { pair.croppedURL = url }
            byBase[base] = pair
        }
        pairs = byBase.values.sorted { $0.base > $1.base }
    }

    static func fileInfo(_ url: URL) -> (duration: String, size: String, date: String) {
        let asset = AVURLAsset(url: url)
        let seconds = CMTimeGetSeconds(asset.duration)
        let duration = seconds.isFinite ? String(format: "%02d:%02d", Int(seconds) / 60, Int(seconds) % 60) : "--:--"
        let sizeBytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        let size = ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file)
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let date = modified.map { DateFormatter.localizedString(from: $0, dateStyle: .short, timeStyle: .short) } ?? "-"
        return (duration, size, date)
    }

    static func thumbnail(_ url: URL) -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        do {
            let cgImage = try generator.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil)
            return UIImage(cgImage: cgImage)
        } catch {
            return nil
        }
    }

    @discardableResult
    static func delete(_ url: URL?) -> Bool {
        guard let url else { return false }
        return (try? FileManager.default.removeItem(at: url)) != nil
    }

    /// Renames the pair's files preserving original_/cropped_ prefixes.
    static func rename(pair: ClipPair, to newBase: String) {
        func move(_ url: URL?, prefix: String) -> URL? {
            guard let url else { return nil }
            let dest = url.deletingLastPathComponent()
                .appendingPathComponent("\(prefix)_\(newBase).mp4")
            try? FileManager.default.moveItem(at: url, to: dest)
            return dest
        }
        _ = move(pair.originalURL, prefix: "original")
        _ = move(pair.croppedURL, prefix: "cropped")
    }

    static func saveToPhotos(_ url: URL) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .video, fileURL: url, options: PHAssetResourceCreationOptions())
            })
        }
    }
}

struct ClipLibraryView: View {
    @StateObject private var store = ClipLibraryStore()
    @Environment(\.dismiss) private var dismiss
    @State private var playerURL: URL?
    @State private var shareURL: URL?
    @State private var renamePair: ClipPair?
    @State private var renameText = ""

    var body: some View {
        NavigationView {
            List {
                if store.pairs.isEmpty {
                    Text("No clips yet. Start a broadcast session, record a clip, then stop it.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.pairs) { pair in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(pair.base).font(.headline)
                        fileRow(label: "Original", url: pair.originalURL, pair: pair)
                        fileRow(label: "Cropped", url: pair.croppedURL, pair: pair)
                        HStack(spacing: 8) {
                            Button("Rename") {
                                renamePair = pair
                                renameText = pair.base
                            }
                            Spacer()
                            Button("Delete both", role: .destructive) {
                                ClipLibraryStore.delete(pair.originalURL)
                                ClipLibraryStore.delete(pair.croppedURL)
                                store.refresh()
                            }
                        }
                        .font(.caption)
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh") { store.refresh() }
                }
            }
            .onAppear { store.refresh() }
            .sheet(item: Binding<URL?>.init(get: { playerURL }, set: { playerURL = $0 })) { url in
                PlayerView(url: url)
            }
            .sheet(item: Binding<URL?>.init(get: { shareURL }, set: { shareURL = $0 })) { url in
                ShareView(url: url)
            }
            .alert("Rename clip pair", isPresented: Binding(
                get: { renamePair != nil },
                set: { if !$0 { renamePair = nil } }
            )) {
                TextField("Name", text: $renameText)
                Button("Rename") {
                    if let pair = renamePair {
                        ClipLibraryStore.rename(pair: pair, to: renameText)
                        store.refresh()
                    }
                    renamePair = nil
                }
                Button("Cancel", role: .cancel) { renamePair = nil }
            }
        }
    }

    @ViewBuilder
    private func fileRow(label: String, url: URL?, pair: ClipPair) -> some View {
        if let url {
            let info = ClipLibraryStore.fileInfo(url)
            HStack(spacing: 10) {
                if let thumb = ClipLibraryStore.thumbnail(url) {
                    Image(uiImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 72, height: 44)
                        .clipped()
                        .cornerRadius(4)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.subheadline.bold())
                    Text(url.lastPathComponent).font(.caption).lineLimit(1)
                    Text("\(info.duration) · \(info.size) · \(info.date)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    Button("Play") { playerURL = url }
                    Button("Share…") { shareURL = url }
                    Button("Save to Photos") { ClipLibraryStore.saveToPhotos(url) }
                    Button("Delete \(label.lowercased()) only", role: .destructive) {
                        ClipLibraryStore.delete(url)
                        store.refresh()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        } else {
            HStack {
                Text(label).font(.subheadline.bold())
                Spacer()
                Text(label == "Cropped" ? "export pending" : "missing")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct PlayerView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = AVPlayer(url: url)
        return controller
    }
    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}
}

private struct ShareView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

extension URL: Identifiable {
    public var id: String { absoluteString }
}
