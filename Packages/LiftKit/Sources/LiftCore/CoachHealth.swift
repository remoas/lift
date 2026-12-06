import Foundation

// Apple Health, read-only, as Coach sees it: plain values the app copies out of
// HealthKit on the phone. Nothing here is ever sent anywhere. Every figure Coach
// shows is written by these functions, never by the model.

public struct HeartRateSample: Hashable, Sendable {
    public var date: Date
    public var bpm: Double
    public init(date: Date, bpm: Double) { self.date = date; self.bpm = bpm }
}

/// One reading of a daily-ish quantity: resting heart rate (bpm) or HRV SDNN (ms).
public struct HealthReading: Hashable, Sendable {
    public var date: Date
    public var value: Double
    public init(date: Date, value: Double) { self.date = date; self.value = value }
}

/// A stretch Apple Health records as asleep (any stage). Overlaps from more than
/// one source (Watch and iPhone) are merged before adding up.
public struct SleepSegment: Hashable, Sendable {
    public var start: Date
    public var end: Date
    public init(start: Date, end: Date) { self.start = start; self.end = end }
}

public struct HealthWorkout: Hashable, Sendable {
    public var start: Date
    public var end: Date
    /// Display name, e.g. "Traditional Strength Training", "Running".
    public var activity: String
    public init(start: Date, end: Date, activity: String) { self.start = start; self.end = end; self.activity = activity }
}

public struct CoachHealth: Sendable {
    public var heartRate: [HeartRateSample]
    public var restingHeartRate: [HealthReading]
    public var hrv: [HealthReading]
    public var sleep: [SleepSegment]
    public var workouts: [HealthWorkout]

    public init(heartRate: [HeartRateSample] = [], restingHeartRate: [HealthReading] = [], hrv: [HealthReading] = [],
                sleep: [SleepSegment] = [], workouts: [HealthWorkout] = []) {
        self.heartRate = heartRate.sorted { $0.date < $1.date }
        self.restingHeartRate = restingHeartRate
        self.hrv = hrv
        self.sleep = sleep
        self.workouts = workouts
    }

    public var isEmpty: Bool {
        heartRate.isEmpty && restingHeartRate.isEmpty && hrv.isEmpty && sleep.isEmpty && workouts.isEmpty
    }
}

/// Matching a set to heart rate by its completion time. A set's work happens in
/// the seconds before "done" is tapped, and heart rate keeps rising for a few
/// seconds after the last rep, so a set's window is [done − 45 s, done + 30 s],
/// never reaching back into the previous set's window. Recovery is the lowest
/// heart rate in the rest between one set's window and the next.
public enum HeartRateMatch {
    public static let before: TimeInterval = 45
    public static let after: TimeInterval = 30

    public struct SetHeartRate: Equatable, Sendable {
        public var average: Int
        public var peak: Int
        public var samples: Int
    }

    public struct Recovery: Equatable, Sendable {
        /// Lowest heart rate between the sets.
        public var lowest: Int
        /// Completion to completion.
        public var rest: TimeInterval
    }

    public static func window(completedAt done: Date, previous: Date?) -> DateInterval {
        var start = done.addingTimeInterval(-before)
        if let previous {
            let floor = previous.addingTimeInterval(after)
            if floor > start { start = min(done, floor) }
        }
        return DateInterval(start: start, end: done.addingTimeInterval(after))
    }

    public static func samples(_ all: [HeartRateSample], in window: DateInterval) -> [HeartRateSample] {
        all.filter { $0.date >= window.start && $0.date <= window.end }
    }

    public static func setHeartRate(_ all: [HeartRateSample], completedAt done: Date, previous: Date?) -> SetHeartRate? {
        let inWindow = samples(all, in: window(completedAt: done, previous: previous))
        guard !inWindow.isEmpty else { return nil }
        let avg = inWindow.map(\.bpm).reduce(0, +) / Double(inWindow.count)
        let peak = inWindow.map(\.bpm).max() ?? avg
        return SetHeartRate(average: Int(avg.rounded()), peak: Int(peak.rounded()), samples: inWindow.count)
    }

    public static func recovery(_ all: [HeartRateSample], from done: Date, toNext next: Date) -> Recovery? {
        let start = done.addingTimeInterval(after)
        let end = next.addingTimeInterval(-before)
        guard end > start else { return nil }
        let rest = all.filter { $0.date > start && $0.date < end }
        guard let low = rest.map(\.bpm).min() else { return nil }
        return Recovery(lowest: Int(low.rounded()), rest: next.timeIntervalSince(done))
    }

    /// Total time asleep after merging overlapping segments.
    public static func asleep(_ segments: [SleepSegment]) -> TimeInterval {
        var total: TimeInterval = 0
        var current: SleepSegment?
        for s in segments.filter({ $0.end > $0.start }).sorted(by: { $0.start < $1.start }) {
            if var c = current, s.start <= c.end {
                c.end = max(c.end, s.end)
                current = c
            } else {
                if let c = current { total += c.end.timeIntervalSince(c.start) }
                current = s
            }
        }
        if let c = current { total += c.end.timeIntervalSince(c.start) }
        return total
    }
}

