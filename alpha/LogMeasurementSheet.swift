import SwiftUI
import SwiftData

/// Logs a new bodyweight / body fat / waist entry using the same
/// ruler-picker interaction as the workout set editor (big value,
/// ±big/±small buttons, draggable ruler, fraction ruler for weight).
struct LogMeasurementSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let kind: MeasureKind
    let lastValue: Double?

    @State private var value: Double

    init(kind: MeasureKind, lastValue: Double?) {
        self.kind = kind
        self.lastValue = lastValue
        self._value = State(initialValue: lastValue ?? Self.defaultValue(for: kind))
    }

    private static func defaultValue(for kind: MeasureKind) -> Double {
        switch kind {
        case .weight: return 150
        case .bodyFat: return 20
        case .waist: return 32
        }
    }

    private var usesFraction: Bool { kind == .weight }

    private var mainStep: Double {
        switch kind {
        case .weight: return 1
        case .bodyFat: return 0.1
        case .waist: return 0.25
        }
    }
    private var majorEvery: Int {
        switch kind {
        case .weight: return 5
        case .bodyFat: return 10
        case .waist: return 4
        }
    }
    private var bigAdjust: Double {
        switch kind {
        case .weight: return 1
        case .bodyFat: return 5
        case .waist: return 2
        }
    }
    private var smallAdjust: Double {
        switch kind {
        case .weight: return 0.1
        case .bodyFat: return 1
        case .waist: return 0.5
        }
    }

    private var wholePart: Double { value.rounded(.down) }
    private var fractionPart: Double { value - wholePart }

    private var mainBinding: Binding<Double> {
        Binding(
            get: { usesFraction ? wholePart : value },
            set: { newWhole in
                value = usesFraction ? max(0, newWhole) + fractionPart : max(0, newWhole)
            }
        )
    }

    private var fractionBinding: Binding<Double> {
        Binding(
            get: { fractionPart },
            set: { value = wholePart + $0 }
        )
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                Text("LOG")
                    .mono(12, .bold)
                    .foregroundStyle(Theme.dim)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Theme.panel2, in: Capsule())
                Text(kind.title)
                    .mono(12, .bold)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.white, in: Capsule())
                Spacer()
            }
            if usesFraction {
                RulerSlider(
                    value: fractionBinding,
                    step: 0.1,
                    majorEvery: 2,
                    pxPerTick: 24,
                    range: 0...0.9,
                    labelFormat: { ".\(Int(($0 * 10).rounded()))" }
                )
                .frame(height: 46)
            }
            HStack {
                VStack(spacing: 10) {
                    adjustButton("-\(fmtWeight(bigAdjust))") { adjust(-bigAdjust) }
                    adjustButton("-\(fmtWeight(smallAdjust))") { adjust(-smallAdjust) }
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(fmtWeight(value)).mono(44, .bold)
                    Text(kind.unit).mono(20).foregroundStyle(Theme.dim)
                }
                Spacer()
                VStack(spacing: 10) {
                    adjustButton("+\(fmtWeight(bigAdjust))") { adjust(bigAdjust) }
                    adjustButton("+\(fmtWeight(smallAdjust))") { adjust(smallAdjust) }
                }
            }
            RulerSlider(
                value: mainBinding,
                step: mainStep,
                majorEvery: majorEvery,
                pxPerTick: 14,
                range: 0...1000,
                labelFormat: { fmtWeight($0) }
            )
            .frame(height: 62)
            HStack {
                if let lastValue {
                    Text("Last: \(fmtWeight(lastValue)) \(kind.unit)")
                        .mono(12)
                        .foregroundStyle(Theme.dim)
                }
                Spacer()
                Button {
                    save()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                        Text("SAVE").mono(13, .bold)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Theme.blue, in: Capsule())
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(Color(white: 0.05))
        .presentationDetents([.height(360)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .fontDesign(.monospaced)
    }

    private func adjust(_ delta: Double) {
        Haptics.tick()
        value = max(0, value + delta)
    }

    private func adjustButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .mono(13, .semibold)
                .foregroundStyle(Theme.dim)
                .frame(width: 60, height: 34)
                .background(Theme.panel2.opacity(0.5), in: Capsule())
        }
    }

    private func save() {
        guard value > 0 else { return }
        if kind == .weight {
            context.insert(BodyWeightEntry(weight: value))
        } else {
            context.insert(MeasurementEntry(kind: kind, value: value))
        }
        HealthKitManager.shared.saveMeasurement(kind: kind, value: value, date: .now)
        Haptics.success()
        dismiss()
    }
}
