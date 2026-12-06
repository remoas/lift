import Foundation

/// One done set as Coach sees it: plain values copied out of the store.
public struct CoachSet: Hashable, Sendable {
    public var exercise: String
    public var primary: [MuscleGroup]
    public var snapshot: SetSnapshot
    /// When the set was really finished (tapped done live, on the phone or
    /// Watch). nil for sets logged before set timing existed and for back-logged
    /// workouts, whose times are made up. Only these are matched to heart rate.
    public var completedAt: Date?

    public init(exercise: String, primary: [MuscleGroup] = [], snapshot: SetSnapshot, completedAt: Date? = nil) {
        self.exercise = exercise
        self.primary = primary
        self.snapshot = snapshot
        self.completedAt = completedAt
    }
}

/// Read-only answers over the user's own log for Coach's tools. Every number
/// is taken from logged sets and shown in the unit it was logged in. Estimated
/// 1RM is only used when it is clearly labelled as an estimate — never as the
/// weight on the bar.
public struct CoachHistory: Sendable {
    public let sets: [CoachSet]
    /// Preferred unit when a total has to be labelled and every set already
    /// used this unit. Totals never convert a set out of the unit it was logged in.
    public let unit: WeightUnit
    public let now: Date
    public let calendar: Calendar

    public init(sets: [CoachSet], unit: WeightUnit, now: Date = Date(), calendar: Calendar = .current) {
        self.sets = sets.sorted { $0.snapshot.date < $1.snapshot.date }
        self.unit = unit.isMass ? unit : .lb
        self.now = now
        self.calendar = calendar
    }

    public var isEmpty: Bool { sets.isEmpty }

    // MARK: Exercises

    /// Logged exercise names, most-logged first.
    public var exerciseNames: [String] {
        var counts: [String: Int] = [:]
        var last: [String: Date] = [:]
        for s in sets where s.snapshot.kind != .warmup {
            counts[s.exercise, default: 0] += 1
            last[s.exercise] = max(last[s.exercise] ?? .distantPast, s.snapshot.date)
        }
        return counts.keys.sorted { (counts[$0]!, last[$0]!) > (counts[$1]!, last[$1]!) }
    }

    /// Matches what the user (or the model) called an exercise to a logged one:
    /// exact, then whole-word containment, then shared words. nil = never logged.
    public func resolve(_ query: String) -> String? {
        let q = Self.words(query)
        guard !q.isEmpty else { return nil }
        let names = exerciseNames
        if let exact = names.first(where: { Self.words($0) == q }) { return exact }
        let qs = Set(q)
        if let all = names.first(where: { qs.isSubset(of: Set(Self.words($0))) }) { return all }
        let scored = names.map { name -> (String, Int) in (name, qs.intersection(Self.words(name)).count) }
            .filter { $0.1 > 0 }
        guard let best = scored.max(by: { $0.1 < $1.1 }) else { return nil }
        return best.0
    }

    // MARK: Tool answers

