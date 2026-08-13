import WidgetKit
import SwiftUI

/// Entry point for the widget extension. Currently hosts only the in-workout
/// Live Activity; home-screen widgets would be added here too.
@main
struct alphaWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
    }
}
