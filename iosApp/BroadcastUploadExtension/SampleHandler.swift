//
//  SampleHandler.swift
//  BroadcastUploadExtension
//
//  New-spec architecture (2027-01-01):
//  - A broadcast SESSION is started/stopped by the user in Apple's
//    system picker UI. This handler only runs while a session is alive.
//  - Inside a session, the main app drives CLIPS via commands in the
//    shared App Group suite (clip.command: recording/paused/stopClip),
//    polled every 250 ms. While idle, frames are discarded, nothing is
//    written.
//  - A recording clip writes an ORIGINAL full-screen file
//    (original_YYYYMMDD_HHMMSS.mp4) into the App Group container.
//    The quality long-edge cap (quality.maxDimension in the suite)
//    downscales the original in the writer — never upscales; native
//    means compressed passthrough. Cropping to the defined frame is
//    NOT done here: it happens after Stop as an export in the main app.
//  - Pause discards video+audio buffers; resume shifts timestamps by
//    the total paused duration (continuous output, A/V in sync).
//  - Mic samples are discarded (picker mic button is off; voice
//    commands must never be recorded).
//  - Failures are logged to extension.log in the App Group container
//    (extension crashes are otherwise silent).
//

import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ReplayKit
import UIKit

/// Shared App Group container (main app + this extension, same
/// Personal Team). Falls back to extension Documents only for unsigned
/// simulator/CI builds where no group entitlement is applied.
enum BroadcastContainer {
    static let appGroupIdentifier = "group.com.jogs.screenrecorder"

