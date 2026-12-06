import Foundation

// Device-neutral presentation logic shared by the iPhone set row, rest bar and
// PR banner now, and the Watch and Live Activity in phase 2.

public enum SetRowState: Equatable, Sendable {
    case upcoming
    case current
    case done
    case best
}

public struct SetRowModel: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var number: Int
    public var kind: SetKind
    public var lastTime: String?      // "185 lb × 8", nil = never done
    public var weightText: String?    // "185", nil = "Add weight"
    public var unit: WeightUnit
    public var reps: Int
    public var secondary: String?     // "84 kg" when the other unit is shown
    public var state: SetRowState
    public var loadKind: LoadKind
    public var weight: Double

    public init(id: UUID, number: Int, kind: SetKind, lastTime: String?, weightText: String?, unit: WeightUnit, reps: Int, secondary: String?, state: SetRowState, loadKind: LoadKind = .loaded, weight: Double = 0) {
        self.id = id
        self.number = number
        self.kind = kind
        self.lastTime = lastTime
        self.weightText = weightText
        self.unit = unit
        self.reps = reps
        self.secondary = secondary
        self.state = state
        self.loadKind = loadKind
        self.weight = weight
    }

    public var isDone: Bool { state == .done || state == .best }

    public var accessibilityLabel: String {
        let last = lastTime.map { "last time \($0.replacingOccurrences(of: " × ", with: " by ").replacingOccurrences(of: "Bodyweight", with: "bodyweight"))" } ?? "first time"
        let today: String
        if weightText == nil {
            today = unit.isPlates ? "no plates yet, \(reps) reps" : "no weight yet, \(reps) reps"
        } else {
            let shown = weight > 0 ? weight : Double(weightText ?? "") ?? 0
            today = "today \(LoadText.voiceOver(weight: shown, unit: unit, reps: reps, kind: loadKind))"
        }
        let status = state == .best ? "Done, new best." : (isDone ? "Done." : "Not done.")
        return "Set \(number), \(last), \(today). \(status)"
    }
}

public enum WeightText {
    /// Delegates to `LoadText` so every surface shares one formatter.
    public static func pair(_ set: SetSnapshot, in unit: WeightUnit, step: Double, bodyweight: Bool = false, kind: LoadKind? = nil, style: LoadText.Style = .full) -> String {
        LoadText.pair(set, in: unit, step: step, kind: kind ?? (bodyweight ? .bodyweight : .loaded), style: style)
    }

    public static func weight(_ kg: Double, in unit: WeightUnit) -> String {
        let v = UnitMath.convert(kg, from: .kg, to: unit)
        return "\(UnitMath.format(v.rounded())) \(unit.symbol)"
    }

    /// Most plates a side the set editor draws (AC 146); past that the caption groups them.
    public static let maxDrawnPlates = 6

    /// "45 + 25 + 2.5", or grouped past 6: "45 × 7", "45 × 6 + 10".
    public static func platesText(_ perSide: [Double]) -> String {
        if perSide.count > maxDrawnPlates {
            var runs: [(Double, Int)] = []
            for p in perSide {
                if let last = runs.last, last.0 == p { runs[runs.count - 1].1 += 1 } else { runs.append((p, 1)) }
            }
            return runs.map { $0.1 > 1 ? "\(UnitMath.format($0.0)) × \($0.1)" : UnitMath.format($0.0) }.joined(separator: " + ")
        }
        return perSide.map(UnitMath.format).joined(separator: " + ")
    }

