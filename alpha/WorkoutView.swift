import SwiftUI
import SwiftData
import UIKit

/// Most recent completed performance of an exercise, used for "prev" hints and
/// prefilling weights when starting from a routine. Scoped to the given gym:
/// only sessions at that gym (plus untagged baseline sessions) are considered,
/// so weights hit at one gym don't prefill the same routine at another.
func previousSets(for exerciseName: String, gym: GymLocation?, context: ModelContext) -> [SetEntry] {
    var descriptor = FetchDescriptor<WorkoutSession>(
        predicate: #Predicate { $0.isCompleted },
        sortBy: [SortDescriptor(\.date, order: .reverse)]
    )
    descriptor.fetchLimit = 100
    let sessions = sessionsScoped((try? context.fetch(descriptor)) ?? [], toGym: gym)
    for session in sessions {
        if let entry = session.exercises.first(where: { $0.exerciseName == exerciseName }),
           !entry.sets.isEmpty {
            return entry.sortedSets
        }
    }
    return []
}

// MARK: - Active workout (replica of the original's live-workout flow)

struct ActiveWorkoutView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: WorkoutSession
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date)
    private var allSessions: [WorkoutSession]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]

    @State private var restEnd: Date?
    @State private var restTotal: TimeInterval = 90
    @State private var showExercisePicker = false
    @State private var showRoutinePicker = false
    @State private var showQuickStart = false
    @State private var confirmCancel = false
    @State private var confirmFinish = false
    @State private var showMuscleCards = true
    @State private var path = NavigationPath()

    var body: some View {
        VStack(spacing: 0) {
            WorkoutStatusHeader(
                session: session,
                restEnd: restEnd,
                onStartRest: { startRest(seconds: 90) },
                onAdjustRest: adjustRest,
                onSkipRest: { restEnd = nil; SoundEffects.cancelRestDone() },
                onToggleCards: { showMuscleCards.toggle() }
            )
            NavigationStack(path: $path) {
                content
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: Int.self) { index in
                        ActiveExerciseView(session: session, startIndex: index,
                                           onSetCompleted: { startRest(seconds: $0) })
                            .toolbar(.hidden, for: .navigationBar)
                    }
            }
        }
        .background(Theme.bg)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { now in
            if let end = restEnd, end <= now { restEnd = nil }
        }
        .sheet(isPresented: $showExercisePicker) {
            ExercisePickerSheet { addExercise(named: $0) }
        }
        .sheet(isPresented: $showRoutinePicker) {
            RoutinePickerSheet { apply(routine: $0) }
        }
        .sheet(isPresented: $showQuickStart) {
            QuickStartSheet(session: session)
        }
        .confirmationDialog("Discard this workout?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("DISCARD WORKOUT", role: .destructive) { cancel() }
        }
        .confirmationDialog("Finish workout?", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("FINISH WORKOUT") { finish() }
        }
        .task { debugOpen() }
        .onAppear { syncLiveActivity() }
        .onChange(of: liveSignature) { _, _ in syncLiveActivity() }
        .onDisappear { LiveActivityController.shared.end(); SoundEffects.cancelRestDone() }
    }

    // MARK: Live Activity (in-workout Lock Screen / Dynamic Island)

    private var completedSets: Int { session.exercises.flatMap(\.sets).filter(\.completed).count }
    private var totalSets: Int { session.exercises.flatMap(\.sets).count }

    /// Routine name being trained (e.g. "Push", "Pull", "Lower"); a generic
    /// label for a freeform workout that wasn't started from a routine.
    private var currentTitle: String {
        session.templateName ?? "Workout"
    }

    /// Anything that should trigger a Live Activity update, as one comparable value.
    private var liveSignature: String {
        "\(completedSets)|\(totalSets)|\(restEnd?.timeIntervalSince1970 ?? 0)|\(currentTitle)"
    }

    private func syncLiveActivity() {
        LiveActivityController.shared.sync(
            startDate: session.date,
            completedSets: completedSets,
            totalSets: totalSets,
            restStart: restEnd?.addingTimeInterval(-restTotal),
            restEnd: restEnd,
            title: currentTitle
        )
    }

    private var content: some View {
        Group {
            if session.exercises.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if showMuscleCards {
                            MusclePartCards(session: session, definitions: definitions)
                        }
                        TextField("Add a note...", text: $session.notes, axis: .vertical)
                            .mono(13)
                        ForEach(Array(session.sortedExercises.enumerated()), id: \.element.id) { index, exercise in
                            NavigationLink(value: index) {
                                ActiveExerciseBlock(
                                    index: index,
                                    exercise: exercise,
                                    muscle: muscleFor(exercise.exerciseName),
                                    allSessions: allSessions,
                                    gym: session.gym
                                )
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) {
                                    deleteExercise(exercise)
                                } label: {
                                    Label("Remove exercise", systemImage: "trash")
                                }
                            }
                        }
                        Spacer(minLength: 100)
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .background(Theme.bg)
        .overlay(alignment: .bottomLeading) { listControls }
        .overlay(alignment: .bottomTrailing) { finishButton }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer().frame(height: 30)
            Text("No exercises selected").mono(15, .bold)
            Button {
                showExercisePicker = true
            } label: {
                Text("Add an exercise to begin").mono(13).foregroundStyle(Theme.dim)
            }
            Text("Or").mono(13).foregroundStyle(Theme.dim).padding(.vertical, 8)
            Button {
                showRoutinePicker = true
            } label: {
                Text("Select a routine").mono(13).foregroundStyle(Theme.text)
            }
            Text("Or").mono(13).foregroundStyle(Theme.dim).padding(.vertical, 8)
            Button {
                Haptics.open()
                showQuickStart = true
            } label: {
                Text("Pick by location & movement").mono(13).foregroundStyle(Theme.text)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var listControls: some View {
        HStack(spacing: 2) {
            Menu {
                Button {
                    showRoutinePicker = true
                } label: {
                    Label("Select routine", systemImage: "list.bullet.rectangle")
                }
                Button {
                    showQuickStart = true
                } label: {
                    Label("Pick by movement", systemImage: "figure.strengthtraining.traditional")
                }
                Button(role: .destructive) {
                    Haptics.warning()
                    confirmCancel = true
                } label: {
                    Label("Discard workout", systemImage: "trash")
                }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 44, height: 44)
            }
            Button {
                Haptics.open()
                showExercisePicker = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 44, height: 44)
            }
        }
        .padding(4)
        .background(Theme.panel, in: Capsule())
        .padding(.leading, 16)
        .padding(.bottom, 10)
    }

    private var finishButton: some View {
        Button {
            Haptics.impact()
            confirmFinish = true
        } label: {
            Image(systemName: "checkmark")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(Theme.blue, in: Circle())
        }
        .padding(.trailing, 16)
        .padding(.bottom, 10)
    }

    // MARK: Actions

    private func muscleFor(_ name: String) -> MuscleGroup {
        definitions.first { $0.name == name }?.muscle ?? .other
    }

    private func addExercise(named name: String) {
        let entry = ExerciseEntry(exerciseName: name, order: session.exercises.count)
        context.insert(entry)
        session.exercises.append(entry)
        let prev = previousSets(for: name, gym: session.gym, context: context)
        let set = SetEntry(setNumber: 1)
        if let first = prev.first {
            set.weight = first.weight
            set.reps = first.reps
            set.restSeconds = first.restSeconds
        }
        context.insert(set)
        entry.sets.append(set)
    }

    private func apply(routine: RoutineTemplate) {
        if session.templateName == nil { session.templateName = routine.name }
        for templateExercise in routine.sortedExercises {
            let entry = ExerciseEntry(exerciseName: templateExercise.exerciseName, order: session.exercises.count)
            context.insert(entry)
            session.exercises.append(entry)
            let prev = previousSets(for: templateExercise.exerciseName, gym: session.gym, context: context)
            for i in 0..<max(1, templateExercise.targetSets) {
                let set = SetEntry(setNumber: i + 1)
                set.reps = templateExercise.targetReps
                if let source = i < prev.count ? prev[i] : prev.last {
                    set.weight = source.weight
                    set.restSeconds = source.restSeconds
                }
                context.insert(set)
                entry.sets.append(set)
            }
        }
    }

    private func deleteExercise(_ exercise: ExerciseEntry) {
        session.exercises.removeAll { $0 === exercise }
        context.delete(exercise)
        for (i, remaining) in session.sortedExercises.enumerated() {
            remaining.order = i
        }
    }

    private func startRest(seconds: Int) {
        restTotal = TimeInterval(max(15, seconds))
        let end = Date().addingTimeInterval(restTotal)
        restEnd = end
        SoundEffects.scheduleRestDone(at: end)
    }

    private func adjustRest(_ delta: TimeInterval) {
        guard let end = restEnd else { return }
        let newEnd = end.addingTimeInterval(delta)
        restEnd = newEnd
        restTotal = max(1, restTotal + delta)
        SoundEffects.scheduleRestDone(at: newEnd)
    }

    private func finish() {
        for exercise in session.exercises {
            for set in exercise.sets where set.weight == 0 && set.reps == 0 {
                exercise.sets.removeAll { $0 === set }
                context.delete(set)
            }
            for (i, set) in exercise.sortedSets.enumerated() {
                set.setNumber = i + 1
            }
        }
        for exercise in session.exercises where exercise.sets.isEmpty {
            session.exercises.removeAll { $0 === exercise }
            context.delete(exercise)
        }
        session.isCompleted = true
        session.endDate = .now
        HealthKitManager.shared.saveWorkout(start: session.date, end: .now)
        LiveActivityController.shared.end()
        SoundEffects.cancelRestDone()
        Haptics.success()
        dismiss()
    }

    private func cancel() {
        context.delete(session)
        LiveActivityController.shared.end()
        SoundEffects.cancelRestDone()
        Haptics.impact()
        dismiss()
    }

    /// CLI verification: "--start-exercise" pushes the first exercise page,
    /// "--open-routine-picker" presents the routine sheet.
    private func debugOpen() {
        let args = CommandLine.arguments
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if args.contains("--start-exercise"), !session.exercises.isEmpty {
                path.append(0)
            } else if args.contains("--open-routine-picker") {
                showRoutinePicker = true
            }
        }
    }
}

