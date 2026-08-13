import SwiftUI
import WidgetKit
import ActivityKit

// Local palette mirror (the widget target can't see the app's Theme.swift).
private enum W {
    static let blue = Color(red: 0.23, green: 0.42, blue: 0.85)
    static let accent = Color(red: 0.702, green: 0.353, blue: 0.784) // #B35AC8
    static let warn = Color(red: 0.98, green: 0.82, blue: 0.30)       // REST yellow
    static let text = Color(white: 0.96)
    static let dim = Color(white: 0.55)
    static let track = Color(white: 0.26)
}

private func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    .system(size: size, weight: weight, design: .monospaced)
}

/// True when the rest window is set and still in the future at render time.
private func resting(_ s: WorkoutActivityAttributes.ContentState) -> Bool {
    guard let end = s.restEnd else { return false }
    return end > .now
}

// MARK: - Building blocks

/// Blue fill over a gray track — the clean bar from the revamped design.
private struct ProgressBar: View {
    let percent: Int
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(W.track)
                Capsule().fill(W.blue)
                    .frame(width: max(10, geo.size.width * CGFloat(percent) / 100))
                    .animation(.spring(response: 0.4, dampingFraction: 0.85), value: percent)
            }
        }
        .frame(height: 10)
    }
}

/// A labelled big-number stat: small colored label over a large white value
/// (SETS 16/25, DONE 64%, REST 1:28).
private struct BigStat<V: View>: View {
    let label: String
    let labelColor: Color
    var alignment: HorizontalAlignment = .leading
    var size: CGFloat = 26
    @ViewBuilder var value: () -> V
    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(label).font(mono(11, .bold)).foregroundStyle(labelColor)
            value()
                .font(.system(size: size, weight: .bold, design: .monospaced))
                .foregroundStyle(W.text)
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}

/// Left stat: REST countdown (yellow) while resting, otherwise SETS.
@ViewBuilder
private func leadingStat(_ s: WorkoutActivityAttributes.ContentState, size: CGFloat = 26) -> some View {
    if resting(s), let start = s.restStart, let end = s.restEnd {
        BigStat(label: "REST", labelColor: W.warn, alignment: .leading, size: size) {
            Text(timerInterval: start...end, countsDown: true)
        }
    } else {
        BigStat(label: "SETS", labelColor: W.blue, alignment: .leading, size: size) {
            Text("\(s.completedSets)/\(s.totalSets)")
        }
    }
}

/// Right stat: SETS while resting (progress % stays legible in the bar),
/// otherwise DONE %.
@ViewBuilder
private func trailingStat(_ s: WorkoutActivityAttributes.ContentState, size: CGFloat = 26) -> some View {
    if resting(s) {
        BigStat(label: "SETS", labelColor: W.blue, alignment: .trailing, size: size) {
            Text("\(s.completedSets)/\(s.totalSets)")
        }
    } else {
        BigStat(label: "DONE", labelColor: W.blue, alignment: .trailing, size: size) {
            Text("\(s.percent)%")
        }
    }
}

/// Dumbbell + routine name (falls back to "Ongoing" for a freeform workout).
private func centerLabel(_ s: WorkoutActivityAttributes.ContentState) -> some View {
    HStack(spacing: 5) {
        Image(systemName: "dumbbell.fill").font(.system(size: 12))
        Text(s.title.isEmpty || s.title == "Workout" ? "Ongoing" : s.title)
            .font(mono(13)).lineLimit(1)
    }
    .foregroundStyle(W.dim)
}

// MARK: - Lock Screen / banner presentation

private struct LockScreenView: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        let s = context.state
        let start = context.attributes.startDate
        VStack(spacing: 12) {
            HStack(alignment: .top) {
                leadingStat(s)
                Spacer(minLength: 6)
                centerLabel(s).padding(.top, 6)
                Spacer(minLength: 6)
                trailingStat(s)
            }
            ProgressBar(percent: s.percent)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Started").font(mono(12)).foregroundStyle(W.dim)
                    Text("Elapsed").font(mono(12)).foregroundStyle(W.dim)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(start, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(mono(12)).foregroundStyle(W.dim)
                    Text(start, style: .timer)
                        .font(mono(12)).foregroundStyle(W.text)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .padding(14)
        .activityBackgroundTint(.black)
        .activitySystemActionForegroundColor(W.text)
    }
}

// MARK: - Activity configuration (Lock Screen + Dynamic Island)

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(context: context)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    leadingStat(s, size: 20)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    trailingStat(s, size: 20)
                }
                DynamicIslandExpandedRegion(.center) {
                    centerLabel(s)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressBar(percent: s.percent)
                }
            } compactLeading: {
                // Rest countdown (yellow) while resting, otherwise the icon.
                if resting(s), let start = s.restStart, let end = s.restEnd {
                    Text(timerInterval: start...end, countsDown: true)
                        .font(mono(13, .semibold)).monospacedDigit()
                        .foregroundStyle(W.warn)
                        .frame(maxWidth: 44, alignment: .leading)
                } else {
                    Image(systemName: "dumbbell.fill").foregroundStyle(W.accent)
                }
            } compactTrailing: {
                // Sets while resting (so both show), otherwise progress %.
                if resting(s) {
                    Text("\(s.completedSets)/\(s.totalSets)")
                        .font(mono(13, .semibold)).monospacedDigit()
                        .foregroundStyle(W.text)
                } else {
                    Text("\(s.percent)%")
                        .font(mono(13, .semibold)).monospacedDigit()
                        .foregroundStyle(W.blue)
                }
            } minimal: {
                Text("\(s.percent)")
                    .font(mono(12, .bold)).monospacedDigit()
                    .foregroundStyle(resting(s) ? W.warn : W.blue)
            }
            .widgetURL(URL(string: "alpha://workout"))
            .keylineTint(W.blue)
        }
    }
}
