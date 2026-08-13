import Foundation
import SwiftData
import CoreLocation

// MARK: - Enums

enum MuscleGroup: String, CaseIterable, Codable, Identifiable {
    case chest, back, shoulders, biceps, triceps, forearms
    case quads, hamstrings, glutes, calves, core, other

    var id: String { rawValue }
    var label: String { rawValue.uppercased() }

    /// Coarse body part, mirroring the original app's taxonomy
    /// (e.g. "Legs > Quadriceps").
    var bodyPart: BodyPart {
        switch self {
        case .quads, .hamstrings, .glutes, .calves: return .legs
        case .back: return .back
        case .chest: return .chest
        case .shoulders: return .shoulders
        case .biceps, .triceps, .forearms: return .arms
        case .core: return .abs
        case .other: return .other
        }
    }
}

enum BodyPart: String, CaseIterable, Identifiable {
    case legs = "Legs", back = "Back", chest = "Chest"
    case shoulders = "Shoulders", arms = "Arms", abs = "Abs", other = "Other"

    var id: String { rawValue }

    /// How many of our muscle groups roll up into this body part —
    /// used for the "4/6 muscles" line on session muscle cards.
    var muscleCount: Int {
        MuscleGroup.allCases.filter { $0.bodyPart == self }.count
    }

    var symbol: String {
        switch self {
        case .legs: return "figure.walk"
        case .back: return "figure.rower"
        case .chest: return "figure.strengthtraining.traditional"
        case .shoulders: return "figure.arms.open"
        case .arms: return "dumbbell.fill"
        case .abs: return "figure.core.training"
        case .other: return "figure.mixed.cardio"
        }
    }
}

enum SetType: String, CaseIterable, Codable {
    case normal, warmup, drop, failure

    /// Marker shown on the set-number button; normal sets show their number instead.
    var marker: String? {
        switch self {
        case .normal: return nil
        case .warmup: return "W"
        case .drop: return "D"
        case .failure: return "F"
        }
    }

    var next: SetType {
        switch self {
        case .normal: return .warmup
        case .warmup: return .drop
        case .drop: return .failure
        case .failure: return .normal
        }
    }
}

// MARK: - Workout models

@Model
final class WorkoutSession {
    var date: Date
    var endDate: Date?
    var templateName: String?
    var notes: String
    var isCompleted: Bool
    /// Snapshot of the routine's gym, copied at start so a completed session's
    /// map stays stable even if the gym is later edited or deleted.
    var locationLabel: String?
    var latitude: Double?
    var longitude: Double?
    /// The gym this workout was performed at (nil = untagged). Used to scope
    /// per-exercise progress/PRs to a location. The snapshot fields above remain
    /// even if this gym is later deleted (relationship nullifies).
    @Relationship var gym: GymLocation?
    @Relationship(deleteRule: .cascade) var exercises: [ExerciseEntry]

    init(date: Date = .now, templateName: String? = nil) {
        self.date = date
        self.endDate = nil
        self.templateName = templateName
        self.notes = ""
        self.isCompleted = false
        self.exercises = []
    }

    /// Session's snapshot coordinate, if one was recorded.
    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var sortedExercises: [ExerciseEntry] {
        exercises.sorted { $0.order < $1.order }
    }

    var totalVolume: Double {
        exercises.flatMap { $0.sets }
            .filter { $0.countsForStats }
            .reduce(0) { $0 + $1.weight * Double($1.reps) }
    }

    var duration: TimeInterval? {
        endDate.map { $0.timeIntervalSince(date) }
    }
}

@Model
final class ExerciseEntry {
    var exerciseName: String
    var order: Int
    var notes: String
    @Relationship(deleteRule: .cascade) var sets: [SetEntry]

    init(exerciseName: String, order: Int) {
        self.exerciseName = exerciseName
        self.order = order
        self.notes = ""
        self.sets = []
    }

    var sortedSets: [SetEntry] {
        sets.sorted { $0.setNumber < $1.setNumber }
    }
}

@Model
final class SetEntry {
    var setNumber: Int
    var weight: Double
    var reps: Int
    var rpe: Double?
    var typeRaw: String
    var completed: Bool
    var restSeconds: Int = 90

