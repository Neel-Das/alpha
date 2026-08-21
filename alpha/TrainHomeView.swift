import SwiftUI
import SwiftData
import Charts

/// Replica of Strongsplit's Train home page: pinned header, weekly Overview
/// with muscle/exercise ranking bars and 10–20 set guides, year strip,
/// totals, routine cards, Measure section, ACCESS grid, floating Start pill.
struct TrainHomeView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date)
    private var sessions: [WorkoutSession]
    @Query(filter: #Predicate<WorkoutSession> { !$0.isCompleted }, sort: \WorkoutSession.date)
    private var activeSessions: [WorkoutSession]
    @Query(sort: \RoutineTemplate.order) private var templates: [RoutineTemplate]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]
    @Query(sort: \BodyWeightEntry.date) private var bodyWeights: [BodyWeightEntry]
    @Query(sort: \MeasurementEntry.date) private var measurements: [MeasurementEntry]

    @State private var presented: WorkoutSession?
    @State private var weekOffset = 0
    @State private var rankPage = 0
    @State private var setsPer: SetsPer = .muscle
    @State private var metric: OverviewMetric = .sets
    @State private var showActivities = false
    @AppStorage("targetSetsMin") private var targetSetsMin = 10.0
    @AppStorage("targetSetsMax") private var targetSetsMax = 20.0
    @State private var measureKind: MeasureKind = .weight
    @State private var measureWindow: Int?
    @State private var showLogMeasure = false
    @State private var showSettings = false
    @State private var showMeasureList = false
    @State private var showQuickStart = false

    enum SetsPer: String, CaseIterable { case muscle = "Muscle", exercise = "Exercise" }
    enum OverviewMetric: String, CaseIterable, Identifiable {
        case sets = "Sets", volume = "Volume", reps = "Reps"
        var id: String { rawValue }
    }

    private var calendar: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.panel2).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        MuscleDiagramSection(setsPerMuscle: weeklyMuscleSets(), target: targetSetsMin)
                            .padding(16)
                            .id("muscles")
                        sectionDivider
                        overviewSection
                            .padding(16)
                            .id("overview")
                        sectionDivider
                        measureSection
                            .padding(16)
                            .id("measure")
                        sectionDivider
                        GymGridPager(gymDays: gymDays)
                            .padding(16)
                            .id("access")
                        Spacer(minLength: 80)
                    }
                }
                .onAppear {
                    // Debug hook for UI verification from the command line:
                    // launch with "--section measure" to jump to a section.
                    let args = CommandLine.arguments
                    if let flag = args.firstIndex(of: "--section"), args.count > flag + 1 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                            proxy.scrollTo(args[flag + 1], anchor: .top)
                        }
                    }
                }
            }
        }
        .background(Theme.bg)
        .overlay(alignment: .bottom) { startPill }
        .fullScreenCover(item: $presented) { session in
            ActiveWorkoutView(session: session)
        }
        .sheet(isPresented: $showSettings) { SettingsSheet() }
        .sheet(isPresented: $showActivities) { ActivitiesSheet() }
        .sheet(isPresented: $showQuickStart) {
            QuickStartSheet { session in
                presented = session
            }
        }
        .sheet(isPresented: $showMeasureList) { MeasurementListSheet(kind: measureKind) }
        .sheet(isPresented: $showLogMeasure) {
            LogMeasurementSheet(kind: measureKind, lastValue: measureEntries(measureKind).last?.value)
        }
        .task { debugStart() }
    }

    private var sectionDivider: some View {
        Rectangle().fill(Theme.panel2).frame(height: 1)
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Train")
                    .mono(13)
                    .foregroundStyle(Theme.dim)
                HStack(spacing: 8) {
                    Text("Today").mono(26, .bold)
                    Text(Date.now.formatted(.dateTime.day().month(.abbreviated)))
                        .mono(16, .semibold)
                        .foregroundStyle(Theme.dim)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.dim)
                }
            }
            Spacer()
            Button {
                Haptics.open()
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.text)
                    .frame(width: 40, height: 40)
                    .background(Theme.panel, in: Circle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    // MARK: - Overview

    private func weekStart(offset: Int) -> Date {
        let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: .now)
        let start = calendar.date(from: comps) ?? .now
        return calendar.date(byAdding: .day, value: offset * 7, to: start) ?? start
    }

    private func sessionsIn(week offset: Int) -> [WorkoutSession] {
        let start = weekStart(offset: offset)
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        return sessions.filter { $0.date >= start && $0.date < end }
    }

    private func metricValue(_ list: [WorkoutSession]) -> Double {
        let sets = list.flatMap { $0.exercises }.flatMap { $0.sets }.filter { $0.countsForStats }
        switch metric {
        case .sets: return Double(sets.count)
        case .volume: return sets.reduce(0) { $0 + $1.weight * Double($1.reps) }
        case .reps: return Double(sets.reduce(0) { $0 + $1.reps })
        }
    }

    private var weekLabel: String {
        switch weekOffset {
        case 0: return "This week"
        case -1: return "Last week"
        default: return "\(-weekOffset) weeks ago"
        }
    }

    private var overviewSection: some View {
        let current = metricValue(sessionsIn(week: weekOffset))
        let previous = metricValue(sessionsIn(week: weekOffset - 1))
        let allRows = rankRows
        let pageCount = max(1, (allRows.count + 4) / 5)
        let page = min(rankPage, pageCount - 1)
        let visibleRows = Array(allRows.dropFirst(page * 5).prefix(5))
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Overview").mono(22, .bold)
                Spacer()
                Menu {
                    ForEach(OverviewMetric.allCases) { m in
                        Button(m.rawValue) {
                            Haptics.select()
                            metric = m
                            rankPage = 0
                        }
                    }
                } label: {
                    pillLabel(icon: "chevron.up.chevron.down", text: metric.rawValue)
                }
                ShareLink(item: weekShareText) {
                    pillLabel(icon: "square.and.arrow.up", text: "Share")
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Menu {
                    ForEach(0..<8, id: \.self) { back in
                        Button(back == 0 ? "This week" : (back == 1 ? "Last week" : "\(back) weeks ago")) {
                            weekOffset = -back
                            rankPage = 0
                        }
                    }
                } label: {
                    Text("⇆ \(weekLabel)")
                        .mono(14)
                        .foregroundStyle(Theme.dim)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(metric == .volume ? kFormat(current) : "\(Int(current))")
                        .mono(32, .bold)
                    Text(metric.rawValue.lowercased())
                        .mono(18)
                        .foregroundStyle(Theme.dim)
                    if previous > 0 {
                        let pct = Int(((current - previous) / previous * 100).rounded())
                        Text("(\(pct >= 0 ? "+" : "")\(pct)%)")
                            .mono(15, .semibold)
                            .foregroundStyle(pct < 0 ? Theme.danger : Theme.progress)
                    }
                }
                Text("Previous: \(metric == .volume ? kFormat(previous) : String(Int(previous)))")
                    .mono(13)
                    .foregroundStyle(Theme.dim)
            }
            HStack(spacing: 10) {
                Text("\(metric.rawValue) per")
                    .mono(14)
                    .foregroundStyle(Theme.dim)
                ForEach(SetsPer.allCases, id: \.self) { mode in
                    Button {
                        Haptics.select()
                        setsPer = mode
                        rankPage = 0
                    } label: {
                        Text(mode.rawValue)
                            .mono(13, .semibold)
                            .foregroundStyle(setsPer == mode ? Color.black : Theme.dim)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(setsPer == mode ? Color.white : Theme.panel, in: Capsule())
                    }
                }
            }
            YearStrip(sessions: sessions, selectedWeekStart: weekStart(offset: weekOffset), calendar: calendar)
            RankBars(rows: visibleRows, rankOffset: page * 5,
                     showGuides: metric == .sets, isVolume: metric == .volume,
                     guideLow: targetSetsMin, guideHigh: targetSetsMax)
            HStack(spacing: 10) {
                circleButton("chevron.left") { if rankPage > 0 { Haptics.select(); rankPage -= 1 } }
                circleButton("chevron.right") { if rankPage < pageCount - 1 { Haptics.select(); rankPage += 1 } }
                Spacer()
                if metric == .sets {
                    Button {
                        Haptics.open()
                        showActivities = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "line.diagonal")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.progress.opacity(0.7))
                            Text("\(Int(targetSetsMin)) - \(Int(targetSetsMax))")
                                .mono(13)
                                .foregroundStyle(Theme.text)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Theme.panel, in: Capsule())
                    }
                }
            }
            totalsBlock
        }
    }

    struct RankRowData: Identifiable {
        let id: String
        let name: String
        let value: Double
    }

    private var rankRows: [RankRowData] {
        let weekSessions = sessionsIn(week: weekOffset)
        func value(of sets: [SetEntry]) -> Double {
            switch metric {
            case .sets: return Double(sets.count)
            case .volume: return sets.reduce(0) { $0 + $1.weight * Double($1.reps) }
            case .reps: return Double(sets.reduce(0) { $0 + $1.reps })
            }
        }
        var rows: [RankRowData] = []
        if setsPer == .muscle {
            var lookup: [String: MuscleGroup] = [:]
            for definition in definitions { lookup[definition.name] = definition.muscle }
            var buckets: [MuscleGroup: [SetEntry]] = [:]
            for session in weekSessions {
                for exercise in session.exercises {
                    let muscle = lookup[exercise.exerciseName] ?? .other
                    buckets[muscle, default: []] += exercise.sets.filter { $0.countsForStats }
                }
            }
            rows = buckets.compactMap { muscle, sets in
                let v = value(of: sets)
                return v > 0 ? RankRowData(id: muscle.rawValue, name: muscle.rawValue.capitalized, value: v) : nil
            }
        } else {
            var buckets: [String: [SetEntry]] = [:]
            for session in weekSessions {
                for exercise in session.exercises {
                    buckets[exercise.exerciseName, default: []] += exercise.sets.filter { $0.countsForStats }
                }
            }
            rows = buckets.compactMap { name, sets in
                let v = value(of: sets)
                return v > 0 ? RankRowData(id: name, name: name, value: v) : nil
            }
        }
        return rows.sorted { $0.value > $1.value }
    }

    private var totalsBlock: some View {
        let weekSessions = sessionsIn(week: weekOffset)
        let sets = weekSessions.flatMap { $0.exercises }.flatMap { $0.sets }.filter { $0.countsForStats }
        let volume = sets.reduce(0.0) { $0 + $1.weight * Double($1.reps) }
        let reps = sets.reduce(0) { $0 + $1.reps }
        let exerciseCount = Set(weekSessions.flatMap { $0.exercises.map(\.exerciseName) }).count
        let durations = weekSessions.compactMap { $0.duration }
        let totalDuration = durations.reduce(0, +)
        return VStack(alignment: .leading, spacing: 8) {
            Text("TOTALS")
                .mono(12, .semibold)
                .foregroundStyle(Theme.dim)
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    totalRow("Sets:", "\(sets.count)")
                    totalRow("Volume:", "\(kFormat(volume)) lb")
                    totalRow("Reps:", "\(reps)")
                    totalRow("Exercises:", "\(exerciseCount)")
                }
                VStack(alignment: .leading, spacing: 6) {
                    totalRow("Sessions:", "\(weekSessions.count)")
                    totalRow("Duration:", totalDuration > 0 ? fmtDuration(totalDuration) : "—")
                    totalRow("Avg:", durations.isEmpty ? "—" : fmtDuration(totalDuration / Double(durations.count)))
                }
            }
        }
        .padding(.top, 4)
    }

    private func totalRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label).mono(13).foregroundStyle(Theme.dim)
            Text(value).mono(13, .semibold)
        }
    }

    private var weekShareText: String {
        let start = weekStart(offset: weekOffset)
        let weekSessions = sessionsIn(week: weekOffset)
        let sets = weekSessions.flatMap { $0.exercises }.flatMap { $0.sets }.filter { $0.countsForStats }
        let volume = sets.reduce(0.0) { $0 + $1.weight * Double($1.reps) }
        return "Week of \(start.formatted(date: .abbreviated, time: .omitted)): "
            + "\(sets.count) sets, \(kFormat(volume)) lb volume, \(weekSessions.count) sessions"
    }

    // MARK: - Routines

    /// Sets logged per muscle group in the current week (for the diagram).
    private func weeklyMuscleSets() -> [MuscleGroup: Int] {
        var lookup: [String: MuscleGroup] = [:]
        for definition in definitions { lookup[definition.name] = definition.muscle }
        var counts: [MuscleGroup: Int] = [:]
        for session in sessionsIn(week: 0) {
            for exercise in session.exercises {
                let muscle = lookup[exercise.exerciseName] ?? .other
                counts[muscle, default: 0] += exercise.sets.filter { $0.countsForStats }.count
            }
        }
        return counts
    }

    // MARK: - Measure

    private func measureEntries(_ kind: MeasureKind) -> [(date: Date, value: Double)] {
        switch kind {
        case .weight:
            return bodyWeights.map { ($0.date, $0.weight) }
        default:
            return measurements.filter { $0.typeRaw == kind.rawValue }.map { ($0.date, $0.value) }
        }
    }

    private func changePill(weeks: Int) -> String {
        let entries = measureEntries(measureKind)
        guard let latest = entries.last else { return "\(weeks)W: —" }
        let cutoff = calendar.date(byAdding: .day, value: -7 * weeks, to: latest.date) ?? latest.date
        guard let baseline = entries.last(where: { $0.date <= cutoff }) ?? entries.first,
              baseline.date < latest.date, baseline.value > 0 else { return "\(weeks)W: —" }
        let pct = (latest.value - baseline.value) / baseline.value * 100
        return String(format: "%dW: %@%.0f%%", weeks, pct >= 0 ? "+" : "", pct)
    }

    private var weeksMeasured: Int {
        guard let yearAgo = calendar.date(byAdding: .day, value: -365, to: .now) else { return 0 }
        let weeks = measureEntries(measureKind)
            .filter { $0.date >= yearAgo }
            .map { entry -> String in
                let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: entry.date)
                return "\(comps.yearForWeekOfYear ?? 0)-\(comps.weekOfYear ?? 0)"
            }
        return Set(weeks).count
    }

    private var measureSection: some View {
        let entries = measureEntries(measureKind)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Measure").mono(22, .bold)
                Spacer()
                ShareLink(item: measureShareText) {
                    pillLabel(icon: "square.and.arrow.up", text: "Share")
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(entries.last.map { fmtWeight($0.value) } ?? "—")
                        .mono(32, .bold)
                    Text(measureKind.unit)
                        .mono(18)
                        .foregroundStyle(Theme.dim)
                }
                if let latest = entries.last {
                    Text("Measured: \(latest.date.formatted(.dateTime.day().month(.abbreviated))) • \(weeksMeasured)/52 weeks ⇆")
                        .mono(13)
                        .foregroundStyle(Theme.dim)
                } else {
                    Text("no entries yet")
                        .mono(13)
                        .foregroundStyle(Theme.dim)
                }
            }
            HStack(spacing: 8) {
                ForEach([1, 4, 12], id: \.self) { weeks in
                    let selected = measureWindow == weeks
                    Button {
                        Haptics.select()
                        measureWindow = selected ? nil : weeks
                    } label: {
                        Text(changePill(weeks: weeks))
                            .mono(12, .semibold)
                            .foregroundStyle(selected ? .black : Theme.text)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(selected ? Color.white : Theme.panel, in: Capsule())
                    }
                }
                Spacer()
                circleButton("list.bullet") { showMeasureList = true }
                circleButton("plus") {
                    Haptics.open()
                    showLogMeasure = true
                }
            }
            MeasureTrendChart(entries: entries, unit: measureKind.unit,
                              calendar: calendar, windowWeeks: measureWindow)
                .id(measureKind)
            HStack(spacing: 10) {
                ForEach(MeasureKind.allCases) { kind in
                    measureCard(kind)
                }
            }
        }
    }

    private func measureCard(_ kind: MeasureKind) -> some View {
        let latest = measureEntries(kind).last
        let selected = measureKind == kind
        return Button {
            Haptics.select()
            measureKind = kind
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(kind.title)
                    .mono(11, .bold)
                    .foregroundStyle(selected ? Theme.blueText : Theme.dim)
                Text(latest.map { fmtWeight($0.value) + kind.unit } ?? "—")
                    .mono(16, .bold)
                    .foregroundStyle(Theme.text)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(selected ? Theme.blueCard : Theme.panel, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var measureShareText: String {
        let entries = measureEntries(measureKind)
        guard let latest = entries.last else { return "No \(measureKind.title.lowercased()) entries yet" }
        return "\(measureKind.title.capitalized): \(fmtWeight(latest.value)) \(measureKind.unit) "
            + "(measured \(latest.date.formatted(date: .abbreviated, time: .omitted)))"
    }

    // MARK: - Gym-days grid

    /// Distinct start-of-day dates (all years) with a completed workout — the
    /// lit cells in GymGridPager. Grid filters to its own year when rendering.
    private var gymDays: Set<Date> {
        Set(sessions.map { calendar.startOfDay(for: $0.date) })
    }

    // MARK: - Start pill + workout creation

    private var startPill: some View {
        Button {
            Haptics.impact()
            if let active = activeSessions.first {
                presented = active
            } else {
                showQuickStart = true
            }
        } label: {
            HStack(spacing: 10) {
                Text(activeSessions.isEmpty ? "Start" : "Resume")
                    .mono(17, .semibold)
                Image(systemName: activeSessions.isEmpty ? "plus" : "play.fill")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 30)
            .padding(.vertical, 14)
            .background(Theme.blue, in: Capsule())
            .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
        }
        .padding(.bottom, 4)
    }

    private func startEmpty() {
        let session = WorkoutSession()
        context.insert(session)
        presented = session
    }

    private func start(from template: RoutineTemplate) {
        if let active = activeSessions.first {
            presented = active
            return
        }
        let session = WorkoutSession(templateName: template.name)
        session.gym = template.location
        session.locationLabel = template.location?.label
        session.latitude = template.location?.latitude
        session.longitude = template.location?.longitude
        context.insert(session)
        for templateExercise in template.sortedExercises {
            let entry = ExerciseEntry(exerciseName: templateExercise.exerciseName, order: session.exercises.count)
            context.insert(entry)
            session.exercises.append(entry)
            let prev = previousSets(for: templateExercise.exerciseName, gym: template.location, context: context)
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
        presented = session
    }

    /// CLI verification: "--start-workout" opens an empty live workout,
    /// "--start-routine" starts one from the first routine.
    private func debugStart() {
        let args = CommandLine.arguments
        if args.contains("--measure-4w") { measureWindow = 4 }
        if args.contains("--log-measure") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { showLogMeasure = true }
        }
        if args.contains("--quick-start") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { showQuickStart = true }
            return
        }
        if args.contains("--open-activities") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { showActivities = true }
            return
        }
        guard args.contains("--start-workout") || args.contains("--start-routine") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            if args.contains("--start-routine"), let first = templates.first {
                start(from: first)
            } else {
                startEmpty()
            }
        }
    }

    // MARK: - Small controls

    private func pillLabel(icon: String, text: String, highlighted: Bool = false) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold))
            Text(text).mono(13, .semibold)
        }
        .foregroundStyle(highlighted ? Color.black : Theme.text)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(highlighted ? Color.white : Theme.panel, in: Capsule())
    }

    private func circleButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 38, height: 38)
                .background(Theme.panel, in: Circle())
        }
    }
}

