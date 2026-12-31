import AVFoundation
import Combine
import CoreVideo
import Foundation
import QuartzCore
import UIKit

/// Demo app-content surface for Phase 10. Only this view's hierarchy is
/// rendered by InAppRecorder — Compose controls live outside it and can
/// never appear in its frames, even in full-frame mode.
final class InAppContentView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.15, green: 0.45, blue: 0.7, alpha: 1)
        isOpaque = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        UIColor(red: 0.15, green: 0.45, blue: 0.7, alpha: 1).setFill()
        UIRectFill(rect)

        let text = "App content only — controls excluded" as NSString
        let font = UIFont.boldSystemFont(ofSize: min(22, max(12, rect.width * 0.045)))
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.white,
        ]
        let textSize = text.size(withAttributes: attrs)
        text.draw(
            at: CGPoint(x: (rect.width - textSize.width) / 2, y: (rect.height - textSize.height) / 2 - 14),
            withAttributes: attrs
        )

        // Moving marker so consecutive frames differ.
        let t = CACurrentMediaTime()
        let dotX = (t * 60).truncatingRemainder(dividingBy: Double(max(1, rect.width - 24))) + 12
        let dotPath = UIBezierPath(ovalIn: CGRect(x: dotX - 8, y: rect.height - 36, width: 16, height: 16))
        UIColor.yellow.setFill()
        dotPath.fill()
    }
}

/// Phase 10 skeleton: records only the attached content view by rendering
/// its hierarchy offscreen at ~30 fps into an H.264 writer in the app's
/// own Documents directory. No ReplayKit, no system broadcast — nothing
/// outside the content view (Compose controls, picker, overlays) can be
/// captured, by construction.
final class InAppRecorder: ObservableObject {
    @Published var status = "In-app idle"
    @Published var isRecording = false

    private weak var contentView: UIView?
    private var detachedContentView: InAppContentView?
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var displayLink: CADisplayLink?
    private var startHostTime: CFTimeInterval?
    private var outputURL: URL?
    private var observers: [NSObjectProtocol] = []

    init() {
        // Shared-controller bridge (IosNotificationRecorderEngine posts
        // these when the selected source is In-App Content). Pause has
        // no in-place equivalent in the offscreen writer, so pause =
        // finish the file and resume = start a new file.
        let center = NotificationCenter.default
        for name in [
            "com.jogs.screenrecorder.inapp.start",
            "com.jogs.screenrecorder.inapp.pause",
            "com.jogs.screenrecorder.inapp.resume",
            "com.jogs.screenrecorder.inapp.stop",
        ] {
            let token = center.addObserver(forName: NSNotification.Name(name), object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                if name.hasSuffix(".pause") || name.hasSuffix(".stop") {
                    self.stop()
                } else {
                    self.start()
                }
            }
            observers.append(token)
        }
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    func attach(contentView: UIView) {
        self.contentView = contentView
    }

    func start() {
        guard writer == nil else { return }
        if contentView == nil {
            // Record a detached content view when the on-screen host is hidden.
            let detached = InAppContentView(frame: CGRect(x: 0, y: 0, width: 414, height: 300))
            detachedContentView = detached
            contentView = detached
        }
        guard let view = contentView else {
            status = "In-app: no content view"
            return
        }
        let scale = view.window?.screen.scale ?? 2
        let width = max(16, Int(view.bounds.width * scale))
        let height = max(16, Int(view.bounds.height * scale))
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "inapp-recording-\(formatter.string(from: Date())).mp4"
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent(name)
        outputURL = url
        do {
            let assetWriter = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let input = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: [
                    AVVideoCodecKey: AVVideoCodecType.h264,
                    AVVideoWidthKey: width,
                    AVVideoHeightKey: height,
                    AVVideoCompressionPropertiesKey: [
                        AVVideoAverageBitRateKey: 4_000_000,
                        AVVideoExpectedSourceFrameRateKey: 30,
                        AVVideoMaxKeyFrameIntervalKey: 60,
                    ],
                ]
            )
            input.expectsMediaDataInRealTime = true
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: input,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: width,
                    kCVPixelBufferHeightKey as String: height,
                ]
            )
            guard assetWriter.canAdd(input) else {
                status = "In-app: cannot add input"
                return
            }
            assetWriter.add(input)
            guard assetWriter.startWriting() else {
                status = "In-app: startWriting failed"
                return
            }
            writer = assetWriter
            videoInput = input
            pixelAdaptor = adaptor
            startHostTime = nil
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
            link.add(to: .main, forMode: .common)
            displayLink = link
            isRecording = true
            status = "In-app recording…"
        } catch {
            status = "In-app: \(error.localizedDescription)"
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let view = contentView, let writer, let input = videoInput,
              let adaptor = pixelAdaptor, input.isReadyForMoreMediaData else { return }

        if startHostTime == nil {
            startHostTime = link.timestamp
            writer.startSession(atSourceTime: .zero)
        }
        guard let start = startHostTime else { return }
        let pts = CMTime(seconds: link.timestamp - start, preferredTimescale: 600)

        let size = view.bounds.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // Render at pixel size matching the writer by scaling the snapshot context.
        let scale = (view.window?.screen.scale ?? 2)
        let pixelSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: pixelSize, format: format)
        let snapshot = renderer.image { _ in
            view.drawHierarchy(in: CGRect(origin: .zero, size: pixelSize), afterScreenUpdates: false)
        }
        guard let cgImage = snapshot.cgImage, let pool = adaptor.pixelBufferPool else { return }
        var outBuffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outBuffer) == kCVReturnSuccess,
              let out = outBuffer else { return }
        CVPixelBufferLockBaseAddress(out, [])
        defer { CVPixelBufferUnlockBaseAddress(out, []) }
        let width = CVPixelBufferGetWidth(out)
        let height = CVPixelBufferGetHeight(out)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(out)
        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(out),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        adaptor.append(out, withPresentationTime: pts)
    }

    func stop() {
        isRecording = false
        displayLink?.invalidate()
        displayLink = nil
        guard let finishingWriter = writer, let input = videoInput, let url = outputURL else {
            status = "In-app idle"
            return
        }
        input.markAsFinished()
        writer = nil
        videoInput = nil
        pixelAdaptor = nil
        startHostTime = nil
        finishingWriter.finishWriting { [weak self] in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            DispatchQueue.main.async {
                self?.status = "In-app saved \(url.lastPathComponent) (\(size) B)"
            }
        }
        status = "In-app finishing…"
    }
}
