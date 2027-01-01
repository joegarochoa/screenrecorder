import AVFoundation
import Foundation
import UIKit

/// Spec Phase 4: after Stop, produce the CROPPED clip in the MAIN APP
/// via AVAssetExportSession + a custom AVMutableVideoComposition:
/// only the defined-frame region (normalized rect from the App Group
/// suite) fills the output, audio tracks preserved. The ORIGINAL file
/// is never modified. Progress is polled every 100 ms for the gauge UI.
final class ClipExporter: ObservableObject {
    @Published var progress: Double = 0
    @Published var label = ""
    @Published var isExporting = false
    @Published var failedMessage: String?
    @Published var originalName = ""
    @Published var croppedName = ""
    @Published var showGauge = false

    private var session: AVAssetExportSession?
    private var progressTimer: Timer?
    private var outputURL: URL?
    private var cancelled = false
    private var pendingOriginalName: String?

    static let appGroupIdentifier = "group.com.jogs.screenrecorder"

    static var clipsDirectory: URL {
        let base: URL
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) {
            base = groupURL
        } else {
            base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        }
        let dir = base.appendingPathComponent("Clips", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var suite: UserDefaults? { UserDefaults(suiteName: Self.appGroupIdentifier) }

    func export(originalFileName: String) {
        guard !originalFileName.isEmpty else { return }
        if isExporting {
            pendingOriginalName = originalFileName // queue; never two at once
            return
        }
        cancelled = false
        failedMessage = nil
        originalName = originalFileName
        let base = originalFileName.hasPrefix("original_")
            ? String(originalFileName.dropFirst("original_".count))
            : originalFileName
        croppedName = "cropped_" + base
        let srcURL = Self.clipsDirectory.appendingPathComponent(originalFileName)
        let outURL = Self.clipsDirectory.appendingPathComponent(croppedName)
        outputURL = outURL
        showGauge = true
        progress = 0
        label = "Decoding to defined frame… 0%"

        guard FileManager.default.fileExists(atPath: srcURL.path) else {
            fail("Original clip not found: \(originalFileName)")
            return
        }
        try? FileManager.default.removeItem(at: outURL)

        let asset = AVURLAsset(url: srcURL)
        guard let track = asset.tracks(withMediaType: .video).first else {
            fail("Original clip has no video track")
            return
        }

        // Normalized defined frame -> display pixels (honors rotation
        // via preferredTransform; never assumes orientation).
        let frame = suiteFrame()
        let displayRect = CGRect(origin: .zero, size: track.naturalSize).applying(track.preferredTransform)
        let displaySize = CGSize(width: abs(displayRect.width), height: abs(displayRect.height))
        func evenFloor(_ v: Double) -> Int { max(2, Int(v) & ~1) }
        let cropW = min(evenFloor(frame.width * Double(displaySize.width)), Int(displaySize.width) & ~1)
        let cropH = min(evenFloor(frame.height * Double(displaySize.height)), Int(displaySize.height) & ~1)
        let cropX = min(max(0, Int(frame.x * Double(displaySize.width))), max(0, Int(displaySize.width) - cropW))
        let cropY = min(max(0, Int(frame.y * Double(displaySize.height))), max(0, Int(displaySize.height) - cropH))
        let renderSize = CGSize(width: cropW, height: cropH)

        let composition = AVMutableVideoComposition()
        composition.renderSize = renderSize
        composition.frameDuration = CMTime(value: 1, timescale: 60)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: asset.duration)
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        let cropOriginDisplay = CGPoint(x: displayRect.minX + Double(cropX), y: displayRect.minY + Double(cropY))
        let transform = track.preferredTransform.concatenating(
            CGAffineTransform(translationX: -cropOriginDisplay.x, y: -cropOriginDisplay.y)
        )
        layerInstruction.setTransform(transform, at: .zero)
        instruction.layerInstructions = [layerInstruction]
        composition.instructions = [instruction]

        if let watermarkLayer = makeWatermarkLayer(renderSize: renderSize) {
            // Documented pattern: composited frames go into videoLayer,
            // which lives inside animationLayer alongside the watermark;
            // the tool renders the animationLayer tree over each frame.
            let animationLayer = CALayer()
            animationLayer.frame = CGRect(origin: .zero, size: renderSize)
            let videoLayer = CALayer()
            videoLayer.frame = CGRect(origin: .zero, size: renderSize)
            animationLayer.addSublayer(videoLayer)
            animationLayer.addSublayer(watermarkLayer)
            composition.animationTool = AVVideoCompositionCoreAnimationTool(
                postProcessingAsVideoLayer: videoLayer,
                in: animationLayer
            )
        }

        guard let exportSession = AVAssetExportSession(
            asset: asset, presetName: AVAssetExportPresetHighestQuality
        ) else {
            fail("Export session unavailable for this clip")
            return
        }
        exportSession.videoComposition = composition
        exportSession.outputURL = outURL
        exportSession.outputFileType = .mp4
        session = exportSession
        isExporting = true

        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, let session = self.session else { return }
            let pct = Int((Double(session.progress) * 100).rounded())
            self.progress = Double(session.progress)
            self.label = session.progress >= 0.99
                ? "Saving cropped video…"
                : "Decoding to defined frame… \(pct)%"
        }

