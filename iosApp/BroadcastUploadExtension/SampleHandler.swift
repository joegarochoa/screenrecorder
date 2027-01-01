//
//  SampleHandler.swift
//  BroadcastUploadExtension
//
//  Phase 2A skeleton (restored after Xcode regenerated the template over
//  it in commit a85740b) + Phase 3 commands:
//  - Passthrough video samples are written to segment files.
//  - The app sends pause/resume/stop commands over Darwin notifications.
//  - Pause drops incoming samples; resume shifts timestamps by the total
//    paused duration so the output timeline stays continuous (no gap).
//  Audio and crop-before-encode join in Phase 4. Real-device recording
//  needs the deferred Phase 2B paid App Group provisioning; on free
//  signing the container below falls back to the extension Documents
//  directory (skeleton only, simulator/CI compile verification).
//

import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import Photos
import ReplayKit
import UIKit

/// Darwin notification names for the app -> extension command channel.
/// Kept as plain strings duplicated in the app target (ContentView.swift)
/// and mirrored by the shared Kotlin BroadcastClock tests.
enum BroadcastCommandName {
    static let pause = "com.jogs.screenrecorder.broadcast.pause"
    static let resume = "com.jogs.screenrecorder.broadcast.resume"
    static let stop = "com.jogs.screenrecorder.broadcast.stop"
    static let cropFull = "com.jogs.screenrecorder.broadcast.crop.full"
    static let cropHalf = "com.jogs.screenrecorder.broadcast.crop.half"
    static let cutPreview = "com.jogs.screenrecorder.broadcast.cut.preview"
    static let cutPreviewStart = "com.jogs.screenrecorder.broadcast.cut.previewStart"
    static let cutConfirm = "com.jogs.screenrecorder.broadcast.cut.confirm"
    static let watermarkOff = "com.jogs.screenrecorder.broadcast.watermark.off"
    static let watermarkText = "com.jogs.screenrecorder.broadcast.watermark.text"
    /// Defined-frame crop as thousandths: "…crop.custom.<x>.<y>.<w>.<h>".
    /// Darwin notifications carry no payload, so the values ride in the
    /// name; the handler also registers a wildcard observer for these.
    static let cropCustomPrefix = "com.jogs.screenrecorder.broadcast.crop.custom."
    /// Fixed signal: "re-read the crop payload from the pasteboard".
    /// (Parameterized Darwin names are not delivered cross-process —
    /// owner device finding: recordings stayed full-frame. The app
    /// writes crop JSON to the shared pasteboard instead.)
    static let cropUpdated = "com.jogs.screenrecorder.broadcast.crop.updated"
    static let cropPasteboardType = "com.jogs.screenrecorder.crop"
    /// Extension -> app lifecycle echoes (Darwin, same center).
    static let statusStarted = "com.jogs.screenrecorder.broadcast.status.started"
    static let statusPaused = "com.jogs.screenrecorder.broadcast.status.paused"
    static let statusResumed = "com.jogs.screenrecorder.broadcast.status.resumed"
    static let statusFinished = "com.jogs.screenrecorder.broadcast.status.finished"
    static let all: [String] = [pause, resume, stop, cropUpdated, cropFull, cropHalf, cutPreview, cutPreviewStart, cutConfirm, watermarkOff, watermarkText]
}

/// Normalized crop rectangle (0..1, origin top-left) — same model as the
/// shared Kotlin CropFrame. Mirrored by Kotlin CropEncodePlanner (the
/// extension cannot link the Shared framework).
struct BroadcastCropRect: Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    static let full = BroadcastCropRect(x: 0, y: 0, width: 1, height: 1)
    /// Centered half-size frame for the full-vs-half benchmark skeleton.
    static let half = BroadcastCropRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)

    var isFull: Bool { self == .full }
}

/// Encoder geometry for a crop: pixel rect origin is bottom-left in
/// CoreImage coordinates; size is floored to even H.264 dimensions.
enum CropPlanner {
    static func pixelRect(sourceWidth: Int, sourceHeight: Int, crop: BroadcastCropRect) -> CGRect {
        let w = max(2, Int(Double(sourceWidth) * crop.width) & ~1)
        let h = max(2, Int(Double(sourceHeight) * crop.height) & ~1)
        let x = min(max(0, Int(Double(sourceWidth) * crop.x)), sourceWidth - w)
        let topY = min(max(0, Int(Double(sourceHeight) * crop.y)), sourceHeight - h)
        let yBottomLeft = sourceHeight - topY - h
        return CGRect(x: x, y: yBottomLeft, width: w, height: h)
    }