// MARK: - Status header (elapsed / rest / % • BPM • KCAL + progress bar)

struct WorkoutStatusHeader: View {
    let session: WorkoutSession
    let restEnd: Date?
    var onStartRest: () -> Void
    var onAdjustRest: (TimeInterval) -> Void
    var onSkipRest: () -> Void
    var onToggleCards: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let allSets = session.exercises.flatMap { $0.sets }
            let done = allSets.filter { $0.completed }.count
            let pct = allSets.isEmpty ? 0 : Int((Double(done) / Double(allSets.count) * 100).rounded())
            let restRemaining = restEnd.map { max(0, $0.timeIntervalSince(timeline.date)) } ?? 0
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ELAPSED: \(fmtClockLong(timeline.date.timeIntervalSince(session.date)))")
                            .foregroundStyle(Theme.text)
                        Text("REST:    \(fmtClockLong(restRemaining))")
                            .foregroundStyle(restRemaining > 0 ? Theme.accent : Theme.text)
                        Text("\(pct)% • 0 BPM • 0 KCAL")
                            .foregroundStyle(Theme.dim)
                    }
                    .mono(12, .semibold)
                    Spacer()
                    Menu {
                        Button("Start 1m 30s rest") { Haptics.impact(); onStartRest() }
                        Button("+15s") { Haptics.tick(); onAdjustRest(15) }
                        Button("-15s") { Haptics.tick(); onAdjustRest(-15) }
                        Button("Skip rest") { Haptics.select(); onSkipRest() }
                    } label: {
                        Image(systemName: "clock")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .frame(width: 38, height: 38)
                            .background(Theme.panel, in: Circle())
                    }
                    Button(action: onToggleCards) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .frame(width: 54, height: 38)
                            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 19))
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.blue.opacity(0.22))
                        Capsule()
                            .fill(Theme.blue)
                            .frame(width: max(26, geo.size.width * CGFloat(pct) / 100))
                            // Fill glides to the new percentage as sets complete.
                            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: pct)
                        Text("\(pct)")
                            .mono(10, .bold)
                            .foregroundStyle(.white)
                            .padding(.leading, 8)
                    }
                }
                .frame(height: 14)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 10)
        }
    }
}

