import SwiftUI
import SwiftData
import Charts

/// Navigation payload for pushing an exercise inside a specific session.
struct ExerciseNav: Hashable {
    let session: WorkoutSession
    let exercise: ExerciseEntry
}

private let sessionDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "EEE, d MMM yyyy"
    return f
}()

// MARK: - Shared helpers

/// All-time heaviest set for an exercise (ties broken by reps).
/// Sessions whose gym matches `gym`, plus untagged (nil-gym) sessions — which
/// act as a shared baseline visible at every gym. This keeps new PRs from
/// leaking between gyms while preserving pre-gym history everywhere.
func sessionsScoped(_ sessions: [WorkoutSession], toGym gym: GymLocation?) -> [WorkoutSession] {
    let gymID = gym?.persistentModelID
    return sessions.filter { $0.gym?.persistentModelID == gymID || $0.gym == nil }
}

func allTimePRSet(for exerciseName: String, in sessions: [WorkoutSession]) -> SetEntry? {
    var best: SetEntry?
    for session in sessions {
        for exercise in session.exercises where exercise.exerciseName == exerciseName {
            for set in exercise.sets where set.countsForStats {
                if let current = best {
                    if set.weight > current.weight ||
                        (set.weight == current.weight && set.reps > current.reps) {
                        best = set
                    }
                } else {
                    best = set
                }
            }
        }
    }
    return best
}

func allTimeBestE1RM(for exerciseName: String, in sessions: [WorkoutSession]) -> Double? {
    let values = sessions.flatMap { $0.exercises }
        .filter { $0.exerciseName == exerciseName }
        .flatMap { $0.sets }
        .filter { $0.countsForStats }
        .map { $0.estimated1RM }
    return values.max()
}

/// "1RM: 291.7lb (-20%)" red/green pill + "PR: 315lb x 6" gray pill.
struct OneRMPills: View {
    let sessionSets: [SetEntry]
    let exerciseName: String
    let allSessions: [WorkoutSession]
    /// Scope PR/1RM history to this gym (plus untagged baseline). nil = no gym.
    var gym: GymLocation? = nil
    /// Active workouts show the pill from planned (not yet checked-off) sets,
    /// like the original does mid-session.
    var requireCompleted: Bool = true

    private var scopedSessions: [WorkoutSession] {
        sessionsScoped(allSessions, toGym: gym)
    }

    private var eligibleSets: [SetEntry] {
        sessionSets.filter {
            requireCompleted ? $0.countsForStats
                             : ($0.reps > 0 && $0.weight > 0 && $0.type != .warmup)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            if let sessionBest = eligibleSets.map({ $0.estimated1RM }).max() {
                let allBest = allTimeBestE1RM(for: exerciseName, in: scopedSessions) ?? sessionBest
                let pct = allBest > 0 ? Int(((sessionBest - allBest) / allBest * 100).rounded()) : 0
                let down = pct < 0
                HStack(spacing: 4) {
                    Text("1RM: \(fmtWeight(sessionBest))lb")
                    Text("(\(down ? "" : "+")\(pct)%)")
                }
                .mono(12, .semibold)
                .foregroundStyle(down ? Theme.danger : Theme.progress)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background((down ? Theme.danger : Theme.progress).opacity(0.14), in: Capsule())
            }
            if let pr = allTimePRSet(for: exerciseName, in: scopedSessions) {
                Text("PR: \(fmtWeight(pr.weight))lb x \(pr.reps)")
                    .mono(12, .semibold)
                    .foregroundStyle(Theme.dim)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.panel2.opacity(0.7), in: Capsule())
            }
            Spacer()
        }
    }
}

/// Floating bottom toolbar: ✕ | [sets ▸ chart ▸ history] | menu
struct SessionToolbar<MenuContent: View>: View {
    let chartSelected: Bool
    var onClose: () -> Void
    var onSets: () -> Void
    var onChart: () -> Void
    var onHistory: () -> Void
    @ViewBuilder var menuContent: () -> MenuContent