    static func baseURL() -> URL {
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) {
            return groupURL
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Directory holding original_*.mp4 clip files.
    static func clipsDirectory() -> URL {
        let dir = baseURL().appendingPathComponent("Clips", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static let logURL: URL = baseURL().appendingPathComponent("extension.log")

    static func log(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        if let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(to: logURL, atomically: true, encoding: .utf8)
        }
        NSLog("ClipWriter: %@", message)
    }
}

/// Broadcast-session + clip status in the shared App Group suite,
/// written by the extension, polled/displayed by the main app.
enum BroadcastSessionState {
    static let activeKey = "broadcast.sessionActive"
    static let timestampKey = "broadcast.sessionTimestamp"

    static var suite: UserDefaults? {
        UserDefaults(suiteName: BroadcastContainer.appGroupIdentifier)
    }

    static func setActive(_ active: Bool) {
        guard let defaults = suite else {
            BroadcastContainer.log("App Group suite unavailable (session flag not written)")
            return
        }
        defaults.set(active, forKey: activeKey)
        defaults.set(Date().timeIntervalSince1970, forKey: timestampKey)
    }
}

/// Writes one ORIGINAL full-screen clip at a time from broadcast
/// samples. All state is confined to a serial queue.
final class ClipWriter {
    private let queue = DispatchQueue(label: "com.jogs.screenrecorder.clipwriter")
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var pixelAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var pendingVideo: [CMSampleBuffer] = []
    private var pendingAudio: [CMSampleBuffer] = []

    /// idle | recording | paused (queue-confined)
    private var clipState = "idle"
    private var clipURL: URL?
    private var clipFileName = ""
    private var clipMaxDimension = 0
    private var decisionMade = false
    private var passthrough = true
    private var targetWidth = 0
    private var targetHeight = 0
    private var statusSeq = 0

    private var pauseStartPTS: CMTime?
    private var totalPausedDuration: CMTime = .zero
    private var lastOriginalPTS: CMTime?
    private var firstAdjustedPTS: CMTime?
    private var lastAdjustedPTS: CMTime?

    private let ciContext = CIContext(options: [.cacheIntermediates: false])

    private var suite: UserDefaults? { BroadcastSessionState.suite }

    // MARK: - Session / clip lifecycle

    func resetForSession() {
        queue.async { [weak self] in
            guard let self else { return }
            self.clipState = "idle"
            self.pendingVideo.removeAll()
            self.pendingAudio.removeAll()
            self.decisionMade = false
            self.totalPausedDuration = .zero
            self.lastOriginalPTS = nil
            // Clear any stale command so a new session never auto-records.
            if let suite = self.suite {
                let seq = (suite.integer(forKey: "clip.commandSeq")) + 1
                suite.set("idle", forKey: "clip.command")
                suite.set(seq, forKey: "clip.commandSeq")
            }
            self.writeClipStatus(state: "idle", fileName: "", duration: 0, size: 0)
            BroadcastContainer.log("session started, clip state idle")
        }
    }

    /// "recording" command: start a clip from idle, resume from paused.
    func handleRecordCommand() {
        queue.async { [weak self] in
            guard let self else { return }
            if self.clipState == "paused" {
                self.resumeLocked()
            } else if self.clipState == "idle" {
                self.startClipLocked()
            }
        }
    }

    func pauseClip() {
        queue.async { [weak self] in
            guard let self, self.clipState == "recording" else { return }
            self.clipState = "paused"
            self.pauseStartPTS = self.lastOriginalPTS
            self.writeClipStatus(state: "paused", fileName: self.clipFileName, duration: self.elapsedSeconds, size: 0)
            BroadcastContainer.log("clip paused \(self.clipFileName)")
        }
    }

    func stopClip() {
        queue.async { [weak self] in
            guard let self, self.clipState == "recording" || self.clipState == "paused" else { return }
            BroadcastContainer.log("clip stop requested \(self.clipFileName)")
            self.finishCurrentClip(report: true)
        }
    }

    /// System broadcast ended: finish any active clip so the original
    /// file is preserved, then the session goes inactive.
    func finishClipForSessionEnd() {
        queue.async { [weak self] in
            guard let self else { return }
            if self.clipState == "recording" || self.clipState == "paused" {
                self.finishCurrentClip(report: true)
            } else {
                self.writeClipStatus(state: "idle", fileName: "", duration: 0, size: 0)
            }
        }
    }

    private func resumeLocked() {
        if let start = pauseStartPTS, let last = lastOriginalPTS {
            let delta = CMTimeSubtract(last, start)
            if delta > .zero {
                totalPausedDuration = CMTimeAdd(totalPausedDuration, delta)
            }
        }
        clipState = "recording"
        pauseStartPTS = nil
        writeClipStatus(state: "recording", fileName: clipFileName, duration: elapsedSeconds, size: 0)
        BroadcastContainer.log("clip resumed \(clipFileName)")
    }

    private func startClipLocked() {
        clipMaxDimension = suite?.integer(forKey: "quality.maxDimension") ?? 0
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        clipFileName = "original_\(formatter.string(from: Date())).mp4"
        clipURL = BroadcastContainer.clipsDirectory().appendingPathComponent(clipFileName)
        clipState = "recording"
        decisionMade = false
        passthrough = true
        pendingVideo.removeAll()
        pendingAudio.removeAll()
        totalPausedDuration = .zero
        pauseStartPTS = nil
        firstAdjustedPTS = nil
        lastAdjustedPTS = nil
        writeClipStatus(state: "recording", fileName: clipFileName, duration: 0, size: 0)
        BroadcastContainer.log("clip recording started \(clipFileName) maxDim=\(clipMaxDimension)")
    }

    private var elapsedSeconds: Double {
        if let first = firstAdjustedPTS, let last = lastAdjustedPTS {
            return max(0, CMTimeGetSeconds(CMTimeSubtract(last, first)))
        }
        return 0
    }

    // MARK: - Sample ingestion

    func appendVideoSample(_ sampleBuffer: CMSampleBuffer) {
        queue.async { [weak self] in
            guard let self else { return }
            let originalPTS = sampleBuffer.presentationTimeStamp
            self.lastOriginalPTS = originalPTS
            guard self.clipState == "recording" else { return } // idle/paused: discard
            let adjustedPTS = CMTimeSubtract(originalPTS, self.totalPausedDuration)
            guard let adjustedBuffer = self.retimedCopy(sampleBuffer, adjustedPTS: adjustedPTS) else { return }
            if self.firstAdjustedPTS == nil { self.firstAdjustedPTS = adjustedPTS }
            self.lastAdjustedPTS = adjustedPTS

            if !self.decisionMade {
                guard let pixelBuffer = CMSampleBufferGetImageBuffer(adjustedBuffer) else { return }
                let srcW = CVPixelBufferGetWidth(pixelBuffer)
                let srcH = CVPixelBufferGetHeight(pixelBuffer)
                let target = Self.targetSize(srcW: srcW, srcH: srcH, maxDimension: self.clipMaxDimension)
                self.targetWidth = target.width
                self.targetHeight = target.height
                self.passthrough = (target.width == srcW && target.height == srcH)
                self.decisionMade = true
                BroadcastContainer.log("clip encode decision \(srcW)x\(srcH) -> \(target.width)x\(target.height) passthrough=\(self.passthrough)")
            }

            if self.passthrough {
                if self.writer == nil {
                    self.pendingVideo.append(adjustedBuffer)
                    if !self.pendingAudio.isEmpty || self.pendingVideo.count >= 30 {
                        self.startPassthroughWriter()
                    }
                    return
                }
                guard let input = self.videoInput, input.isReadyForMoreMediaData else { return }
                input.append(adjustedBuffer)
            } else {
                self.appendReencodedSample(adjustedBuffer, adjustedPTS: adjustedPTS)
            }
        }
    }

    func appendAudioSample(_ sampleBuffer: CMSampleBuffer) {
        queue.async { [weak self] in
            guard let self else { return }
            let originalPTS = sampleBuffer.presentationTimeStamp
            self.lastOriginalPTS = originalPTS
            guard self.clipState == "recording" else { return }
            let adjustedPTS = CMTimeSubtract(originalPTS, self.totalPausedDuration)
            guard let adjustedBuffer = self.retimedCopy(sampleBuffer, adjustedPTS: adjustedPTS) else { return }
            if self.writer == nil {
                self.pendingAudio.append(adjustedBuffer)
                if !self.pendingVideo.isEmpty {
                    if self.passthrough {
                        self.startPassthroughWriter()
                    } else {
                        self.flushPendingReencode()
                    }
                }
                return
            }
            if let audioInput, audioInput.isReadyForMoreMediaData {
                audioInput.append(adjustedBuffer)
            }
        }
    }

    /// Downscale target: native when maxDimension <= 0 or >= long edge (no upscale).
    static func targetSize(srcW: Int, srcH: Int, maxDimension: Int) -> (width: Int, height: Int) {
        let longEdge = max(srcW, srcH)
        guard maxDimension > 0, longEdge > maxDimension else { return (srcW, srcH) }
        let scale = Double(maxDimension) / Double(longEdge)
        let w = max(2, Int(Double(srcW) * scale) & ~1)
        let h = max(2, Int(Double(srcH) * scale) & ~1)
        return (w, h)
    }

    private func appendReencodedSample(_ sampleBuffer: CMSampleBuffer, adjustedPTS: CMTime) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        if writer == nil {
            // Buffer until first app audio so the clip can include the
            // audio track (inputs must exist before startWriting), or
            // ~30 frames elapse (silent source: video-only clip).
            if pendingAudio.isEmpty && pendingVideo.count < 30 {
                pendingVideo.append(sampleBuffer)
                return
            }
            flushPendingReencode()
            if writer != nil {
                appendReencoded(pixelBuffer, adjustedPTS: adjustedPTS)
            } else {
                startReencodeWriter(sourcePixelBuffer: pixelBuffer, adjustedPTS: adjustedPTS)
                appendReencoded(pixelBuffer, adjustedPTS: adjustedPTS)
            }
            return
        }
        appendReencoded(pixelBuffer, adjustedPTS: adjustedPTS)
    }

    private func flushPendingReencode() {
        guard writer == nil, let first = pendingVideo.first,
              let firstPixelBuffer = CMSampleBufferGetImageBuffer(first) else { return }
        let queued = pendingVideo
        pendingVideo.removeAll()
        startReencodeWriter(sourcePixelBuffer: firstPixelBuffer, adjustedPTS: first.presentationTimeStamp)
        for sample in queued {
            if let pb = CMSampleBufferGetImageBuffer(sample) {
                appendReencoded(pb, adjustedPTS: sample.presentationTimeStamp)
            }
        }
    }

    private func appendReencoded(_ sourcePixelBuffer: CVPixelBuffer, adjustedPTS: CMTime) {
        guard let adaptor = pixelAdaptor, let input = videoInput, input.isReadyForMoreMediaData,
              let pool = adaptor.pixelBufferPool else { return }
        var outBuffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outBuffer) == kCVReturnSuccess,
              let out = outBuffer else { return }
        let srcW = CVPixelBufferGetWidth(sourcePixelBuffer)
        let srcH = CVPixelBufferGetHeight(sourcePixelBuffer)
        let scaleX = Double(targetWidth) / Double(srcW)
        let scaleY = Double(targetHeight) / Double(srcH)
        let image = CIImage(cvPixelBuffer: sourcePixelBuffer)
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        ciContext.render(image, to: out)
        adaptor.append(out, withPresentationTime: adjustedPTS)
    }