// MARK: - Muscle part cards (horizontal scroll)

struct MusclePartCards: View {
    let session: WorkoutSession
    let definitions: [ExerciseDefinition]

    private struct Stat: Identifiable {
        var id: String { part.rawValue }
        let part: BodyPart
        let sets: Int
        let musclesHit: Int
    }

    private var stats: [Stat] {
        var lookup: [String: MuscleGroup] = [:]
        for definition in definitions { lookup[definition.name] = definition.muscle }
        var sets: [BodyPart: Int] = [:]
        var muscles: [BodyPart: Set<MuscleGroup>] = [:]
        for exercise in session.exercises {
            let muscle = lookup[exercise.exerciseName] ?? .other
            sets[muscle.bodyPart, default: 0] += exercise.sets.count
            muscles[muscle.bodyPart, default: []].insert(muscle)
        }
        return sets.map { part, count in
            Stat(part: part, sets: count, musclesHit: muscles[part]?.count ?? 0)
        }
        .sorted { $0.sets > $1.sets }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(stats) { stat in
                    HStack(spacing: 12) {
                        Image(systemName: stat.part.symbol)
                            .font(.system(size: 26))
                            .foregroundStyle(Theme.text.opacity(0.85))
                            .frame(width: 52, height: 52)
                            .background(Theme.panel2.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stat.part.rawValue).mono(14, .semibold)
                            Text("\(stat.sets) sets").mono(11).foregroundStyle(Theme.dim)
                            Text("\(stat.musclesHit)/\(stat.part.muscleCount) muscles")
                                .mono(11)
                                .foregroundStyle(Theme.dim)
                        }
                    }
                    .padding(10)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }
}

// MARK: - Exercise block in the live workout list

