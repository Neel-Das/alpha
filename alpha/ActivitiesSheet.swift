import SwiftUI

/// Replica of the original's ACTIVITIES screen (opened from the goal-range
/// pill): weekly target ranges plus step options. Each target row opens the
/// same ruler-picker interaction as the set editor.
struct ActivitiesSheet: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage("targetSetsMin") private var setsMin = 10.0
    @AppStorage("targetSetsMax") private var setsMax = 20.0
    @AppStorage("targetDurationMin") private var durationMin = 150.0   // minutes
    @AppStorage("targetDurationMax") private var durationMax = 300.0
    @AppStorage("targetCaloriesMin") private var caloriesMin = 1600.0
    @AppStorage("targetCaloriesMax") private var caloriesMax = 2200.0
    @AppStorage("targetDistanceMin") private var distanceMin = 5.0     // miles
    @AppStorage("targetDistanceMax") private var distanceMax = 10.0
    @AppStorage("targetStepsMin") private var stepsMin = 35000.0
    @AppStorage("targetStepsMax") private var stepsMax = 49000.0
    @AppStorage("stepsIncludeDistance") private var includeDistance = false
    @AppStorage("stepsShowAsSession") private var showAsSession = false

    @State private var editing: TargetKind?

    enum TargetKind: String, CaseIterable, Identifiable {
        case sets, duration, calories, distance, steps
        var id: String { rawValue }

        var title: String {
            switch self {
            case .sets: return "Sets Per Muscle"
            case .duration: return "Active Duration"
            case .calories: return "Calories Burned"
            case .distance: return "Distance"
            case .steps: return "Step Count"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("ACTIVITIES").mono(15, .bold)
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.dim)
                            .frame(width: 40, height: 40)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("WEEKLY TARGETS")
                        .mono(11, .semibold)
                        .foregroundStyle(Theme.dim)
                        .padding(.leading, 4)
                    card {
                        ForEach(Array(TargetKind.allCases.enumerated()), id: \.element.id) { index, kind in
                            if index > 0 { rowDivider }
                            Button {
                                Haptics.open()
                                editing = kind
                            } label: {
                                row(kind.title, rangeText(kind))
                            }
                        }
                    }
                    Text("STEPS")
                        .mono(11, .semibold)
                        .foregroundStyle(Theme.dim)
                        .padding(.leading, 4)
                        .padding(.top, 14)
                    card {
                        Button {
                            Haptics.select()
                            includeDistance.toggle()
                        } label: {
                            row("Include distance", includeDistance ? "Enabled" : "Disabled")
                        }
                        rowDivider
                        Button {
                            Haptics.select()
                            showAsSession.toggle()
                        } label: {
                            row("Show as session", showAsSession ? "Enabled" : "Disabled")
                        }
                    }
                }
                .padding(16)
            }
        }
        .background(Theme.bg)
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
        .sheet(item: $editing) { kind in
            TargetRangeEditorSheet(
                title: kind.title,
                minValue: minBinding(kind),
                maxValue: maxBinding(kind),
                config: config(kind)
            )
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(Color(white: 0.10), in: RoundedRectangle(cornerRadius: 18))
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Color(white: 0.16))
            .frame(height: 1)
            .padding(.leading, 16)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 16))
                .foregroundStyle(Theme.text)
            Spacer()
            Text(value)
                .mono(14)
                .foregroundStyle(Theme.dim)
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .contentShape(Rectangle())
    }

    private func rangeText(_ kind: TargetKind) -> String {
        let config = config(kind)
        return "\(config.format(minBinding(kind).wrappedValue)) - \(config.format(maxBinding(kind).wrappedValue))"
    }

    private func minBinding(_ kind: TargetKind) -> Binding<Double> {
        switch kind {
        case .sets: return $setsMin
        case .duration: return $durationMin
        case .calories: return $caloriesMin
        case .distance: return $distanceMin
        case .steps: return $stepsMin
        }
    }

    private func maxBinding(_ kind: TargetKind) -> Binding<Double> {
        switch kind {
        case .sets: return $setsMax
        case .duration: return $durationMax
        case .calories: return $caloriesMax
        case .distance: return $distanceMax
        case .steps: return $stepsMax
        }
    }

    private func config(_ kind: TargetKind) -> TargetConfig {
        switch kind {
        case .sets:
            return TargetConfig(step: 1, bigAdjust: 5, smallAdjust: 1, majorEvery: 5,
                                format: { "\(Int($0))" })
        case .duration:
            return TargetConfig(step: 15, bigAdjust: 60, smallAdjust: 15, majorEvery: 4,
                                format: { fmtDuration($0 * 60) })
        case .calories:
            return TargetConfig(step: 50, bigAdjust: 200, smallAdjust: 50, majorEvery: 4,
                                format: { kFormat($0) })
        case .distance:
            return TargetConfig(step: 0.5, bigAdjust: 5, smallAdjust: 1, majorEvery: 2,
                                format: { "\(fmtWeight($0))mi" })
        case .steps:
            return TargetConfig(step: 500, bigAdjust: 5000, smallAdjust: 1000, majorEvery: 2,
                                format: { kFormat($0) })
        }
    }
}

