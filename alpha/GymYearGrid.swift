import SwiftUI

/// Year-in-pixels gym log, styled like the reference LED panel: 7 rows
/// (weekdays) laid out in 12 month-blocks separated by small gaps. A cell lights
/// up bright blue on days a workout was completed. Swipe left/right to move
/// between years (past years are blank when there's no data).
struct GymGridPager: View {
    /// All start-of-day dates (any year) with a completed workout.
    let gymDays: Set<Date>

    @State private var year = Calendar.current.component(.year, from: .now)

    private var currentYear: Int { Calendar.current.component(.year, from: .now) }

    /// Earliest year to allow sliding to — first year with data, but always at
    /// least one blank past year so the slide is discoverable.
    private var startYear: Int {
        let earliestData = gymDays.map { Calendar.current.component(.year, from: $0) }.min()
        return min(earliestData ?? currentYear, currentYear - 1)
    }

    var body: some View {
        // Height depends only on cell size (7 rows + footer), not column count,
        // so it's stable across years. Compute it up front for the pager frame.
        let width = UIScreen.main.bounds.width - 64   // outer 16 + inner 16, both sides
        let metrics = GymYearGrid.metrics(year: currentYear, width: width)

        TabView(selection: $year) {
            ForEach(startYear...currentYear, id: \.self) { y in
                GymYearGrid(year: y, gymDays: gymDays)
                    .tag(y)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: metrics.gridHeight + 44)      // + footer row
    }
}

struct GymYearGrid: View {
    let year: Int
    let gymDays: Set<Date>

    private static let rows = 7
    private static let intra: CGFloat = 0.18   // gap between columns in a month (× cell)
    private static let monthGap: CGFloat = 1.1 // gap between months (× cell)

    private static var cal: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2                       // Monday-first
        return c
    }

    /// Column count for one month, and which date sits at (col,row) — or nil for
    /// the leading/trailing padding cells outside the month.
    private static func monthColumns(_ month: Int, year: Int) -> Int {
        let first = cal.date(from: DateComponents(year: year, month: month, day: 1))!
        let offset = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let days = cal.range(of: .day, in: .month, for: first)!.count
        return (offset + days + 6) / 7
    }

    private static func date(month: Int, col: Int, row: Int, year: Int) -> Date? {
        let first = cal.date(from: DateComponents(year: year, month: month, day: 1))!
        let offset = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let days = cal.range(of: .day, in: .month, for: first)!.count
        let idx = col * 7 + row - offset
        guard idx >= 0, idx < days else { return nil }
        return cal.date(byAdding: .day, value: idx, to: first)
    }

    private static func totalColumns(_ year: Int) -> Int {
        (1...12).reduce(0) { $0 + monthColumns($1, year: year) }
    }

    /// Cell size + total height for a given render width. Cell is chosen so the
    /// 12 month-blocks (with inter-month gaps) exactly fill the width.
    static func metrics(year: Int, width: CGFloat) -> (cell: CGFloat, gridHeight: CGFloat) {
        let cols = totalColumns(year)
        // width = cols*cell + intraGaps + monthGaps, all expressed in cell units.
        let intraCount = CGFloat(max(cols - 1 - 11, 0))
        let denom = CGFloat(cols) + intra * intraCount + monthGap * 11
        let cell = max(2, width / denom)
        let height = cell * CGFloat(rows) + cell * intra * CGFloat(rows - 1)
        return (cell, height)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Canvas { ctx, size in
                let cols = Self.totalColumns(year)
                let intraCount = CGFloat(max(cols - 1 - 11, 0))
                let denom = CGFloat(cols) + Self.intra * intraCount + Self.monthGap * 11
                let cell = max(2, size.width / denom)
                let step = cell * (1 + Self.intra)
                let today = Self.cal.startOfDay(for: .now)

                var x: CGFloat = 0
                for month in 1...12 {
                    let mcols = Self.monthColumns(month, year: year)
                    for c in 0..<mcols {
                        for r in 0..<Self.rows {
                            guard let d = Self.date(month: month, col: c, row: r, year: year)
                            else { continue }
                            let rect = CGRect(x: x + CGFloat(c) * step,
                                              y: CGFloat(r) * step,
                                              width: cell, height: cell)
                            let path = Path(roundedRect: rect, cornerRadius: cell * 0.25)
                            ctx.fill(path, with: .color(color(for: d, today: today)))
                        }
                    }
                    x += CGFloat(mcols) * step - cell * Self.intra + cell * Self.monthGap
                }
            }
            .frame(height: Self.metrics(year: year,
                                        width: UIScreen.main.bounds.width - 64).gridHeight)

            HStack {
                Text(String(year)).mono(15, .bold).foregroundStyle(Theme.text)
                Spacer()
                HStack(spacing: 5) {
                    Text("\(currentWeekLabel)/\(weeksInYear)").mono(15, .bold).foregroundStyle(Theme.text)
                    Text("weeks").mono(15).foregroundStyle(Theme.dim)
                }
            }
        }
        .padding(16)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20))
    }

    private var weeksInYear: Int {
        Self.cal.range(of: .weekOfYear, in: .yearForWeekOfYear,
                       for: Self.cal.date(from: DateComponents(year: year, month: 6, day: 1))!)?.count ?? 52
    }

    private var currentWeekLabel: Int {
        let now = Date.now
        guard Self.cal.component(.year, from: now) == year else {
            return year < Self.cal.component(.year, from: now) ? weeksInYear : 0
        }
        return Self.cal.component(.weekOfYear, from: now)
    }

    private func color(for date: Date, today: Date) -> Color {
        if gymDays.contains(Self.cal.startOfDay(for: date)) { return Theme.blue }
        if date > today { return Theme.blueCard.opacity(0.35) }
        return Theme.blueCard
    }
}