struct ActiveExerciseBlock: View {
    let index: Int
    let exercise: ExerciseEntry
    let muscle: MuscleGroup
    let allSessions: [WorkoutSession]
    var gym: GymLocation? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(index + 1).  \(exercise.exerciseName)").mono(16, .bold)
            Text(muscle.bodyPart.rawValue)
                .mono(12)
                .foregroundStyle(Theme.dim)
            OneRMPills(sessionSets: exercise.sets, exerciseName: exercise.exerciseName,
                       allSessions: allSessions, gym: gym, requireCompleted: false)
            VStack(spacing: 6) {
                ForEach(Array(exercise.sortedSets.enumerated()), id: \.element.id) { setIndex, set in
                    HStack {
                        Text("\(setIndex + 1). \(fmtWeight(set.weight))lb x \(set.reps)")
                            .mono(13)
                        if let marker = set.type.marker {
                            Text(marker).mono(11, .bold).foregroundStyle(Theme.warn)
                        }
                        Spacer()
                        Text(fmtRest(set.restSeconds))
                            .mono(12)
                            .foregroundStyle(Theme.dim)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        set.completed ? Theme.progress.opacity(0.12) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }
}

// MARK: - In-workout exercise page (chart + editable sets + pager)

struct ActiveExerciseView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: WorkoutSession
    var onSetCompleted: (Int) -> Void
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date)
    private var allSessions: [WorkoutSession]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]

    @State private var index: Int
    @State private var pickerTarget: PickerTarget?

    struct PickerTarget: Identifiable {
        let id = UUID()
        let set: SetEntry
        let field: SetPickerSheet.Field
    }

    init(session: WorkoutSession, startIndex: Int, onSetCompleted: @escaping (Int) -> Void) {
        self._session = Bindable(wrappedValue: session)
        self._index = State(initialValue: startIndex)
        self.onSetCompleted = onSetCompleted
    }

    private var exercises: [ExerciseEntry] { session.sortedExercises }
    private var exercise: ExerciseEntry? {
        exercises.indices.contains(index) ? exercises[index] : nil
    }

    private var muscle: MuscleGroup {
        guard let exercise else { return .other }
        return definitions.first { $0.name == exercise.exerciseName }?.muscle ?? .other
    }

    var body: some View {
        ScrollView {
            if let exercise {
                VStack(alignment: .leading, spacing: 16) {
                    ExerciseCardHeader(name: exercise.exerciseName, muscle: muscle)
                    ExerciseChartSection(exerciseName: exercise.exerciseName,
                                         allSessions: sessionsScoped(allSessions, toGym: session.gym))
                        .id(exercise.exerciseName)
                    OneRMPills(sessionSets: exercise.sets, exerciseName: exercise.exerciseName,
                               allSessions: allSessions, gym: session.gym, requireCompleted: false)
                    setTable(exercise)
                    TextField("Add a note...", text: Binding(
                        get: { exercise.notes },
                        set: { exercise.notes = $0 }
                    ), axis: .vertical)
                    .mono(13)
                    Spacer(minLength: 100)
                }
                .padding(16)
            }
        }
        .background(Theme.bg)
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .bottom) { pagerBar }
        .sheet(item: $pickerTarget) { target in
            SetPickerSheet(
                set: target.set,
                setIndex: (exercise?.sortedSets.firstIndex { $0 === target.set }) ?? 0,
                exercise: exercise,
                prev: prevFor(setOf: target.set),
                startField: target.field,
                onCompleted: { rest in onSetCompleted(rest) }
            )
        }
        .task { debugPicker() }
    }

    private func setTable(_ exercise: ExerciseEntry) -> some View {
        VStack(spacing: 10) {
            HStack {
                Text("#").frame(width: 24, alignment: .leading)
                Text("WEIGHT").frame(maxWidth: .infinity, alignment: .leading)
                Text("REPS").frame(maxWidth: .infinity, alignment: .leading)
                Text("REST").frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark").frame(width: 30)
            }
            .mono(10, .semibold)
            .foregroundStyle(Theme.dim)
            ForEach(Array(exercise.sortedSets.enumerated()), id: \.element.id) { setIndex, set in
                setRow(exercise: exercise, setIndex: setIndex, set: set)
            }
            Button {
                Haptics.tick()
                addSet(to: exercise)
            } label: {
                Text("+ ADD SET")
                    .mono(12, .semibold)
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private func setRow(exercise: ExerciseEntry, setIndex: Int, set: SetEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("\(set.type.marker ?? "\(setIndex + 1)")")
                    .mono(13, .semibold)
                    .foregroundStyle(set.type == .normal ? Theme.text : Theme.warn)
                    .frame(width: 24, alignment: .leading)
                valueBox("\(fmtWeight(set.weight))lb") {
                    pickerTarget = PickerTarget(set: set, field: .weight)
                }
                valueBox("\(set.reps)") {
                    pickerTarget = PickerTarget(set: set, field: .reps)
                }
                valueBox(fmtRest(set.restSeconds)) {
                    pickerTarget = PickerTarget(set: set, field: .rest)
                }
                Button {
                    // Feedback motion: the state change animates so the box
                    // fill, row tint and checkmark confirm the tap together.
                    withAnimation(.snappy(duration: 0.22)) { set.completed.toggle() }
                    if set.completed {
                        onSetCompleted(set.restSeconds)
                        fireCompletionHaptic(for: set)
                    } else {
                        Haptics.tick()
                    }
                } label: {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(set.completed ? Theme.progress : Theme.dim, lineWidth: 1.5)
                        .background(
                            set.completed
                                ? RoundedRectangle(cornerRadius: 6).fill(Theme.progress.opacity(0.25))
                                : nil
                        )
                        .overlay {
                            if set.completed {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(Theme.progress)
                                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                            }
                        }
                        .frame(width: 26, height: 26)
                }
                .frame(width: 30)
            }
            if let prev = prevFor(setIndex: setIndex) {
                Text("↩ \(fmtWeight(prev.weight))lb, \(prev.reps) reps, \(fmtRest(prev.restSeconds)) rest")
                    .mono(11)
                    .foregroundStyle(Theme.dim)
                    .padding(.leading, 32)
            }
        }
        .padding(6)
        .background(
            set.completed ? Theme.progress.opacity(0.10) : Color.clear,
            in: RoundedRectangle(cornerRadius: 10)
        )
        .contextMenu {
            Button(role: .destructive) {
                deleteSet(set, from: exercise)
            } label: {
                Label("Delete set", systemImage: "trash")
            }
        }
    }

    /// Rewards a completed set: a full PR celebration if it beats the
    /// all-time best e1RM for this exercise, otherwise a firm confirming tap.
    private func fireCompletionHaptic(for set: SetEntry) {
        guard let exercise, set.countsForStats else { Haptics.impact(); return }
        // Best e1RM among every OTHER counting set of this exercise — scoped to
        // this gym (plus untagged baseline) so a PR at one gym doesn't suppress
        // the celebration at another.
        let others = sessionsScoped(allSessions, toGym: session.gym).flatMap { $0.exercises }
            .filter { $0.exerciseName == exercise.exerciseName }
            .flatMap { $0.sets }
            .filter { $0.countsForStats && $0 !== set }
            .map { $0.estimated1RM }
        if let best = others.max(), set.estimated1RM > best {
            Haptics.personalRecord()
        } else {
            Haptics.impact()
        }
    }

    private func valueBox(_ text: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.open()
            action()
        } label: {
            Text(text)
                .mono(13, .semibold)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.panel2.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private var pagerBar: some View {
        HStack(spacing: 14) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 46, height: 46)
                    .background(Theme.panel2, in: Circle())
            }
            HStack(spacing: 10) {
                Button {
                    if index > 0 { Haptics.select(); index -= 1 }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(index > 0 ? Theme.text : Theme.dim)
                        .frame(width: 38, height: 38)
                }
                Text("\(index + 1)/\(exercises.count)")
                    .mono(13, .semibold)
                Button {
                    if index < exercises.count - 1 { Haptics.select(); index += 1 }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(index < exercises.count - 1 ? Theme.text : Theme.dim)
                        .frame(width: 38, height: 38)
                }
            }
            .padding(.horizontal, 8)
            .background(Color.black.opacity(0.92), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.panel2, lineWidth: 1))
            .frame(height: 54)
            if let exercise {
                ShareLink(item: "\(exercise.exerciseName): \(exercise.sortedSets.map { "\(fmtWeight($0.weight))x\($0.reps)" }.joined(separator: ", "))") {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 46, height: 46)
                        .background(Theme.panel2, in: Circle())
                }
            }
        }
        .padding(.bottom, 8)
    }

    private func addSet(to exercise: ExerciseEntry) {
        let set = SetEntry(setNumber: exercise.sets.count + 1)
        if let last = exercise.sortedSets.last {
            set.weight = last.weight
            set.reps = last.reps
            set.restSeconds = last.restSeconds
        }
        context.insert(set)
        exercise.sets.append(set)
    }

    private func deleteSet(_ set: SetEntry, from exercise: ExerciseEntry) {
        exercise.sets.removeAll { $0 === set }
        context.delete(set)
        for (i, remaining) in exercise.sortedSets.enumerated() {
            remaining.setNumber = i + 1
        }
    }

    private func prevFor(setIndex: Int) -> SetEntry? {
        guard let exercise else { return nil }
        let prev = previousSets(for: exercise.exerciseName, gym: session.gym, context: context)
        if prev.indices.contains(setIndex) { return prev[setIndex] }
        return prev.last
    }

    private func prevFor(setOf set: SetEntry) -> SetEntry? {
        guard let exercise,
              let setIndex = exercise.sortedSets.firstIndex(where: { $0 === set }) else { return nil }
        return prevFor(setIndex: setIndex)
    }

    /// CLI verification: "--open-picker" opens the weight wheel on set 1.
    private func debugPicker() {
        guard CommandLine.arguments.contains("--open-picker") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if let first = exercise?.sortedSets.first {
                pickerTarget = PickerTarget(set: first, field: .weight)
            }
        }
    }
}