// MARK: - Measurement trend chart (connected dots + scrub bubble)

struct MeasureTrendChart: View {
    let entries: [(date: Date, value: Double)]
    let unit: String
    let calendar: Calendar
    /// nil = fit the whole history; otherwise show the most recent N weeks.
    var windowWeeks: Int?

    @State private var selectedDate: Date?

    private struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
    }

    private var allPoints: [Point] {
        entries.enumerated().map { Point(id: $0.offset, date: $0.element.date, value: $0.element.value) }
    }

    /// X domain: a trailing window when a timeframe is selected, otherwise
    /// stretched to exactly fit the data (so it squishes as history grows).
    private var domain: ClosedRange<Date> {
        let now = Date.now
        if let weeks = windowWeeks {
            let start = calendar.date(byAdding: .day, value: -7 * weeks, to: now) ?? now
            return start...now.addingTimeInterval(43_200)
        }
        let dates = allPoints.map(\.date)
        guard let first = dates.min(), let last = dates.max() else {
            return now.addingTimeInterval(-604_800)...now
        }
        let span = last.timeIntervalSince(first)
        let pad = max(86_400 * 2, span * 0.04)
        return first.addingTimeInterval(-pad)...last.addingTimeInterval(pad)
    }

    private var points: [Point] {
        allPoints.filter { domain.contains($0.date) }
    }

    private var axisFormat: Date.FormatStyle {
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        if span <= 86_400 * 130 { return .dateTime.day().month(.abbreviated) }
        if span <= 86_400 * 370 { return .dateTime.month(.abbreviated) }
        return .dateTime.month(.abbreviated).year(.twoDigits)
    }

    /// Nearest data point to the scrub position.
    private var selectedPoint: Point? {
        guard let selectedDate else { return nil }
        return points.min {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        }
    }

    var body: some View {
        Chart {
            ForEach(points) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(Theme.blue)
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
                PointMark(
                    x: .value("Date", point.date),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(Theme.blue)
                .symbolSize(36)
            }
            if let selected = selectedPoint {
                RuleMark(x: .value("Selected", selected.date))
                    .foregroundStyle(Theme.dim.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    .annotation(
                        position: .top,
                        spacing: 6,
                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
                    ) {
                        VStack(spacing: 2) {
                            Text("\(fmtWeight(selected.value)) \(unit)")
                                .mono(13, .bold)
                                .foregroundStyle(Theme.text)
                            Text(selected.date.formatted(.dateTime.day().month(.abbreviated)))
                                .mono(10)
                                .foregroundStyle(Theme.dim)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 8))
                    }
                PointMark(
                    x: .value("Date", selected.date),
                    y: .value("Value", selected.value)
                )
                .foregroundStyle(.white)
                .symbolSize(70)
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) {
                AxisValueLabel(format: axisFormat)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.dim)
            }
        }
        .chartYAxis {
            AxisMarks { AxisGridLine().foregroundStyle(Theme.panel2) }
        }
        .frame(height: 150)
        .animation(.snappy, value: windowWeeks)
        .onAppear {
            // CLI verification: render the scrub bubble without a gesture.
            if CommandLine.arguments.contains("--select-chart") {
                selectedDate = points.last?.date
            }
        }
    }
}

