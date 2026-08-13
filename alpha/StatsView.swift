import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date)
    private var sessions: [WorkoutSession]
    @Query(sort: \BodyWeightEntry.date) private var bodyWeights: [BodyWeightEntry]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]
    @Query(sort: \RoutineTemplate.order) private var templates: [RoutineTemplate]
    @Query(sort: \MeasurementEntry.date) private var measurements: [MeasurementEntry]

    @State private var showAddWeight = false
    @State private var weightText = ""

    var body: some View {
        NavigationStack {
            List {
                Section("PROGRESS") {
                    NavigationLink {
                        ExerciseProgressView()
                    } label: {
                        Text("EXERCISE CHARTS").mono(13, .semibold)
                    }
                    NavigationLink {
                        PRListView()
                    } label: {
                        Text("PERSONAL RECORDS").mono(13, .semibold)
                    }
                }
                Section("SETS THIS WEEK / MUSCLE") {
                    WeeklyVolumeChart(sessions: sessions, definitions: definitions)
                }
                Section("BODYWEIGHT (LB)") {
                    if bodyWeights.count >= 2 {
                        Chart(bodyWeights) { entry in
                            LineMark(
                                x: .value("Date", entry.date),
                                y: .value("LB", entry.weight)
                            )
                            .foregroundStyle(Theme.accent)
                            PointMark(
                                x: .value("Date", entry.date),
                                y: .value("LB", entry.weight)
                            )
                            .foregroundStyle(Theme.accent)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 160)
                        .padding(.vertical, 4)
                    }
                    if let latest = bodyWeights.last {
                        LabeledContent {
                            Text("\(fmtWeight(latest.weight)) lb").mono(13, .semibold)
                        } label: {
                            Text("CURRENT").mono(12).foregroundStyle(Theme.dim)
                        }
                    }
                    Button {
                        weightText = ""
                        showAddWeight = true
                    } label: {
                        Text("+ LOG BODYWEIGHT")
                            .mono(13, .bold)
                            .foregroundStyle(Theme.accent)
                    }
                    if !bodyWeights.isEmpty {
                        NavigationLink {
                            BodyWeightListView()
                        } label: {
                            Text("ALL ENTRIES").mono(12).foregroundStyle(Theme.dim)
                        }
                    }
                }
                Section("DATA") {
                    ShareLink(item: exportJSON) {
                        Text("EXPORT ALL DATA (JSON)")
                            .mono(13, .semibold)
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
            .terminalList()
            .navigationTitle("STATS")
            .alert("LOG BODYWEIGHT", isPresented: $showAddWeight) {
                TextField("weight (lb)", text: $weightText)
                    .keyboardType(.decimalPad)
                Button("SAVE") { saveBodyWeight() }
                Button("CANCEL", role: .cancel) {}
            }
        }
    }

    private func saveBodyWeight() {
        guard let weight = Double(weightText), weight > 0 else { return }
        context.insert(BodyWeightEntry(weight: weight))
    }

    private var exportJSON: String {
        buildExportJSON(sessions: sessions, templates: templates,
                        bodyWeights: bodyWeights, measurements: measurements,
                        definitions: definitions)
    }
}

// MARK: - Weekly volume by muscle group

struct WeeklyVolumeChart: View {
    let sessions: [WorkoutSession]
    let definitions: [ExerciseDefinition]

    private struct MuscleRow: Identifiable {
        var id: String { muscle }
        let muscle: String
        let sets: Int
    }

    private var rows: [MuscleRow] {
        guard let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: .now) else { return [] }
        var lookup: [String: MuscleGroup] = [:]
        for definition in definitions {
            lookup[definition.name] = definition.muscle
        }
        var counts: [MuscleGroup: Int] = [:]
        for session in sessions where session.date >= weekAgo {
            for exercise in session.exercises {
                let muscle = lookup[exercise.exerciseName] ?? .other
                counts[muscle, default: 0] += exercise.sets.filter { $0.countsForStats }.count
            }
        }
        return MuscleGroup.allCases.compactMap { muscle in
            counts[muscle].map { MuscleRow(muscle: muscle.label, sets: $0) }
        }
    }

    var body: some View {
        if rows.isEmpty {
            Text("no sets logged in the last 7 days")
                .mono(12)
                .foregroundStyle(Theme.dim)
        } else {
            Chart(rows) { row in
                BarMark(
                    x: .value("Sets", row.sets),
                    y: .value("Muscle", row.muscle)
                )
                .foregroundStyle(Theme.accent)
                .annotation(position: .trailing) {
                    Text("\(row.sets)")
                        .mono(10)
                        .foregroundStyle(Theme.dim)
                }
            }
            .chartXAxis(.hidden)
            .frame(height: CGFloat(rows.count) * 30 + 16)
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Exercise progress charts

struct ExerciseProgressView: View {
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date)
    private var sessions: [WorkoutSession]
    @State private var selected = ""
    @State private var metric: Metric = .bestSet

    enum Metric: String, CaseIterable, Identifiable {
        case bestSet = "BEST SET"
        case est1RM = "EST 1RM"
        case volume = "VOLUME"
        var id: String { rawValue }
    }

    private var exerciseNames: [String] {
        Array(Set(sessions.flatMap { $0.exercises.map(\.exerciseName) })).sorted()
    }

    private struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
    }

    private var points: [Point] {
        var result: [Point] = []
        for session in sessions {
            let sets = session.exercises
                .filter { $0.exerciseName == selected }
                .flatMap { $0.sets }
                .filter { $0.countsForStats }
            guard !sets.isEmpty else { continue }
            let value: Double
            switch metric {
            case .bestSet:
                value = sets.map(\.weight).max() ?? 0
            case .est1RM:
                value = sets.map { $0.estimated1RM }.max() ?? 0
            case .volume:
                value = sets.reduce(0) { $0 + $1.weight * Double($1.reps) }
            }
            result.append(Point(id: result.count, date: session.date, value: value))
        }
        return result
    }

    var body: some View {
        List {
            Section {
                Picker("EXERCISE", selection: $selected) {
                    ForEach(exerciseNames, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .pickerStyle(.menu)
                .mono(13)
                Picker("METRIC", selection: $metric) {
                    ForEach(Metric.allCases) { metric in
                        Text(metric.rawValue).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
            }
            Section {
                if points.isEmpty {
                    Text("no logged sets for this exercise yet")
                        .mono(12)
                        .foregroundStyle(Theme.dim)
                } else {
                    Chart(points) { point in
                        LineMark(
                            x: .value("Date", point.date),
                            y: .value("Value", point.value)
                        )
                        .foregroundStyle(Theme.accent)
                        PointMark(
                            x: .value("Date", point.date),
                            y: .value("Value", point.value)
                        )
                        .foregroundStyle(Theme.accent)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 220)
                    .padding(.vertical, 4)
                }
            }
            if !points.isEmpty {
                Section("SESSIONS") {
                    ForEach(points.reversed()) { point in
                        HStack {
                            Text(point.date.formatted(date: .abbreviated, time: .omitted))
                                .mono(12)
                                .foregroundStyle(Theme.dim)
                            Spacer()
                            Text("\(fmtWeight(point.value)) lb")
                                .mono(12, .semibold)
                        }
                    }
                }
            }
        }
        .terminalList()
        .navigationTitle("EXERCISE CHARTS")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if selected.isEmpty { selected = exerciseNames.first ?? "" }
        }
    }
}

// MARK: - Personal records

struct PRListView: View {
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date)
    private var sessions: [WorkoutSession]

    private struct PR: Identifiable {
        var id: String { name }
        let name: String
        let weight: Double
        let reps: Int
        let est1RM: Double
        let date: Date
    }

    private var records: [PR] {
        var best: [String: PR] = [:]
        for session in sessions {
            for exercise in session.exercises {
                for set in exercise.sets where set.countsForStats {
                    let candidate = PR(name: exercise.exerciseName, weight: set.weight,
                                       reps: set.reps, est1RM: set.estimated1RM, date: session.date)
                    if let current = best[exercise.exerciseName] {
                        if set.weight > current.weight ||
                            (set.weight == current.weight && set.reps > current.reps) {
                            best[exercise.exerciseName] = candidate
                        }
                    } else {
                        best[exercise.exerciseName] = candidate
                    }
                }
            }
        }
        return best.values.sorted { $0.name < $1.name }
    }

    var body: some View {
        List {
            if records.isEmpty {
                Text("no PRs yet — go lift something")
                    .mono(12)
                    .foregroundStyle(Theme.dim)
            }
            ForEach(records) { record in
                VStack(alignment: .leading, spacing: 3) {
                    Text(record.name.uppercased())
                        .mono(13, .semibold)
                    HStack {
                        Text("\(fmtWeight(record.weight)) lb × \(record.reps)")
                            .mono(12)
                            .foregroundStyle(Theme.accent)
                        Text("e1RM \(fmtWeight(record.est1RM))")
                            .mono(11)
                            .foregroundStyle(Theme.dim)
                        Spacer()
                        Text(record.date.formatted(date: .abbreviated, time: .omitted))
                            .mono(10)
                            .foregroundStyle(Theme.dim)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .terminalList()
        .navigationTitle("PERSONAL RECORDS")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Body weight list

struct BodyWeightListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BodyWeightEntry.date, order: .reverse) private var entries: [BodyWeightEntry]

    var body: some View {
        List {
            ForEach(entries) { entry in
                HStack {
                    Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                        .mono(12)
                        .foregroundStyle(Theme.dim)
                    Spacer()
                    Text("\(fmtWeight(entry.weight)) lb")
                        .mono(13, .semibold)
                }
            }
            .onDelete(perform: delete)
        }
        .terminalList()
        .navigationTitle("BODYWEIGHT LOG")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            context.delete(entries[index])
        }
    }
}
