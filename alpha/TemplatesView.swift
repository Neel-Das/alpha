import SwiftUI
import SwiftData

/// One workout type (e.g. "Push") and its per-gym variants. Templates that
/// share a name are the same workout done at different gyms.
struct RoutineGroup: Identifiable {
    let name: String
    let variants: [RoutineTemplate]
    var id: String { name.lowercased() }
}

/// ROUTINES tab — styled routine cards (matching the in-workout routine
/// picker) with a body-part filter and search/create bar. Tapping a routine
/// opens a workout-style preview (RoutinePreviewView). Routines with the same
/// name at multiple gyms collapse into one card that asks which gym on tap.
struct TemplatesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \RoutineTemplate.order) private var templates: [RoutineTemplate]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]

    @State private var search = ""
    @State private var filter: BodyPart?
    @State private var alphabetical = true
    @State private var path = NavigationPath()
    @State private var chooserGroup: RoutineGroup?
    @State private var addGymGroup: RoutineGroup?

    private var muscleLookup: [String: MuscleGroup] {
        var lookup: [String: MuscleGroup] = [:]
        for definition in definitions { lookup[definition.name] = definition.muscle }
        return lookup
    }

    private func parts(of template: RoutineTemplate) -> [BodyPart] {
        var seen: [BodyPart] = []
        for exercise in template.sortedExercises {
            let part = (muscleLookup[exercise.exerciseName] ?? .other).bodyPart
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

    /// `filtered` collapsed so same-named routines become one group.
    private var groupedRoutines: [RoutineGroup] {
        var order: [String] = []
        var buckets: [String: [RoutineTemplate]] = [:]
        for template in filtered {
            let key = template.name.lowercased()
            if buckets[key] == nil { order.append(key); buckets[key] = [] }
            buckets[key]?.append(template)
        }
        return order.compactMap { key in
            guard let variants = buckets[key], let first = variants.first else { return nil }
            return RoutineGroup(name: first.name, variants: variants)
        }
    }

    /// Number of distinct workouts (groups), for the header count.
    private var workoutCount: Int {
        Set(templates.map { $0.name.lowercased() }).count
    }

    private var canCreate: Bool {
        let trimmed = search.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty &&
            !templates.contains { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Routines").mono(22, .bold)
                        Text("\(workoutCount) workouts").mono(12).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    Button {
                        Haptics.select()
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
                            Text(templates.isEmpty ? "no routines yet — type a name below to create one"
                                                   : "no matching routines")
                                .mono(12)
                                .foregroundStyle(Theme.dim)
                                .padding(.top, 30)
                        }
                        if canCreate {
                            Button {
                                create()
                            } label: {
                                HStack {
                                    Image(systemName: "plus.circle.fill")
                                    Text("Create \"\(search.trimmingCharacters(in: .whitespaces))\"")
                                        .mono(14, .semibold)
                                }
                                .foregroundStyle(Theme.accent)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
                            }
                        }
                        ForEach(groupedRoutines) { group in
                            Button {
                                Haptics.select()
                                if group.variants.count == 1 {
                                    path.append(group.variants[0])
                                } else {
                                    chooserGroup = group
                                }
                            } label: {
                                routineGroupCard(group)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    addGymGroup = group
                                } label: {
                                    Label("Add this workout at another gym",
                                          systemImage: "mappin.and.ellipse")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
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
                    if !search.isEmpty {
                        Button {
                            search = ""
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .frame(width: 46, height: 46)
                                .background(Theme.panel2, in: Circle())
                        }
                    }
                    TextField("Search or create", text: $search)
                        .mono(13)
                        .submitLabel(.done)
                        .onSubmit { if canCreate { create() } }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .background(Theme.panel2.opacity(0.7), in: Capsule())
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .background(Theme.bg)
            .navigationDestination(for: RoutineTemplate.self) { template in
                RoutinePreviewView(template: template)
            }
            .task {
                if CommandLine.arguments.contains("--open-routine-preview"),
                   let first = filtered.first {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { path.append(first) }
                }
            }
            .sheet(item: $chooserGroup) { group in
                RoutineGymChooser(group: group) { variant in
                    chooserGroup = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { path.append(variant) }
                }
            }
            .sheet(item: $addGymGroup) { group in
                GymLocationPicker(current: nil) { gym in
                    addVariant(to: group, gym: gym)
                }
            }
        }
    }

    /// Creates a new same-named routine at `gym`, seeded from the group's first
    /// variant's exercises (loads then get tuned for that gym).
    private func addVariant(to group: RoutineGroup, gym: GymLocation?) {
        let new = RoutineTemplate(name: group.name, order: templates.count)
        new.location = gym
        if let source = group.variants.first {
            for te in source.sortedExercises {
                let copy = TemplateExercise(exerciseName: te.exerciseName,
                                            targetSets: te.targetSets,
                                            targetReps: te.targetReps,
                                            order: te.order)
                new.exercises.append(copy)
            }
        }
        context.insert(new)
        Haptics.success()
    }

    private func routineGroupCard(_ group: RoutineGroup) -> some View {
        let template = group.variants[0]
        let exercises = template.sortedExercises
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(group.name).mono(15, .bold).foregroundStyle(Theme.text)
                Spacer()
                gymChip(for: group)
            }
            Text(parts(of: template).map(\.rawValue).joined(separator: ", "))
                .mono(12)
                .foregroundStyle(Theme.dim)
                .lineLimit(1)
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

    /// Small pill on a routine card: "N gyms" when there are variants, else the
    /// single gym's label — nothing when the routine has no gym assigned.
    @ViewBuilder
    private func gymChip(for group: RoutineGroup) -> some View {
        if group.variants.count > 1 {
            chip(text: "\(group.variants.count) gyms", system: "mappin.and.ellipse")
        } else if let label = group.variants[0].location?.label {
            chip(text: label, system: "mappin.circle.fill")
        }
    }

    private func chip(text: String, system: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: system).font(.system(size: 10, weight: .semibold))
            Text(text).mono(11, .semibold).lineLimit(1)
        }
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.accent.opacity(0.14), in: Capsule())
    }

    private func filterChip(_ label: String, part: BodyPart?) -> some View {
        Button {
            Haptics.select()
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

    private func create() {
        let trimmed = search.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        context.insert(RoutineTemplate(name: trimmed, order: templates.count))
        Haptics.success()
        search = ""
    }
}

// MARK: - Gym chooser (shown when a workout has variants at multiple gyms)

/// Presented when tapping a routine that exists at more than one gym: pick the
/// gym and the matching variant (with its own loads) loads.
struct RoutineGymChooser: View {
    let group: RoutineGroup
    var onPick: (RoutineTemplate) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(group.variants) { variant in
                        Button {
                            Haptics.select()
                            onPick(variant)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: variant.location?.coordinate == nil ? "mappin" : "mappin.circle.fill")
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(variant.location?.label ?? "No gym")
                                        .mono(14, .semibold).foregroundStyle(Theme.text)
                                    Text("\(variant.sortedExercises.count) exercises")
                                        .mono(11).foregroundStyle(Theme.dim)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Theme.dim)
                            }
                        }
                    }
                } header: {
                    Text("WHERE ARE YOU TRAINING?")
                }
            }
            .terminalList()
            .navigationTitle(group.name)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Routine preview (renders like the active workout)