// MARK: - Wheel/ruler value picker sheet

struct SetPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var set: SetEntry
    let setIndex: Int
    let exercise: ExerciseEntry?
    let prev: SetEntry?
    var onCompleted: (Int) -> Void

    @State private var field: Field

    enum Field: String {
        case weight = "WEIGHT", reps = "REPS", rest = "REST"
    }

    init(set: SetEntry, setIndex: Int, exercise: ExerciseEntry?, prev: SetEntry?,
         startField: Field, onCompleted: @escaping (Int) -> Void) {
        self._set = Bindable(wrappedValue: set)
        self.setIndex = setIndex
        self.exercise = exercise
        self.prev = prev
        self._field = State(initialValue: startField)
        self.onCompleted = onCompleted
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                Text("#\(setIndex + 1)")
                    .mono(12, .bold)
                    .foregroundStyle(Theme.dim)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Theme.panel2, in: Capsule())
                Text(field.rawValue)
                    .mono(12, .bold)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.white, in: Capsule())
                Spacer()
                Button {
                    applyToAllSets()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .semibold))
                        Text("All").mono(12, .semibold)
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.panel2, in: Capsule())
                }
            }
            if field == .weight {
                RulerSlider(
                    value: fractionBinding,
                    step: 0.25,
                    majorEvery: 1,
                    pxPerTick: 42,
                    range: 0...0.75,
                    labelFormat: { String(format: ".%02d", Int(($0 * 100).rounded())) }
                )
                .frame(height: 46)
            }
            HStack {
                VStack(spacing: 10) {
                    adjustButton(bigAdjust.label(negative: true)) { adjust(-bigAdjust.value) }
                    adjustButton(smallAdjust.label(negative: true)) { adjust(-smallAdjust.value) }
                }
                Spacer()
                bigValue
                Spacer()
                VStack(spacing: 10) {
                    adjustButton(bigAdjust.label(negative: false)) { adjust(bigAdjust.value) }
                    adjustButton(smallAdjust.label(negative: false)) { adjust(smallAdjust.value) }
                }
            }
            RulerSlider(
                value: mainBinding,
                step: mainStep,
                majorEvery: mainMajorEvery,
                pxPerTick: 12,
                range: 0...100000,
                labelFormat: mainLabelFormat
            )
            .frame(height: 62)
            HStack(spacing: 8) {
                fieldPill(.weight, "\(fmtWeight(set.weight))lb")
                fieldPill(.reps, "\(set.reps) reps")
                fieldPill(.rest, fmtRest(set.restSeconds))
                Spacer()
                Button {
                    set.completed = true
                    // PR if it beats the last recorded performance of this set.
                    if let prev, set.countsForStats, set.estimated1RM > prev.estimated1RM {
                        Haptics.personalRecord()
                    } else {
                        Haptics.impact()
                    }
                    dismiss()
                    onCompleted(set.restSeconds)
                } label: {
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(set.completed ? Theme.progress : Theme.dim, lineWidth: 1.5)
                        .overlay {
                            if set.completed {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(Theme.progress)
                            }
                        }
                        .frame(width: 30, height: 30)
                }
            }
            Rectangle().fill(Theme.panel2).frame(height: 1)
            HStack(alignment: .top) {
                Menu {
                    ForEach(SetType.allCases, id: \.self) { type in
                        Button(modifierName(type)) { Haptics.select(); set.type = type }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MODIFIERS").mono(10, .semibold).foregroundStyle(Theme.dim)
                        Text(modifierName(set.type)).mono(13).foregroundStyle(Theme.text)
                    }
                }
                Spacer()
                if let prev {
                    Button {
                        set.weight = prev.weight
                        set.reps = prev.reps
                        set.restSeconds = prev.restSeconds
                    } label: {
                        VStack(alignment: .trailing, spacing: 4) {
                            HStack(spacing: 4) {
                                Text("PREVIOUS").mono(10, .semibold).foregroundStyle(Theme.dim)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Theme.dim)
                            }
                            Text("↩ \(fmtWeight(prev.weight))lb, \(prev.reps) reps")
                                .mono(12)
                                .foregroundStyle(Theme.dim)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(Color(white: 0.05))
        .presentationDetents([.height(500)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
    }

    // MARK: Field plumbing

    private struct Adjust {
        let value: Double
        func label(negative: Bool) -> String {
            let v = fmtWeight(value)
            return negative ? "-\(v)" : "+\(v)"
        }
    }

    private var bigAdjust: Adjust {
        switch field {
        case .weight: return Adjust(value: 10)
        case .reps: return Adjust(value: 5)
        case .rest: return Adjust(value: 30)
        }
    }

    private var smallAdjust: Adjust {
        switch field {
        case .weight: return Adjust(value: 5)
        case .reps: return Adjust(value: 1)
        case .rest: return Adjust(value: 15)
        }
    }

    private var mainStep: Double {
        switch field {
        case .weight: return 1
        case .reps: return 1
        case .rest: return 5
        }
    }

    private var mainMajorEvery: Int {
        switch field {
        case .weight: return 5
        case .reps: return 5
        case .rest: return 6
        }
    }

    private var mainLabelFormat: (Double) -> String {
        switch field {
        case .weight, .reps: return { fmtWeight($0) }
        case .rest: return { fmtRest(Int($0)) }
        }
    }

    private var mainBinding: Binding<Double> {
        switch field {
        case .weight:
            return Binding(
                get: { set.weight.rounded(.down) },
                set: { set.weight = max(0, $0) + fractionPart }
            )
        case .reps:
            return Binding(
                get: { Double(set.reps) },
                set: { set.reps = max(0, Int($0)) }
            )
        case .rest:
            return Binding(
                get: { Double(set.restSeconds) },
                set: { set.restSeconds = max(0, Int($0)) }
            )
        }
    }

    private var fractionPart: Double {
        return set.weight - set.weight.rounded(.down)
    }

    private var fractionBinding: Binding<Double> {
        Binding(
            get: { fractionPart },
            set: { set.weight = set.weight.rounded(.down) + $0 }
        )
    }

    private var bigValue: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            switch field {
            case .weight:
                Text(fmtWeight(set.weight)).mono(44, .bold)
                Text("lb").mono(20).foregroundStyle(Theme.dim)
            case .reps:
                Text("\(set.reps)").mono(44, .bold)
                Text("reps").mono(20).foregroundStyle(Theme.dim)
            case .rest:
                Text(fmtRest(set.restSeconds)).mono(38, .bold)
            }
        }
    }

    private func adjustButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .mono(13, .semibold)
                .foregroundStyle(Theme.dim)
                .frame(width: 52, height: 34)
                .background(Theme.panel2.opacity(0.5), in: Capsule())
        }
    }

    private func adjust(_ delta: Double) {
        Haptics.tick()
        switch field {
        case .weight: set.weight = max(0, set.weight + delta)
        case .reps: set.reps = max(0, set.reps + Int(delta))
        case .rest: set.restSeconds = max(0, set.restSeconds + Int(delta))
        }
    }

    private func applyToAllSets() {
        guard let exercise else { return }
        Haptics.impact()
        for other in exercise.sets {
            switch field {
            case .weight: other.weight = set.weight
            case .reps: other.reps = set.reps
            case .rest: other.restSeconds = set.restSeconds
            }
        }
    }

    private func fieldPill(_ target: Field, _ label: String) -> some View {
        Button {
            Haptics.select()
            field = target
        } label: {
            Text(label)
                .mono(12, .semibold)
                .foregroundStyle(field == target ? .black : Theme.dim)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(field == target ? Color.white : Theme.panel2, in: Capsule())
        }
    }

    private func modifierName(_ type: SetType) -> String {
        switch type {
        case .normal: return "None set"
        case .warmup: return "Warmup"
        case .drop: return "Drop set"
        case .failure: return "Failure"
        }
    }
}

