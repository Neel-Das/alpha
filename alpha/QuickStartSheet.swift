import SwiftUI
import SwiftData

/// Location-first quick start: pick a gym, then a base movement (e.g. Elbow
/// Flexion), then the exercises you do most for it — added live to a workout you
/// build on the fly, no pre-made routine required.
struct QuickStartSheet: View {
    /// Called with the assembled session when the user taps Start.
    var onStart: (WorkoutSession) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \GymLocation.order) private var gyms: [GymLocation]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }) private var history: [WorkoutSession]

    @State private var path: [Step] = []
    @State private var chosenGym: GymLocation?
    @State private var added: [String] = []          // exercise names, in pick order

    enum Step: Hashable { case movements, exercises(Movement) }

    /// How many past sessions included each exercise — the global "most
    /// frequent" signal used to rank the exercise list.
    private var frequency: [String: Int] {
        var f: [String: Int] = [:]
        for session in history {
            for name in Set(session.exercises.map(\.exerciseName)) {
                f[name, default: 0] += 1
            }
        }
        return f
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
        .safeAreaInset(edge: .bottom) { startBar }
        .onAppear(perform: applyDebugStep)
    }

    /// CLI verification: "--qs-step movements" or "--qs-step exercises:<rawValue>"
    /// (e.g. exercises:elbowFlexion) deep-links into the flow for screenshots.
    private func applyDebugStep() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--qs-step"), args.count > i + 1 else { return }
        let spec = args[i + 1]
        if spec == "movements" {
            path = [.movements]
        } else if spec.hasPrefix("exercises:"),
                  let m = Movement(rawValue: String(spec.dropFirst("exercises:".count))) {
            path = [.movements, .exercises(m)]
        }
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
        .navigationTitle("Quick Start")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Empty") {
                    Haptics.impact()
                    let s = WorkoutSession()
                    context.insert(s)
                    onStart(s)
                    dismiss()
                }
            }
        }
    }

    private func gymRow(label: String, systemImage: String, gym: GymLocation?) -> some View {
        Button {
            Haptics.select()
            chosenGym = gym
            path.append(.movements)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: systemImage).foregroundStyle(Theme.accent).frame(width: 22)
                Text(label).mono(15).foregroundStyle(Theme.text)
                Spacer()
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
                                Image(systemName: m.symbol)
                                    .font(.system(size: 16))
                                    .foregroundStyle(Theme.blueText)
                                    .frame(width: 26)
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
        .navigationTitle(chosenGym?.label ?? "No gym")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Step 3 — exercises, ranked by frequency

    private func exerciseStep(_ movement: Movement) -> some View {
        let freq = frequency
        let matches = definitions
            .filter { MovementMap.movement(forExercise: $0.name, muscle: $0.muscle) == movement }
            .sorted {
                let a = freq[$0.name] ?? 0, b = freq[$1.name] ?? 0
                return a == b ? $0.name < $1.name : a > b
            }
        return List {
            Section {
                ForEach(matches, id: \.name) { def in
                    exerciseRow(def.name, count: freq[def.name] ?? 0)
                }
                if matches.isEmpty {
                    Text("No exercises for this movement yet.").mono(13).foregroundStyle(Theme.dim)
                }
            } header: {
                Text("MOST FREQUENT FIRST")
            }
        }
        .terminalList()
        .navigationTitle(movement.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func exerciseRow(_ name: String, count: Int) -> some View {
        let isAdded = added.contains(name)
        return Button {
            Haptics.tick()
            if isAdded { added.removeAll { $0 == name } } else { added.append(name) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isAdded ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 20))
                    .foregroundStyle(isAdded ? Theme.progress : Theme.dim)
                Text(name).mono(15).foregroundStyle(Theme.text)
                Spacer()
                if count > 0 {
                    Text("\(count)×").mono(12, .semibold).foregroundStyle(Theme.blueText)
                }
            }
        }
    }

    // MARK: Start bar

    @ViewBuilder
    private var startBar: some View {
        if !added.isEmpty {
            Button {
                Haptics.impact()
                onStart(buildSession())
                dismiss()
            } label: {
                HStack {
                    Text("\(added.count) exercise\(added.count == 1 ? "" : "s")")
                        .mono(14, .semibold).foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    HStack(spacing: 8) {
                        Text("Start").mono(17, .bold)
                        Image(systemName: "play.fill").font(.system(size: 14, weight: .bold))
                    }
                    .foregroundStyle(.white)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
                .background(Theme.blue, in: RoundedRectangle(cornerRadius: 18))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
    }

    private func buildSession() -> WorkoutSession {
        let session = WorkoutSession()
        session.gym = chosenGym
        session.locationLabel = chosenGym?.label
        session.latitude = chosenGym?.latitude
        session.longitude = chosenGym?.longitude
        context.insert(session)
        for name in added {
            let entry = ExerciseEntry(exerciseName: name, order: session.exercises.count)
            context.insert(entry)
            session.exercises.append(entry)
            // Prefill from the most recent performance at this gym (global-aware
            // via the shared baseline), so loads carry over like a routine would.
            let prev = previousSets(for: name, gym: chosenGym, context: context)
            let count = max(1, prev.count)
            for i in 0..<count {
                let set = SetEntry(setNumber: i + 1)
                if let source = i < prev.count ? prev[i] : prev.last {
                    set.weight = source.weight
                    set.reps = source.reps
                    set.restSeconds = source.restSeconds
                }
                context.insert(set)
                entry.sets.append(set)
            }
        }
        return session
    }
}