    var body: some View {
        HStack(spacing: 14) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 46, height: 46)
                    .background(Theme.panel2, in: Circle())
            }
            HStack(spacing: 6) {
                toolbarIcon("slider.horizontal.3", selected: !chartSelected, action: onSets)
                toolbarIcon("chart.bar.xaxis", selected: chartSelected, action: onChart)
                toolbarIcon("clock.arrow.circlepath", selected: false, action: onHistory)
            }
            .padding(6)
            .background(Color.black.opacity(0.92), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.panel2, lineWidth: 1))
            Menu {
                menuContent()
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 46, height: 46)
                    .background(Theme.panel2, in: Circle())
            }
        }
        .padding(.bottom, 8)
    }

    private func toolbarIcon(_ symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(selected ? Color.black : Theme.dim)
                .frame(width: 44, height: 44)
                .background(selected ? Color.white.opacity(0.9) : .clear, in: Circle())
        }
    }
}

// MARK: - Session detail

struct SessionDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: WorkoutSession
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date)
    private var allSessions: [WorkoutSession]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]

    @State private var chartMode = false
    @State private var showRelated = false
    @State private var confirmDelete = false

    private var muscleLookup: [String: MuscleGroup] {
        var lookup: [String: MuscleGroup] = [:]
        for definition in definitions { lookup[definition.name] = definition.muscle }
        return lookup
    }

    private struct PartStat: Identifiable {
        var id: String { part.rawValue }
        let part: BodyPart
        let sets: Int
        let musclesHit: Int
    }

    /// Set counts per body part — counts every set (incl. unchecked),
    /// matching the original's muscle cards.
    private var partStats: [PartStat] {
        let lookup = muscleLookup
        var sets: [BodyPart: Int] = [:]
        var muscles: [BodyPart: Set<MuscleGroup>] = [:]
        for exercise in session.exercises {
            let muscle = lookup[exercise.exerciseName] ?? .other
            sets[muscle.bodyPart, default: 0] += exercise.sets.count
            muscles[muscle.bodyPart, default: []].insert(muscle)
        }
        return sets.map { part, count in
            PartStat(part: part, sets: count, musclesHit: muscles[part]?.count ?? 0)
        }
        .sorted { $0.sets > $1.sets }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if session.locationLabel != nil {
                    RoutineMapHeader(label: session.locationLabel,
                                     coordinate: session.coordinate)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.templateName ?? "Workout").mono(24, .bold)
                    Text(sessionDateFormatter.string(from: session.date))
                        .mono(13)
                        .foregroundStyle(Theme.dim)
                    Text(partStats.map { $0.part.rawValue }.joined(separator: ", "))
                        .mono(13)
                        .foregroundStyle(Theme.dim)
                }
                Rectangle().fill(Theme.panel2).frame(height: 1)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(partStats) { stat in
                            muscleCard(stat)
                        }
                    }
                }
                if chartMode {
                    distributionView
                } else {
                    TextField("Add a note...", text: $session.notes, axis: .vertical)
                        .mono(13)
                        .foregroundStyle(Theme.text)
                    ForEach(Array(session.sortedExercises.enumerated()), id: \.element.id) { index, exercise in
                        NavigationLink(value: ExerciseNav(session: session, exercise: exercise)) {
                            exerciseBlock(index: index, exercise: exercise)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer(minLength: 90)
            }
            .padding(16)
        }
        .background(Theme.bg)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .overlay(alignment: .bottom) {
            SessionToolbar(
                chartSelected: chartMode,
                onClose: { dismiss() },
                onSets: { chartMode = false },
                onChart: { chartMode = true },
                onHistory: { showRelated = true }
            ) {
                ShareLink(item: shareText) { Label("Share", systemImage: "square.and.arrow.up") }
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Delete workout", systemImage: "trash")
                }
            }
        }
        .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("DELETE WORKOUT", role: .destructive) {
                context.delete(session)
                dismiss()
            }
        }
        .sheet(isPresented: $showRelated) {
            RelatedSessionsSheet(
                title: session.templateName ?? "WORKOUT",
                sessions: allSessions.filter { $0.templateName == session.templateName }.reversed()
            )
        }
    }

    private func muscleCard(_ stat: PartStat) -> some View {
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

    private func exerciseBlock(index: Int, exercise: ExerciseEntry) -> some View {
        let muscle = muscleLookup[exercise.exerciseName] ?? .other
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(index + 1).  \(exercise.exerciseName)").mono(16, .bold)
            Text(muscle.bodyPart.rawValue)
                .mono(12)
                .foregroundStyle(Theme.dim)
            OneRMPills(sessionSets: exercise.sets, exerciseName: exercise.exerciseName,
                       allSessions: allSessions, gym: session.gym)
            VStack(spacing: 8) {
                ForEach(Array(exercise.sortedSets.enumerated()), id: \.element.id) { setIndex, set in
                    HStack {
                        Text("\(setIndex + 1). \(fmtWeight(set.weight))lb x \(set.reps)")
                            .mono(13)
                            .foregroundStyle(set.completed ? Theme.text : Theme.dim)
                            .strikethrough(!set.completed, color: Theme.dim)
                        if let marker = set.type.marker {
                            Text(marker).mono(11, .bold).foregroundStyle(Theme.warn)
                        }
                        Spacer()
                        Text(fmtRest(set.restSeconds))
                            .mono(12)
                            .foregroundStyle(Theme.dim)
                    }
                }
            }
            .padding(.top, 2)
            if !exercise.notes.isEmpty {
                Text(exercise.notes).mono(12).foregroundStyle(Theme.dim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
    }

    private var distributionView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("SESSION DISTRIBUTION").mono(12, .semibold).foregroundStyle(Theme.dim)
            ForEach(partStats) { stat in
                HStack {
                    Image(systemName: stat.part.symbol)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.dim)
                        .frame(width: 28)
                    Text(stat.part.rawValue).mono(14, .semibold)
                    Spacer()
                    Text("\(stat.sets) sets").mono(13).foregroundStyle(Theme.dim)
                }
                .padding(12)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            }
            HStack(spacing: 20) {
                statPair("VOLUME", "\(kFormat(session.totalVolume)) lb")
                if let duration = session.duration {
                    statPair("DURATION", fmtDuration(duration))
                }
                statPair("SETS", "\(session.exercises.flatMap { $0.sets }.filter { $0.countsForStats }.count)")
            }
            .padding(.top, 6)
        }
    }

    private func statPair(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).mono(10, .semibold).foregroundStyle(Theme.dim)
            Text(value).mono(14, .bold)
        }
    }

    private var shareText: String {
        let name = session.templateName ?? "Workout"
        let date = sessionDateFormatter.string(from: session.date)
        return "\(name) — \(date): \(kFormat(session.totalVolume)) lb volume, "
            + "\(session.exercises.flatMap { $0.sets }.filter { $0.countsForStats }.count) sets"
    }
}

