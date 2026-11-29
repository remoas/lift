import SwiftUI
import LiftCore

extension HistoryCalendar.Entry {
    /// A finished workout as the calendar counts it (working sets, warm-ups excluded).
    @MainActor init(_ w: Workout) {
        let minutes = Int(((w.endedAt ?? w.startedAt).timeIntervalSince(w.startedAt) / 60).rounded())
        self.init(start: w.startedAt, minutes: max(minutes, 0), volumeKg: w.volumeKg,
                  sets: w.doneSets.filter { $0.kind != .warmup }.count,
                  bests: LiftStore.bestSetIDs(in: w).count)
    }
}

/// One day cell: heat fill (or none), today ringed in textPrimary, numeral always visible
/// so the heat is never colour-only (scope §3.3).
private struct DayCell: View {
    let date: Date
    let level: Int
    let isToday: Bool
    let isFuture: Bool
    var side: CGFloat = 36

    var body: some View {
        let day = Calendar.current.component(.day, from: date)
        Text("\(day)")
            .font(.subheadline.weight(level == 0 ? .regular : .semibold).monospacedDigit())
            .foregroundStyle(ink)
            .frame(width: side, height: side)
            .background { if level > 0 { Circle().fill(fill) } }
            .overlay { if isToday { Circle().strokeBorder(Theme.Colors.textPrimary, lineWidth: 1.5) } }
    }

    private var fill: Color {
        switch level {
        case 1: return Theme.Colors.heat1
        case 2: return Theme.Colors.heat2
        default: return Theme.Colors.heat3
        }
    }

    private var ink: Color {
        if level == 3 { return Theme.Colors.onAccent }
        if level > 0 { return Theme.Colors.textPrimary }
        return isFuture ? Theme.Colors.textTertiary : Theme.Colors.textSecondary
    }
}

private func dayLabel(_ date: Date, _ day: HistoryCalendar.Day?) -> String {
    let name = date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    guard let d = day, d.workouts > 0 else { return "\(name), no workout" }
    var parts = [name, "\(d.minutes) min", "\(d.sets) set\(d.sets == 1 ? "" : "s")"]
    if d.bests > 0 { parts.append("\(d.bests) best\(d.bests == 1 ? "" : "s")") }
    return parts.joined(separator: ", ")
}

/// Log blank (AC 143): Monday–Sunday, trained days heat3, today ringed.
struct WeekStrip: View {
    let entries: [HistoryCalendar.Entry]
    var now = Date()

    var body: some View {
        let cal = Calendar.current
        let days = HistoryCalendar.days(entries)
        let week = HistoryCalendar.week(containing: now)
        HStack(spacing: 0) {
            ForEach(week, id: \.self) { date in
                let key = cal.startOfDay(for: date)
                let trained = (days[key]?.workouts ?? 0) > 0
                VStack(spacing: Theme.Spacing.s1) {
                    Text(date.formatted(.dateTime.weekday(.narrow)))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.Colors.textSecondary)
                    DayCell(date: date, level: trained ? 3 : 0, isToday: cal.isDateInToday(date), isFuture: date > now)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(dayLabel(date, days[key]))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// History (AC 151 / 154): this month, Monday first, days filled heat1–3 by volume
/// tercile, today ringed. Not tappable; the rows below open the workouts.
struct MonthCalendar: View {
    let entries: [HistoryCalendar.Entry]
    var now = Date()

    var body: some View {
        let cal = Calendar.current
        let monthEntries = entries.filter { cal.isDate($0.start, equalTo: now, toGranularity: .month) }
        let days = HistoryCalendar.days(monthEntries)
        let levels = HistoryCalendar.levels(Array(days.values))
        let grid = HistoryCalendar.monthGrid(containing: now)
        VStack(alignment: .leading, spacing: Theme.Spacing.s3) {
            HStack(alignment: .firstTextBaseline) {
                Text(now.formatted(.dateTime.month(.wide)))
                    .font(Theme.Fonts.title).foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                if !monthEntries.isEmpty {
                    let n = Set(days.keys).count
                    Text("\(n) day\(n == 1 ? "" : "s") trained")
                        .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            // Plain stacks, not a LazyVGrid: a lazy grid inside a List row looped the
            // collection view's self-sizing on the small phone (crash on SE, QA e153f07).
            VStack(spacing: Theme.Spacing.s1) {
                HStack(spacing: 0) {
                    ForEach(HistoryCalendar.week(containing: now), id: \.self) { d in
                        Text(d.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption.weight(.medium)).foregroundStyle(Theme.Colors.textSecondary)
                            .frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                    }
                }
                ForEach(Array(stride(from: 0, to: grid.count, by: 7)), id: \.self) { start in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { col in
                            let i = start + col
                            Group {
                                if i < grid.count, let date = grid[i] {
                                    let key = cal.startOfDay(for: date)
                                    DayCell(date: date, level: levels[key] ?? 0, isToday: cal.isDateInToday(date), isFuture: date > now)
                                        .accessibilityElement(children: .ignore)
                                        .accessibilityLabel(dayLabel(date, days[key]))
                                } else {
                                    Color.clear.frame(height: 36).accessibilityHidden(true)
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            if let sentence = summaryLine(monthEntries, days: days) {
                Text(sentence)
                    .font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(Theme.Spacing.s4)
        .cardSurface()
    }

    /// Computed, never decorative copy (scope §3.3.5). Silent with fewer than 3 days.
    private func summaryLine(_ month: [HistoryCalendar.Entry], days: [Date: HistoryCalendar.Day]) -> String? {
        guard days.count >= 3 else { return nil }
        let bests = month.reduce(0) { $0 + $1.bests }
        let workouts = month.count
        var s = "\(workouts) workouts this month"
        if bests > 0 { s += ", \(bests) best\(bests == 1 ? "" : "s")" }
        return s + ". Darker days moved more weight."
    }
}
