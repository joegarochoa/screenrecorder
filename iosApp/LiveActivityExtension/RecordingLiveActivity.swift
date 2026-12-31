import ActivityKit
import SwiftUI
import WidgetKit

/// Live Activity UI: lock-screen/banner status card with a live
/// counting timer while recording, frozen elapsed while paused.
struct RecordingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 4) {
                Text(context.state.phase)
                    .font(.headline)
                if context.state.phase == "Recording" {
                    let start = Date(timeIntervalSince1970: context.state.updatedAtEpoch - context.state.elapsedAtUpdate)
                    Text(timerInterval: start...Date.distantFuture)
                        .font(.caption.monospacedDigit())
                } else {
                    Text("Elapsed \(Self.format(context.state.elapsedAtUpdate))")
                        .font(.caption.monospacedDigit())
                }
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.state.phase)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.phase == "Recording" {
                        let start = Date(timeIntervalSince1970: context.state.updatedAtEpoch - context.state.elapsedAtUpdate)
                        Text(timerInterval: start...Date.distantFuture)
                            .font(.caption.monospacedDigit())
                    } else {
                        Text(Self.format(context.state.elapsedAtUpdate))
                            .font(.caption.monospacedDigit())
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("ScreenRecorder")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Text(context.state.phase == "Recording" ? "● REC" : "❚❚")
                    .font(.caption2)
            } compactTrailing: {
                if context.state.phase == "Recording" {
                    let start = Date(timeIntervalSince1970: context.state.updatedAtEpoch - context.state.elapsedAtUpdate)
                    Text(timerInterval: start...Date.distantFuture)
                        .font(.caption2.monospacedDigit())
                } else {
                    Text(Self.format(context.state.elapsedAtUpdate))
                        .font(.caption2.monospacedDigit())
                }
            } minimal: {
                Text(context.state.phase == "Recording" ? "●" : "❚❚")
            }
            .keylineTint(context.state.phase == "Recording" ? .red : .orange)
        }
    }

    static func format(_ seconds: Double) -> String {
        let s = Int(seconds)
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
}

@main
struct RecordingLiveActivityBundle: WidgetBundle {
    @WidgetBundleBuilder
    var body: some Widget {
        RecordingLiveActivityWidget()
    }
}
