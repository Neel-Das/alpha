import SwiftUI
import SwiftData

/// Location-first exercise builder, opened from inside a live workout: pick a
/// gym, then a base movement (e.g. Elbow Flexion), then add the exercises you do
/// most for it — shown with the same rich cards as the workout itself (1RM / PR
/// pills + your last sets). Picks are added live to the current session.
struct QuickStartSheet: View {
    @Bindable var session: WorkoutSession

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \GymLocation.order) private var gyms: [GymLocation]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }) private var history: [WorkoutSession]

    @State private var path: [Step] = []

    enum Step: Hashable { case movements, exercises(Movement) }

    private var frequency: [String: Int] {
        var f: [String: Int] = [:]
        for s in history {
            for name in Set(s.exercises.map(\.exerciseName)) { f[name, default: 0] += 1 }
        }
        return f
    }

    private func muscle(for name: String) -> MuscleGroup {
        definitions.first { $0.name == name }?.muscle ?? .other
    }

    var body: some View {
        NavigationStack(path: $path) {
            locationStep
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .movements: movementStep
                    case .exercises(let m): exerciseStep(m)
                    }
                }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
        .onAppear(perform: applyDebugStep)
    }

    // MARK: Step 1 — location

    private var locationStep: some View {
        List {
            Section {
                gymRow(label: "No gym", systemImage: "mappin.slash", gym: nil)
                ForEach(gyms) { gym in
                    gymRow(label: gym.label,
                           systemImage: gym.coordinate == nil ? "mappin" : "mappin.circle.fill",
                           gym: gym)
                }
            } header: {
                Text("WHERE ARE YOU TRAINING?")
            }
        }
        .terminalList()
        .navigationTitle("By Movement")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
        }
    }

    private func gymRow(label: String, systemImage: String, gym: GymLocation?) -> some View {
        let selected = session.gym?.persistentModelID == gym?.persistentModelID
        return Button {
            Haptics.select()
            session.gym = gym
            session.locationLabel = gym?.label
            session.latitude = gym?.latitude
            session.longitude = gym?.longitude
            path.append(.movements)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: systemImage).foregroundStyle(Theme.accent).frame(width: 22)
                Text(label).mono(15).foregroundStyle(Theme.text)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Theme.dim)
            }
        }
    }

    // MARK: Step 2 — movement

    private var movementStep: some View {
        List {
            ForEach(MovementRegion.allCases) { region in
                Section {
                    ForEach(Movement.inRegion(region)) { m in
                        Button {
                            Haptics.select()
                            path.append(.exercises(m))
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: m.symbol).font(.system(size: 16))
                                    .foregroundStyle(Theme.blueText).frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.title).mono(15, .semibold).foregroundStyle(Theme.text)
                                    Text(m.jointAction).mono(11).foregroundStyle(Theme.dim)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Theme.dim)
                            }
                        }
                    }
                } header: {
                    Text(region.rawValue.uppercased())
                }
            }
        }
        .terminalList()
        .navigationTitle(session.gym?.label ?? "No gym")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Step 3 — exercises, in-workout-style cards ranked by frequency

    private func exerciseStep(_ movement: Movement) -> some View {
        let freq = frequency
        let matches = definitions
            .filter { MovementMap.movement(forExercise: $0.name, muscle: $0.muscle) == movement }
            .sorted {
                let a = freq[$0.name] ?? 0, b = freq[$1.name] ?? 0
                return a == b ? $0.name < $1.name : a > b
            }
        return ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(matches, id: \.name) { def in
                    MovementExerciseCard(
                        name: def.name,
                        muscle: def.muscle,
                        prev: previousSets(for: def.name, gym: session.gym, context: context),
                        history: history,
                        gym: session.gym,
                        count: freq[def.name] ?? 0,
                        isAdded: session.exercises.contains { $0.exerciseName == def.name },
                        toggle: { toggle(def.name) }
                    )
                }
                if matches.isEmpty {
                    Text("No exercises for this movement yet.")
                        .mono(13).foregroundStyle(Theme.dim).padding(.top, 40)
                }
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle(movement.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func toggle(_ name: String) {
        if let existing = session.exercises.first(where: { $0.exerciseName == name }) {
            Haptics.tick()
            session.exercises.removeAll { $0.exerciseName == name }
            context.delete(existing)
        } else {
            Haptics.impact()
            let entry = ExerciseEntry(exerciseName: name, order: session.exercises.count)
            context.insert(entry)
            session.exercises.append(entry)
            let prev = previousSets(for: name, gym: session.gym, context: context)
            for i in 0..<max(1, prev.count) {
                let set = SetEntry(setNumber: i + 1)
                if let src = i < prev.count ? prev[i] : prev.last {
                    set.weight = src.weight; set.reps = src.reps; set.restSeconds = src.restSeconds
                }
                context.insert(set)
                entry.sets.append(set)
            }
        }
    }

    /// CLI: "--qs-step movements" | "--qs-step exercises:<rawValue>" deep-links a step.
    private func applyDebugStep() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--qs-step"), args.count > i + 1 else { return }
        let spec = args[i + 1]
        if spec == "movements" { path = [.movements] }
        else if spec.hasPrefix("exercises:"),
                let m = Movement(rawValue: String(spec.dropFirst("exercises:".count))) {
            path = [.movements, .exercises(m)]
        }
    }
}

/// A candidate exercise rendered like an in-workout block: name, muscle, 1RM/PR
/// pills, and your last sets — with an add/remove control.
private struct MovementExerciseCard: View {
    let name: String
    let muscle: MuscleGroup
    let prev: [SetEntry]
    let history: [WorkoutSession]
    let gym: GymLocation?
    let count: Int
    let isAdded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(name).mono(16, .bold).foregroundStyle(Theme.text)
                    if count > 0 {
                        Text("\(count)×").mono(11, .semibold).foregroundStyle(Theme.blueText)
                    }
                    Spacer()
                    Image(systemName: isAdded ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isAdded ? Theme.progress : Theme.blue)
                }
                Text(muscle.bodyPart.rawValue).mono(12).foregroundStyle(Theme.dim)
                OneRMPills(sessionSets: prev, exerciseName: name,
                           allSessions: history, gym: gym, requireCompleted: false)
                if prev.isEmpty {
                    Text("No history yet").mono(12).foregroundStyle(Theme.dim)
                } else {
                    ForEach(Array(prev.prefix(3).enumerated()), id: \.element.id) { i, set in
                        HStack {
                            Text("\(i + 1). \(fmtWeight(set.weight))lb x \(set.reps)")
                                .mono(13).foregroundStyle(Theme.text.opacity(0.85))
                            Spacer()
                            Text(fmtRest(set.restSeconds)).mono(12).foregroundStyle(Theme.dim)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(isAdded ? Theme.progress.opacity(0.10) : Theme.panel,
                        in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isAdded ? Theme.progress.opacity(0.5) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