extension CoachHistory {
    public static let healthFooter = "Heart rate, HRV and sleep are context only, not a medical reading."

    /// Rep drop-off across a session's working sets, with heart rate from Apple
    /// Health beside each set as supporting evidence. `query` names an exercise;
    /// if it names none, the most recent workout's timed exercises are used.
    public func heartRateEvidence(_ query: String, health: CoachHealth?, maxExercises: Int = 3) -> String {
        let targets: [(String, Session)]
        if let name = resolve(query), let session = sessionsOf(name).last(where: { !workingSets($0).isEmpty }) {
            targets = [(name, session)]
        } else {
            targets = lastWorkoutSessions(limit: maxExercises)
        }
        guard !targets.isEmpty else { return "Nothing is logged yet, so there are no sets to compare." }
        var blocks: [String] = []
        var anyTimed = false
        var anyHR = false
        for (name, session) in targets {
            let (text, timed, hr) = evidenceBlock(name: name, session: session, health: health)
            blocks.append(text)
            anyTimed = anyTimed || timed
            anyHR = anyHR || hr
        }
        var footer: String
        if health == nil {
            footer = "Apple Health isn't connected, so there's no heart rate to show beside these sets."
        } else if !anyTimed {
            footer = "These sets were logged before Lift recorded set times (or were added afterwards), so they can't be matched to heart rate."
        } else if !anyHR {
            footer = "Apple Health has no heart-rate samples near these sets. Heart rate during sets needs an Apple Watch worn while you lift."
        } else {
            footer = "Heart rate is from Apple Health, matched to when each set was marked done."
        }
        footer += " " + Self.healthFooter
        return (blocks + [footer]).joined(separator: "\n\n")
    }

    /// Resting heart rate, HRV and sleep: the last `days` against the `days` before.
    public func recoveryContext(health: CoachHealth?, days: Int = 7) -> String {
        guard let health else {
            return "Apple Health isn't connected, so I can't see resting heart rate, HRV or sleep."
        }
        let span = max(3, min(days, 28))
        let recentStart = calendar.date(byAdding: .day, value: -span, to: now) ?? now
        let priorStart = calendar.date(byAdding: .day, value: -2 * span, to: now) ?? now
        var lines = ["Last \(span) days from Apple Health, against the \(span) days before:"]

        func dailyMean(_ readings: [HealthReading], _ from: Date, _ to: Date) -> (Double, Int)? {
            var byDay: [Date: [Double]] = [:]
            for r in readings where r.date >= from && r.date < to {
                byDay[calendar.startOfDay(for: r.date), default: []].append(r.value)
            }
            guard !byDay.isEmpty else { return nil }
            let means = byDay.values.map { $0.reduce(0, +) / Double($0.count) }
            return (means.reduce(0, +) / Double(means.count), means.count)
        }
        func line(_ label: String, _ unit: String, _ readings: [HealthReading]) -> String {
            guard let recent = dailyMean(readings, recentStart, now.addingTimeInterval(1)) else {
                return "\(label): none in Apple Health in the last \(span) days."
            }
            var text = "\(label): \(Int(recent.0.rounded())) \(unit) average over \(recent.1) day\(recent.1 == 1 ? "" : "s")"
            if let prior = dailyMean(readings, priorStart, recentStart) {
                text += " (\(Int(prior.0.rounded())) \(unit) the \(span) days before)"
            }
            return text + "."
        }
        lines.append(line("Resting heart rate", "bpm", health.restingHeartRate))
        lines.append(line("Heart rate variability (SDNN)", "ms", health.hrv))
        lines.append(sleepLine(health.sleep, recentStart: recentStart, priorStart: priorStart, span: span))

        let recentWorkouts = health.workouts.filter { $0.start >= recentStart && $0.start <= now }
        if !recentWorkouts.isEmpty {
            var counts: [String: Int] = [:]
            for w in recentWorkouts { counts[w.activity, default: 0] += 1 }
            let parts = counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { "\($0.value) \($0.key)" }
            lines.append("Workouts in Apple Health: \(recentWorkouts.count) (" + parts.joined(separator: ", ") + ").")
        }
        let lifted = Set(sets.filter { $0.snapshot.date >= recentStart && $0.snapshot.kind != .warmup }.map(\.snapshot.workoutID)).count
        lines.append("Lift workouts logged: \(lifted).")
        lines.append(Self.healthFooter)
        return lines.joined(separator: "\n")
    }