    /// Built-in-recorder-class bitrate scaled by cropped area: native
    /// crop resolution at comparable bits-per-pixel to Apple's screen
    /// recording (owner requirement 2027-01-01). Mirrors Kotlin
    /// CropEncodePlanner.FULL_FRAME_BITRATE_BPS.
    static func bitrateBps(sourceWidth: Int, sourceHeight: Int, crop: BroadcastCropRect) -> Int {
        let fullArea = Double(max(1, sourceWidth * sourceHeight))
        let cropArea = Double(max(1, sourceWidth) * max(1, sourceHeight)) * crop.width * crop.height
        let scale = min(1.0, max(0.05, cropArea / fullArea))
        return Int(24_000_000.0 * scale)
    }
}

/// Broadcast-session flag in the shared App Group defaults, written by
/// the extension and polled by the main app ("session active/inactive").
/// The App Group is the ONLY app<->extension channel in the current
/// design (spec 2027-01-01); if the suite is unavailable (unsigned CI
/// builds) this is a logged no-op.
enum BroadcastSessionState {
    static let activeKey = "broadcast.sessionActive"
    static let timestampKey = "broadcast.sessionTimestamp"

    static func setActive(_ active: Bool) {
        guard let defaults = UserDefaults(suiteName: BroadcastContainer.appGroupIdentifier) else {
            NSLog("BroadcastSessionState: App Group suite unavailable")
            return
        }
        defaults.set(active, forKey: activeKey)
        defaults.set(Date().timeIntervalSince1970, forKey: timestampKey)
    }
}

/// Shared App Group container. With the App Group entitlement applied
/// (both targets, Personal Team), `containerURL` returns the shared
/// container; the extension-Documents fallback remains only for
/// unsigned simulator/CI builds where no group entitlement is applied.
enum BroadcastContainer {
    static let appGroupIdentifier = "group.com.jogs.screenrecorder"

