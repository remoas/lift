import Foundation

/// Weekdays Lift may remind on. A day counts only after it shows up in two
/// different weeks, and at most three days are kept, so the reminder is never
/// every day. One session is not a habit yet; the first-workout ask names that
/// day on its own.
public enum UsualTraining {
    public static let minimumWeeks = 2
    public static let maxDays = 3
    public static let explanation = "Lift can remind you on days you usually train. Never on launch, never every day."

    /// Calendar weekdays (1 = Sunday) seen in at least two Monday-start weeks.
    /// Most frequent first. Ties run Monday-first. Never more than `maxDays`.
    public static func usualWeekdays(starts: [Date], calendar base: Calendar = .current) -> [Int] {
        let cal = HistoryCalendar.calendar(base)
        var weeksByDay: [Int: Set<Date>] = [:]
        for start in starts {
            let weekday = cal.component(.weekday, from: start)
            weeksByDay[weekday, default: []].insert(Week.start(of: start, calendar: cal))
        }
        let ranked = weeksByDay
            .filter { $0.value.count >= minimumWeeks }
            .sorted { a, b in
                if a.value.count != b.value.count { return a.value.count > b.value.count }
                return mondayIndex(a.key, cal) < mondayIndex(b.key, cal)
            }
        return ranked.prefix(maxDays).map(\.key)
    }

    /// Days to schedule: the inferred habit, or the stored fallback (the day
    /// they opted in on) while a habit is still forming. Capped at `maxDays`.
    public static func scheduleWeekdays(starts: [Date], fallback: [Int], calendar base: Calendar = .current) -> [Int] {
        let inferred = usualWeekdays(starts: starts, calendar: base)
        if !inferred.isEmpty { return inferred }
        return cap(fallback)
    }

    /// Days named on the first Finish ask. Uses the habit when one exists,
    /// otherwise the weekday of the workout they just logged.
    public static func promptWeekdays(starts: [Date], workoutStart: Date, calendar base: Calendar = .current) -> [Int] {
        let usual = usualWeekdays(starts: starts, calendar: base)
        if !usual.isEmpty { return usual }
        let cal = HistoryCalendar.calendar(base)
        return [cal.component(.weekday, from: workoutStart)]
    }

    public static func promptTitle(weekdays: [Int], calendar base: Calendar = .current) -> String {
        let names = list(weekdays, calendar: base)
        if names.isEmpty { return "You usually train on a weekday." }
        return "You usually train on \(names)."
    }

    public static func weekdayName(_ weekday: Int, calendar: Calendar = .current) -> String {
        WeekConsistency.weekdayName(weekday, calendar: calendar)
    }

    /// "Tuesday" / "Tuesday and Thursday" / "Monday, Thursday, and Saturday".
    public static func list(_ weekdays: [Int], calendar base: Calendar = .current) -> String {
        let names = weekdays.map { weekdayName($0, calendar: base) }.filter { !$0.isEmpty }
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default:
            return "\(names.dropLast().joined(separator: ", ")), and \(names.last!)"
        }
    }

    /// Median start hour, clamped to the daytime, so a reminder is not at 1 a.m.
    public static func reminderHour(starts: [Date], calendar base: Calendar = .current) -> Int {
        let cal = HistoryCalendar.calendar(base)
        let hours = starts.map { cal.component(.hour, from: $0) }.sorted()
        guard !hours.isEmpty else { return 9 }
        let median = hours[hours.count / 2]
        return min(19, max(7, median))
    }

    public static func notificationBody(weekday: Int, calendar: Calendar = .current) -> String {
        let name = weekdayName(weekday, calendar: calendar)
        guard !name.isEmpty else { return "You usually train today." }
        return "You usually train on \(name)."
    }

    private static func cap(_ days: [Int]) -> [Int] {
        var unique: [Int] = []
        for day in days where (1...7).contains(day) && !unique.contains(day) {
            unique.append(day)
            if unique.count == maxDays { break }
        }
        return unique
    }

    private static func mondayIndex(_ weekday: Int, _ cal: Calendar) -> Int {
        (weekday - cal.firstWeekday + 7) % 7
    }
}

/// Text-only invite. Lift has no public link while it is internal TestFlight;
/// `url` stays nil until there is one. No rewards.
public enum LiftInvite {
    public static let url: URL? = nil
    public static let line = "I've been logging lifts in Lift."

    public static func message(url: URL? = LiftInvite.url) -> String {
        guard let url else { return line }
        return "\(line) \(url.absoluteString)"
    }
}