// MARK: - Draggable ruler

struct RulerSlider: View {
    @Binding var value: Double
    var step: Double
    var majorEvery: Int
    var pxPerTick: CGFloat = 12
    var range: ClosedRange<Double> = 0...100000
    var labelFormat: (Double) -> String = { fmtWeight($0) }

    @State private var dragBase: Double?

    var body: some View {
        GeometryReader { geo in
            let center = geo.size.width / 2
            Canvas { ctx, size in
                let ticksVisible = Int(center / pxPerTick) + 2
                let snapped = (value / step).rounded() * step
                let offsetPx = CGFloat((value - snapped) / step) * pxPerTick
                for i in (-ticksVisible)...ticksVisible {
                    let tickValue = snapped + Double(i) * step
                    guard tickValue >= range.lowerBound - 0.0001,
                          tickValue <= range.upperBound + 0.0001 else { continue }
                    let x = center + CGFloat(i) * pxPerTick - offsetPx
                    let tickIndex = Int((tickValue / step).rounded())
                    let isMajor = majorEvery <= 1 || tickIndex % majorEvery == 0
                    let height: CGFloat = isMajor ? 16 : 9
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: 8))
                    path.addLine(to: CGPoint(x: x, y: 8 + height))
                    ctx.stroke(path, with: .color(Color(white: 0.42)), lineWidth: 1.5)
                    if isMajor {
                        ctx.draw(
                            Text(labelFormat(tickValue))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(Color(white: 0.5)),
                            at: CGPoint(x: x, y: size.height - 8)
                        )
                    }
                }
                var indicator = Path()
                indicator.move(to: CGPoint(x: center, y: 2))
                indicator.addLine(to: CGPoint(x: center, y: 30))
                ctx.stroke(indicator, with: .color(Theme.blue), lineWidth: 4)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { gesture in
                    if dragBase == nil {
                        dragBase = value
                        Haptics.prepare()
                    }
                    let raw = (dragBase ?? value) - Double(gesture.translation.width / pxPerTick) * step
                    let snapped = min(max((raw / step).rounded() * step,
                                          range.lowerBound), range.upperBound)
                    // Tick each time the wheel lands on a new notch.
                    if snapped != value { Haptics.tick() }
                    value = snapped
                }
                .onEnded { _ in dragBase = nil }
        )
    }
}