    static func directory() -> URL {
        let base: URL
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) {
            base = groupURL
        } else {
            base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        }
        let dir = base.appendingPathComponent("BroadcastSegments", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

/// Writes one `.mov` segment per broadcast (a new segment starts only
/// when the crop changes mid-broadcast). The full-frame path passes
/// compressed samples through; a defined crop re-encodes cropped pixels
/// (Phase 4). Speaker/app audio (`audioApp`) is written alongside video
/// on both paths; mic samples are ignored by design (voice commands
/// must not be recorded). Paused samples are dropped and later
/// timestamps are shifted by the accumulated pause duration, so output
/// PTS stays continuous with no gap.
final class SegmentWriter {
    private let queue = DispatchQueue(label: "com.jogs.screenrecorder.segmentwriter")
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var pendingVideo: [CMSampleBuffer] = []
    private var pendingAudio: [CMSampleBuffer] = []
    private var lastFinishedURL: URL?
    private var saveOnFinishToPhotos = false
    private var pixelAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var segmentIndex = 0
    private var segmentStartTime: CMTime?
    private var finishedFileNames: [String] = []
    /// Phase 4 crop state (queue-confined). Full = passthrough path.
    private var cropRect: BroadcastCropRect = .full
    /// Phase 6 watermark text (queue-confined); nil = off.
    private var watermarkText: String?
    private let ciContext = CIContext(options: [.cacheIntermediates: false])

    // Phase 3 pause state (queue-confined).
    private var isPaused = false
    private var pauseStartPTS: CMTime?
    private var totalPausedDuration: CMTime = .zero
    private var lastOriginalPTS: CMTime?
    private var firstAdjustedPTS: CMTime?
    private var lastAdjustedPTS: CMTime?

    func startNewBroadcast() {
        queue.async { [weak self] in
            guard let self else { return }
            self.segmentIndex = 0
            self.finishedFileNames = []
            self.isPaused = false
            self.pauseStartPTS = nil
            self.pendingVideo.removeAll()
            self.pendingAudio.removeAll()
            self.audioInput = nil
            self.lastFinishedURL = nil
            self.saveOnFinishToPhotos = false
            self.totalPausedDuration = .zero
            self.lastOriginalPTS = nil
            self.firstAdjustedPTS = nil
            self.lastAdjustedPTS = nil
            self.writeStatus(event: "broadcastStarted")
        }
    }

    /// Drop all incoming samples until [resume]. Records the pause
    /// boundary from the last seen sample timestamp.
    func pause() {
        queue.async { [weak self] in
            guard let self, !self.isPaused else { return }
            self.isPaused = true
            self.pauseStartPTS = self.lastOriginalPTS
            self.writeStatus(event: "broadcastPausedByCommand")
        }
    }

    /// Resume appending; timestamps from now on are shifted earlier by
    /// the total paused wall-clock (in PTS terms), excluding the pause.
    func resume() {
        queue.async { [weak self] in
            guard let self, self.isPaused else { return }
            if let start = self.pauseStartPTS, let last = self.lastOriginalPTS {
                let delta = CMTimeSubtract(last, start)
                if delta > .zero {
                    self.totalPausedDuration = CMTimeAdd(self.totalPausedDuration, delta)
                }
            }
            self.isPaused = false
            self.pauseStartPTS = nil
            self.writeStatus(event: "broadcastResumedByCommand")
        }
    }

    func setWatermarkText(_ text: String?) {
        queue.async { [weak self] in
            self?.watermarkText = text
        }
    }

    /// Change crop for subsequent segments (encoder size is per-segment).
    func setCrop(_ rect: BroadcastCropRect) {
        queue.async { [weak self] in
            guard let self, rect != self.cropRect else { return }
            self.cropRect = rect
            self.finishCurrentSegment() // next sample starts encoded at the new size
            self.writeStatus(event: "cropChanged")
        }
    }

    /// Read the defined frame the app published to the shared
    /// pasteboard (JSON thousandths) and apply it. Called at broadcast
    /// start (covers manual picker starts) and on crop.updated signals.
    /// Serialized on the writer queue: enqueued after startNewBroadcast
    /// and before any sample processing, so the first segment is
    /// already cropped.
    func applyCropFromPasteboard() {
        queue.async { [weak self] in
            guard let self else { return }
            guard let raw = UIPasteboard.general.value(forPasteboardType: BroadcastCommandName.cropPasteboardType) as? String,
                  let data = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Int],
                  let x = obj["x"], let y = obj["y"], let w = obj["width"], let h = obj["height"] else {
                NSLog("SegmentWriter: no crop payload on pasteboard yet")
                return
            }
            self.setCropCustom(x: x, y: y, width: w, height: h)
        }
    }

    /// Defined-frame crop from the app (thousandths in the Darwin name).
    /// Sanitized to the unit square; ignored if degenerate.
    func setCropCustom(x: Int, y: Int, width: Int, height: Int) {
        let cx = min(max(x, 0), 999)
        let cy = min(max(y, 0), 999)
        let cw = min(max(width, 1), 1000 - cx)
        let ch = min(max(height, 1), 1000 - cy)
        setCrop(BroadcastCropRect(
            x: Double(cx) / 1000.0,
            y: Double(cy) / 1000.0,
            width: Double(cw) / 1000.0,
            height: Double(ch) / 1000.0
        ))
    }

    func appendVideoSample(_ sampleBuffer: CMSampleBuffer) {
        queue.async { [weak self] in
            guard let self else { return }
            let originalPTS = sampleBuffer.presentationTimeStamp
            self.lastOriginalPTS = originalPTS
            if self.isPaused {
                return // dropped: excluded from output, timer frozen upstream
            }
            let adjustedPTS = CMTimeSubtract(originalPTS, self.totalPausedDuration)
            guard let adjustedBuffer = self.retimedCopy(sampleBuffer, adjustedPTS: adjustedPTS) else {
                return
            }
            if self.firstAdjustedPTS == nil {
                self.firstAdjustedPTS = adjustedPTS
            }
            self.lastAdjustedPTS = adjustedPTS

            if self.cropRect.isFull {
                // Passthrough path: compressed video (+ app audio when present).
                // Writer starts once first audio arrives (both inputs must be
                // added before startWriting) or after ~1s of buffered video.
                if self.writer == nil {
                    self.pendingVideo.append(adjustedBuffer)
                    if !self.pendingAudio.isEmpty || self.pendingVideo.count >= 30 {
                        self.startPassthroughSegment()
                    }
                    return
                }
                guard let input = self.videoInput, input.isReadyForMoreMediaData else { return }
                input.append(adjustedBuffer)
            } else {
                // Crop-before-encode path (Phase 4): crop pixels, encode
                // at cropped size only. Speaker audio must ride along,
                // so buffer frames until the first app-audio sample
                // (writer inputs must exist before startWriting) or
                // ~30 frames elapse (silent source: video-only segment).
                guard let pixelBuffer = CMSampleBufferGetImageBuffer(adjustedBuffer) else { return }
                if self.writer == nil {
                    if self.pendingAudio.isEmpty && self.pendingVideo.count < 30 {
                        self.pendingVideo.append(adjustedBuffer)
                        return
                    }
                    let queued = self.pendingVideo
                    self.pendingVideo.removeAll()
                    if let first = queued.first {
                        if let firstPixelBuffer = CMSampleBufferGetImageBuffer(first) {
                            self.startCroppedSegment(
                                sourcePixelBuffer: firstPixelBuffer,
                                adjustedPTS: first.presentationTimeStamp
                            )
                        }
                        for sample in queued {
                            if let queuedPixelBuffer = CMSampleBufferGetImageBuffer(sample) {
                                self.appendCropped(
                                    queuedPixelBuffer,
                                    adjustedPTS: sample.presentationTimeStamp
                                )
                            }
                        }
                    } else {
                        self.startCroppedSegment(sourcePixelBuffer: pixelBuffer, adjustedPTS: adjustedPTS)
                        self.appendCropped(pixelBuffer, adjustedPTS: adjustedPTS)
                    }
                    return
                }
                self.appendCropped(pixelBuffer, adjustedPTS: adjustedPTS)
            }
        }
    }

    func appendAudioSample(_ sampleBuffer: CMSampleBuffer) {
        queue.async { [weak self] in
            guard let self else { return }
            let originalPTS = sampleBuffer.presentationTimeStamp
            self.lastOriginalPTS = originalPTS
            if self.isPaused { return }
            let adjustedPTS = CMTimeSubtract(originalPTS, self.totalPausedDuration)
            guard let adjustedBuffer = self.retimedCopy(sampleBuffer, adjustedPTS: adjustedPTS) else { return }
            if self.writer == nil {
                self.pendingAudio.append(adjustedBuffer)
                if self.cropRect.isFull {
                    if !self.pendingVideo.isEmpty {
                        self.startPassthroughSegment()
                    }
                } else if let first = self.pendingVideo.first,
                          let firstPixelBuffer = CMSampleBufferGetImageBuffer(first) {
                    // First speaker audio arrived: start the cropped
                    // segment (with audio input) and flush queued frames.
                    let queued = self.pendingVideo
                    self.pendingVideo.removeAll()
                    self.startCroppedSegment(
                        sourcePixelBuffer: firstPixelBuffer,
                        adjustedPTS: first.presentationTimeStamp
                    )
                    for sample in queued {
                        if let queuedPixelBuffer = CMSampleBufferGetImageBuffer(sample) {
                            self.appendCropped(
                                queuedPixelBuffer,
                                adjustedPTS: sample.presentationTimeStamp
                            )
                        }
                    }
                }
                return
            }
            if let audioInput, audioInput.isReadyForMoreMediaData {
                audioInput.append(adjustedBuffer)
            }
            // Audio arriving after the writer started without an audio
            // input (video-first start after 30 buffered frames) is dropped.
        }
    }

    func finishBroadcast() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isPaused = false
            self.pauseStartPTS = nil
            self.saveOnFinishToPhotos = true
            self.finishCurrentSegment()
            self.writeStatus(event: "broadcastFinished")
        }
    }

    /// Phase 5 skeleton: report the last-30s preview window (kept timeline).
    /// The actual IN/OUT ranges live in the app's shared edit list; the
    /// extension cannot receive parameters over Darwin notifications, so
    /// confirm is acknowledged here and applied at export (Phase 5/2B).
    func writeCutPreviewStatus(beginning: Bool = false) {
        queue.async { [weak self] in
            guard let self else { return }
            var elapsed: Double = 0
            if let first = self.firstAdjustedPTS, let last = self.lastAdjustedPTS {
                elapsed = CMTimeGetSeconds(CMTimeSubtract(last, first))
            }
            let payload: [String: Any] = [
                "event": "cutPreviewRequested",
                "mode": beginning ? "beginning" : "end",
                "previewStartSeconds": beginning ? 0 : max(0, elapsed - 30),
                "previewEndSeconds": beginning ? min(30, elapsed) : elapsed,
                "date": ISO8601DateFormatter().string(from: Date()),
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload) {
                let url = BroadcastContainer.directory().appendingPathComponent("status.json")
                try? data.write(to: url, options: [.atomic])
            }
        }
    }

    func writeStatus(event: String) {
        // Lifecycle echoes for the app (Live Activity + shared state).
        let statusName: String?
        switch event {
        case "broadcastStarted": statusName = BroadcastCommandName.statusStarted
        case "broadcastPausedByCommand", "broadcastPaused": statusName = BroadcastCommandName.statusPaused
        case "broadcastResumedByCommand", "broadcastResumed": statusName = BroadcastCommandName.statusResumed
        case "broadcastFinished": statusName = BroadcastCommandName.statusFinished
        default: statusName = nil
        }
        if let statusName {
            CFNotificationCenterPostNotification(
                CFNotificationCenterGetDarwinNotifyCenter(),
                CFNotificationName(statusName as CFString),
                nil,
                nil,
                true
            )
        }
        var payload: [String: Any] = [
            "event": event,
            "segments": finishedFileNames,
            "date": ISO8601DateFormatter().string(from: Date()),
            "paused": isPaused,
            "totalPausedSeconds": CMTimeGetSeconds(totalPausedDuration),
            "crop": ["x": cropRect.x, "y": cropRect.y, "width": cropRect.width, "height": cropRect.height],
        ]
        if let first = firstAdjustedPTS, let last = lastAdjustedPTS {
            payload["elapsedSeconds"] = CMTimeGetSeconds(CMTimeSubtract(last, first))
        } else {
            payload["elapsedSeconds"] = 0
        }
        if let data = try? JSONSerialization.data(withJSONObject: payload) {
            let url = BroadcastContainer.directory().appendingPathComponent("status.json")
            try? data.write(to: url, options: [.atomic])
        }
    }

    private func startPassthroughSegment() {
        guard let firstVideo = pendingVideo.first,
              let videoFormat = CMSampleBufferGetFormatDescription(firstVideo) else { return }
        segmentIndex += 1
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "segment-\(segmentIndex)-\(formatter.string(from: Date())).mov"
        let url = BroadcastContainer.directory().appendingPathComponent(name)
        do {
            let assetWriter = try AVAssetWriter(outputURL: url, fileType: .mov)
            let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: videoFormat)
            vInput.expectsMediaDataInRealTime = true
            guard assetWriter.canAdd(vInput) else { return }
            assetWriter.add(vInput)
            var sessionStart = firstVideo.presentationTimeStamp
            if let firstAudio = pendingAudio.first,
               let audioFormat = CMSampleBufferGetFormatDescription(firstAudio) {
                let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: audioFormat)
                aInput.expectsMediaDataInRealTime = true
                if assetWriter.canAdd(aInput) {
                    assetWriter.add(aInput)
                    audioInput = aInput
                    sessionStart = CMTimeMinimum(sessionStart, firstAudio.presentationTimeStamp)
                }
            }
            guard assetWriter.startWriting() else {
                NSLog("SegmentWriter: startWriting failed: \(String(describing: assetWriter.error))")
                return
            }
            assetWriter.startSession(atSourceTime: sessionStart)
            writer = assetWriter
            videoInput = vInput
            segmentStartTime = sessionStart
            for pending in pendingVideo where vInput.isReadyForMoreMediaData {
                vInput.append(pending)
            }
            if let audioInput {
                for pending in pendingAudio where audioInput.isReadyForMoreMediaData {
                    audioInput.append(pending)
                }
            }
            pendingVideo.removeAll()
            pendingAudio.removeAll()
            NSLog("SegmentWriter(passthrough+audio): started \(name) audio=\(audioInput != nil)")
        } catch {
            NSLog("SegmentWriter(passthrough): failed: \(error)")
        }
    }

    private func saveToPhotos(_ url: URL) {
        PHPhotoLibrary.shared().performChanges({
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .video, fileURL: url, options: PHAssetResourceCreationOptions())
        }, completionHandler: { success, error in
            NSLog("SegmentWriter: saveToPhotos success=\(success) error=\(String(describing: error))")
        })
    }

    private func startSegment(with sampleBuffer: CMSampleBuffer, adjustedPTS: CMTime) {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) else { return }
        segmentIndex += 1
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "segment-\(segmentIndex)-\(formatter.string(from: Date())).mov"
        let url = BroadcastContainer.directory().appendingPathComponent(name)
        do {
            let assetWriter = try AVAssetWriter(outputURL: url, fileType: .mov)
            let input = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: nil,
                sourceFormatHint: formatDescription
            )
            input.expectsMediaDataInRealTime = true
            guard assetWriter.canAdd(input) else { return }
            assetWriter.add(input)
            guard assetWriter.startWriting() else {
                NSLog("SegmentWriter: startWriting failed: \(String(describing: assetWriter.error))")
                return
            }
            assetWriter.startSession(atSourceTime: adjustedPTS)
            writer = assetWriter
            videoInput = input
            segmentStartTime = adjustedPTS
            NSLog("SegmentWriter: started \(name) at adjusted \(CMTimeGetSeconds(adjustedPTS))s")
        } catch {
            NSLog("SegmentWriter: failed to create writer: \(error)")
        }
    }

    private func startCroppedSegment(sourcePixelBuffer: CVPixelBuffer, adjustedPTS: CMTime) {
        let srcW = CVPixelBufferGetWidth(sourcePixelBuffer)
        let srcH = CVPixelBufferGetHeight(sourcePixelBuffer)
        let rect = CropPlanner.pixelRect(sourceWidth: srcW, sourceHeight: srcH, crop: cropRect)
        let encW = Int(rect.width)
        let encH = Int(rect.height)
        segmentIndex += 1
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "segment-\(segmentIndex)-\(formatter.string(from: Date())).mov"
        let url = BroadcastContainer.directory().appendingPathComponent(name)
        do {
            let assetWriter = try AVAssetWriter(outputURL: url, fileType: .mov)
            let outputSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: encW,
                AVVideoHeightKey: encH,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: CropPlanner.bitrateBps(sourceWidth: srcW, sourceHeight: srcH, crop: cropRect),
                    AVVideoExpectedSourceFrameRateKey: 60,
                    AVVideoMaxKeyFrameIntervalKey: 60,
                ],
            ]
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: outputSettings)
            input.expectsMediaDataInRealTime = true
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: input,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: encW,
                    kCVPixelBufferHeightKey as String: encH,
                ]
            )
            guard assetWriter.canAdd(input) else { return }
            assetWriter.add(input)
            // Speaker/app audio rides in the same file (owner spec:
            // defined frame + whatever comes out of the speaker).
            var sessionStart = adjustedPTS
            if let firstAudio = pendingAudio.first,
               let audioFormat = CMSampleBufferGetFormatDescription(firstAudio) {
                let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: audioFormat)
                aInput.expectsMediaDataInRealTime = true
                if assetWriter.canAdd(aInput) {
                    assetWriter.add(aInput)
                    audioInput = aInput
                    sessionStart = CMTimeMinimum(sessionStart, firstAudio.presentationTimeStamp)
                }
            }
            guard assetWriter.startWriting() else {
                NSLog("SegmentWriter(crop): startWriting failed: \(String(describing: assetWriter.error))")
                return
            }
            assetWriter.startSession(atSourceTime: sessionStart)
            writer = assetWriter
            videoInput = input
            pixelAdaptor = adaptor
            segmentStartTime = sessionStart
            if let audioInput {
                for pending in pendingAudio where audioInput.isReadyForMoreMediaData {
                    audioInput.append(pending)
                }
                pendingAudio.removeAll()
            }
            NSLog("SegmentWriter(crop): started \(name) \(encW)x\(encH) audio=\(audioInput != nil)")
        } catch {
            NSLog("SegmentWriter(crop): failed: \(error)")
        }
    }

    private func appendCropped(_ sourcePixelBuffer: CVPixelBuffer, adjustedPTS: CMTime) {
        guard let adaptor = pixelAdaptor, let input = videoInput, input.isReadyForMoreMediaData,
              let pool = adaptor.pixelBufferPool else { return }
        let srcW = CVPixelBufferGetWidth(sourcePixelBuffer)
        let srcH = CVPixelBufferGetHeight(sourcePixelBuffer)
        let rect = CropPlanner.pixelRect(sourceWidth: srcW, sourceHeight: srcH, crop: cropRect)
        var outBuffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outBuffer) == kCVReturnSuccess,
              let out = outBuffer else { return }
        var imageToRender = CIImage(cvPixelBuffer: sourcePixelBuffer).cropped(to: rect)
        if let text = watermarkText, !text.isEmpty,
           let cg = ciContext.createCGImage(imageToRender, from: imageToRender.extent) {
            // Watermark demo preset (Phase 6 skeleton): bottom-right text at 80% opacity.
            let size = imageToRender.extent.size
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            let composited = renderer.image { _ in
                UIImage(cgImage: cg).draw(in: CGRect(origin: .zero, size: size))
                let font = UIFont.boldSystemFont(ofSize: max(10, size.width * 0.06))
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: UIColor.white.withAlphaComponent(0.8),
                ]
                let nsText = text as NSString
                let textSize = nsText.size(withAttributes: attrs)
                nsText.draw(
                    at: CGPoint(x: size.width - textSize.width - 16, y: size.height - textSize.height - 16),
                    withAttributes: attrs
                )
            }
            if let wmCG = composited.cgImage {
                imageToRender = CIImage(cgImage: wmCG)
            }
        }
        ciContext.render(imageToRender, to: out)
        adaptor.append(out, withPresentationTime: adjustedPTS)
    }

    private func finishCurrentSegment() {
        guard let finishingWriter = writer, let input = videoInput, let url = finishingWriter.outputURL as URL? else { return }
        input.markAsFinished()
        audioInput?.markAsFinished()
        writer = nil
        videoInput = nil
        audioInput = nil
        pixelAdaptor = nil
        segmentStartTime = nil
        lastFinishedURL = url
        finishedFileNames.append(url.lastPathComponent)
        let shouldSaveToPhotos = saveOnFinishToPhotos
        finishingWriter.finishWriting { [weak self] in
            NSLog("SegmentWriter: finished \(url.lastPathComponent) status=\(finishingWriter.status.rawValue)")
            if shouldSaveToPhotos {
                self?.saveToPhotos(url)
            }
        }
    }

    /// Copy with PTS/DTS shifted by the pause offset. Returns nil on failure.
    /// Called only on the writer queue, so `totalPausedDuration` is safe to read.
    private func retimedCopy(_ sampleBuffer: CMSampleBuffer, adjustedPTS: CMTime) -> CMSampleBuffer? {
        if totalPausedDuration == .zero {
            return sampleBuffer
        }
        let decode = CMSampleBufferGetDecodeTimeStamp(sampleBuffer)
        var timing = CMSampleTimingInfo(
            duration: CMSampleBufferGetDuration(sampleBuffer),
            presentationTimeStamp: adjustedPTS,
            decodeTimeStamp: decode.isValid ? CMTimeSubtract(decode, totalPausedDuration) : adjustedPTS
        )
        var copy: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleBufferOut: &copy
        )
        guard status == noErr, let copy else { return nil }
        return copy
    }

    private static func isSyncSample(_ sampleBuffer: CMSampleBuffer) -> Bool {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [NSDictionary]
        guard let dict = attachments?.first else { return true }
        // "NotSync" is the CMSampleBuffer attachment key present on non-keyframes.
        return !dict.allKeys.contains { ($0 as? String) == "NotSync" }
    }
}