// MARK: - Reusable exercise history chart (pills + dual-axis chart)

struct ExerciseChartSection: View {
    let exerciseName: String
    let allSessions: [WorkoutSession]

    @State private var metric: ChartMetric = .weightReps
    @State private var range: ChartRange = .threeMonths
    @State private var compare: Compare = .none

    enum ChartMetric: String, CaseIterable, Identifiable {
        case weightReps = "Weight x Reps"
        case est1RM = "Est 1RM"
        case volume = "Volume"
        var id: String { rawValue }
    }
    enum ChartRange: String, CaseIterable, Identifiable {
        case threeMonths = "3M", sixMonths = "6M", year = "1Y", all = "ALL"
        var id: String { rawValue }
        var months: Int? {
            switch self {
            case .threeMonths: return 3
            case .sixMonths: return 6
            case .year: return 12
            case .all: return nil
            }
        }
    }
    enum Compare: String, CaseIterable, Identifiable {
        case none = "None", pr = "PR line"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                menuPill(icon: "chart.xyaxis.line", text: metric.rawValue) {
                    ForEach(ChartMetric.allCases) { m in
                        Button(m.rawValue) { metric = m }
                    }
                }
                Spacer()
                menuPill(icon: "calendar", text: range.rawValue) {
                    ForEach(ChartRange.allCases) { r in
                        Button(r.rawValue) { range = r }
                    }
                }
                menuPill(icon: "arrow.left.arrow.right", text: compare.rawValue) {
                    ForEach(Compare.allCases) { c in
                        Button(c.rawValue) { compare = c }
                    }
                }
            }
            chart
        }
    }

    private func menuPill<Content: View>(icon: String, text: String,
                                         @ViewBuilder content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(text).mono(12, .semibold)
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Theme.panel, in: Capsule())
        }
    }

    private struct ChartPoint: Identifiable {
        let id: Int
        let date: Date
        let value: Double
        let reps: Int
    }

    private var rangeStart: Date {
        guard let months = range.months else {
            return allSessions.first?.date ?? .now
        }
        return Calendar.current.date(byAdding: .month, value: -months, to: .now) ?? .now
    }

    private var chartPoints: [ChartPoint] {
        var points: [ChartPoint] = []
        for s in allSessions where s.date >= rangeStart {
            let sets = s.exercises
                .filter { $0.exerciseName == exerciseName }
                .flatMap { $0.sets }
                .filter { $0.countsForStats }
            guard let best = sets.max(by: { $0.weight < $1.weight }) else { continue }
            let value: Double
            switch metric {
            case .weightReps: value = best.weight
            case .est1RM: value = sets.map { $0.estimated1RM }.max() ?? 0
            case .volume: value = sets.reduce(0) { $0 + $1.weight * Double($1.reps) }
            }
            points.append(ChartPoint(id: points.count, date: s.date, value: value, reps: best.reps))
        }
        return points
    }

    private var chart: some View {
        let points = chartPoints
        let maxValue = points.map(\.value).max() ?? 1
        let maxReps = Double(points.map(\.reps).max() ?? 1)
        let scale = maxValue / max(maxReps, 1)
        let showBars = metric == .weightReps
        let repTicks: [Double] = showBars
            ? Array(Set([0.25, 0.5, 0.75, 1.0].map { ($0 * maxReps).rounded() })).filter { $0 > 0 }.sorted()
            : []
        return Chart {
            if showBars {
                ForEach(points) { point in
                    BarMark(
                        x: .value("Date", point.date),
                        y: .value("Reps", Double(point.reps) * scale),
                        width: 10
                    )
                    .foregroundStyle(Theme.panel2)
                    .cornerRadius(2)
                }
            }
            ForEach(points) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(Theme.blue)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
                PointMark(
                    x: .value("Date", point.date),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(Theme.blue)
                .symbolSize(30)
            }
            if compare == .pr, let pr = allTimePRSet(for: exerciseName, in: allSessions) {
                RuleMark(y: .value("PR", pr.weight))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Theme.dim)
            }
        }
        .chartXScale(domain: rangeStart...Date.now.addingTimeInterval(86400))
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: .stride(by: .month, count: 1)) {
                AxisValueLabel(format: .dateTime.month(.abbreviated))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.dim)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) {
                AxisGridLine().foregroundStyle(Theme.panel2.opacity(0.6))
                AxisValueLabel()
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.dim)
            }
            AxisMarks(position: .trailing, values: repTicks.map { $0 * scale }) { value in
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text("\(Int((v / max(scale, 0.001)).rounded()))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.dim)
                    }
                }
            }
        }
        .frame(height: 210)
        .padding(.vertical, 4)
    }
}

