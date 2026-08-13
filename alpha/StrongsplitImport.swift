import Foundation
import SwiftData

/// Seeds the store with the user's real data exported from the original
/// Strongsplit app (strongsplit_sessions_2026-07-10.csv). Runs once, on the
/// first launch of a fresh install (no sessions and no routines yet).
/// Routines are derived from the first performance of each routine, which
/// matches the original app's routine screen exactly.
enum StrongsplitImport {
    /// Bump when the embedded session/bodyweight data changes so existing
    /// installs re-import it (see reseedDataIfOutdated).
    static let dataVersion = 1
    private static let dataVersionKey = "sessionDataSeedVersion"

    static func seedIfNeeded(context: ModelContext) {
        guard !CommandLine.arguments.contains("--demo") else { return }
        let sessionCount = (try? context.fetchCount(FetchDescriptor<WorkoutSession>())) ?? 0
        let templateCount = (try? context.fetchCount(FetchDescriptor<RoutineTemplate>())) ?? 0
        guard sessionCount == 0, templateCount == 0 else { return }

        importCustomExercises(context: context)
        let rows = parse()
        importSessions(rows, context: context)
        seedRoutines(context: context)

        importBodyWeights(context: context)
        // Fresh install is already current — don't re-seed on next launch.
        UserDefaults.standard.set(dataVersion, forKey: dataVersionKey)
    }

