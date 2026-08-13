import SwiftUI

/// Terminal-style palette: pure black background, grayscale panels,
/// one green accent, red only for destructive actions.
enum Theme {
    static let bg = Color.black
    static let panel = Color(white: 0.09)
    static let panel2 = Color(white: 0.16)
    static let text = Color(white: 0.92)
    static let dim = Color(white: 0.50)
    static let accent = Color(red: 0.702, green: 0.353, blue: 0.784) // #B35AC8
    /// Green — reserved for progress & completion (checked-off sets, positive
    /// change %, the weekly goal zone). All other accents use `accent`.
    static let progress = Color(red: 0.35, green: 0.90, blue: 0.45)
    static let danger = Color(red: 1.00, green: 0.38, blue: 0.38)
    static let warn = Color(red: 0.95, green: 0.80, blue: 0.30)
    // Blue is used only where the original app uses it: Start pill,
    // measurement chart/cards.
    static let blue = Color(red: 0.23, green: 0.42, blue: 0.85)
    static let blueCard = Color(red: 0.09, green: 0.18, blue: 0.40)
    static let blueText = Color(red: 0.55, green: 0.70, blue: 1.00)
}

extension View {
    func mono(_ size: CGFloat = 14, _ weight: Font.Weight = .regular) -> some View {
        font(.system(size: size, weight: weight, design: .monospaced))
    }

    /// Standard dark treatment for every List in the app.
    func terminalList() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
    }
}

// MARK: - Formatting

func fmtWeight(_ w: Double) -> String {
    w.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(w)) : String(format: "%.1f", w)
}

func fmtDuration(_ t: TimeInterval) -> String {
    let total = Int(t)
    let h = total / 3600
    let m = (total % 3600) / 60
    if h == 0 { return "\(m)m" }
    return m == 0 ? "\(h)h" : "\(h)h \(m)m"
}

/// 90 → "1m 30s", 60 → "1m", 45 → "45s"
func fmtRest(_ seconds: Int) -> String {
    let m = seconds / 60
    let s = seconds % 60
    if m == 0 { return "\(s)s" }
    return s == 0 ? "\(m)m" : "\(m)m \(s)s"
}

/// Always HH:MM:SS, e.g. "00:00:12" — the active-workout header style.
func fmtClockLong(_ t: TimeInterval) -> String {
    let total = max(0, Int(t))
    return String(format: "%02d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
}

func fmtClock(_ t: TimeInterval) -> String {
    let total = max(0, Int(t))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}
