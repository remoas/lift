import Foundation

/// How many days someone trained in a Monday-start week, and the one quiet
/// line Log may show after a lighter week. A rest day is never a miss: the
/// count only goes up when a workout happened, and nothing freezes.
public enum WeekConsistency {
    /// Editable in Settings. The line on Log never blocks logging.
    public static let defaultGoal = 3

    public static func clampedGoal(_ goal: Int) -> Int { min(7, max(1, goal)) }

    /// Distinct local days in the Monday-start week of `now` that have a workout.
    /// Two workouts on one day count once.
    public static func trainedDayCount(starts: [Date], inWeekOf now: Date = Date(), calendar base: Calendar = .current) -> Int {
        let cal = HistoryCalendar.calendar(base)
        return HistoryCalendar.week(containing: now, calendar: cal).filter { day in
            starts.contains { cal.isDate($0, inSameDayAs: day) }
        }.count
    }

    /// "2 days trained this week". Zero is "No days trained this week", not a failure.
    public static func line(trainedDays: Int) -> String {
        switch trainedDays {
        case ..<1: return "No days trained this week"
        case 1: return "1 day trained this week"
        default: return "\(trainedDays) days trained this week"
        }
    }

    /// One line for the first open of a week, when last week was under the goal
    /// and there is older history. Nil when last week met the goal, or when
    /// there is nothing before this week (a new log stays quiet).
    public static func quietWeekLine(starts: [Date], now: Date = Date(), goal: Int, calendar base: Calendar = .current) -> String? {
        let cal = HistoryCalendar.calendar(base)
        let thisStart = Week.start(of: now, calendar: cal)
        let earlier = starts.filter { $0 < thisStart }
        guard !earlier.isEmpty else { return nil }
        guard let previous = cal.date(byAdding: .day, value: -1, to: thisStart) else { return nil }
        let n = trainedDayCount(starts: earlier, inWeekOf: previous, calendar: cal)
        guard n < clampedGoal(goal) else { return nil }
        let unit = n == 1 ? "day" : "days"
        return "Last week you trained \(n) \(unit). Start this week when you're ready."
    }

    public static func weekdayName(_ weekday: Int, calendar base: Calendar = .current) -> String {
        var cal = HistoryCalendar.calendar(base)
        if cal.locale == nil { cal.locale = Locale(identifier: "en_US") }
        let symbols = cal.weekdaySymbols
        let index = weekday - 1
        guard symbols.indices.contains(index) else { return "" }
        return symbols[index]
    }

    static func weekdayWide(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? Locale(identifier: "en_US")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }

    /// Widget status. This week's latest session is "Last trained today",
    /// "yesterday", or the weekday. An empty week is "No session yet this week",
    /// except the day after a session, which stays "Last trained yesterday".
    public static func widgetStatus(lastTrained: Date?, now: Date = Date(), calendar base: Calendar = .current) -> String {
        guard let last = lastTrained else { return "No session yet this week" }
        let cal = HistoryCalendar.calendar(base)
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: last), to: cal.startOfDay(for: now)).day ?? 0
        if days <= 0 { return "Last trained today" }
        if days == 1 { return "Last trained yesterday" }
        let weekStart = Week.start(of: now, calendar: cal)
        if last < weekStart { return "No session yet this week" }
        return "Last trained \(weekdayWide(last, calendar: cal))"
    }
}

/// What the Home Screen widget draws. Written by the app, read by LiftWidgets
/// through the app group. The rest Live Activity does not use this snapshot.
public struct TrainingWeekSnapshot: Codable, Equatable, Sendable {
    /// Monday at the start of the week, local calendar.
    public var weekStart: Date
    /// Monday through Sunday. True means a finished workout started that day.
    public var trained: [Bool]
    /// Latest finished workout, any week. Nil when nothing has been saved.
    public var lastTrained: Date?
    public var updatedAt: Date

    public init(weekStart: Date, trained: [Bool], lastTrained: Date?, updatedAt: Date) {
        self.weekStart = weekStart
        self.trained = trained
        self.lastTrained = lastTrained
        self.updatedAt = updatedAt
    }

    public static func make(starts: [Date], now: Date = Date(), calendar base: Calendar = .current) -> TrainingWeekSnapshot {
        let cal = HistoryCalendar.calendar(base)
        let start = Week.start(of: now, calendar: cal)
        let trained = (0..<7).map { offset -> Bool in
            guard let day = cal.date(byAdding: .day, value: offset, to: start) else { return false }
            return starts.contains { cal.isDate($0, inSameDayAs: day) }
        }
        return TrainingWeekSnapshot(weekStart: start, trained: trained, lastTrained: starts.max(), updatedAt: now)
    }

    public static var placeholder: TrainingWeekSnapshot {
        TrainingWeekSnapshot(weekStart: Date(), trained: Array(repeating: false, count: 7), lastTrained: nil, updatedAt: Date())
    }

    public func status(now: Date = Date(), calendar: Calendar = .current) -> String {
        WeekConsistency.widgetStatus(lastTrained: lastTrained, now: now, calendar: calendar)
    }

    /// "Monday trained, Tuesday rest, …". Rest is rest, not a miss.
    public func accessibilitySummary(calendar base: Calendar = .current) -> String {
        let cal = HistoryCalendar.calendar(base)
        return trained.enumerated().map { offset, on in
            let day = cal.date(byAdding: .day, value: offset, to: weekStart) ?? weekStart
            let name = WeekConsistency.weekdayName(cal.component(.weekday, from: day), calendar: cal)
            return "\(name) \(on ? "trained" : "rest")"
        }.joined(separator: ", ")
    }
}

/// App-group snapshot the widget reads. Unsigned builds may not apply the
/// entitlement; the suite then stays local to each process and the widget
/// shows its empty state instead of failing.
public enum TrainingSnapshotStore {
    public static let appGroupID = "group.com.benspink.lift"
    public static let widgetKind = "LiftTrainingWeek"
    private static let key = "lift.week.snapshot"

    public static func suite() -> UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    public static func save(_ snapshot: TrainingWeekSnapshot) {
        save(snapshot, defaults: suite())
    }

    public static func save(_ snapshot: TrainingWeekSnapshot, defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    public static func load() -> TrainingWeekSnapshot? {
        load(defaults: suite())
    }

    public static func load(defaults: UserDefaults) -> TrainingWeekSnapshot? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(TrainingWeekSnapshot.self, from: data)
    }
}
