import Foundation
import ActivityKit

/// Starts / updates / ends the in-workout Live Activity. All updates are local
/// (no push token), which is what keeps this working on a free Apple team.
///
/// The app calls `sync(...)` from the active-workout view whenever the set
/// count or rest window changes; the controller diffs and pushes only when the
/// content actually changed, and starts the activity lazily on first sync.
final class LiveActivityController {
    static let shared = LiveActivityController()
    private init() {}

    private var activity: Activity<WorkoutActivityAttributes>?
    private var lastState: WorkoutActivityAttributes.ContentState?

    /// Push the current workout state to the Live Activity, starting it if
    /// needed. Safe to call every time the workout view re-renders.
    func sync(startDate: Date,
              completedSets: Int,
              totalSets: Int,
              restStart: Date?,
              restEnd: Date?,
              title: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        // Rest window is only meaningful while it's still in the future.
        let liveRestEnd = (restEnd.map { $0 > .now } == true) ? restEnd : nil
        let liveRestStart = liveRestEnd == nil ? nil : restStart

        let state = WorkoutActivityAttributes.ContentState(
            completedSets: completedSets,
            totalSets: totalSets,
            restStart: liveRestStart,
            restEnd: liveRestEnd,
            title: title
        )

        if let activity {
            guard state != lastState else { return }
            lastState = state
            Task {
                await activity.update(
                    ActivityContent(state: state, staleDate: nil)
                )
            }
            return
        }

        // First sync — start the activity.
        let attributes = WorkoutActivityAttributes(startDate: startDate)
        do {
            activity = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil
            )
            lastState = state
        } catch {
            // Non-fatal: the workout still works without the Live Activity.
            activity = nil
        }
    }

    /// End the Live Activity (workout finished or discarded).
    func end() {
        guard let activity else { return }
        let final = lastState
        self.activity = nil
        self.lastState = nil
        Task {
            let content = final.map { ActivityContent(state: $0, staleDate: nil) }
            await activity.end(content, dismissalPolicy: .immediate)
        }
    }
}