        exportSession.exportAsynchronously { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.progressTimer?.invalidate()
                self.progressTimer = nil
                self.isExporting = false
                switch exportSession.status {
                case .completed:
                    self.progress = 1
                    self.label = "Done — \(self.croppedName)"
                    if let suite = self.suite {
                        suite.set(self.croppedName, forKey: "clip.croppedFileName")
                        suite.set(self.originalName, forKey: "clip.pairedOriginalFileName")
                    }
                case .cancelled:
                    self.deletePartial()
                    self.label = "Export cancelled — original kept"
                case .failed:
                    self.deletePartial()
                    self.failedMessage = "Export failed: \(exportSession.error?.localizedDescription ?? "unknown error"). Original untouched."
                    self.label = self.failedMessage ?? ""
                default:
                    self.deletePartial()
                }
                self.session = nil
                self.startPendingIfAny()
            }
        }
    }

    func cancelExport() {
        cancelled = true
        label = "Cancelling…"
        session?.cancelExport()
    }

    func retryExport() {
        guard !originalName.isEmpty else { return }
        export(originalFileName: originalName)
    }

    func dismissGauge() {
        showGauge = false
    }

    private func startPendingIfAny() {
        guard let pending = pendingOriginalName else { return }
        pendingOriginalName = nil
        export(originalFileName: pending)
    }

    private func fail(_ message: String) {
        failedMessage = message
        label = message
        isExporting = false
        showGauge = true
    }

    private func deletePartial() {
        if let outputURL {
            try? FileManager.default.removeItem(at: outputURL)
        }
    }

    private func suiteFrame() -> (x: Double, y: Double, width: Double, height: Double) {
        guard let suite, suite.object(forKey: "frame.x") != nil else {
            return (0, 0, 1, 1)
        }
        return (
            suite.double(forKey: "frame.x"),
            suite.double(forKey: "frame.y"),
            suite.double(forKey: "frame.width"),
            suite.double(forKey: "frame.height")
        )
    }

    /// Text watermark layer from suite settings (spec Phase 6: applied
    /// in export composition, only to the cropped file). Returns nil
    /// when disabled/unset.
    private func makeWatermarkLayer(renderSize: CGSize) -> CALayer? {
        guard let suite, suite.bool(forKey: "wm.enabled") else { return nil }
        let text = (suite.string(forKey: "wm.text") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let sizePercent = suite.object(forKey: "wm.sizePercent") != nil
            ? suite.double(forKey: "wm.sizePercent") : 20
        let opacity = suite.object(forKey: "wm.opacity") != nil
            ? suite.double(forKey: "wm.opacity") : 0.8
        let width = max(40, renderSize.width * CGFloat(min(max(sizePercent, 5), 100) / 100))
        let height = width * 0.25
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let image = renderer.image { _ in
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let font = UIFont.boldSystemFont(ofSize: height * 0.55)
            (text as NSString).draw(
                in: CGRect(origin: .zero, size: CGSize(width: width, height: height)),
                withAttributes: [
                    .font: font,
                    .foregroundColor: UIColor.white,
                    .paragraphStyle: paragraph,
                ]
            )
        }
        guard let cgImage = image.cgImage else { return nil }

        // Center point: custom x/y percent if set, else anchor fraction.
        let anchor = suite.string(forKey: "wm.anchor") ?? "BOTTOM_RIGHT"
        let fractions: [String: (Double, Double)] = [
            "TOP_LEFT": (0, 0), "TOP_CENTER": (0.5, 0), "TOP_RIGHT": (1, 0),
            "CENTER_LEFT": (0, 0.5), "CENTER": (0.5, 0.5), "CENTER_RIGHT": (1, 0.5),
            "BOTTOM_LEFT": (0, 1), "BOTTOM_CENTER": (0.5, 1), "BOTTOM_RIGHT": (1, 1),
        ]
        var fx = fractions[anchor]?.0 ?? 1
        var fy = fractions[anchor]?.1 ?? 1
        if suite.object(forKey: "wm.xPercent") != nil { fx = suite.double(forKey: "wm.xPercent") / 100 }
        if suite.object(forKey: "wm.yPercent") != nil { fy = suite.double(forKey: "wm.yPercent") / 100 }
        let centerX = CGFloat(fx) * renderSize.width
        let centerY = CGFloat(fy) * renderSize.height
        let originX = min(max(0, centerX - width / 2), max(0, renderSize.width - width))
        let originY = min(max(0, centerY - height / 2), max(0, renderSize.height - height))

        let layer = CALayer()
        layer.isGeometryFlipped = true
        layer.frame = CGRect(x: originX, y: originY, width: width, height: height)
        layer.contents = cgImage
        layer.opacity = Float(min(max(opacity, 0), 1))
        return layer
    }
}
