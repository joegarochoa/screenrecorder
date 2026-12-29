//
//  SampleHandler.swift
//  BroadcastUploadExtension
//
//  Phase 2A skeleton: writes passthrough video sample buffers to segment
//  files in the shared container directory. Audio tracks and the
//  crop-before-encode pipeline are Phase 4/7 work; pause/resume command
//  handling is Phase 3. Real-device verification requires the paid
//  App Group provisioning of Phase 2B (free Personal Team profiles do
//  not support the App Groups capability).
//

import AVFoundation
import CoreMedia
import Foundation
import ReplayKit

/// Shared App Group container. Registered and provisioned in Phase 2B;
/// until then `containerURL(forSecurityApplicationGroupIdentifier:)`
/// may return nil and segments fall back to this extension's own
/// Documents directory (visible only to the extension — skeleton only).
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
final class SegmentWriter {
    private let queue = DispatchQueue(label: "com.jogs.screenrecorder.segmentwriter")
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var segmentIndex = 0
    private var segmentStartTime: CMTime?
    private var finishedFileNames: [String] = []

    func startNewBroadcast() {
        queue.async { [weak self] in
            guard let self else { return }
            self.segmentIndex = 0
            self.finishedFileNames = []
            self.writeStatus(event: "broadcastStarted")
        }
    }

    func appendVideoSample(_ sampleBuffer: CMSampleBuffer) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.writer == nil {
                self.startSegment(with: sampleBuffer)
            } else if let start = self.segmentStartTime,
                      CMTimeGetSeconds(CMTimeSubtract(sampleBuffer.presentationTimeStamp, start)) >= 10,
                      Self.isSyncSample(sampleBuffer) {
                self.finishCurrentSegment()
                self.startSegment(with: sampleBuffer)
            }
            guard let input = self.videoInput, input.isReadyForMoreMediaData else { return }
            input.append(sampleBuffer)
        }
    }

    func finishBroadcast() {
        queue.async { [weak self] in
            guard let self else { return }
            self.finishCurrentSegment()
            self.writeStatus(event: "broadcastFinished")
        }
    }

    func writeStatus(event: String) {
        let payload: [String: Any] = [
            "event": event,
            "segments": finishedFileNames,
            "date": ISO8601DateFormatter().string(from: Date()),
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload) {
            let url = BroadcastContainer.directory().appendingPathComponent("status.json")
            try? data.write(to: url, options: [.atomic])
        }
    }

    private func startSegment(with sampleBuffer: CMSampleBuffer) {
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
            assetWriter.startSession(atSourceTime: sampleBuffer.presentationTimeStamp)
            writer = assetWriter
            videoInput = input
            segmentStartTime = sampleBuffer.presentationTimeStamp
            NSLog("SegmentWriter: started \(name)")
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

    private static func isSyncSample(_ sampleBuffer: CMSampleBuffer) -> Bool {
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [NSDictionary]
        guard let dict = attachments?.first else { return true }
        // "NotSync" is the CMSampleBuffer attachment key present on non-keyframes.
        return !dict.allKeys.contains { ($0 as? String) == "NotSync" }
    }
}

class SampleHandler: RPBroadcastSampleHandler {

    private let segmentWriter = SegmentWriter()

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        segmentWriter.startNewBroadcast()
    }

    override func broadcastPaused() {
        // ReplayKit stops delivering samples while paused (Phase 3 adds
        // the app->extension pause command channel; nothing to flush here).
        segmentWriter.writeStatus(event: "broadcastPaused")
    }

    override func broadcastResumed() {
        segmentWriter.writeStatus(event: "broadcastResumed")
    }

    override func broadcastFinished() {
        segmentWriter.finishBroadcast()
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        switch sampleBufferType {
        case RPSampleBufferType.video:
            segmentWriter.appendVideoSample(sampleBuffer)
        case RPSampleBufferType.audioApp:
            // Audio tracks join with the Phase 4 encode pipeline (Phase 2A is video-only passthrough).
            break
        case RPSampleBufferType.audioMic:
            break
        @unknown default:
            break
        }
    }
}