// MARK: - Year strip (Jan–Dec, white bar = selected week)

struct YearStrip: View {
    let sessions: [WorkoutSession]
    let selectedWeekStart: Date
    let calendar: Calendar

    private var weekCounts: [Int] {
        var counts = Array(repeating: 0, count: 52)
        let year = calendar.component(.year, from: .now)
        for session in sessions where calendar.component(.year, from: session.date) == year {
            let week = min(52, max(1, calendar.component(.weekOfYear, from: session.date)))
            counts[week - 1] += 1
        }
        return counts
    }

    private var selectedIndex: Int? {
        guard calendar.component(.year, from: selectedWeekStart) == calendar.component(.year, from: .now)
        else { return nil }
        return min(52, max(1, calendar.component(.weekOfYear, from: selectedWeekStart))) - 1
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .center, spacing: 0) {
                ForEach(0..<52, id: \.self) { index in
                    let count = weekCounts[index]
                    let isSelected = index == selectedIndex
                    Capsule()
                        .fill(isSelected ? Color.white : Theme.dim.opacity(count > 0 ? 0.7 : 0))
                        .frame(width: isSelected ? 5 : 4,
                               height: isSelected ? 70 : min(44, 10 + CGFloat(count) * 8))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 76)
            HStack {
                Text("Jan")
                Spacer()
                Text("Apr")
                Spacer()
                Text("Jul")
                Spacer()
                Text("Oct")
                Spacer()
                Text("Dec")
            }
            .mono(13)
            .foregroundStyle(Theme.dim)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Ranked bars with 10–20 set guides

struct RankBars: View {
    let rows: [TrainHomeView.RankRowData]
    var rankOffset: Int = 0
    let showGuides: Bool
    let isVolume: Bool
    var guideLow: Double = 10
    var guideHigh: Double = 20

    var body: some View {
        if rows.isEmpty {
            Text("no sets logged this week")
                .mono(13)
                .foregroundStyle(Theme.dim)
                .padding(.vertical, 8)
        } else {
            let maxValue = rows.map(\.value).max() ?? 0
            let domain = showGuides ? max(guideHigh + 1, maxValue + 3) : max(1, maxValue * 1.25)
            GeometryReader { geo in
                let width = geo.size.width - 44
                // Value axis starts after the rank-badge area, mirroring the
                // original: chip width = base + value·unit, guides likewise.
                let base: CGFloat = 44
                let unit = (width - base) / CGFloat(domain)
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 10) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            // Full-width track (the "unfilled" part of the bar)
                            // with the value chip layered on top, like the original.
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(Color(white: 0.09))
                                HStack(spacing: 8) {
                                    Text("\(rankOffset + index + 1)")
                                        .mono(11, .semibold)
                                        .foregroundStyle(Theme.dim)
                                        .frame(width: 22, height: 22)
                                        .background(Color(white: 0.27), in: RoundedRectangle(cornerRadius: 6))
                                    Text(row.name)
                                        .mono(13, .semibold)
                                        .lineLimit(1)
                                        .fixedSize()
                                }
                                .padding(.leading, 8)
                                .padding(.trailing, 10)
                                .frame(height: 42)
                                .frame(minWidth: base + CGFloat(row.value) * unit,
                                       alignment: .leading)
                                .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 10))
                            }
                            .frame(height: 42)
                            .overlay(alignment: .trailing) {
                                Text(isVolume ? kFormat(row.value) : "\(Int(row.value))")
                                    .mono(14, .semibold)
                                    .padding(.trailing, 12)
                            }
                        }
                    }
                    // Bars reflow (widths + reorder) when the metric or week
                    // changes, instead of snapping to the new ranking.
                    .animation(.snappy(duration: 0.35), value: rows.map { "\($0.id):\($0.value)" })
                    if showGuides {
                        // Weekly-target goal zone: tinted band with dashed
                        // edges, drawn over the tracks so it stays visible.
                        let zoneStart = base + CGFloat(guideLow) * unit
                        let zoneEnd = base + CGFloat(guideHigh) * unit
                        Rectangle()
                            .fill(Theme.progress.opacity(0.07))
                            .frame(width: zoneEnd - zoneStart, height: geo.size.height)
                            .offset(x: zoneStart)
                            .allowsHitTesting(false)
                        ForEach([guideLow, guideHigh], id: \.self) { guide in
                            Path { path in
                                let x = base + CGFloat(guide) * unit
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: geo.size.height))
                            }
                            .stroke(Theme.progress.opacity(0.65),
                                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 6]))
                            .allowsHitTesting(false)
                        }
                    }
                }
            }
            .frame(height: CGFloat(rows.count) * 52)
        }
    }
}

