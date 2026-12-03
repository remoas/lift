import Foundation

/// Redesign v2 AC 143 / 151: the Log week strip and the History month calendar.
/// Pure date maths, so the bucketing rules are pinned by tests (scope §3.3).
public enum HistoryCalendar {
    /// One finished workout, as the calendar needs it.
    public struct Entry: Sendable {
        public var start: Date
        public var minutes: Int
        public var volumeKg: Double
        public var sets: Int
        public var bests: Int
        public init(start: Date, minutes: Int, volumeKg: Double, sets: Int, bests: Int) {
            self.start = start; self.minutes = minutes; self.volumeKg = volumeKg; self.sets = sets; self.bests = bests
        }
    }

    /// Everything trained on one calendar day (two workouts on a day are summed).
    public struct Day: Equatable, Sendable {
        public var date: Date
        public var workouts = 0
        public var minutes = 0
        public var volumeKg: Double = 0
        public var sets = 0
        public var bests = 0
        /// 0 = not trained; 1–3 = heat1–3.
        public var level = 0
    }

    /// Monday-first, like `Week.start` (the app's week everywhere).
    public static func calendar(_ base: Calendar = .current) -> Calendar {
        var c = base
        c.firstWeekday = 2
        return c
    }

    /// Per-day totals, keyed by start of day. A workout counts on its start day,
    /// including one auto-finished after 3 h or back-logged to an earlier date.
    public static func days(_ entries: [Entry], calendar base: Calendar = .current) -> [Date: Day] {
        let cal = calendar(base)
        var out: [Date: Day] = [:]
        for e in entries {
            let key = cal.startOfDay(for: e.start)
            var d = out[key] ?? Day(date: key)
            d.workouts += 1
            d.minutes += e.minutes
            d.volumeKg += e.volumeKg
            d.sets += e.sets
            d.bests += e.bests
            out[key] = d
        }
        return out
    }

    /// Heat for one month's trained days (AC 151). Volume terciles within the month;
    /// with only 1–2 trained days every day is heat2 (terciles are meaningless).
    /// Days with no volume (bodyweight or assisted only) rank by working sets
    /// against the month's median volume per set, so a pull-up day is not blank.
    public static func levels(_ days: [Day]) -> [Date: Int] {
        let trained = days.filter { $0.workouts > 0 }
        guard !trained.isEmpty else { return [:] }
        if trained.count <= 2 { return Dictionary(uniqueKeysWithValues: trained.map { ($0.date, 2) }) }
        let perSet = trained.filter { $0.volumeKg > 0 && $0.sets > 0 }.map { $0.volumeKg / Double($0.sets) }.sorted()
        let medianPerSet = perSet.isEmpty ? 1 : perSet[perSet.count / 2]
        func score(_ d: Day) -> Double { d.volumeKg > 0 ? d.volumeKg : Double(d.sets) * medianPerSet }
        let sorted = trained.sorted { score($0) < score($1) }
        var out: [Date: Int] = [:]
        for (i, d) in sorted.enumerated() {
            // Rank-based terciles: lowest third heat1, middle heat2, top third heat3.
            out[d.date] = min(3, 1 + (i * 3) / sorted.count)
        }
        return out
    }

    /// The month grid: leading blanks (nil) so the 1st sits under its weekday, Monday first.
    public static func monthGrid(containing date: Date, calendar base: Calendar = .current) -> [Date?] {
        let cal = calendar(base)
        guard let month = cal.dateInterval(of: .month, for: date) else { return [] }
        let first = month.start
        let weekday = cal.component(.weekday, from: first)        // 1 = Sunday
        let lead = (weekday - cal.firstWeekday + 7) % 7
        let count = cal.range(of: .day, in: .month, for: first)?.count ?? 30
        var cells: [Date?] = Array(repeating: nil, count: lead)
        for i in 0..<count { cells.append(cal.date(byAdding: .day, value: i, to: first)) }
        return cells
    }

    /// Monday-to-Sunday days of the week containing `date`.
    public static func week(containing date: Date, calendar base: Calendar = .current) -> [Date] {
        let cal = calendar(base)
        let start = Week.start(of: date, calendar: cal)
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    /// Midnight at the start of the local month containing `date`.
    public static func startOfMonth(_ date: Date, calendar base: Calendar = .current) -> Date {
        let cal = calendar(base)
        let parts = cal.dateComponents([.year, .month], from: date)
        return cal.date(from: parts) ?? cal.startOfDay(for: date)
    }

    /// Months the History calendar can show. `latest` is the month of `now`
    /// (never a future month). `earliest` is the month of the oldest workout,
    /// or `latest` when nothing is older than that. A workout counts in the
    /// month of its start, in this calendar's time zone.
    public struct MonthBounds: Equatable, Sendable {
        public var earliest: Date
        public var latest: Date
    }

    public static func monthBounds(entries: [Entry], now: Date = Date(), calendar base: Calendar = .current) -> MonthBounds {
        let latest = startOfMonth(now, calendar: base)
        let earliestEntry = entries.map(\.start).min().map { startOfMonth($0, calendar: base) } ?? latest
        return MonthBounds(earliest: min(earliestEntry, latest), latest: latest)
    }

    /// `month` moved by `delta` months, clamped to `bounds`. Stepping starts from
    /// the 1st, so a 31st never skips a short month.
    public static func stepping(_ month: Date, by delta: Int, within bounds: MonthBounds, calendar base: Calendar = .current) -> Date {
        let cal = calendar(base)
        let current = startOfMonth(month, calendar: cal)
        let shifted = cal.date(byAdding: .month, value: delta, to: current).map { startOfMonth($0, calendar: cal) } ?? current
        if shifted < bounds.earliest { return bounds.earliest }
        if shifted > bounds.latest { return bounds.latest }
        return shifted
    }

    public static func canStepBack(from month: Date, within bounds: MonthBounds, calendar base: Calendar = .current) -> Bool {
        startOfMonth(month, calendar: base) > bounds.earliest
    }

    public static func canStepForward(from month: Date, within bounds: MonthBounds, calendar base: Calendar = .current) -> Bool {
        startOfMonth(month, calendar: base) < bounds.latest
    }

    /// Same local calendar day. A session that starts at 23:30 belongs to that
    /// day, not the next one, including across a daylight-saving fallback.
    public static func isSameDay(_ date: Date, as other: Date, calendar base: Calendar = .current) -> Bool {
        calendar(base).isDate(date, inSameDayAs: other)
    }

    /// Entries whose start falls on `day`'s local calendar day, in input order.
    public static func entries(on day: Date, from entries: [Entry], calendar base: Calendar = .current) -> [Entry] {
        entries.filter { isSameDay($0.start, as: day, calendar: base) }
    }

    /// True when at least one entry started on `day` (local calendar).
    public static func hasWorkout(on day: Date, in entries: [Entry], calendar base: Calendar = .current) -> Bool {
        !self.entries(on: day, from: entries, calendar: base).isEmpty
    }

    /// "Last trained Thursday, 48 min." The weekday within the last 6 days, else the date.
    public static func lastSession(_ start: Date, minutes: Int, now: Date = Date(), calendar base: Calendar = .current) -> String {
        let cal = calendar(base)
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: now)).day ?? 0
        let when: String
        switch days {
        case ...0: when = "today"
        case 1: when = "yesterday"
        case 2...6: when = start.formatted(.dateTime.weekday(.wide))
        default: when = "on " + start.formatted(.dateTime.day().month(.wide))
        }
        return minutes > 0 ? "Last trained \(when), \(minutes) min." : "Last trained \(when)."
    }
}