    /// Where to read heart rate: each recent workout with set times, from two
    /// minutes before its first timed set to two minutes after its last.
    public func heartRateWindows(days: Int = 60, maxWorkouts: Int = 20) -> [DateInterval] {
        let start = calendar.date(byAdding: .day, value: -days, to: now) ?? now
        var byWorkout: [UUID: [Date]] = [:]
        for s in sets { if let t = s.completedAt, t >= start { byWorkout[s.snapshot.workoutID, default: []].append(t) } }
        return byWorkout.values.compactMap { times -> DateInterval? in
            guard let a = times.min(), let b = times.max() else { return nil }
            return DateInterval(start: a.addingTimeInterval(-120), end: b.addingTimeInterval(120))
        }
        .sorted { $0.start > $1.start }
        .prefix(maxWorkouts)
        .sorted { $0.start < $1.start }
    }

    // MARK: Private

    func workingSets(_ session: Session) -> [SetSnapshot] {
        session.sets.filter { $0.kind.countsForRecords && $0.reps > 0 }
    }

    /// The most recent workout's exercises that have working sets, in the order done.
    func lastWorkoutSessions(limit: Int) -> [(String, Session)] {
        guard let last = sets.last(where: { $0.snapshot.kind.countsForRecords })?.snapshot.workoutID else { return [] }
        var order: [String] = []
        for s in sets where s.snapshot.workoutID == last && !order.contains(s.exercise) { order.append(s.exercise) }
        let found: [(String, Session)] = order.compactMap { name in
            guard let session = sessionsOf(name).first(where: { $0.workoutID == last }), !workingSets(session).isEmpty else { return nil }
            return (name, session)
        }
        let timed = found.filter { pair in workingSets(pair.1).contains { completion(of: $0) != nil } }
        return Array((timed.isEmpty ? found : timed).prefix(max(1, limit)))
    }

    func completion(of snapshot: SetSnapshot) -> Date? {
        sets.first(where: { $0.snapshot.id == snapshot.id })?.completedAt
    }

    func evidenceBlock(name: String, session: Session, health: CoachHealth?) -> (String, Bool, Bool) {
        let work = workingSets(session)
            .map { ($0, completion(of: $0)) }
            .sorted { ($0.1 ?? $0.0.date) < ($1.1 ?? $1.0.date) }
        var lines = ["\(name), \(day(session.date)):"]
        var peaks: [Int] = []
        var anyTimed = false
        var previous: Date?
        for (i, item) in work.enumerated() {
            let (set, done) = item
            var line = "Set \(i + 1): \(setText(set))"
            if let done {
                anyTimed = true
                if let hr = health.flatMap({ HeartRateMatch.setHeartRate($0.heartRate, completedAt: done, previous: previous) }) {
                    line += ", heart rate avg \(hr.average), peak \(hr.peak) bpm"
                    peaks.append(hr.peak)
                } else if health != nil {
                    line += ", no heart-rate samples"
                }
                if let prev = previous, let health,
                   let rec = HeartRateMatch.recovery(health.heartRate, from: prev, toNext: done) {
                    lines.append("Rest \(Self.clock(rec.rest)), heart rate down to \(rec.lowest) bpm")
                }
                previous = done
            } else {
                line += ", no set time"
            }
            lines.append(line)
        }
        let reps = work.map(\.0.reps)
        if reps.count >= 2, let first = reps.first, let last = reps.last {
            let chain = reps.map(String.init).joined(separator: " → ")
            if last < first {
                lines.append("Reps fell \(first - last) across \(reps.count) sets: \(chain).")
            } else if last > first {
                lines.append("Reps rose across \(reps.count) sets: \(chain).")
            } else {
                lines.append("Reps held across \(reps.count) sets: \(chain).")
            }
        }
        if peaks.count >= 2, let a = peaks.first, let b = peaks.last {
            lines.append("Peak heart rate, first to last timed set: \(a) → \(b) bpm.")
        }
        return (lines.joined(separator: "\n"), anyTimed, !peaks.isEmpty)
    }

    func sleepLine(_ segments: [SleepSegment], recentStart: Date, priorStart: Date, span: Int) -> String {
        // A night belongs to the day you woke up.
        var byNight: [Date: [SleepSegment]] = [:]
        for s in segments where s.end > priorStart && s.end <= now.addingTimeInterval(1) {
            byNight[calendar.startOfDay(for: s.end), default: []].append(s)
        }
        let nights = byNight.mapValues { HeartRateMatch.asleep($0) }.filter { $0.value >= 30 * 60 }
        let recentDay = calendar.startOfDay(for: recentStart)
        let recent = nights.filter { $0.key > recentDay }
        let prior = nights.filter { $0.key <= recentDay }
        guard !recent.isEmpty else { return "Sleep: none in Apple Health in the last \(span) days." }
        func hours(_ n: [Date: TimeInterval]) -> String { Self.oneDecimal(n.values.reduce(0, +) / Double(n.count) / 3600) }
        var text = "Sleep: \(hours(recent)) h a night over \(recent.count) night\(recent.count == 1 ? "" : "s")"
        if !prior.isEmpty { text += " (\(hours(prior)) h over \(prior.count) the \(span) days before)" }
        if let latest = recent.max(by: { $0.key < $1.key }) {
            text += ". Latest night (\(day(latest.key))): \(Self.oneDecimal(latest.value / 3600)) h"
        }
        return text + "."
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
