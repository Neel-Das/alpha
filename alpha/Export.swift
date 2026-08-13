import Foundation

// Codable snapshot of the whole store, shared by the settings sheet
// and the STATS tab export.

private struct ExportSet: Codable {
    var setNumber: Int
    var weight: Double
    var reps: Int
    var rpe: Double?
    var type: String
}

private struct ExportExercise: Codable {
    var name: String
    var notes: String
    var sets: [ExportSet]
}

private struct ExportSession: Codable {
    var date: Date
    var endDate: Date?
    var name: String?
    var notes: String
    var exercises: [ExportExercise]
}

private struct ExportTemplateExercise: Codable {
    var name: String
    var targetSets: Int
    var targetReps: Int
}

private struct ExportTemplate: Codable {
    var name: String
    var exercises: [ExportTemplateExercise]
}

private struct ExportMeasurement: Codable {
    var date: Date
    var kind: String
    var value: Double
}

private struct ExportPayload: Codable {
    var exportedAt: Date
    var unit: String
    var sessions: [ExportSession]
    var routines: [ExportTemplate]
    var measurements: [ExportMeasurement]
    var customExercises: [String]
}

func buildExportJSON(
    sessions: [WorkoutSession],
    templates: [RoutineTemplate],
    bodyWeights: [BodyWeightEntry],
    measurements: [MeasurementEntry],
    definitions: [ExerciseDefinition]
) -> String {
    let payload = ExportPayload(
        exportedAt: .now,
        unit: "lb",
        sessions: sessions.map { session in
            ExportSession(
                date: session.date,
                endDate: session.endDate,
                name: session.templateName,
                notes: session.notes,
                exercises: session.sortedExercises.map { exercise in
                    ExportExercise(
                        name: exercise.exerciseName,
                        notes: exercise.notes,
                        sets: exercise.sortedSets.map { set in
                            ExportSet(setNumber: set.setNumber, weight: set.weight,
                                      reps: set.reps, rpe: set.rpe, type: set.typeRaw)
                        }
                    )
                }
            )
        },
        routines: templates.map { template in
            ExportTemplate(
                name: template.name,
                exercises: template.sortedExercises.map {
                    ExportTemplateExercise(name: $0.exerciseName, targetSets: $0.targetSets, targetReps: $0.targetReps)
                }
            )
        },
        measurements: bodyWeights.map { ExportMeasurement(date: $0.date, kind: "weight", value: $0.weight) }
            + measurements.map { ExportMeasurement(date: $0.date, kind: $0.typeRaw, value: $0.value) },
        customExercises: definitions.filter(\.isCustom).map(\.name)
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    guard let encoded = try? encoder.encode(payload) else { return "{}" }
    return String(data: encoded, encoding: .utf8) ?? "{}"
}

/// 26900 → "26.9k", 35000 → "35k"
func kFormat(_ value: Double) -> String {
    guard value >= 1000 else { return fmtWeight(value) }
    let thousands = (value / 100).rounded() / 10
    return fmtWeight(thousands) + "k"
}