    /// Plate-loaded machine, the same caption as the bar's. `plates.bar` is the
    /// carriage weight (0 for none). Two points: "45 + 25 a side · 4 plates".
    /// One point: "45 + 45 + 25 on the peg · 3 plates". "Closest: 185 lb" when
    /// the plates can't make it, "No plates" with nothing on.
    public static func machinePlateLine(target: Double, plates: PlateSet, points: Int) -> String {
        let load = PlateCalculator.load(target: target, using: plates, points: points)
        let u = plates.unit.symbol
        if !load.isExact { return "Closest: \(UnitMath.format(load.loaded)) \(u)" }
        let carriage = plates.bar > 0 ? "\(UnitMath.format(plates.bar)) \(u) carriage · " : ""
        if load.perSide.isEmpty { return plates.bar > 0 ? "Just the \(UnitMath.format(plates.bar)) \(u) carriage" : "No plates" }
        let count = load.perSide.count * load.points
        let counted = "\(count) \(count == 1 ? "plate" : "plates")"
        let place = load.points == 1 ? "on the peg" : "a side"
        return "\(carriage)\(platesText(load.perSide)) \(place) · \(counted)"
    }

    /// "45 lb bar · 45 + 25 + 2.5 a side", "Just the bar" or "Closest: 185 lb" (AC 146).
    /// Past 6 a side: "45 lb bar · 45 × 7 a side", "45 lb bar · 45 × 6 + 10 a side".
    public static func plateLine(target: Double, plates: PlateSet) -> String {
        let load = PlateCalculator.load(target: target, using: plates)
        let u = plates.unit.symbol
        if !load.isExact { return "Closest: \(UnitMath.format(load.loaded)) \(u)" }
        if load.perSide.isEmpty { return "Just the bar" }
        let side = platesText(load.perSide)
        return "\(UnitMath.format(plates.bar)) \(u) bar · \(side) a side"
    }
}

/// The single banner shown for a set: the strongest kind only.
public struct PRBannerContent: Equatable, Sendable {
    public var kind: RecordKind
    public var exercise: String
    public var headline: String   // "205 lb × 5"
    public var why: String
    public var accessibility: String

    /// Priority: Heaviest > Estimated max > Most reps > Biggest set.
    public static func top(_ kinds: [RecordKind]) -> RecordKind? {
        RecordKind.allCases.first(where: kinds.contains)
    }

    public static func make(kinds: [RecordKind], exercise: String, set: SetSnapshot, history: [SetSnapshot], unit: WeightUnit, loadKind: LoadKind = .loaded) -> PRBannerContent? {
        // Don't invent a 0 lb estimated 1RM for bodyweight / band / assisted lifts, or for stack plates.
        let kinds = (loadKind == .loaded && !set.unit.isPlates) ? kinds : kinds.filter { $0 != .bestE1RM }
        guard let kind = top(kinds) else { return nil }
        let book = PRDetector.book(from: history)
        let shown = set.unit.isPlates ? WeightUnit.plates : (set.unit == unit || !unit.isMass ? set.unit : unit)
        let headline = LoadText.pair(weight: set.weight, unit: shown, reps: set.reps, kind: loadKind)
        func inUnit(_ kg: Double) -> String { UnitMath.format(UnitMath.convert(kg, from: .kg, to: unit).rounded()) }
        let newE1 = set.e1RMKg.map { inUnit($0) + " " + unit.symbol }
        let why: String
        switch kind {
        case .heaviestWeight:
            if set.unit.isPlates {
                let prev = book.sets.filter { $0.unit.isPlates }.map(\.weight).max() ?? 0
                let delta = set.weight - prev
                why = "Heaviest yet, up \(UnitMath.format(delta)) \(WeightUnit.plates.symbol(for: delta)) from \(UnitMath.format(prev))."
            } else {
                let delta = UnitMath.convert(set.weightKg - book.heaviestKg, from: .kg, to: unit)
                var s = "Heaviest yet, up \(UnitMath.format((delta * 2).rounded() / 2)) \(unit.symbol) from \(inUnit(book.heaviestKg))."
                if let newE1, loadKind == .loaded { s += " Estimated max is now \(newE1)." }
                why = s
            }
        case .bestE1RM:
            let delta = UnitMath.convert((set.e1RMKg ?? 0) - book.bestE1RMKg, from: .kg, to: unit)
            why = "Your estimated max is now \(newE1 ?? ""), up \(UnitMath.format(delta.rounded()))."
        case .mostReps:
            let prev = set.unit.isPlates ? (book.mostReps(atOrAbovePlates: set.weight) ?? 0) : (book.mostReps(atOrAboveKg: set.weightKg) ?? 0)
            let d = set.reps - prev
            let load = LoadText.pair(weight: set.weight, unit: shown, reps: set.reps, kind: loadKind)
            let at = load.replacingOccurrences(of: " × \(set.reps)", with: "")
            why = "\(set.reps) reps at \(at), \(d) more than ever."
        case .bestVolume:
            if set.unit.isPlates {
                why = "Your biggest set of \(exercise), \(LoadText.pair(weight: set.weight, unit: .plates, reps: set.reps, kind: loadKind))."
            } else {
                why = "Your biggest set of \(exercise), \(UnitMath.format(UnitMath.convert(set.volumeKg, from: .kg, to: unit).rounded())) \(unit.symbol)."
            }
        }
        return PRBannerContent(kind: kind, exercise: exercise, headline: headline, why: why,
                               accessibility: "New best, \(exercise), \(LoadText.voiceOver(weight: set.weight, unit: shown, reps: set.reps, kind: loadKind))")
    }
}