    // MARK: - Writers

    private func startPassthroughWriter() {
        guard let url = clipURL, let firstVideo = pendingVideo.first,
              let videoFormat = CMSampleBufferGetFormatDescription(firstVideo) else { return }
        do {
            let assetWriter = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: videoFormat)
            vInput.expectsMediaDataInRealTime = true
            guard assetWriter.canAdd(vInput) else {
                BroadcastContainer.log("passthrough writer cannot add video input")
                return
            }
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
                BroadcastContainer.log("passthrough startWriting failed: \(String(describing: assetWriter.error))")
                return
            }
            assetWriter.startSession(atSourceTime: sessionStart)
            writer = assetWriter
            videoInput = vInput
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
            BroadcastContainer.log("passthrough writer started \(clipFileName) audio=\(audioInput != nil)")
        } catch {
            BroadcastContainer.log("passthrough writer failed: \(error)")
        }
    }

    private func startReencodeWriter(sourcePixelBuffer: CVPixelBuffer, adjustedPTS: CMTime) {
        guard let url = clipURL else { return }
        let pixels = Double(targetWidth * targetHeight)
        let bitrate = Int(max(1_000_000.0, min(32_000_000.0, 24_000_000.0 * pixels / 3_686_400.0)))
        do {
            let assetWriter = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let outputSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: targetWidth,
                AVVideoHeightKey: targetHeight,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: bitrate,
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
                    kCVPixelBufferWidthKey as String: targetWidth,
                    kCVPixelBufferHeightKey as String: targetHeight,
                ]
            )
            guard assetWriter.canAdd(input) else {
                BroadcastContainer.log("reencode writer cannot add video input")
                return
            }
            assetWriter.add(input)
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
                BroadcastContainer.log("reencode startWriting failed: \(String(describing: assetWriter.error))")
                return
            }
            assetWriter.startSession(atSourceTime: sessionStart)
            writer = assetWriter
            videoInput = input
            pixelAdaptor = adaptor
            if let audioInput {
                for pending in pendingAudio where audioInput.isReadyForMoreMediaData {
                    audioInput.append(pending)
                }
                pendingAudio.removeAll()
            }
            BroadcastContainer.log("reencode writer started \(clipFileName) \(targetWidth)x\(targetHeight) bitrate=\(bitrate) audio=\(audioInput != nil)")
        } catch {
            BroadcastContainer.log("reencode writer failed: \(error)")
        }
    }

    private func finishCurrentClip(report: Bool) {
        let fileName = clipFileName
        let duration = elapsedSeconds
        clipState = "idle"
        pendingVideo.removeAll()
        pendingAudio.removeAll()
        decisionMade = false
        guard let finishingWriter = writer, let input = videoInput, let url = clipURL else {
            if report {
                writeClipStatus(state: "idle", fileName: "", duration: 0, size: 0)
            }
            return
        }
        input.markAsFinished()
        audioInput?.markAsFinished()
        writer = nil
        videoInput = nil
        audioInput = nil
        pixelAdaptor = nil
        finishingWriter.finishWriting { [weak self] in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            BroadcastContainer.log("clip finished \(fileName) status=\(finishingWriter.status.rawValue) duration=\(duration)s size=\(size)")
            guard let self, report else { return }
            self.queue.async {
                self.writeClipStatus(state: "finished", fileName: fileName, duration: duration, size: size)
            }
        }
    }

    private func writeClipStatus(state: String, fileName: String, duration: Double, size: Int) {
        statusSeq += 1
        guard let suite else {
            BroadcastContainer.log("clip status \(state) \(fileName) (App Group suite unavailable)")
            return
        }
        suite.set(state, forKey: "clip.state")
        suite.set(statusSeq, forKey: "clip.stateSeq")
        suite.set(fileName, forKey: "clip.fileName")
        suite.set(duration, forKey: "clip.durationSeconds")
        suite.set(size, forKey: "clip.fileSize")
    }

    /// Copy with PTS/DTS shifted by the pause offset. Returns nil on failure.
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
}