    init(setNumber: Int, weight: Double = 0, reps: Int = 0, type: SetType = .normal) {
        self.setNumber = setNumber
        self.weight = weight
        self.reps = reps
        self.rpe = nil
        self.typeRaw = type.rawValue
        self.completed = false
        self.restSeconds = 90
    }

    var type: SetType {
        get { SetType(rawValue: typeRaw) ?? .normal }
        set { typeRaw = newValue.rawValue }
    }

    /// Only checked-off working sets count toward volume/PR math,
    /// matching the original Strongsplit's stats behavior.
    var countsForStats: Bool {
        completed && type != .warmup && reps > 0 && weight > 0
    }

    /// Brzycki estimated one-rep max — the original Strongsplit's default
    /// formula (235×8 → 291.7, matching its "1RM: 291.5lb" pill).
    var estimated1RM: Double {
        reps >= 36 ? weight * 2 : weight * 36.0 / (37.0 - Double(reps))
    }
}

// MARK: - Routine models

@Model
final class RoutineTemplate {
    var name: String
    var createdAt: Date
    var order: Int
    /// The gym this routine variant belongs to. Multiple templates sharing a
    /// `name` at different `location`s are the "same workout at different gyms".
    /// nil = no gym assigned (legacy routines migrate to this).
    @Relationship var location: GymLocation?
    @Relationship(deleteRule: .cascade) var exercises: [TemplateExercise]

    init(name: String, order: Int) {
        self.name = name
        self.createdAt = .now
        self.order = order
        self.exercises = []
    }

    var sortedExercises: [TemplateExercise] {
        exercises.sorted { $0.order < $1.order }
    }
}

/// A reusable gym. Defined once, attached to any number of routine variants.
/// `latitude`/`longitude` are nil for a label-only gym (no map pin).
@Model
final class GymLocation {
    var label: String
    var latitude: Double?
    var longitude: Double?
    var createdAt: Date
    var order: Int
    /// Routines assigned to this gym (inverse of RoutineTemplate.location).
    @Relationship(inverse: \RoutineTemplate.location) var routines: [RoutineTemplate]
    /// Sessions performed at this gym (inverse of WorkoutSession.gym). Nullifies
    /// on delete — sessions keep their snapshot label.
    @Relationship(inverse: \WorkoutSession.gym) var sessions: [WorkoutSession]

    init(label: String, latitude: Double? = nil, longitude: Double? = nil, order: Int = 0) {
        self.label = label
        self.latitude = latitude
        self.longitude = longitude
        self.createdAt = .now
        self.order = order
        self.routines = []
        self.sessions = []
    }

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

@Model
final class TemplateExercise {
    var exerciseName: String
    var targetSets: Int
    var targetReps: Int
    var order: Int

    init(exerciseName: String, targetSets: Int = 3, targetReps: Int = 8, order: Int) {
        self.exerciseName = exerciseName
        self.targetSets = targetSets
        self.targetReps = targetReps
        self.order = order
    }
}

// MARK: - Body weight

@Model
final class BodyWeightEntry {
    var date: Date
    var weight: Double

    init(date: Date = .now, weight: Double) {
        self.date = date
        self.weight = weight
    }
}

// MARK: - Body measurements (body fat %, waist)

@Model
final class MeasurementEntry {
    var date: Date
    var typeRaw: String
    var value: Double

    init(date: Date = .now, kind: MeasureKind, value: Double) {
        self.date = date
        self.typeRaw = kind.rawValue
        self.value = value
    }
}

enum MeasureKind: String, CaseIterable, Identifiable {
    case weight, bodyFat, waist

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weight: return "WEIGHT"
        case .bodyFat: return "BODY FAT"
        case .waist: return "WAIST"
        }
    }

    var unit: String {
        switch self {
        case .weight: return "lb"
        case .bodyFat: return "%"
        case .waist: return "\""
        }
    }
}

// MARK: - Exercise library

@Model
final class ExerciseDefinition {
    var name: String
    var muscleRaw: String
    var isCustom: Bool

    init(name: String, muscle: MuscleGroup, isCustom: Bool) {
        self.name = name
        self.muscleRaw = muscle.rawValue
        self.isCustom = isCustom
    }

    var muscle: MuscleGroup {
        get { MuscleGroup(rawValue: muscleRaw) ?? .other }
        set { muscleRaw = newValue.rawValue }
    }
}
