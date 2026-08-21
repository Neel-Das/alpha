import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            TrainHomeView()
                .tabItem { Label("TRAIN", systemImage: "figure.strengthtraining.traditional") }
                .tag(0)
            TemplatesView()
                .tabItem { Label("ROUTINES", systemImage: "list.bullet.rectangle") }
                .tag(1)
            HistoryView()
                .tabItem { Label("HISTORY", systemImage: "clock.arrow.circlepath") }
                .tag(2)
            StatsView()
                .tabItem { Label("STATS", systemImage: "chart.xyaxis.line") }
                .tag(3)
        }
        .onChange(of: selectedTab) { _, _ in Haptics.select() }
        .task {
            Haptics.prepare()
            seedExercisesIfNeeded()
            StrongsplitImport.seedIfNeeded(context: context)
            StrongsplitImport.reseedRoutinesIfOutdated(context: context)
            StrongsplitImport.reseedDataIfOutdated(context: context)
            DemoData.seedIfRequested(context: context)
            let args = CommandLine.arguments
            if args.contains("--open-session") || args.contains("--open-exercise") {
                selectedTab = 2
            }
            if args.contains("--routines-tab") || args.contains("--open-routine-preview") {
                selectedTab = 1
            }
            if !args.contains("--no-prompts") {
                await SoundEffects.requestAuthorization()
            }
            await HealthKitManager.shared.requestAuthorizationIfNeeded()
            await HealthKitManager.shared.importBodyMass(context: context)
        }
    }

    private func seedExercisesIfNeeded() {
        let count = (try? context.fetchCount(FetchDescriptor<ExerciseDefinition>())) ?? 0
        guard count == 0 else { return }
        for (name, muscle) in ExerciseCatalog.presets {
            context.insert(ExerciseDefinition(name: name, muscle: muscle, isCustom: false))
        }
    }
}
