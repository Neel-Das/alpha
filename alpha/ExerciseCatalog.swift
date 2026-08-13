import Foundation

/// Preset exercise library seeded into SwiftData on first launch.
enum ExerciseCatalog {
    static let presets: [(String, MuscleGroup)] = [
        // Chest
        ("Bench Press", .chest),
        ("Incline Bench Press", .chest),
        ("Dumbbell Bench Press", .chest),
        ("Incline Dumbbell Press", .chest),
        ("Chest Fly", .chest),
        ("Cable Crossover", .chest),
        ("Push Up", .chest),
        ("Dip", .chest),
        // Back
        ("Deadlift", .back),
        ("Barbell Row", .back),
        ("Dumbbell Row", .back),
        ("Lat Pulldown", .back),
        ("Pull Up", .back),
        ("Chin Up", .back),
        ("Seated Cable Row", .back),
        ("T-Bar Row", .back),
        ("Rack Pull", .back),
        // Shoulders
        ("Overhead Press", .shoulders),
        ("Dumbbell Shoulder Press", .shoulders),
        ("Arnold Press", .shoulders),
        ("Lateral Raise", .shoulders),
        ("Front Raise", .shoulders),
        ("Rear Delt Fly", .shoulders),
        ("Face Pull", .shoulders),
        ("Shrug", .shoulders),
        // Biceps
        ("Barbell Curl", .biceps),
        ("Dumbbell Curl", .biceps),
        ("Hammer Curl", .biceps),
        ("Preacher Curl", .biceps),
        ("Cable Curl", .biceps),
        ("Incline Dumbbell Curl", .biceps),
        // Triceps
        ("Triceps Pushdown", .triceps),
        ("Skull Crusher", .triceps),
        ("Overhead Triceps Extension", .triceps),
        ("Close-Grip Bench Press", .triceps),
        // Forearms
        ("Wrist Curl", .forearms),
        ("Reverse Curl", .forearms),
        // Quads
        ("Squat", .quads),
        ("Front Squat", .quads),
        ("Leg Press", .quads),
        ("Leg Extension", .quads),
        ("Bulgarian Split Squat", .quads),
        ("Lunge", .quads),
        ("Hack Squat", .quads),
        ("Goblet Squat", .quads),
        // Hamstrings
        ("Romanian Deadlift", .hamstrings),
        ("Leg Curl", .hamstrings),
        ("Good Morning", .hamstrings),
        ("Stiff-Leg Deadlift", .hamstrings),
        // Glutes
        ("Hip Thrust", .glutes),
        ("Glute Bridge", .glutes),
        ("Cable Kickback", .glutes),
        // Calves
        ("Standing Calf Raise", .calves),
        ("Seated Calf Raise", .calves),
        // Core
        ("Plank", .core),
        ("Crunch", .core),
        ("Cable Crunch", .core),
        ("Hanging Leg Raise", .core),
        ("Russian Twist", .core),
        ("Ab Wheel Rollout", .core),
    ]
}