/// Date-based rest countdown, correct after backgrounding.
public struct RestCountdown: Codable, Equatable, Sendable {
    public var endsAt: Date
    public var total: TimeInterval
    public var setID: UUID?

    public init(seconds: Int, from now: Date = Date(), setID: UUID? = nil) {
        total = TimeInterval(max(seconds, 0))
        endsAt = now.addingTimeInterval(total)
        self.setID = setID
    }

    public func remaining(at date: Date) -> TimeInterval { max(endsAt.timeIntervalSince(date), 0) }
    /// 1 → 0 as rest drains (the draining line).
    public func progress(at date: Date) -> Double { total > 0 ? remaining(at: date) / total : 0 }

    public mutating func adjust(by seconds: Int, now: Date = Date()) {
        endsAt = endsAt.addingTimeInterval(TimeInterval(seconds))
        total = max(total + TimeInterval(seconds), 1)
        if endsAt < now { endsAt = now }
    }

    public static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

public enum Week {
    /// Monday-start week containing `date`.
    public static func start(of date: Date, calendar: Calendar = .current) -> Date {
        var cal = calendar
        cal.firstWeekday = 2
        return cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
    }

    public static func count(_ dates: [Date], inWeekOf date: Date, calendar: Calendar = .current) -> Int {
        let s = start(of: date, calendar: calendar)
        let e = s.addingTimeInterval(7 * 86_400)
        return dates.filter { $0 >= s && $0 < e }.count
    }

    public static func ordinal(_ n: Int) -> String {
        let words = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"]
        return n >= 1 && n <= words.count ? words[n - 1] : "\(n)th"
    }
}

/// Exercise-detail lede. Every variant that uses e1RM names "estimated max".
public enum ExerciseDetailLede {
    public static func text(workoutCount: Int, loadKind: LoadKind,
                            latestText: String? = nil, holdingForThree: Bool = false,
                            delta: Int? = nil, since: String? = nil) -> String? {
        if workoutCount == 0 { return "Not logged yet." }
        if workoutCount == 1 { return "You've logged this once. Next time, you'll have a number to beat." }
        if loadKind != .loaded { return "Logged \(workoutCount) times." }
        guard let latestText else { return nil }
        if holdingForThree { return "Estimated max holding at \(latestText) for 3 sessions." }
        if let delta, let since {
            let direction = delta >= 0 ? "up" : "down"
            return "Your estimated max is \(latestText), \(direction) \(abs(delta)) since \(since)."
        }
        return "Your estimated max is \(latestText)."
    }
}