/// Read-only preview of a routine that looks like the live-workout screen:
/// status header, muscle cards, and the same exercise blocks (1RM/PR pills +
/// set rows) — built from a transient, non-persisted session so nothing is
/// saved until the user taps Start.
struct RoutinePreviewView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var template: RoutineTemplate
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date)
    private var allSessions: [WorkoutSession]
    @Query(filter: #Predicate<WorkoutSession> { !$0.isCompleted }, sort: \WorkoutSession.date)
    private var activeSessions: [WorkoutSession]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]

    @State private var preview: WorkoutSession?
    @State private var showCards = true
    @State private var presented: WorkoutSession?
    @State private var showEdit = false
    @State private var confirmDelete = false

    /// Rebuild the transient preview whenever the routine's contents change.
    private var signature: String {
        template.name + template.sortedExercises
            .map { "\($0.exerciseName)|\($0.targetSets)|\($0.targetReps)" }
            .joined(separator: ",")
    }

    private func muscle(_ name: String) -> MuscleGroup {
        definitions.first { $0.name == name }?.muscle ?? .other
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                staticHeader
                Rectangle().fill(Theme.panel2).frame(height: 1)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if template.location != nil {
                            RoutineMapHeader(label: template.location?.label,
                                             coordinate: template.location?.coordinate)
                        }
                        if let preview {
                            if showCards {
                                MusclePartCards(session: preview, definitions: definitions)
                            }
                            Text("Add a note...")
                                .mono(13)
                                .foregroundStyle(Theme.dim)
                            ForEach(Array(preview.sortedExercises.enumerated()), id: \.offset) { index, exercise in
                                ActiveExerciseBlock(
                                    index: index,
                                    exercise: exercise,
                                    muscle: muscle(exercise.exerciseName),
                                    allSessions: allSessions,
                                    gym: template.location
                                )
                            }
                            if preview.exercises.isEmpty {
                                Text("no exercises yet — tap ☰ ▸ Edit routine to add some")
                                    .mono(12)
                                    .foregroundStyle(Theme.dim)
                                    .padding(.top, 20)
                            }
                        }
                        Spacer(minLength: 100)
                    }
                    .padding(16)
                }
            }
        }
        .overlay(alignment: .bottomLeading) { menuControl }
        .overlay(alignment: .bottomTrailing) { startButton }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task(id: signature) { preview = buildPreview() }
        .fullScreenCover(item: $presented) { session in
            ActiveWorkoutView(session: session)
        }
        .navigationDestination(isPresented: $showEdit) {
            TemplateDetailView(template: template)
        }
        .confirmationDialog("Delete this routine?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("DELETE ROUTINE", role: .destructive) {
                context.delete(template)
                dismiss()
            }
        }
    }

    // MARK: Static workout-style header (no live timer for a preview)

    private var staticHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ELAPSED: 00:00:00").foregroundStyle(Theme.text)
                    Text("REST:    00:00:00").foregroundStyle(Theme.text)
                    Text("0% • 0 BPM • 0 KCAL").foregroundStyle(Theme.dim)
                }
                .mono(12, .semibold)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 38, height: 38)
                        .background(Theme.panel, in: Circle())
                }
                Button {
                    Haptics.select()
                    showCards.toggle()
                } label: {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 54, height: 38)
                        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 19))
                }
            }
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.blue.opacity(0.22))
                Capsule().fill(Theme.blue).frame(width: 26)
                Text("0").mono(10, .bold).foregroundStyle(.white).padding(.leading, 8)
            }
            .frame(height: 14)
            Text(template.name.uppercased())
                .mono(13, .bold)
                .foregroundStyle(Theme.dim)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var menuControl: some View {
        Menu {
            Button {
                Haptics.open()
                showEdit = true
            } label: {
                Label("Edit routine", systemImage: "pencil")
            }
            Button(role: .destructive) {
                Haptics.warning()
                confirmDelete = true
            } label: {
                Label("Delete routine", systemImage: "trash")
            }
        } label: {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 52, height: 52)
                .background(Theme.panel, in: Circle())
        }
        .padding(.leading, 16)
        .padding(.bottom, 10)
    }

    private var startButton: some View {
        Button {
            start()
        } label: {
            HStack(spacing: 8) {
                Text(activeSessions.isEmpty ? "Start" : "Resume").mono(16, .semibold)
                Image(systemName: activeSessions.isEmpty ? "play.fill" : "arrow.right")
                    .font(.system(size: 14, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 24)
            .frame(height: 52)
            .background(Theme.blue, in: Capsule())
            .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
        }
        .padding(.trailing, 16)
        .padding(.bottom, 10)
    }

    // MARK: Session building

    /// Transient (never inserted) session used purely for rendering.
    private func buildPreview() -> WorkoutSession {
        let session = WorkoutSession(templateName: template.name)
        for te in template.sortedExercises {
            let entry = ExerciseEntry(exerciseName: te.exerciseName, order: session.exercises.count)
            session.exercises.append(entry)
            let prev = previousSets(for: te.exerciseName, gym: template.location, context: context)
            for i in 0..<max(1, te.targetSets) {
                let set = SetEntry(setNumber: i + 1)
                set.reps = te.targetReps
                if let src = i < prev.count ? prev[i] : prev.last {
                    set.weight = src.weight
                    set.restSeconds = src.restSeconds
                }
                entry.sets.append(set)
            }
        }
        return session
    }

    /// Commits a real session and opens the live workout.
    private func start() {
        Haptics.impact()
        if let active = activeSessions.first {
            presented = active
            return
        }
        let session = WorkoutSession(templateName: template.name)
        // Tag the session's gym (scopes per-exercise progress) and snapshot its
        // label/coords so the logged session's map stays stable if the gym changes.
        session.gym = template.location
        session.locationLabel = template.location?.label
        session.latitude = template.location?.latitude
        session.longitude = template.location?.longitude
        context.insert(session)
        for te in template.sortedExercises {
            let entry = ExerciseEntry(exerciseName: te.exerciseName, order: session.exercises.count)
            context.insert(entry)
            session.exercises.append(entry)
            let prev = previousSets(for: te.exerciseName, gym: template.location, context: context)
            for i in 0..<max(1, te.targetSets) {
                let set = SetEntry(setNumber: i + 1)
                set.reps = te.targetReps
                if let src = i < prev.count ? prev[i] : prev.last {
                    set.weight = src.weight
                    set.restSeconds = src.restSeconds
                }
                context.insert(set)
                entry.sets.append(set)
            }
        }
        presented = session
    }
}

// MARK: - Routine detail (editing)

struct TemplateDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var template: RoutineTemplate
    @State private var showPicker = false
    @State private var showGymPicker = false
    @State private var editing: TemplateExercise?

    var body: some View {
        List {
            Section("NAME") {
                TextField("routine name", text: $template.name)
                    .mono(14, .semibold)
            }
            Section("GYM") {
                Button {
                    showGymPicker = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: template.location?.coordinate == nil
                              ? (template.location == nil ? "mappin.slash" : "mappin")
                              : "mappin.circle.fill")
                            .foregroundStyle(template.location == nil ? Theme.dim : Theme.accent)
                        Text(template.location?.label ?? "No gym — tap to set")
                            .mono(14).foregroundStyle(Theme.text)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Theme.dim)
                    }
                }
            }
            Section("EXERCISES") {
                if template.exercises.isEmpty {
                    Text("no exercises yet")
                        .mono(12)
                        .foregroundStyle(Theme.dim)
                }
                ForEach(template.sortedExercises) { exercise in
                    Button {
                        editing = exercise
                    } label: {
                        HStack {
                            Text(exercise.exerciseName)
                                .mono(13)
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Text("\(exercise.targetSets)×\(exercise.targetReps)")
                                .mono(13, .semibold)
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
                .onDelete(perform: delete)
                .onMove(perform: move)
                Button {
                    showPicker = true
                } label: {
                    Text("+ ADD EXERCISE")
                        .mono(13, .bold)
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .terminalList()
        .navigationTitle(template.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .sheet(isPresented: $showPicker) {
            ExercisePickerSheet { name in add(name) }
        }
        .sheet(isPresented: $showGymPicker) {
            GymLocationPicker(current: template.location) { gym in
                template.location = gym
            }
        }
        .sheet(item: $editing) { exercise in
            TargetEditorSheet(exercise: exercise)
        }
    }

    private func add(_ name: String) {
        let exercise = TemplateExercise(exerciseName: name, order: template.exercises.count)
        context.insert(exercise)
        template.exercises.append(exercise)
        Haptics.select()
    }

    private func delete(at offsets: IndexSet) {
        let sorted = template.sortedExercises
        for index in offsets {
            let exercise = sorted[index]
            template.exercises.removeAll { $0 === exercise }
            context.delete(exercise)
        }
        for (i, exercise) in template.sortedExercises.enumerated() {
            exercise.order = i
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var reordered = template.sortedExercises
        reordered.move(fromOffsets: source, toOffset: destination)
        for (i, exercise) in reordered.enumerated() {
            exercise.order = i
        }
    }
}

// MARK: - Target sets/reps editor

struct TargetEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var exercise: TemplateExercise

    var body: some View {
        NavigationStack {
            List {
                Stepper("TARGET SETS: \(exercise.targetSets)", value: $exercise.targetSets, in: 1...12)
                    .mono(13)
                Stepper("TARGET REPS: \(exercise.targetReps)", value: $exercise.targetReps, in: 1...50)
                    .mono(13)
            }
            .terminalList()
            .navigationTitle(exercise.exerciseName.uppercased())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("DONE") { dismiss() }
                        .mono(13, .bold)
                }
            }
        }
        .presentationDetents([.height(240)])
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
    }
}