// MARK: - Exercise-in-session detail

struct ExerciseSessionDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let session: WorkoutSession
    @Bindable var exercise: ExerciseEntry
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date)
    private var allSessions: [WorkoutSession]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]

    @State private var showRelated = false

    private var muscle: MuscleGroup {
        definitions.first { $0.name == exercise.exerciseName }?.muscle ?? .other
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.templateName ?? "Workout").mono(24, .bold)
                    Text(sessionDateFormatter.string(from: session.date))
                        .mono(13)
                        .foregroundStyle(Theme.dim)
                }
                Rectangle().fill(Theme.panel2).frame(height: 1)
                ExerciseCardHeader(name: exercise.exerciseName, muscle: muscle)
                ExerciseChartSection(exerciseName: exercise.exerciseName,
                                     allSessions: sessionsScoped(allSessions, toGym: session.gym))
                OneRMPills(sessionSets: exercise.sets, exerciseName: exercise.exerciseName,
                           allSessions: allSessions, gym: session.gym)
                setEditor
                TextField("Add a note...", text: $exercise.notes, axis: .vertical)
                    .mono(13)
                Spacer(minLength: 90)
            }
            .padding(16)
        }
        .background(Theme.bg)
        .scrollDismissesKeyboard(.interactively)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .overlay(alignment: .bottom) {
            SessionToolbar(
                chartSelected: true,
                onClose: { dismiss() },
                onSets: { dismiss() },
                onChart: {},
                onHistory: { showRelated = true }
            ) {
                ShareLink(item: shareText) { Label("Share", systemImage: "square.and.arrow.up") }
            }
        }
        .sheet(isPresented: $showRelated) {
            RelatedSessionsSheet(
                title: exercise.exerciseName.uppercased(),
                sessions: allSessions
                    .filter { s in s.exercises.contains { $0.exerciseName == exercise.exerciseName } }
                    .reversed()
            )
        }
    }

    // MARK: Set editor

    private var setEditor: some View {
        VStack(spacing: 10) {
            HStack {
                Text("#").frame(width: 26, alignment: .leading)
                Text("WEIGHT").frame(maxWidth: .infinity, alignment: .leading)
                Text("REPS").frame(maxWidth: .infinity, alignment: .leading)
                Text("REST (S)").frame(maxWidth: .infinity, alignment: .leading)
            }
            .mono(10, .semibold)
            .foregroundStyle(Theme.dim)
            ForEach(Array(exercise.sortedSets.enumerated()), id: \.element.id) { index, set in
                setRow(index: index, set: set)
            }
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private func setRow(index: Int, set: SetEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("\(index + 1)")
                    .mono(13, .semibold)
                    .foregroundStyle(set.completed ? Theme.text : Theme.dim)
                    .frame(width: 26, alignment: .leading)
                editBox {
                    HStack(spacing: 2) {
                        DecimalField(placeholder: "0", value: bindingWeight(set))
                            .multilineTextAlignment(.leading)
                        Text("lb").foregroundStyle(Theme.dim)
                    }
                }
                editBox {
                    IntField(placeholder: "0", value: bindingReps(set))
                        .multilineTextAlignment(.leading)
                }
                editBox {
                    IntField(placeholder: "90", value: bindingRest(set))
                        .multilineTextAlignment(.leading)
                }
            }
            if let prev = previousPerformance(setIndex: index) {
                Text("↩ \(fmtWeight(prev.weight))lb, \(prev.reps) reps, \(fmtRest(prev.restSeconds)) rest")
                    .mono(11)
                    .foregroundStyle(Theme.dim)
                    .padding(.leading, 34)
            }
        }
    }

    private func editBox<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .mono(13, .semibold)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel2.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }

    private func bindingWeight(_ set: SetEntry) -> Binding<Double> {
        Binding(get: { set.weight }, set: { set.weight = $0 })
    }
    private func bindingReps(_ set: SetEntry) -> Binding<Int> {
        Binding(get: { set.reps }, set: { set.reps = $0 })
    }
    private func bindingRest(_ set: SetEntry) -> Binding<Int> {
        Binding(get: { set.restSeconds }, set: { set.restSeconds = max(0, $0) })
    }

    /// Matching set from the most recent *other* session with this exercise.
    private func previousPerformance(setIndex: Int) -> SetEntry? {
        for other in allSessions.reversed() where other !== session {
            let sets = other.exercises
                .filter { $0.exerciseName == exercise.exerciseName }
                .flatMap { $0.sortedSets }
            if sets.indices.contains(setIndex) { return sets[setIndex] }
            if !sets.isEmpty { return sets.last }
        }
        return nil
    }

    private var shareText: String {
        let best = exercise.sets.filter { $0.countsForStats }.map { $0.estimated1RM }.max() ?? 0
        return "\(exercise.exerciseName) — \(sessionDateFormatter.string(from: session.date)): "
            + "est 1RM \(fmtWeight(best)) lb"
    }
}

/// Icon + name + "Legs > Quadriceps" breadcrumb card.
struct ExerciseCardHeader: View {
    let name: String
    let muscle: MuscleGroup

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: muscle.bodyPart.symbol)
                .font(.system(size: 26))
                .foregroundStyle(Theme.text.opacity(0.85))
                .frame(width: 52, height: 52)
                .background(Theme.panel2.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).mono(17, .bold)
                Text("\(muscle.bodyPart.rawValue) > \(muscle.rawValue.capitalized)")
                    .mono(12)
                    .foregroundStyle(Theme.dim)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Related sessions sheet (clock button)

struct RelatedSessionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let sessions: [WorkoutSession]

    var body: some View {
        NavigationStack {
            List {
                ForEach(sessions) { session in
                    HStack {
                        Text(sessionDateFormatter.string(from: session.date))
                            .mono(12)
                            .foregroundStyle(Theme.dim)
                        Spacer()
                        Text("\(kFormat(session.totalVolume)) lb")
                            .mono(13, .semibold)
                    }
                }
            }
            .terminalList()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("CLOSE") { dismiss() }.mono(13, .semibold)
                }
            }
        }
        .presentationDetents([.medium])
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
    }
}
