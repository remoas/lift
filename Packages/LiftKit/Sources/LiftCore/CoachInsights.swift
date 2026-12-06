import Foundation

/// One done set as Coach sees it: plain values copied out of the store.
public struct CoachSet: Hashable, Sendable {
    public var exercise: String
    public var primary: [MuscleGroup]
    public var snapshot: SetSnapshot

    public init(exercise: String, primary: [MuscleGroup] = [], snapshot: SetSnapshot) {
        self.exercise = exercise
        self.primary = primary
        self.snapshot = snapshot
    }
}

/// Read-only answers over the user's own log for Coach's tools. Every number
/// here is computed from logged sets; nothing is estimated beyond Epley e1RM,
/// which the app already shows. Output is short plain text because the
/// on-device model has a small context window.
public struct CoachHistory: Sendable {
    public let sets: [CoachSet]
    /// The unit answers are written in (Settings' unit).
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
        var lines = ["\(name), last \(groups.count) session\(groups.count == 1 ? "" : "s") (\(unit.symbol)):"]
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
        if let best = mass.filter({ $0.e1RMKg != nil }).max(by: { $0.e1RMKg! < $1.e1RMKg! }), let e = best.e1RMKg {
            parts.append("Best estimated 1RM: \(weight(kg: e)) \(unit.symbol) (from \(setText(best)) on \(day(best.date)))")
        }
        if let reps = work.max(by: { ($0.reps, $0.weightKg) < ($1.reps, $1.weightKg) }) {
            parts.append("Most reps in a set: \(setText(reps)) on \(day(reps.date))")
        }
        if let vol = mass.max(by: { $0.volumeKg < $1.volumeKg }) {
            parts.append("Biggest set: \(setText(vol)) = \(weight(kg: vol.volumeKg)) \(unit.symbol) moved")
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
            let kg = items.reduce(0) { $0 + $1.snapshot.volumeKg }
            lines.append("Week of \(day(week)): \(workouts) workout\(workouts == 1 ? "" : "s"), \(hard) hard sets, \(weight(kg: kg)) \(unit.symbol) volume")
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

    /// Best estimated 1RM per session over `weeks`, first vs latest, and whether it has stalled.
    public func strengthTrend(_ query: String, weeks: Int = 8) -> String {
        guard let name = resolve(query) else { return notLogged(query) }
        let start = calendar.date(byAdding: .day, value: -7 * max(2, min(weeks, 26)), to: now) ?? now
        let groups = sessionsOf(name).filter { $0.date >= start }
        guard !groups.isEmpty else { return "\(name): no sessions in the last \(weeks) weeks." }
        let usesPlates = groups.allSatisfy { g in g.sets.allSatisfy(\.unit.isPlates) }
        let points: [(Date, Double, SetSnapshot)] = groups.compactMap { g in
            let work = g.sets.filter { $0.kind.countsForRecords && $0.reps > 0 }
            if usesPlates {
                return work.max(by: { $0.plateVolume < $1.plateVolume }).map { (g.date, $0.plateVolume, $0) }
            }
            return work.filter { $0.e1RMKg != nil }.max(by: { $0.e1RMKg! < $1.e1RMKg! }).map { (g.date, $0.e1RMKg!, $0) }
        }
        guard let first = points.first, let last = points.last else {
            return "\(name): sessions logged, but no loaded working sets to trend (bodyweight or 13+ reps)."
        }
        let metric = usesPlates ? "best plates × reps" : "best estimated 1RM"
        func value(_ v: Double) -> String { usesPlates ? Self.oneDecimal(v) : "\(weight(kg: v)) \(unit.symbol)" }
        var lines = ["\(name), \(points.count) session\(points.count == 1 ? "" : "s") in the last \(weeks) weeks, \(metric) per session:"]
        lines.append(points.suffix(8).map { "\(day($0.0)) \(value($0.1)) (\(setText($0.2)))" }.joined(separator: "; "))
        if points.count >= 2 {
            let change = first.1 > 0 ? (last.1 - first.1) / first.1 * 100 : 0
            lines.append("Change: \(value(first.1)) → \(value(last.1)) (\(change >= 0 ? "+" : "")\(Self.oneDecimal(change))%)")
        }
        let recent = points.suffix(3).map(\.1)
        if recent.count == 3, let hi = recent.max(), let lo = recent.min(), hi > 0, (hi - lo) / hi < 0.015, recent.last! <= recent.first! * 1.01 {
            lines.append("Flat for the last 3 sessions.")
        }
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
                if let t = top[s.exercise], (t.weightKg, t.weight, t.reps) >= (s.snapshot.weightKg, s.snapshot.weight, s.snapshot.reps) { continue }
                top[s.exercise] = s.snapshot
            }
            let body = order.map { "\($0) \(hard[$0] ?? 0)×, top \(top[$0].map(setText) ?? "-")" }.joined(separator: "; ")
            return "\(day(items[0].snapshot.date)): \(body)"
        }.joined(separator: "\n")
    }

    /// Empty-state prompts built from the log, so they are always answerable.
    public var suggestions: [String] {
        guard let top = exerciseNames.first else {
            return ["How should I warm up for a heavy day?", "How many hard sets a week build muscle?"]
        }
        return ["How's my \(top) trending?", "What are my \(top) bests?", "Am I doing enough hard sets per week?"]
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

    func setText(_ s: SetSnapshot) -> String {
        let reps = "\(s.reps)"
        if s.unit.isPlates { return "\(UnitMath.format(s.weight)) \(s.unit.symbol(for: s.weight)) × \(reps)" }
        if s.weight <= 0 { return "bodyweight × \(reps)" }
        return "\(weight(kg: s.weightKg)) × \(reps)" + (s.kind == .warmup ? " warm-up" : s.kind == .drop ? " drop" : "")
    }

    /// Kilograms in the answer unit, rounded to what you'd load (1 lb, 0.5 kg).
    func weight(kg: Double) -> String {
        let v = UnitMath.convert(kg, from: .kg, to: unit)
        let rounded = unit == .kg ? (v * 2).rounded() / 2 : v.rounded()
        if rounded >= 10_000 {
            let f = NumberFormatter()
            f.numberStyle = .decimal
            f.maximumFractionDigits = 0
            f.locale = Locale(identifier: "en_US")
            return f.string(from: NSNumber(value: rounded)) ?? UnitMath.format(rounded)
        }
        return UnitMath.format(rounded)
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
