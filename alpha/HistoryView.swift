import SwiftUI
import SwiftData

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date, order: .reverse)
    private var sessions: [WorkoutSession]

    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if sessions.isEmpty {
                    Text("no workouts logged yet")
                        .mono(12)
                        .foregroundStyle(Theme.dim)
                }
                ForEach(sessions) { session in
                    NavigationLink(value: session) {
                        SessionRow(session: session)
                    }
                }
                .onDelete(perform: delete)
            }
            .terminalList()
            .navigationTitle("HISTORY")
            .navigationDestination(for: WorkoutSession.self) { session in
                SessionDetailView(session: session)
            }
            .navigationDestination(for: ExerciseNav.self) { nav in
                ExerciseSessionDetailView(session: nav.session, exercise: nav.exercise)
            }
            .task { debugAutoOpen() }
        }
    }

    /// CLI verification hook: "--open-session" pushes the latest session,
    /// "--open-exercise" additionally pushes its first exercise.
    private func debugAutoOpen() {
        let args = CommandLine.arguments
        guard args.contains("--open-session") || args.contains("--open-exercise") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            guard let latest = sessions.first else { return }
            path.append(latest)
            if args.contains("--open-exercise"), let first = latest.sortedExercises.first {
                path.append(ExerciseNav(session: latest, exercise: first))
            }
        }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            context.delete(sessions[index])
        }
    }
}

struct SessionRow: View {
    let session: WorkoutSession

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(session.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()).uppercased())
                .mono(11)
                .foregroundStyle(Theme.dim)
            Text(session.templateName ?? "WORKOUT")
                .mono(14, .semibold)
            Text(summary)
                .mono(11)
                .foregroundStyle(Theme.dim)
        }
        .padding(.vertical, 2)
    }

    private var summary: String {
        var parts = ["\(session.exercises.count) exercises"]
        parts.append("\(fmtWeight(session.totalVolume)) lb")
        if let duration = session.duration {
            parts.append(fmtDuration(duration))
        }
        return parts.joined(separator: " · ")
    }
}