private func broadcastCommandCallback(
    center: CFNotificationCenter?,
    observer: UnsafeMutableRawPointer?,
    name: CFNotificationName?,
    object: UnsafeRawPointer?,
    userInfo: CFDictionary?
) {
    guard let observer, let name else { return }
    let handler = Unmanaged<SampleHandler>.fromOpaque(observer).takeUnretainedValue()
    handler.handleBroadcastCommand(name.rawValue as String)
}

class SampleHandler: RPBroadcastSampleHandler {

    private let segmentWriter = SegmentWriter()
    private var isFinishingBroadcast = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        isFinishingBroadcast = false
        registerForCommands()
        BroadcastSessionState.setActive(true)
        segmentWriter.startNewBroadcast()
        segmentWriter.applyCropFromPasteboard()
    }

    override func broadcastPaused() {
        // System pause (e.g. interruption): ReplayKit stops delivering
        // samples entirely; nothing to drop or shift here.
        segmentWriter.writeStatus(event: "broadcastPaused")
    }

    override func broadcastResumed() {
        segmentWriter.writeStatus(event: "broadcastResumed")
    }

    override func broadcastFinished() {
        isFinishingBroadcast = true
        unregisterForCommands()
        BroadcastSessionState.setActive(false)
        segmentWriter.finishBroadcast()
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        switch sampleBufferType {
        case RPSampleBufferType.video:
            segmentWriter.appendVideoSample(sampleBuffer)
        case RPSampleBufferType.audioApp:
            segmentWriter.appendAudioSample(sampleBuffer)
        case RPSampleBufferType.audioMic:
            break
        @unknown default:
            break
        }
    }

    // MARK: - Darwin command channel (app -> extension)

    func handleBroadcastCommand(_ command: String) {
        // Defined-frame crop (values ride in the Darwin name; delivered
        // by the wildcard observer registered alongside the exact ones).
        if command.hasPrefix(BroadcastCommandName.cropCustomPrefix) {
            let values = command.dropFirst(BroadcastCommandName.cropCustomPrefix.count)
                .split(separator: ".", omittingEmptySubsequences: false)
            if values.count == 4,
               let x = Int(values[0]), let y = Int(values[1]),
               let w = Int(values[2]), let h = Int(values[3]) {
                segmentWriter.setCropCustom(x: x, y: y, width: w, height: h)
            }
            return
        }
        switch command {
        case BroadcastCommandName.cropUpdated:
            segmentWriter.applyCropFromPasteboard()
        case BroadcastCommandName.pause:
            segmentWriter.pause()
        case BroadcastCommandName.resume:
            segmentWriter.resume()
        case BroadcastCommandName.stop:
            // Actually end the broadcast (voice/button Stop). Swift
            // requires a non-nil Error here; ReplayKit's own
            // "successful" code signals a clean user stop as closely as
            // the API allows. Finalize+save explicitly first (the
            // broadcastFinished() callback may or may not also fire on
            // this path; both are safe/idempotent). Guarded because
            // the wildcard observer can deliver the command twice.
            guard !isFinishingBroadcast else { return }
            isFinishingBroadcast = true
            segmentWriter.finishBroadcast()
            let stopError = NSError(
                domain: RPRecordingErrorDomain,
                code: 0, // RPRecordingErrorCodeSuccessful
                userInfo: [NSLocalizedDescriptionKey: "Broadcast stopped"]
            )
            // Darwin callbacks may arrive off-main; ReplayKit expects
            // handler calls on the main runloop.
            DispatchQueue.main.async { [weak self] in
                self?.finishBroadcastWithError(stopError)
            }
        case BroadcastCommandName.cropFull:
            segmentWriter.setCrop(.full)
        case BroadcastCommandName.cropHalf:
            segmentWriter.setCrop(.half)
        case BroadcastCommandName.cutPreview:
            segmentWriter.writeCutPreviewStatus(beginning: false)
        case BroadcastCommandName.cutPreviewStart:
            segmentWriter.writeCutPreviewStatus(beginning: true)
        case BroadcastCommandName.cutConfirm:
            segmentWriter.writeStatus(event: "cutConfirmedRangesHeldByApp")
        case BroadcastCommandName.watermarkOff:
            segmentWriter.setWatermarkText(nil)
        case BroadcastCommandName.watermarkText:
            segmentWriter.setWatermarkText("Watermark")
        default:
            break
        }
    }

    private func registerForCommands() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for name in BroadcastCommandName.all {
            CFNotificationCenterAddObserver(
                center,
                Unmanaged.passUnretained(self).toOpaque(),
                broadcastCommandCallback,
                name as CFString,
                nil,
                .deliverImmediately
            )
        }
        // Wildcard observer for dynamic crop.custom.* names (exact-name
        // observers cannot match parameterized names). Duplicate exact
        // deliveries are harmless: pause/resume/crop are state-guarded
        // and stop is guarded by isFinishingBroadcast.
        CFNotificationCenterAddObserver(
            center,
            Unmanaged.passUnretained(self).toOpaque(),
            broadcastCommandCallback,
            nil,
            nil,
            .deliverImmediately
        )
    }

    private func unregisterForCommands() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterRemoveObserver(
            center,
            Unmanaged.passUnretained(self).toOpaque(),
            nil,
            nil
        )
    }
}