// MARK: - Routine picker sheet

struct RoutinePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \RoutineTemplate.order) private var templates: [RoutineTemplate]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]
    @State private var search = ""
    @State private var filter: BodyPart?
    @State private var alphabetical = true
    var onPick: (RoutineTemplate) -> Void

    private var muscleLookup: [String: MuscleGroup] {
        var lookup: [String: MuscleGroup] = [:]
        for definition in definitions { lookup[definition.name] = definition.muscle }
        return lookup
    }

    private func parts(of template: RoutineTemplate) -> [BodyPart] {
        let lookup = muscleLookup
        var seen: [BodyPart] = []
        for exercise in template.sortedExercises {
            let part = (lookup[exercise.exerciseName] ?? .other).bodyPart
            if !seen.contains(part) { seen.append(part) }
        }
        return seen
    }

    private var filtered: [RoutineTemplate] {
        var result = templates
        if alphabetical {
            result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        if let filter {
            result = result.filter { parts(of: $0).contains(filter) }
        }
        if !search.isEmpty {
            result = result.filter { $0.name.localizedCaseInsensitiveContains(search) }
        }
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Routines").mono(22, .bold)
                    Text("\(templates.count) items").mono(12).foregroundStyle(Theme.dim)
                }
                Spacer()
                Button {
                    alphabetical.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                        Text(alphabetical ? "Alphabetical" : "Custom").mono(12, .semibold)
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.panel2, in: Capsule())
                }
            }
            .padding(16)
            ScrollView {
                VStack(spacing: 12) {
                    if filtered.isEmpty {
                        Text("no matching routines")
                            .mono(12)
                            .foregroundStyle(Theme.dim)
                            .padding(.top, 30)
                    }
                    ForEach(filtered) { template in
                        Button {
                            Haptics.select()
                            onPick(template)
                            dismiss()
                        } label: {
                            routineCard(template)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip("All", part: nil)
                    ForEach(BodyPart.allCases.filter { $0 != .other }) { part in
                        filterChip(part.rawValue, part: part)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 10)
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 46, height: 46)
                        .background(Theme.panel2, in: Circle())
                }
                TextField("Search or create", text: $search)
                    .mono(13)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .background(Theme.panel2.opacity(0.7), in: Capsule())
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .background(Color(white: 0.05))
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
    }

    private func routineCard(_ template: RoutineTemplate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(template.name).mono(15, .bold).foregroundStyle(Theme.text)
                Spacer()
                if let label = template.location?.label {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin.circle.fill").font(.system(size: 10, weight: .semibold))
                        Text(label).mono(11, .semibold).lineLimit(1)
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
            Text(parts(of: template).map(\.rawValue).joined(separator: ", "))
                .mono(12)
                .foregroundStyle(Theme.dim)
                .lineLimit(1)
            let exercises = template.sortedExercises
            ForEach(Array(exercises.prefix(2).enumerated()), id: \.element.id) { index, exercise in
                HStack {
                    Text("\(index + 1).\(exercise.exerciseName)")
                        .mono(13)
                        .foregroundStyle(Theme.text.opacity(0.85))
                        .lineLimit(1)
                    Spacer()
                    Text("x\(exercise.targetSets)")
                        .mono(13)
                        .foregroundStyle(Theme.dim)
                }
            }
            if exercises.count > 2 {
                Text("+ \(exercises.count - 2) more").mono(13).foregroundStyle(Theme.dim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private func filterChip(_ label: String, part: BodyPart?) -> some View {
        Button {
            filter = part
        } label: {
            Text(label)
                .mono(13, .semibold)
                .foregroundStyle(filter == part ? .white : Theme.dim)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(filter == part ? Theme.blue : Theme.panel2, in: Capsule())
        }
    }
}

// MARK: - Exercise picker (library)

struct ExercisePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]
    @State private var search = ""
    @State private var showNew = false
    var onPick: (String) -> Void

    private var filtered: [ExerciseDefinition] {
        search.isEmpty ? definitions : definitions.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private var grouped: [(MuscleGroup, [ExerciseDefinition])] {
        let groups = Dictionary(grouping: filtered) { $0.muscle }
        return MuscleGroup.allCases.compactMap { muscle in
            groups[muscle].map { (muscle, $0) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showNew = true
                    } label: {
                        Text("+ NEW CUSTOM EXERCISE")
                            .mono(13, .bold)
                            .foregroundStyle(Theme.accent)
                    }
                }
                ForEach(grouped, id: \.0) { muscle, list in
                    Section(muscle.label) {
                        ForEach(list) { definition in
                            Button {
                                Haptics.select()
                                onPick(definition.name)
                                dismiss()
                            } label: {
                                HStack {
                                    Text(definition.name)
                                        .mono(13)
                                        .foregroundStyle(Theme.text)
                                    if definition.isCustom {
                                        Spacer()
                                        Text("CUSTOM")
                                            .mono(9)
                                            .foregroundStyle(Theme.dim)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .terminalList()
            .searchable(text: $search, prompt: "search exercises")
            .navigationTitle("ADD EXERCISE")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("CLOSE") { dismiss() }
                        .mono(13, .semibold)
                }
            }
            .sheet(isPresented: $showNew) {
                NewExerciseSheet { name in
                    onPick(name)
                    dismiss()
                }
            }
        }
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
    }
}

struct NewExerciseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var muscle: MuscleGroup = .chest
    var onCreate: (String) -> Void

    var body: some View {
        NavigationStack {
            List {
                TextField("exercise name", text: $name)
                    .mono(14)
                Picker("MUSCLE", selection: $muscle) {
                    ForEach(MuscleGroup.allCases) { group in
                        Text(group.label).tag(group)
                    }
                }
                .mono(13)
            }
            .terminalList()
            .navigationTitle("NEW EXERCISE")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("CANCEL") { dismiss() }
                        .mono(13)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("SAVE") { save() }
                        .mono(13, .bold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        context.insert(ExerciseDefinition(name: trimmed, muscle: muscle, isCustom: true))
        onCreate(trimmed)
        dismiss()
    }
}
