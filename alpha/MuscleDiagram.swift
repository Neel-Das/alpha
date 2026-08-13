import SwiftUI
import UIKit

/// "Muscles hit this week" diagram at the top of the Train page: a single
/// anatomical figure the user drags left/right to twist between front and
/// back. Muscle groups are color-coded by the sets logged this week: light
/// red (untrained) → yellow → green (weekly target reached). Anatomy vector
/// data from MuscleAnatomyData.swift.
struct MuscleDiagramSection: View {
    let setsPerMuscle: [MuscleGroup: Int]
    let target: Double

    @State private var rotationY: Double = 0
    @State private var dragStart: Double = 0
    @State private var lastHapticFace = 0

    private let sensitivity = 0.6      // degrees per point dragged
    /// Seconds of release momentum folded into the snap decision. Higher =
    /// a gentler flick is enough to flip faces.
    private let flickCoast = 0.3

    /// −1 (fully back) … +1 (fully front), from the current spin angle.
    private var facing: Double { cos(rotationY * .pi / 180) }
    private var showingFront: Bool { facing >= 0 }

    var body: some View {
        ZStack {
            figure(front: true)
                .opacity(frontOpacity)
                .rotation3DEffect(.degrees(rotationY),
                                  axis: (x: 0, y: 1, z: 0), perspective: 0.3)
            figure(front: false)
                .opacity(1 - frontOpacity)
                .rotation3DEffect(.degrees(rotationY + 180),
                                  axis: (x: 0, y: 1, z: 0), perspective: 0.3)
        }
        .frame(height: 300)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { value in
                    rotationY = dragStart + Double(value.translation.width) * sensitivity
                    hapticIfCrossed()
                }
                .onEnded { value in
                    // Commit on projected momentum, not just where the finger
                    // stopped: a quick flick carries past the 90° edge on its
                    // own, so a fast swipe flips faces without having to twist
                    // the figure more than halfway. Clamped to one face per
                    // gesture so a hard flick can't spin through several.
                    let velocity = Double(value.velocity.width) * sensitivity
                    let projected = rotationY + velocity * flickCoast
                    let reachable = min(max(projected, rotationY - 180), rotationY + 180)
                    let snapped = (reachable / 180).rounded() * 180

                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        rotationY = snapped
                    }
                    dragStart = snapped
                    // Keep the crossing-haptic state in sync when a flick flips
                    // the face without the drag itself passing the edge.
                    lastHapticFace = cos(snapped * .pi / 180) >= 0 ? 1 : -1
                    Haptics.snap()
                }
        )
        .onAppear {
            // CLI verification hook: --muscle-rotation <deg> sets the angle.
            let args = CommandLine.arguments
            if let i = args.firstIndex(of: "--muscle-rotation"), args.count > i + 1,
               let deg = Double(args[i + 1]) {
                rotationY = deg
                dragStart = deg
            }
        }
    }

    /// Smooth crossfade centered on the 90°/270° edges, biased so a face is
    /// fully opaque through most of its half-turn.
    private var frontOpacity: Double {
        let f = (facing + 1) / 2            // 0…1
        return min(1, max(0, (f - 0.4) / 0.2))
    }

    private func figure(front: Bool) -> some View {
        MuscleFigure(front: front, setsPerMuscle: setsPerMuscle, target: target)
            .padding(.horizontal, 12)
    }

    private func hapticIfCrossed() {
        let face = showingFront ? 1 : -1
        if face != lastHapticFace {
            lastHapticFace = face
            Haptics.tick()
        }
    }
}

/// One side (front or back) of the anatomical figure, drawn with the ported
/// SVG muscle paths over a faint body-outline silhouette.
struct MuscleFigure: View {
    let front: Bool
    let setsPerMuscle: [MuscleGroup: Int]
    let target: Double

    /// Muscles start light red (untrained) and shift red → yellow → green as
    /// the week's sets climb toward the goal, reaching green once the target
    /// weekly volume is hit. Encodes progress against the 10–20 set band.
    private func fill(_ muscle: MuscleGroup) -> Color {
        let sets = Double(setsPerMuscle[muscle] ?? 0)
        let p = min(1.0, sets / max(target, 1))   // 0 (none) … 1 (goal reached)
        let hue = 0.33 * p                          // 0=red → ~0.16 yellow → 0.33=green
        let saturation = 0.60 + 0.25 * p            // deeper red when low, vivid green at goal
        let brightness = 0.70 + 0.10 * p            // darker at the red end, brightening toward green
        return Color(hue: hue, saturation: saturation, brightness: brightness)
    }

    /// Repo slug → app MuscleGroup. Several slugs fold into one group
    /// (obliques+abs → core; trapezius+upper-back+lower-back → back).
    private static let slugToMuscle: [String: MuscleGroup] = [
        "chest": .chest, "obliques": .core, "abs": .core,
        "biceps": .biceps, "triceps": .triceps, "deltoids": .shoulders,
        "quadriceps": .quads, "forearm": .forearms,
        "trapezius": .back, "upper-back": .back, "lower-back": .back,
        "gluteal": .glutes, "hamstring": .hamstrings, "calves": .calves,
    ]

    var body: some View {
        Canvas { ctx, size in
            let regions = front ? MuscleAnatomy.front : MuscleAnatomy.back
            let outline = front ? MuscleAnatomy.frontOutline : MuscleAnatomy.backOutline
            let xOffset: CGFloat = front ? 0 : -MuscleAnatomy.backXOffset

            // Fit the 724×1448 design space into the canvas, centered.
            let vbW = MuscleAnatomy.viewBoxWidth
            let vbH = MuscleAnatomy.viewBoxHeight
            let scale = min(size.width / vbW, size.height / vbH)
            let ox = (size.width - vbW * scale) / 2
            let oy = (size.height - vbH * scale) / 2
            let transform = CGAffineTransform(translationX: ox, y: oy)
                .scaledBy(x: scale, y: scale)
                .translatedBy(x: xOffset, y: 0)

            // Faint silhouette outline underneath.
            var outlinePath = SVGPath.parse(outline).applying(transform)
            ctx.stroke(outlinePath, with: .color(Color(white: 0.16)), lineWidth: 1)
            ctx.fill(outlinePath, with: .color(Color(white: 0.10)))
            // (re-stroke over the fill so the edge stays crisp)
            outlinePath = SVGPath.parse(outline).applying(transform)
            ctx.stroke(outlinePath, with: .color(Color(white: 0.20)), lineWidth: 1.2)

            // Muscle regions on top, colored by weekly sets.
            for (slug, region) in regions {
                let muscle = Self.slugToMuscle[slug] ?? .other
                let color = fill(muscle)
                for d in region.allPaths {
                    let path = SVGPath.parse(d).applying(transform)
                    ctx.fill(path, with: .color(color))
                    ctx.stroke(path, with: .color(Color(white: 0.08)), lineWidth: 0.5)
                }
            }
        }
    }
}