struct TargetConfig {
    let step: Double
    let bigAdjust: Double
    let smallAdjust: Double
    let majorEvery: Int
    let format: (Double) -> String
}

// MARK: - Min/max ruler editor (same interaction as the set picker)

struct TargetRangeEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @Binding var minValue: Double
    @Binding var maxValue: Double
    let config: TargetConfig

    @State private var bound: Bound = .min

    enum Bound: String {
        case min = "MIN", max = "MAX"
    }

    private var current: Binding<Double> {
        switch bound {
        case .min:
            return Binding(
                get: { minValue },
                set: { minValue = min(max(0, $0), maxValue) }
            )
        case .max:
            return Binding(
                get: { maxValue },
                set: { maxValue = max(max(0, $0), minValue) }
            )
        }
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                Text(title.uppercased())
                    .mono(12, .bold)
                    .foregroundStyle(Theme.dim)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Theme.panel2, in: Capsule())
                Text(bound.rawValue)
                    .mono(12, .bold)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.white, in: Capsule())
                Spacer()
            }
            HStack {
                VStack(spacing: 10) {
                    adjustButton("-\(config.format(config.bigAdjust))") { adjust(-config.bigAdjust) }
                    adjustButton("-\(config.format(config.smallAdjust))") { adjust(-config.smallAdjust) }
                }
                Spacer()
                Text(config.format(current.wrappedValue))
                    .mono(40, .bold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer()
                VStack(spacing: 10) {
                    adjustButton("+\(config.format(config.bigAdjust))") { adjust(config.bigAdjust) }
                    adjustButton("+\(config.format(config.smallAdjust))") { adjust(config.smallAdjust) }
                }
            }
            RulerSlider(
                value: current,
                step: config.step,
                majorEvery: config.majorEvery,
                pxPerTick: 14,
                range: 0...10_000_000,
                labelFormat: config.format
            )
            .frame(height: 62)
            HStack(spacing: 8) {
                boundPill(.min)
                boundPill(.max)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 34)
                        .background(Theme.blue, in: Capsule())
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(Color(white: 0.05))
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
    }

    private func adjust(_ delta: Double) {
        Haptics.tick()
        current.wrappedValue = current.wrappedValue + delta
    }

    private func adjustButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .mono(12, .semibold)
                .foregroundStyle(Theme.dim)
                .frame(width: 64, height: 34)
                .background(Theme.panel2.opacity(0.5), in: Capsule())
        }
    }

    private func boundPill(_ target: Bound) -> some View {
        Button {
            Haptics.select()
            bound = target
        } label: {
            Text("\(target.rawValue) \(config.format(target == .min ? minValue : maxValue))")
                .mono(12, .semibold)
                .foregroundStyle(bound == target ? .black : Theme.dim)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(bound == target ? Color.white : Theme.panel2, in: Capsule())
        }
    }
}
