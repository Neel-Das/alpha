import SwiftUI
import SwiftData
import UIKit
import UserNotifications

@main
struct StrongSplitApp: App {
    init() {
        UNUserNotificationCenter.current().delegate = RestNotificationDelegate.shared

        // Nav titles are UIKit under the hood, so the monospaced font has to
        // be applied via appearance attributes. Only the fonts are overridden;
        // backgrounds are left to the system so iOS 26 nav bars render normally.
        let mono = [
            NSAttributedString.Key.font: UIFont.monospacedSystemFont(ofSize: 16, weight: .bold),
        ]
        let monoLarge = [
            NSAttributedString.Key.font: UIFont.monospacedSystemFont(ofSize: 30, weight: .bold),
        ]
        UINavigationBar.appearance().titleTextAttributes = mono
        UINavigationBar.appearance().largeTitleTextAttributes = monoLarge
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .fontDesign(.monospaced)
                .tint(Theme.accent)
        }
        .modelContainer(for: [
            WorkoutSession.self,
            ExerciseEntry.self,
            SetEntry.self,
            RoutineTemplate.self,
            TemplateExercise.self,
            GymLocation.self,
            BodyWeightEntry.self,
            MeasurementEntry.self,
            ExerciseDefinition.self,
        ])
    }
}
