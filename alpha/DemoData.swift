import Foundation
import SwiftData

/// Seeds sample data when the app is launched with the `--demo` argument
/// (used to preview the UI in the simulator). Never runs on a normal launch.
enum DemoData {
    static func seedIfRequested(context: ModelContext) {
        guard CommandLine.arguments.contains("--demo") else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<WorkoutSession>())) ?? 0
        guard existing == 0 else { return }

        let routines: [(String, [(String, Int, Int)])] = [
            ("lower", [("Leg Press", 2, 10), ("Leg Curl", 2, 12), ("Squat", 3, 8),
                       ("Romanian Deadlift", 3, 10), ("Standing Calf Raise", 3, 15),
                       ("Barbell Row", 2, 10), ("Crunch", 2, 15)]),
            ("push", [("Dumbbell Shoulder Press", 2, 10), ("Incline Bench Press", 2, 8),
                      ("Lateral Raise", 3, 15), ("Triceps Pushdown", 3, 12), ("Chest Fly", 2, 12)]),
            ("upper", [("Dumbbell Shoulder Press", 1, 10), ("Lat Pulldown", 1, 10),
                       ("Bench Press", 3, 8), ("Barbell Row", 3, 10), ("Barbell Curl", 2, 12),
                       ("Skull Crusher", 2, 12), ("Face Pull", 2, 15), ("Lateral Raise", 2, 15),
                       ("Hammer Curl", 2, 12), ("Wrist Curl", 3, 15), ("Reverse Curl", 2, 12)]),
        ]
        for (index, (name, exercises)) in routines.enumerated() {
            let template = RoutineTemplate(name: name, order: index)
            context.insert(template)
            for (exerciseIndex, (exerciseName, sets, reps)) in exercises.enumerated() {
                let te = TemplateExercise(exerciseName: exerciseName, targetSets: sets,
                                          targetReps: reps, order: exerciseIndex)
                context.insert(te)
                template.exercises.append(te)
            }
        }

        // Sessions: 3 this week, 4 last week.
        let plan: [(daysAgo: Int, routine: Int)] = [
            (0, 2), (1, 1), (2, 0),
            (7, 2), (8, 1), (10, 0), (12, 2),
        ]
        for (daysAgo, routineIndex) in plan {
            let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
            let session = WorkoutSession(date: date, templateName: routines[routineIndex].0)
            session.isCompleted = true
            session.endDate = date.addingTimeInterval(TimeInterval(4200 + daysAgo * 300))
            context.insert(session)
            for (exerciseIndex, (exerciseName, sets, reps)) in routines[routineIndex].1.enumerated() {
                let entry = ExerciseEntry(exerciseName: exerciseName, order: exerciseIndex)
                context.insert(entry)
                session.exercises.append(entry)
                for setIndex in 0..<sets {
                    let set = SetEntry(setNumber: setIndex + 1,
                                       weight: Double(60 + (exerciseIndex * 25 + daysAgo * 5) % 120),
                                       reps: max(5, reps - setIndex))
                    set.completed = true
                    context.insert(set)
                    entry.sets.append(set)
                }
            }
        }

        // Body weight across the year.
        for (daysAgo, weight) in [(180, 152.0), (90, 150.5), (30, 148.2), (21, 147.9),
                                  (14, 147.5), (7, 146.9), (1, 146.8)] {
            let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
            context.insert(BodyWeightEntry(date: date, weight: weight))
        }
    }
}
