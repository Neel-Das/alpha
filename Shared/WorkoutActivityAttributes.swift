import Foundation
import ActivityKit

/// Shared contract between the app (which drives the Live Activity) and the
/// widget extension (which renders it). Compiled into BOTH targets.
///
/// `startDate` is fixed for the life of the workout (used for the elapsed
/// timer, which counts up natively). Everything that changes during the
/// workout lives in `ContentState`.
struct WorkoutActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        /// Completed vs. total sets — drives the same progress bar as in-app.
        var completedSets: Int
        var totalSets: Int
        /// Rest window. Both nil when not resting; when resting, the widget
        /// counts down natively between these two dates (no push needed).
        var restStart: Date?
        var restEnd: Date?
        /// Current exercise name (or a status line when done).
        var title: String

        var progress: Double {
            totalSets == 0 ? 0 : min(1, Double(completedSets) / Double(totalSets))
        }
        var percent: Int { Int((progress * 100).rounded()) }
    }

    /// Workout start — anchors the up-counting elapsed timer.
    var startDate: Date
}
