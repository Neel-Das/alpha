import Foundation

/// Anatomical region a movement belongs to — used only to group the movement
/// picker into sections.
enum MovementRegion: String, CaseIterable, Identifiable {
    case push = "Push", pull = "Pull", arms = "Arms", legs = "Legs", core = "Core"
    var id: String { rawValue }
    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// A "base movement" = the primary joint action / movement pattern an exercise
/// trains, independent of the specific implement. Picking a movement (e.g.
/// Elbow Flexion) surfaces every exercise that trains it, ranked by how often
/// you've done them. This is the scientific spine of the location-first flow:
/// classification is by primary joint action (biomechanics), finer than muscle
/// groups so "elbow flexion" and "elbow extension" are distinct.
///
/// Compound lifts are filed under their *defining* action (Squat → knee+hip
/// extension pattern; Deadlift → hip hinge), the convention used in strength
/// science's fundamental-movement-pattern framework.
enum Movement: String, CaseIterable, Identifiable {
    // Push
    case horizontalPress        // shoulder horizontal flexion + elbow extension
    case chestFly               // shoulder horizontal adduction (isolation)
    case verticalPress          // shoulder flexion + abduction (overhead)
    case lateralRaise           // shoulder abduction
    case frontRaise             // shoulder flexion (isolation)
    // Pull
    case verticalPull           // shoulder adduction / extension (overhead pull)
    case horizontalPull         // shoulder extension + scapular retraction (row)
    case rearDelt               // shoulder horizontal abduction
    case shrug                  // scapular elevation
    // Arms
    case elbowFlexion           // biceps
    case elbowExtension         // triceps
    case wristFlexion           // wrist flexion
    case wristExtension         // wrist extension / radial deviation
    // Legs
    case squat                  // bilateral knee + hip extension
    case lunge                  // single-leg knee + hip extension
    case kneeExtension          // knee extension (isolation)
    case hipHinge               // hip extension via hinge (deadlift pattern)
    case kneeFlexion            // knee flexion (hamstring curl)
    case hipExtension           // hip extension (glute-dominant, short lever)
    case calfRaise              // ankle plantarflexion
    // Core
    case spinalFlexion          // trunk flexion (crunch)
    case hipFlexion             // hip flexion (leg raise)
    case antiExtension          // isometric anti-extension brace
    case rotation               // trunk rotation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .horizontalPress: return "Horizontal Press"
        case .chestFly:        return "Chest Fly"
        case .verticalPress:   return "Overhead Press"
        case .lateralRaise:    return "Lateral Raise"
        case .frontRaise:      return "Front Raise"
        case .verticalPull:    return "Vertical Pull"
        case .horizontalPull:  return "Row"
        case .rearDelt:        return "Rear Delt"
        case .shrug:           return "Shrug"
        case .elbowFlexion:    return "Elbow Flexion"
        case .elbowExtension:  return "Elbow Extension"
        case .wristFlexion:    return "Wrist Flexion"
        case .wristExtension:  return "Wrist Extension"
        case .squat:           return "Squat"
        case .lunge:           return "Lunge"
        case .kneeExtension:   return "Knee Extension"
        case .hipHinge:        return "Hip Hinge"
        case .kneeFlexion:     return "Knee Flexion"
        case .hipExtension:    return "Hip Extension"
        case .calfRaise:       return "Calf Raise"
        case .spinalFlexion:   return "Spinal Flexion"
        case .hipFlexion:      return "Hip Flexion"
        case .antiExtension:   return "Core Brace"
        case .rotation:        return "Rotation"
        }
    }

    /// The joint action, shown as a subtitle so the taxonomy is legible.
    var jointAction: String {
        switch self {
        case .horizontalPress: return "Shoulder horiz. flexion"
        case .chestFly:        return "Shoulder horiz. adduction"
        case .verticalPress:   return "Shoulder flexion + abduction"
        case .lateralRaise:    return "Shoulder abduction"
        case .frontRaise:      return "Shoulder flexion"
        case .verticalPull:    return "Shoulder adduction"
        case .horizontalPull:  return "Shoulder extension + retraction"
        case .rearDelt:        return "Shoulder horiz. abduction"
        case .shrug:           return "Scapular elevation"
        case .elbowFlexion:    return "Elbow flexion"
        case .elbowExtension:  return "Elbow extension"
        case .wristFlexion:    return "Wrist flexion"
        case .wristExtension:  return "Wrist extension"
        case .squat:           return "Knee + hip extension"
        case .lunge:           return "Single-leg knee + hip ext."
        case .kneeExtension:   return "Knee extension"
        case .hipHinge:        return "Hip extension (hinge)"
        case .kneeFlexion:     return "Knee flexion"
        case .hipExtension:    return "Hip extension (glute)"
        case .calfRaise:       return "Ankle plantarflexion"
        case .spinalFlexion:   return "Trunk flexion"
        case .hipFlexion:      return "Hip flexion"
        case .antiExtension:   return "Anti-extension (isometric)"
        case .rotation:        return "Trunk rotation"
        }
    }

    var symbol: String {
        switch self {
        case .horizontalPress, .chestFly: return "figure.strengthtraining.traditional"
        case .verticalPress, .lateralRaise, .frontRaise: return "figure.arms.open"
        case .verticalPull, .horizontalPull, .rearDelt, .shrug: return "figure.rower"
        case .elbowFlexion, .elbowExtension, .wristFlexion, .wristExtension: return "dumbbell.fill"
        case .squat, .lunge, .kneeExtension: return "figure.walk"
        case .hipHinge, .hipExtension, .kneeFlexion: return "figure.strengthtraining.functional"
        case .calfRaise: return "figure.step.training"
        case .spinalFlexion, .hipFlexion, .antiExtension, .rotation: return "figure.core.training"
        }
    }

    var region: MovementRegion {
        switch self {
        case .horizontalPress, .chestFly, .verticalPress, .lateralRaise, .frontRaise:
            return .push
        case .verticalPull, .horizontalPull, .rearDelt, .shrug:
            return .pull
        case .elbowFlexion, .elbowExtension, .wristFlexion, .wristExtension:
            return .arms
        case .squat, .lunge, .kneeExtension, .hipHinge, .kneeFlexion, .hipExtension, .calfRaise:
            return .legs
        case .spinalFlexion, .hipFlexion, .antiExtension, .rotation:
            return .core
        }
    }

    static func inRegion(_ region: MovementRegion) -> [Movement] {
        allCases.filter { $0.region == region }
    }
}

