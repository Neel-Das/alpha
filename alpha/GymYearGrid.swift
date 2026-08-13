import SwiftUI

/// Year-in-pixels gym log: a GitHub-contribution-style grid, 7 rows (weekdays)
/// × ~53 columns (weeks). A cell lights up bright blue on days a workout was
/// completed. Replaces the old ACCESS grid at the bottom of the Train screen.
struct GymYearGrid: View {
    /// Start-of-day dates on which a workout was completed (this calendar year).
    let gymDays: Set<Date>
    var year: Int = Calendar.current.component(.year, from: .now)

    private let rows = 7
    private let spacing: CGFloat = 3

    private var calendar: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2          // Monday-first, matches the rest of the app
        return c
    }

    /// First day of the week that contains Jan 1 — so column 0 lines up and every
    /// real date maps cleanly onto (col, row) below.
    private var gridStart: Date {
        let jan1 = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? .now
        return calendar.dateInterval(of: .weekOfYear, for: jan1)?.start ?? jan1
    }

    private var columns: Int {
        // Weeks from gridStart through Dec 31 (52 or 53 depending on the year).
        let dec31 = calendar.date(from: DateComponents(year: year, month: 12, day: 31)) ?? .now
        let days = (calendar.dateComponents([.day], from: gridStart, to: dec31).day ?? 364)
        return days / 7 + 1
    }

    /// 1-based index of the current week within the year (for the "N/53" label).
    private var currentWeek: Int {
        let days = calendar.dateComponents([.day], from: gridStart,
                                           to: calendar.startOfDay(for: .now)).day ?? 0
        return min(max(days / 7 + 1, 1), columns)
    }

    private func date(col: Int, row: Int) -> Date {
        calendar.date(byAdding: .day, value: col * 7 + row, to: gridStart) ?? gridStart
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Canvas { ctx, size in
                let cell = (size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
                let today = calendar.startOfDay(for: .now)
                for col in 0..<columns {
                    for row in 0..<rows {
                        let d = date(col: col, row: row)
                        guard calendar.component(.year, from: d) == year else { continue }
                        let x = CGFloat(col) * (cell + spacing)
                        let y = CGFloat(row) * (cell + spacing)
                        let rect = CGRect(x: x, y: y, width: cell, height: cell)
                        let path = Path(roundedRect: rect, cornerRadius: max(1.5, cell * 0.22))
                        ctx.fill(path, with: .color(color(for: d, today: today)))
                    }
                }
            }
            // Grid is `columns` × `rows` cells; fix the aspect so height tracks width.
            .aspectRatio(CGFloat(columns) / CGFloat(rows), contentMode: .fit)

            HStack {
                Text(String(year)).mono(15, .bold).foregroundStyle(Theme.text)
                Spacer()
                HStack(spacing: 5) {
                    Text("\(currentWeek)/\(columns)").mono(15, .bold).foregroundStyle(Theme.text)
                    Text("weeks").mono(15).foregroundStyle(Theme.dim)
                }
            }
        }
        .padding(16)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20))
    }

    private func color(for date: Date, today: Date) -> Color {
        if gymDays.contains(calendar.startOfDay(for: date)) { return Theme.blue }  // trained
        if date > today { return Theme.blueCard.opacity(0.35) }                    // future
        return Theme.blueCard                                                       // rest day
    }
}