// MARK: - Sheets

struct InfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let message: String

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(message)
                    .mono(14)
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .background(Theme.bg)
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

struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted }, sort: \WorkoutSession.date)
    private var sessions: [WorkoutSession]
    @Query(sort: \RoutineTemplate.order) private var templates: [RoutineTemplate]
    @Query(sort: \BodyWeightEntry.date) private var bodyWeights: [BodyWeightEntry]
    @Query(sort: \MeasurementEntry.date) private var measurements: [MeasurementEntry]
    @Query(sort: \ExerciseDefinition.name) private var definitions: [ExerciseDefinition]

    var body: some View {
        NavigationStack {
            List {
                Section("UNITS") {
                    LabeledContent {
                        Text("lb").mono(13, .semibold)
                    } label: {
                        Text("WEIGHT").mono(13).foregroundStyle(Theme.dim)
                    }
                }
                Section("DATA") {
                    ShareLink(item: buildExportJSON(sessions: sessions, templates: templates,
                                                    bodyWeights: bodyWeights, measurements: measurements,
                                                    definitions: definitions)) {
                        Text("EXPORT ALL DATA (JSON)")
                            .mono(13, .semibold)
                            .foregroundStyle(Theme.accent)
                    }
                }
                Section("SIGNING") {
                    Text("Free-tier build: re-run from Xcode every 7 days to renew the provisioning profile. Your data is kept.")
                        .mono(12)
                        .foregroundStyle(Theme.dim)
                }
                Section("ABOUT") {
                    Text("StrongSplit personal clone — local only, no account, no subscription.")
                        .mono(12)
                        .foregroundStyle(Theme.dim)
                }
                Section("ACKNOWLEDGEMENTS") {
                    Text("Anatomical muscle diagram vector data derived from react-muscle-highlighter by soroojshehryar, © soroojshehryar, MIT License. github.com/soroojshehryar/react-muscle-highlighter")
                        .mono(11)
                        .foregroundStyle(Theme.dim)
                }
            }
            .terminalList()
            .navigationTitle("SETTINGS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("CLOSE") { dismiss() }.mono(13, .semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
    }
}

struct MeasurementListSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let kind: MeasureKind
    @Query(sort: \BodyWeightEntry.date, order: .reverse) private var bodyWeights: [BodyWeightEntry]
    @Query(sort: \MeasurementEntry.date, order: .reverse) private var measurements: [MeasurementEntry]

    var body: some View {
        NavigationStack {
            List {
                if kind == .weight {
                    ForEach(bodyWeights) { entry in
                        row(entry.date, entry.weight)
                    }
                    .onDelete { offsets in
                        for index in offsets { context.delete(bodyWeights[index]) }
                    }
                } else {
                    let filtered = measurements.filter { $0.typeRaw == kind.rawValue }
                    ForEach(filtered) { entry in
                        row(entry.date, entry.value)
                    }
                    .onDelete { offsets in
                        for index in offsets { context.delete(filtered[index]) }
                    }
                }
            }
            .terminalList()
            .navigationTitle("\(kind.title) LOG")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("CLOSE") { dismiss() }.mono(13, .semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
    }

    private func row(_ date: Date, _ value: Double) -> some View {
        HStack {
            Text(date.formatted(date: .abbreviated, time: .shortened))
                .mono(12)
                .foregroundStyle(Theme.dim)
            Spacer()
            Text("\(fmtWeight(value)) \(kind.unit)")
                .mono(13, .semibold)
        }
    }
}