/// Primary-movement classification for every preset exercise. Unknown/custom
/// exercises fall back to a movement inferred from their muscle group.
enum MovementMap {
    static let byExercise: [String: Movement] = [
        // Push — chest / shoulders
        "Bench Press": .horizontalPress,
        "Incline Bench Press": .horizontalPress,
        "Dumbbell Bench Press": .horizontalPress,
        "Incline Dumbbell Press": .horizontalPress,
        "Push Up": .horizontalPress,
        "Dip": .horizontalPress,
        "Close-Grip Bench Press": .horizontalPress,
        "Chest Fly": .chestFly,
        "Cable Crossover": .chestFly,
        "Overhead Press": .verticalPress,
        "Dumbbell Shoulder Press": .verticalPress,
        "Arnold Press": .verticalPress,
        "Lateral Raise": .lateralRaise,
        "Front Raise": .frontRaise,
        // Pull — back
        "Lat Pulldown": .verticalPull,
        "Pull Up": .verticalPull,
        "Chin Up": .verticalPull,
        "Barbell Row": .horizontalPull,
        "Dumbbell Row": .horizontalPull,
        "Seated Cable Row": .horizontalPull,
        "T-Bar Row": .horizontalPull,
        "Rear Delt Fly": .rearDelt,
        "Face Pull": .rearDelt,
        "Shrug": .shrug,
        // Arms
        "Barbell Curl": .elbowFlexion,
        "Dumbbell Curl": .elbowFlexion,
        "Hammer Curl": .elbowFlexion,
        "Preacher Curl": .elbowFlexion,
        "Cable Curl": .elbowFlexion,
        "Incline Dumbbell Curl": .elbowFlexion,
        "Triceps Pushdown": .elbowExtension,
        "Skull Crusher": .elbowExtension,
        "Overhead Triceps Extension": .elbowExtension,
        "Wrist Curl": .wristFlexion,
        "Reverse Curl": .wristExtension,
        // Legs
        "Squat": .squat,
        "Front Squat": .squat,
        "Leg Press": .squat,
        "Hack Squat": .squat,
        "Goblet Squat": .squat,
        "Lunge": .lunge,
        "Bulgarian Split Squat": .lunge,
        "Leg Extension": .kneeExtension,
        "Deadlift": .hipHinge,
        "Romanian Deadlift": .hipHinge,
        "Stiff-Leg Deadlift": .hipHinge,
        "Good Morning": .hipHinge,
        "Rack Pull": .hipHinge,
        "Leg Curl": .kneeFlexion,
        "Hip Thrust": .hipExtension,
        "Glute Bridge": .hipExtension,
        "Cable Kickback": .hipExtension,
        "Standing Calf Raise": .calfRaise,
        "Seated Calf Raise": .calfRaise,
        // Core
        "Plank": .antiExtension,
        "Ab Wheel Rollout": .antiExtension,
        "Crunch": .spinalFlexion,
        "Cable Crunch": .spinalFlexion,
        "Hanging Leg Raise": .hipFlexion,
        "Russian Twist": .rotation,
    ]

    /// Fallback for custom exercises (only a muscle group is known).
    static func fallback(for muscle: MuscleGroup) -> Movement {
        switch muscle {
        case .chest:      return .horizontalPress
        case .back:       return .horizontalPull
        case .shoulders:  return .verticalPress
        case .biceps:     return .elbowFlexion
        case .triceps:    return .elbowExtension
        case .forearms:   return .wristFlexion
        case .quads:      return .squat
        case .hamstrings: return .kneeFlexion
        case .glutes:     return .hipExtension
        case .calves:     return .calfRaise
        case .core, .other: return .antiExtension
        }
    }

    static func movement(forExercise name: String, muscle: MuscleGroup) -> Movement {
        byExercise[name] ?? fallback(for: muscle)
    }
}
