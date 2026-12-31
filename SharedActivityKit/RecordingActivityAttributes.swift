import ActivityKit
import Foundation

/// Live Activity attributes shared by the app target and the widget
/// extension (this file is compiled into both targets).
/// `updatedAtEpoch - elapsedAtUpdate` is the counting-start epoch the
/// widget uses for its live timer while phase == "Recording".
struct RecordingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: String // "Recording" or "Paused"
        var elapsedAtUpdate: Double
        var updatedAtEpoch: Double
    }
}
