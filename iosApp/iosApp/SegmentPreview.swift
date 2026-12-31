import AVFoundation
import CoreMedia
import Foundation
import SwiftUI
import UIKit

struct SegmentThumbnail: Identifiable {
    let id = UUID()
    let timeSec: Double
    let image: UIImage
}

/// Loads timestamped preview thumbnails from app-sandbox recordings
/// (ScreenCaptureRecorder segments, or the single InAppRecorder file)
/// so the user can identify the correct scene before cutting.
/// Broadcast-extension segments live in the extension sandbox and are
/// not readable here without an App Group (Phase 2B).
@MainActor
final class SegmentPreviewStore: ObservableObject {
    @Published var thumbnails: [SegmentThumbnail] = []
    @Published var status = "No preview loaded"

    func load(beginning: Bool) {
        Task { await loadAsync(beginning: beginning) }
    }

    private func loadAsync(beginning: Bool) async {
        thumbnails = []
        status = "Loading preview…"
        let urls = Self.segmentFiles()
        guard !urls.isEmpty else {
            status = "No recordings found yet — record with ●Rec or InApp first"
            return
        }
        var assets: [(asset: AVURLAsset, duration: Double)] = []
        var total: Double = 0
        for url in urls {
            let asset = AVURLAsset(url: url)
            if let duration = try? await asset.load(.duration) {
                let seconds = CMTimeGetSeconds(duration)
                if seconds > 0 {
                    assets.append((asset, seconds))
                    total += seconds
                }
            }
        }
        guard total > 0 else {
            status = "Recordings found but unreadable (0 duration)"
            return
        }
        let windowStart = beginning ? 0.0 : max(0, total - 30)
        let windowEnd = beginning ? min(30, total) : total
        var result: [SegmentThumbnail] = []
        for offset in [0, 6, 12, 18, 24, 29] {
            let sampleTime = min(windowStart + Double(offset), max(windowStart, windowEnd - 0.05))
            var remaining = sampleTime
            var chosen = assets[0].asset
            var local = sampleTime
            for entry in assets {
                if remaining <= entry.duration {
                    chosen = entry.asset
                    local = remaining
                    break
                }
                remaining -= entry.duration
                local = remaining
            }
            let generator = AVAssetImageGenerator(asset: chosen)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 320, height: 180)
            generator.requestedTimeToleranceBefore = .positiveInfinity
            generator.requestedTimeToleranceAfter = .positiveInfinity
            if let cgImage = try? generator.copyCGImage(at: CMTime(seconds: local, preferredTimescale: 600), actualTime: nil) {
                result.append(SegmentThumbnail(timeSec: sampleTime, image: UIImage(cgImage: cgImage)))
            }
        }
        thumbnails = result
        status = result.isEmpty
            ? "Preview failed (no frames)"
            : "Preview \(beginning ? "first" : "last") 30s of \(Int(total))s — pick the scene time in Cut"
    }

    static func segmentFiles() -> [URL] {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let recordingsDir = docs.appendingPathComponent("ScreenRecordings", isDirectory: true)
        var urls = (try? FileManager.default.contentsOfDirectory(
            at: recordingsDir, includingPropertiesForKeys: nil, options: []
        )) ?? []
        urls = urls.filter { $0.pathExtension.lowercased() == "mp4" }
        if urls.isEmpty {
            urls = ((try? FileManager.default.contentsOfDirectory(
                at: docs, includingPropertiesForKeys: nil, options: []
            )) ?? []).filter {
                $0.lastPathComponent.hasPrefix("inapp-recording") && $0.pathExtension.lowercased() == "mp4"
            }
        }
        return urls.sorted { a, b in
            let da = (try? FileManager.default.attributesOfItem(atPath: a.path)[.creationDate] as? Date) ?? .distantPast
            let db = (try? FileManager.default.attributesOfItem(atPath: b.path)[.creationDate] as? Date) ?? .distantPast
            return da < db
        }
    }
}

struct CutPreviewStripView: View {
    @ObservedObject var store: SegmentPreviewStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(store.status)
                .font(.caption)
                .foregroundStyle(.secondary)
            if !store.thumbnails.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.thumbnails) { thumb in
                            VStack(spacing: 2) {
                                Image(uiImage: thumb.image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 160, height: 90)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                Text(Self.formatTime(thumb.timeSec))
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .frame(height: 118)
            }
        }
        .padding(.horizontal, 16)
    }

    static func formatTime(_ seconds: Double) -> String {
        let s = Int(seconds)
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}