    public func exerciseHistory(_ query: String, sessions: Int = 4) -> String {
        guard let name = resolve(query) else { return notLogged(query) }
        let groups = sessionsOf(name).suffix(max(1, min(sessions, 6)))
        var lines = ["\(name), last \(groups.count) session\(groups.count == 1 ? "" : "s"):"]
        for g in groups {
            let work = g.sets.filter { $0.kind != .warmup }
            let shown = work.isEmpty ? g.sets : work
            lines.append("\(day(g.date)): " + shown.map(setText).joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }

    public func personalRecords(_ query: String) -> String {
        guard let name = resolve(query) else { return notLogged(query) }
        let work = snapshots(name).filter { $0.kind.countsForRecords && $0.reps > 0 }
        guard !work.isEmpty else { return "\(name): no working sets logged yet." }
        var parts: [String] = []
        let mass = work.filter { $0.unit.isMass && $0.weight > 0 }
        if let heaviest = mass.max(by: { ($0.weightKg, $0.reps) < ($1.weightKg, $1.reps) }) {
            parts.append("Heaviest: \(setText(heaviest)) on \(day(heaviest.date))")
        }
        if let best = mass.max(by: { ($0.nativeE1RM ?? -1) < ($1.nativeE1RM ?? -1) }), let est = estimated1RMText(best) {
            parts.append("Best estimated 1RM: \(est) (from \(setText(best)) on \(day(best.date)))")
        }
        if let reps = work.max(by: { ($0.reps, $0.weightKg) < ($1.reps, $1.weightKg) }) {
            parts.append("Most reps in a set: \(setText(reps)) on \(day(reps.date))")
        }
        if let vol = mass.max(by: { $0.nativeVolume < $1.nativeVolume }) {
            parts.append("Biggest set: \(setText(vol)) = \(volumeAmount(vol)) moved")
        }
        let plates = work.filter(\.unit.isPlates)
        if let p = plates.max(by: { ($0.weight, $0.reps) < ($1.weight, $1.reps) }) {
            parts.append("Heaviest on the stack: \(setText(p)) on \(day(p.date))")
        }
        return "\(name) bests:\n" + parts.joined(separator: "\n")
    }

    /// Weekly hard sets and volume over the last `days`, optionally for one exercise.
    public func trainingVolume(days: Int = 28, exercise query: String? = nil) -> String {
        let span = max(7, min(days, 84))
        let start = calendar.date(byAdding: .day, value: -span, to: now) ?? now
        var pool = sets.filter { $0.snapshot.date >= start && $0.snapshot.kind != .warmup }
        var label = "All lifts"
        if let q = query?.trimmingCharacters(in: .whitespaces), !q.isEmpty {
            guard let name = resolve(q) else { return notLogged(q) }
            pool = pool.filter { $0.exercise == name }
            label = name
        }
        guard !pool.isEmpty else { return "\(label): nothing logged in the last \(span) days." }
        var weeks: [Date: [CoachSet]] = [:]
        for s in pool { weeks[weekStart(s.snapshot.date), default: []].append(s) }
        var lines = ["\(label), last \(span) days, by week (hard sets = working and failure sets):"]
        for (week, items) in weeks.sorted(by: { $0.key < $1.key }) {
            let hard = items.filter { $0.snapshot.kind.countsForRecords }.count
            let workouts = Set(items.map(\.snapshot.workoutID)).count
            lines.append("Week of \(day(week)): \(workouts) workout\(workouts == 1 ? "" : "s"), \(hard) hard sets, \(volumeText(items.map(\.snapshot)))")
        }
        if query == nil || query?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            var byRegion: [String: Int] = [:]
            for s in pool where s.snapshot.kind.countsForRecords {
                for region in Set(s.primary.map(\.region)) { byRegion[region, default: 0] += 1 }
            }
            if !byRegion.isEmpty {
                let weeksCount = max(1.0, Double(span) / 7)
                let parts = byRegion.sorted { $0.value > $1.value }.map { "\($0.key) \(Self.oneDecimal(Double($0.value) / weeksCount))" }
                lines.append("Hard sets per week by body part: " + parts.joined(separator: ", "))
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Each session's top working set (weight × reps, as logged) and working
    /// volume. Changes under 1%, or the same top set, are called flat.
    public func strengthTrend(_ query: String, weeks: Int = 8) -> String {
        guard let name = resolve(query) else { return notLogged(query) }
        let start = calendar.date(byAdding: .day, value: -7 * max(2, min(weeks, 26)), to: now) ?? now
        let groups = sessionsOf(name).filter { $0.date >= start }
        guard !groups.isEmpty else { return "\(name): no sessions in the last \(weeks) weeks." }
        let points: [(Date, SetSnapshot, [SetSnapshot])] = groups.compactMap { g in
            let work = g.sets.filter { $0.kind.countsForRecords && $0.reps > 0 }
            guard let top = work.max(by: Self.lighterTop) else { return nil }
            return (g.date, top, work)
        }
        guard let first = points.first, let last = points.last else {
            return "\(name): sessions logged, but no working sets to trend."
        }
        var lines = ["\(name), \(points.count) session\(points.count == 1 ? "" : "s") in the last \(weeks) weeks:"]
        for (date, top, work) in points.suffix(8) {
            lines.append("\(day(date)): top \(setText(top)), \(volumeText(work)) (\(work.count) working set\(work.count == 1 ? "" : "s"))")
        }
        lines.append(changeLine(from: first.1, to: last.1))
        return lines.joined(separator: "\n")
    }

    public func recentWorkouts(_ count: Int = 3) -> String {
        var byWorkout: [UUID: [CoachSet]] = [:]
        for s in sets { byWorkout[s.snapshot.workoutID, default: []].append(s) }
        let recent = byWorkout.values.sorted { ($0.first?.snapshot.date ?? .distantPast) > ($1.first?.snapshot.date ?? .distantPast) }
            .prefix(max(1, min(count, 5)))
        guard !recent.isEmpty else { return "No workouts logged yet." }
        return recent.map { items in
            var order: [String] = []
            var hard: [String: Int] = [:]
            var top: [String: SetSnapshot] = [:]
            for s in items where s.snapshot.kind != .warmup {
                if hard[s.exercise] == nil { order.append(s.exercise); hard[s.exercise] = 0 }
                if s.snapshot.kind.countsForRecords { hard[s.exercise]! += 1 }
                if let t = top[s.exercise], !Self.lighterTop(t, s.snapshot) { continue }
                top[s.exercise] = s.snapshot
            }
            let body = order.map { "\($0) \(hard[$0] ?? 0)×, top \(top[$0].map(setText) ?? "-")" }.joined(separator: "; ")
            return "\(day(items[0].snapshot.date)): \(body)"
        }.joined(separator: "\n")
    }

    public static let heartRateSuggestion = "How did my heart rate track my last sets?"

    /// Empty-state prompts built from the log, so they are always answerable.
    public var suggestions: [String] {
        guard let top = exerciseNames.first else {
            return ["How should I warm up for a heavy day?", "How many hard sets a week build muscle?"]
        }
        var list = ["How's my \(top) trending?", "What are my \(top) bests?", "Am I doing enough hard sets per week?"]
        // Only once there are set times to match heart rate to.
        if sets.contains(where: { $0.completedAt != nil }) { list.append(Self.heartRateSuggestion) }
        return list
    }

    // MARK: Helpers

    struct Session { let workoutID: UUID; let date: Date; let sets: [SetSnapshot] }

    func snapshots(_ name: String) -> [SetSnapshot] { sets.filter { $0.exercise == name }.map(\.snapshot) }

    func sessionsOf(_ name: String) -> [Session] {
        var order: [UUID] = []
        var map: [UUID: [SetSnapshot]] = [:]
        for s in snapshots(name) {
            if map[s.workoutID] == nil { order.append(s.workoutID); map[s.workoutID] = [] }
            map[s.workoutID]!.append(s)
        }
        return order.map { Session(workoutID: $0, date: map[$0]!.first!.date, sets: map[$0]!) }
            .sorted { $0.date < $1.date }
    }

    func notLogged(_ query: String) -> String {
        let names = exerciseNames.prefix(12)
        if names.isEmpty { return "Nothing is logged yet, so there is no history to look at." }
        return "No logged sets match \"\(query)\". Logged exercises: " + names.joined(separator: ", ") + "."
    }

    /// The set as logged: "225 lb × 10", never converted through kilograms.
    func setText(_ s: SetSnapshot) -> String {
        let reps = "\(s.reps)"
        let kind = s.kind == .warmup ? " warm-up" : s.kind == .drop ? " drop" : ""
        if s.unit.isPlates {
            return "\(UnitMath.format(s.weight)) \(s.unit.symbol(for: s.weight)) × \(reps)\(kind)"
        }
        if s.weight <= 0 { return "bodyweight × \(reps)\(kind)" }
        return "\(UnitMath.format(s.weight)) \(s.unit.symbol) × \(reps)\(kind)"
    }

    /// Working-set volume in each logged unit, unconverted. "6750 lb volume".
    func volumeText(_ sets: [SetSnapshot]) -> String {
        var byUnit: [WeightUnit: Double] = [:]
        for s in sets where s.kind != .warmup && s.weight > 0 && s.reps > 0 {
            byUnit[s.unit, default: 0] += s.weight * Double(s.reps)
        }
        guard !byUnit.isEmpty else { return "no loaded volume" }
        return byUnit.sorted { $0.key.rawValue < $1.key.rawValue }
            .map { "\(UnitMath.format($0.value)) \($0.key.isPlates ? $0.key.symbol(for: $0.value) : $0.key.symbol)" }
            .joined(separator: " + ") + " volume"
    }

    func volumeAmount(_ s: SetSnapshot) -> String {
        let v = s.weight * Double(max(s.reps, 0))
        if s.unit.isPlates { return "\(UnitMath.format(v)) \(s.unit.symbol(for: v))" }
        return "\(UnitMath.format(v)) \(s.unit.symbol)"
    }

    /// Epley in the set's own unit, labelled by the caller as an estimate.
    func estimated1RMText(_ s: SetSnapshot) -> String? {
        guard s.unit.isMass, let native = s.nativeE1RM else { return nil }
        let rounded = s.unit == .kg ? (native * 2).rounded() / 2 : native.rounded()
        return "\(UnitMath.format(rounded)) \(s.unit.symbol)"
    }

    /// True if `a` is a lighter (or equal-but-fewer-reps) top set than `b`.
    static func lighterTop(_ a: SetSnapshot, _ b: SetSnapshot) -> Bool {
        if a.unit.isPlates != b.unit.isPlates { return a.unit.isPlates && !b.unit.isPlates }
        if a.unit.isPlates { return (a.weight, a.reps) < (b.weight, b.reps) }
        return (a.weightKg, a.reps) < (b.weightKg, b.reps)
    }

    func changeLine(from first: SetSnapshot, to last: SetSnapshot) -> String {
        if first.unit == last.unit, first.weight == last.weight, first.reps == last.reps {
            return "Top set is unchanged (\(setText(first)))."
        }
        let sameKind = first.unit.isMass && last.unit.isMass || first.unit.isPlates && last.unit.isPlates
        if sameKind, first.unit.isMass || first.unit == last.unit {
            let a = first.unit.isPlates ? first.weight : first.weightKg
            let b = last.unit.isPlates ? last.weight : last.weightKg
            let rel = a > 0 ? (b - a) / a : 0
            if abs(rel) < 0.01 {
                return "Top set is flat: \(setText(first)) → \(setText(last))."
            }
            let direction = rel > 0 ? "up" : "down"
            return "Top set is \(direction): \(setText(first)) → \(setText(last)) (\(rel >= 0 ? "+" : "")\(Self.oneDecimal(rel * 100))%)."
        }
        return "Top set: \(setText(first)) → \(setText(last))."
    }

    func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = "EEE d MMM"
        return f.string(from: d)
    }

    func weekStart(_ d: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: d)?.start ?? calendar.startOfDay(for: d)
    }

    static func oneDecimal(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
    }

    static func words(_ s: String) -> [String] {
        s.lowercased()
            .replacingOccurrences(of: "-", with: " ")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 }
    }
}

extension SetSnapshot {
    /// Logged weight × reps in the set's own unit (0 for bodyweight).
    var nativeVolume: Double { weight * Double(max(reps, 0)) }

    /// Epley in the set's own unit. nil above 12 reps, empty, or non-mass sets.
    var nativeE1RM: Double? {
        guard unit.isMass, let _ = e1RMKg else { return nil }
        if reps == 1 { return weight }
        return weight * (1 + Double(reps) / 30)
    }
}