    /// Runs on every launch: if the stored data-seed version is behind, wipe
    /// existing sessions + bodyweight + measurements and re-import the
    /// canonical history. Routines and custom exercises are left to their
    /// own seeds. Use to correct a stale/placeholder install without the
    /// user having to delete and reinstall the app.
    static func reseedDataIfOutdated(context: ModelContext) {
        guard !CommandLine.arguments.contains("--demo") else { return }
        let stored = UserDefaults.standard.integer(forKey: dataVersionKey)
        guard stored < dataVersion else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<WorkoutSession>())) ?? 0
        // Nothing to migrate on a brand-new store — seedIfNeeded handles that.
        guard existing > 0 else {
            UserDefaults.standard.set(dataVersion, forKey: dataVersionKey)
            return
        }
        for s in (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? [] { context.delete(s) }
        for b in (try? context.fetch(FetchDescriptor<BodyWeightEntry>())) ?? [] { context.delete(b) }
        for m in (try? context.fetch(FetchDescriptor<MeasurementEntry>())) ?? [] { context.delete(m) }
        importCustomExercises(context: context)
        importSessions(parse(), context: context)
        importBodyWeights(context: context)
        UserDefaults.standard.set(dataVersion, forKey: dataVersionKey)
    }

    /// Bodyweight history transcribed from the user's Weight Progress lists
    /// (2025–2026) and the original app's July 2026 Measure detail
    /// (year, month, day, hour, minute, lb). Entries without a recorded
    /// time default to 9:00.
    private static let bodyWeights: [(y: Int, m: Int, d: Int, hh: Int, mm: Int, weight: Double)] = [
        // 2025 (Weight Progress list)
        (2025, 6, 8, 9, 0, 150.0),
        (2025, 6, 12, 9, 0, 148.3),
        (2025, 6, 14, 9, 0, 146.2),
        (2025, 6, 15, 9, 0, 145.1),
        (2025, 6, 22, 9, 0, 146.9),
        (2025, 7, 1, 9, 0, 143.1),
        (2025, 7, 4, 9, 0, 147.4),
        (2025, 7, 6, 9, 0, 143.6),
        (2025, 7, 16, 9, 0, 143.4),
        (2025, 7, 25, 9, 0, 144.3),
        (2025, 8, 31, 9, 0, 145.1),
        (2025, 11, 7, 9, 0, 149.1),
        (2025, 11, 9, 9, 0, 147.9),
        (2025, 12, 21, 9, 0, 150.2),
        // 2026 (Weight Progress history)
        (2026, 1, 3, 9, 0, 152.4),
        (2026, 3, 11, 9, 0, 149.8),
        (2026, 6, 4, 9, 0, 149.4),
        (2026, 6, 15, 9, 0, 148.0),
        (2026, 6, 19, 9, 0, 149.1),
        (2026, 6, 23, 9, 0, 148.6),
        (2026, 6, 24, 9, 0, 147.7),
        (2026, 6, 25, 9, 0, 146.2),
        (2026, 6, 26, 9, 0, 145.4),
        (2026, 6, 27, 9, 0, 146.4),
        (2026, 6, 29, 9, 0, 146.8),
        (2026, 6, 30, 9, 0, 147.0),
        // July 2026 (original app's Measure detail, real timestamps)
        (2026, 7, 2, 9, 29, 147.7),
        (2026, 7, 3, 9, 33, 147.3),
        (2026, 7, 4, 10, 50, 146.4),
        (2026, 7, 5, 9, 39, 147.4),
        (2026, 7, 6, 8, 39, 148.1),
        (2026, 7, 7, 9, 8, 146.3),
        (2026, 7, 8, 10, 39, 146.4),
        (2026, 7, 9, 0, 0, 145.9),
    ]

    private static func importBodyWeights(context: ModelContext) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        for entry in bodyWeights {
            let comps = DateComponents(year: entry.y, month: entry.m, day: entry.d,
                                       hour: entry.hh, minute: entry.mm)
            guard let date = calendar.date(from: comps) else { continue }
            context.insert(BodyWeightEntry(date: date, weight: entry.weight))
        }
    }

    // MARK: - Parsing

    private struct Row {
        let start: Date
        let end: Date
        let routine: String
        let exercise: String
        let setIndex: Int
        let type: SetType
        let completed: Bool
        let weight: Double
        let reps: Int
        let rest: Int
    }

    private static func parse() -> [Row] {
        let iso = ISO8601DateFormatter()
        var rows: [Row] = []
        for line in csv.split(separator: "\n").dropFirst() {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 11,
                  let start = iso.date(from: fields[0]),
                  let end = iso.date(from: fields[1]),
                  let setIndex = Int(fields[4]),
                  let weight = Double(fields[8]),
                  let reps = Int(fields[9]) else { continue }
            let type: SetType
            switch fields[5] {
            case "warmup": type = .warmup
            case "drop": type = .drop
            case "failure": type = .failure
            default: type = .normal
            }
            rows.append(Row(start: start, end: end, routine: fields[2], exercise: fields[3],
                            setIndex: setIndex, type: type, completed: fields[6] == "true",
                            weight: weight, reps: reps, rest: Int(fields[10]) ?? 90))
        }
        return rows
    }

    // MARK: - Sessions

    private static func importSessions(_ rows: [Row], context: ModelContext) {
        var sessionKeys: [Date] = []
        var rowsBySession: [Date: [Row]] = [:]
        for row in rows {
            if rowsBySession[row.start] == nil { sessionKeys.append(row.start) }
            rowsBySession[row.start, default: []].append(row)
        }
        for key in sessionKeys {
            guard let sessionRows = rowsBySession[key], let first = sessionRows.first else { continue }
            let session = WorkoutSession(date: first.start, templateName: first.routine)
            session.endDate = first.end
            session.isCompleted = true
            context.insert(session)
            var entries: [String: ExerciseEntry] = [:]
            for row in sessionRows {
                let entry: ExerciseEntry
                if let existing = entries[row.exercise] {
                    entry = existing
                } else {
                    entry = ExerciseEntry(exerciseName: row.exercise, order: session.exercises.count)
                    context.insert(entry)
                    session.exercises.append(entry)
                    entries[row.exercise] = entry
                }
                let set = SetEntry(setNumber: row.setIndex + 1, weight: row.weight,
                                   reps: row.reps, type: row.type)
                set.completed = row.completed
                set.restSeconds = row.rest
                context.insert(set)
                entry.sets.append(set)
            }
        }
    }

    // MARK: - Routines (the user's canonical routine definitions)

    /// Bump this when `routineDefinitions` changes so existing installs
    /// re-seed their routines on next launch (see reseedRoutinesIfOutdated).
    static let routinesVersion = 2
    private static let routinesVersionKey = "routinesSeedVersion"

    /// (routine name, [(exercise, target sets, target reps)]) — transcribed
    /// from the user's routine export (exercise, set_index count, reps).
    /// Rest is a flat 180s (3m) across all sets per the export.
    private static let routineDefinitions: [(name: String, exercises: [(String, Int, Int)])] = [
        ("upper", [
            ("Machine Shoulder Press", 1, 6),
            ("Lat Pulldown", 1, 8),
            ("Cable Lateral Raise", 1, 9),
            ("Seated Machine Row", 1, 9),
            ("Incline Dumbbell Press", 1, 9),
            ("Dumbbell Preacher Curl", 1, 7),
            ("Machine Chest Fly", 1, 10),
            ("Tricep Pushdown", 1, 6),
            ("Dumbbell Wrist Curl", 1, 7),
            ("Barbell Wrist Curl Behind the Back", 1, 10),
            ("Reverse Cable Crossover", 1, 7),
        ]),
        ("lower", [
            ("Leg Press", 2, 8),
            ("Seated Leg Curl", 2, 8),
            ("Leg Extension", 2, 8),
            ("Hip Adduction Machine", 2, 8),
            ("Standing Calf Raise", 2, 15),
            ("Back Extension", 2, 15),
            ("Machine Crunch", 2, 8),
        ]),
        ("push", [
            ("Machine Shoulder Press", 2, 8),
            ("Incline Bench Press", 2, 8),
            ("Tricep Pushdown", 2, 6),
            ("Machine Chest Fly", 2, 10),
            ("Cable Lateral Raise", 2, 9),
        ]),
    ]

    private static func seedRoutines(context: ModelContext) {
        for (index, def) in routineDefinitions.enumerated() {
            let template = RoutineTemplate(name: def.name, order: index)
            context.insert(template)
            for (exerciseIndex, ex) in def.exercises.enumerated() {
                let te = TemplateExercise(exerciseName: ex.0, targetSets: ex.1,
                                          targetReps: ex.2, order: exerciseIndex)
                context.insert(te)
                template.exercises.append(te)
            }
        }
        UserDefaults.standard.set(routinesVersion, forKey: routinesVersionKey)
    }

    /// Runs on every launch: if the stored routine-seed version is behind the
    /// current one, replaces all routines with the canonical definitions.
    /// Only touches RoutineTemplate/TemplateExercise — session history,
    /// measurements, and custom exercises are left untouched.
    static func reseedRoutinesIfOutdated(context: ModelContext) {
        guard !CommandLine.arguments.contains("--demo") else { return }
        let stored = UserDefaults.standard.integer(forKey: routinesVersionKey)
        guard stored < routinesVersion else { return }
        let existing = (try? context.fetch(FetchDescriptor<RoutineTemplate>())) ?? []
        // Nothing to migrate on a brand-new store — seedIfNeeded handles that.
        guard !existing.isEmpty else { return }
        for template in existing { context.delete(template) }
        importCustomExercises(context: context)   // ensure custom exercises exist
        seedRoutines(context: context)
    }

    // MARK: - Custom exercise definitions

    private static let customExercises: [(String, MuscleGroup)] = [
        ("Seated Leg Curl", .hamstrings),
        ("Hip Adduction Machine", .glutes),
        ("Back Extension", .back),
        ("Machine Crunch", .core),
        ("Machine Shoulder Press", .shoulders),
        ("Cable Lateral Raise", .shoulders),
        ("Seated Machine Row", .back),
        ("Dumbbell Preacher Curl", .biceps),
        ("Machine Chest Fly", .chest),
        ("Reverse Cable Crossover", .shoulders),
        ("Tricep Pushdown", .triceps),
        ("Dumbbell Wrist Curl", .forearms),
        ("Barbell Wrist Curl Behind the Back", .forearms),
    ]

    private static func importCustomExercises(context: ModelContext) {
        let existing = Set(((try? context.fetch(FetchDescriptor<ExerciseDefinition>())) ?? []).map(\.name))
        for (name, muscle) in customExercises where !existing.contains(name) {
            context.insert(ExerciseDefinition(name: name, muscle: muscle, isCustom: true))
        }
    }

    // MARK: - Data (verbatim from strongsplit_sessions_2026-07-10.csv)

    private static let csv = """
start_time,end_time,routine,exercise,set_index,set_type,is_completed,complete_time,weight_lb,reps,rest_s
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Leg Press,0,working,true,2026-07-04T22:28:43Z,235,8,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Leg Press,1,working,true,2026-07-04T22:28:46Z,235,8,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Seated Leg Curl,0,working,true,2026-07-04T22:28:59Z,145,8,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Seated Leg Curl,1,working,true,2026-07-04T22:34:39Z,145,8,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Leg Extension,0,working,true,2026-07-04T22:38:22Z,160,8,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Leg Extension,1,working,true,2026-07-04T22:42:12Z,160,8,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Hip Adduction Machine,0,working,false,,65,8,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Hip Adduction Machine,1,working,false,,65,8,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Standing Calf Raise,0,working,true,2026-07-04T23:03:26Z,90,15,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Standing Calf Raise,1,working,true,2026-07-04T23:03:28Z,90,15,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Back Extension,0,working,true,2026-07-04T22:54:39Z,45,15,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Back Extension,1,working,false,,45,15,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Machine Crunch,0,working,true,2026-07-04T22:54:31Z,45,8,90
2026-07-04T22:16:16Z,2026-07-04T23:03:43Z,lower,Machine Crunch,1,working,true,2026-07-04T22:54:32Z,45,8,90
2026-07-05T18:14:13Z,2026-07-05T19:40:28Z,upper,Machine Shoulder Press,0,working,true,2026-07-05T18:21:27Z,100,6,90
2026-07-05T18:14:13Z,2026-07-05T19:40:28Z,upper,Lat Pulldown,0,working,true,2026-07-05T18:28:32Z,160,8,90
2026-07-05T18:14:13Z,2026-07-05T19:40:28Z,upper,Cable Lateral Raise,0,working,true,2026-07-05T18:34:40Z,19,9,90
2026-07-05T18:14:13Z,2026-07-05T19:40:28Z,upper,Seated Machine Row,0,working,true,2026-07-05T18:47:03Z,290,9,90
2026-07-05T18:14:13Z,2026-07-05T19:40:28Z,upper,Incline Dumbbell Press,0,working,true,2026-07-05T18:53:20Z,95,9,90
2026-07-05T18:14:13Z,2026-07-05T19:40:28Z,upper,Dumbbell Preacher Curl,0,working,true,2026-07-05T19:10:47Z,50,7,90
2026-07-05T18:14:13Z,2026-07-05T19:40:28Z,upper,Machine Chest Fly,0,working,true,2026-07-05T19:15:39Z,33,10,90
2026-07-05T18:14:13Z,2026-07-05T19:40:28Z,upper,Reverse Cable Crossover,0,working,true,2026-07-05T19:23:01Z,18,7,90
2026-07-05T18:14:13Z,2026-07-05T19:40:28Z,upper,Tricep Pushdown,0,working,true,2026-07-05T19:02:23Z,23,6,90
2026-07-05T18:14:13Z,2026-07-05T19:40:28Z,upper,Dumbbell Wrist Curl,0,working,true,2026-07-05T19:31:36Z,15,7,90
2026-07-05T18:14:13Z,2026-07-05T19:40:28Z,upper,Barbell Wrist Curl Behind the Back,0,working,true,2026-07-05T19:39:55Z,25,10,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Leg Press,0,working,true,2026-07-07T23:34:36Z,315,6,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Seated Leg Curl,0,working,true,2026-07-07T23:11:27Z,160,10,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Seated Leg Curl,1,working,true,2026-07-07T23:28:50Z,160,10,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Leg Extension,0,working,true,2026-07-07T23:40:42Z,170,10,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Leg Extension,1,working,true,2026-07-07T23:54:09Z,170,5,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Hip Adduction Machine,0,working,false,,65,8,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Hip Adduction Machine,1,working,false,,65,8,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Standing Calf Raise,0,working,true,2026-07-08T00:07:25Z,90,15,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Standing Calf Raise,1,working,true,2026-07-08T00:10:23Z,90,15,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Back Extension,0,working,true,2026-07-08T00:28:44Z,45,7,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Back Extension,1,working,false,,45,7,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Machine Crunch,0,working,true,2026-07-08T00:20:05Z,190,8,90
2026-07-07T23:10:55Z,2026-07-08T00:32:30Z,lower,Machine Crunch,1,working,true,2026-07-08T00:21:42Z,190,9,90
2026-07-08T21:42:24Z,2026-07-08T22:41:01Z,push,Machine Shoulder Press,0,working,true,2026-07-08T21:45:02Z,95,8,90
2026-07-08T21:42:24Z,2026-07-08T22:41:01Z,push,Machine Shoulder Press,1,working,true,2026-07-08T21:53:03Z,95,5,90
2026-07-08T21:42:24Z,2026-07-08T22:41:01Z,push,Incline Bench Press,0,working,true,2026-07-08T21:55:04Z,155,8,90
2026-07-08T21:42:24Z,2026-07-08T22:41:01Z,push,Incline Bench Press,1,working,true,2026-07-08T21:55:04Z,155,8,90
2026-07-08T21:42:24Z,2026-07-08T22:41:01Z,push,Tricep Pushdown,0,working,true,2026-07-08T22:08:12Z,20,8,90
2026-07-08T21:42:24Z,2026-07-08T22:41:01Z,push,Tricep Pushdown,1,working,true,2026-07-08T22:13:51Z,25,5,90
2026-07-08T21:42:24Z,2026-07-08T22:41:01Z,push,Machine Chest Fly,0,working,true,2026-07-08T22:30:31Z,28,6,90
2026-07-08T21:42:24Z,2026-07-08T22:41:01Z,push,Machine Chest Fly,1,working,true,2026-07-08T22:33:40Z,28,7,90
2026-07-08T21:42:24Z,2026-07-08T22:41:01Z,push,Cable Lateral Raise,0,working,true,2026-07-08T22:36:54Z,19,8,90
2026-07-08T21:42:24Z,2026-07-08T22:41:01Z,push,Cable Lateral Raise,1,working,true,2026-07-08T22:40:31Z,19,7,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Machine Shoulder Press,0,working,false,,100,6,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Lat Pulldown,0,working,true,2026-07-10T06:57:48Z,140,12,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Lat Pulldown,1,working,true,2026-07-10T06:58:00Z,160,6,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Cable Lateral Raise,0,working,false,,19,9,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Seated Machine Row,0,working,true,2026-07-10T06:59:03Z,300,8,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Seated Machine Row,1,working,true,2026-07-10T06:59:12Z,300,7,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Incline Dumbbell Press,0,working,false,,95,9,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Dumbbell Preacher Curl,0,working,true,2026-07-10T06:59:32Z,50,8,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Dumbbell Preacher Curl,1,working,true,2026-07-10T06:59:39Z,50,6,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Machine Chest Fly,0,working,false,,33,10,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Reverse Cable Crossover,0,working,false,,18,7,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Tricep Pushdown,0,working,false,,23,6,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Dumbbell Wrist Curl,0,working,true,2026-07-10T07:00:09Z,18,7,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Dumbbell Wrist Curl,1,working,true,2026-07-10T07:00:13Z,18,7,90
2026-07-10T06:57:20Z,2026-07-10T07:00:45Z,upper,Barbell Wrist Curl Behind the Back,0,working,true,2026-07-10T07:00:33Z,25,10,90
"""
}