class SampleHandler: RPBroadcastSampleHandler {

    private let clipWriter = ClipWriter()
    private var commandTimer: DispatchSourceTimer?
    private var lastCommandSeq = -1

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        BroadcastSessionState.setActive(true)
        clipWriter.resetForSession()
        startCommandPolling()
    }

    override func broadcastPaused() {
        BroadcastContainer.log("system broadcastPaused")
    }

    override func broadcastResumed() {
        BroadcastContainer.log("system broadcastResumed")
    }

    override func broadcastFinished() {
        stopCommandPolling()
        BroadcastSessionState.setActive(false)
        clipWriter.finishClipForSessionEnd()
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        switch sampleBufferType {
        case RPSampleBufferType.video:
            clipWriter.appendVideoSample(sampleBuffer)
        case RPSampleBufferType.audioApp:
            clipWriter.appendAudioSample(sampleBuffer)
        case RPSampleBufferType.audioMic:
            break // mic never recorded (picker mic off; voice commands stay out of clips)
        @unknown default:
            break
        }
    }

    // MARK: - App Group command polling (the only app<->extension channel)

    private func startCommandPolling() {
        stopCommandPolling()
        lastCommandSeq = -1
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "com.jogs.screenrecorder.clipcommandpoll"))
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            guard let suite = BroadcastSessionState.suite else { return }
            let seq = suite.integer(forKey: "clip.commandSeq")
            guard seq != self.lastCommandSeq else { return }
            self.lastCommandSeq = seq
            let command = suite.string(forKey: "clip.command") ?? "idle"
            switch command {
            case "recording":
                self.clipWriter.handleRecordCommand()
            case "paused":
                self.clipWriter.pauseClip()
            case "stopClip":
                self.clipWriter.stopClip()
            default:
                break // idle: nothing to do
            }
        }
        timer.resume()
        commandTimer = timer
    }

    private func stopCommandPolling() {
        commandTimer?.cancel()
        commandTimer = nil
    }
}
