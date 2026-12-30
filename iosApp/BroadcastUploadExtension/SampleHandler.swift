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
import CoreMedia
import Foundation
import ReplayKit

/// Darwin notification names for the app -> extension command channel.
/// Kept as plain strings duplicated in the app target (ContentView.swift)
/// and mirrored by the shared Kotlin BroadcastClock tests.
enum BroadcastCommandName {
    static let pause = "com.jogs.screenrecorder.broadcast.pause"
    static let resume = "com.jogs.screenrecorder.broadcast.resume"
    static let stop = "com.jogs.screenrecorder.broadcast.stop"
    static let all: [String] = [pause, resume, stop]
}

/// Shared App Group container (Phase 2B). Until provisioned,
/// `containerURL(forSecurityApplicationGroupIdentifier:)` may return nil
/// and segments fall back to this extension's own Documents directory.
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

/// Writes one `.mov` segment per broadcast (rolled over every ~10 s on a
/// keyframe). Video samples are passed through compressed; no re-encode.
/// Paused samples are dropped and later timestamps are shifted by the
/// accumulated pause duration, so output PTS stays continuous.
final class SegmentWriter {
    private let queue = DispatchQueue(label: "com.jogs.screenrecorder.segmentwriter")
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var segmentIndex = 0
    private var segmentStartTime: CMTime?
    private var finishedFileNames: [String] = []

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

            if self.writer == nil {
                self.startSegment(with: adjustedBuffer, adjustedPTS: adjustedPTS)
            } else if let start = self.segmentStartTime,
                      CMTimeGetSeconds(CMTimeSubtract(adjustedPTS, start)) >= 10,
                      Self.isSyncSample(sampleBuffer) {
                self.finishCurrentSegment()
                self.startSegment(with: adjustedBuffer, adjustedPTS: adjustedPTS)
            }
            guard let input = self.videoInput, input.isReadyForMoreMediaData else { return }
            input.append(adjustedBuffer)
        }
    }

    func finishBroadcast() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isPaused = false
            self.pauseStartPTS = nil
            self.finishCurrentSegment()
            self.writeStatus(event: "broadcastFinished")
        }
    }

    func writeStatus(event: String) {
        var payload: [String: Any] = [
            "event": event,
            "segments": finishedFileNames,
            "date": ISO8601DateFormatter().string(from: Date()),
            "paused": isPaused,
            "totalPausedSeconds": CMTimeGetSeconds(totalPausedDuration),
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

    private func finishCurrentSegment() {
        guard let finishingWriter = writer, let input = videoInput, let url = finishingWriter.outputURL as URL? else { return }
        input.markAsFinished()
        writer = nil
        videoInput = nil
        segmentStartTime = nil
        finishedFileNames.append(url.lastPathComponent)
        finishingWriter.finishWriting {
            NSLog("SegmentWriter: finished \(url.lastPathComponent) status=\(finishingWriter.status.rawValue)")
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

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        registerForCommands()
        segmentWriter.startNewBroadcast()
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
        unregisterForCommands()
        segmentWriter.finishBroadcast()
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        switch sampleBufferType {
        case RPSampleBufferType.video:
            segmentWriter.appendVideoSample(sampleBuffer)
        case RPSampleBufferType.audioApp:
            // Audio tracks join with the Phase 4 encode pipeline.
            break
        case RPSampleBufferType.audioMic:
            break
        @unknown default:
            break
        }
    }

    // MARK: - Darwin command channel (app -> extension)

    func handleBroadcastCommand(_ command: String) {
        switch command {
        case BroadcastCommandName.pause:
            segmentWriter.pause()
        case BroadcastCommandName.resume:
            segmentWriter.resume()
        case BroadcastCommandName.stop:
            // Finishes the current segment/file. Terminating the broadcast
            // itself remains the system picker's job (Phase 2B device test).
            segmentWriter.finishBroadcast()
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
