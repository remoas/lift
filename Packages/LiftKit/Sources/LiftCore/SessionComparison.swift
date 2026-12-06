import Foundation

/// The kind of day a workout was, worked out from what was lifted. Lift has no
/// saved routines, so the muscles trained are the day's identity.
public enum DayType: String, Codable, CaseIterable, Sendable {
    case push, pull, legs
    /// No one group had most of the work (full body, upper body).
    case mixed

    public var label: String {
        switch self {
        case .push: return "Push"
        case .pull: return "Pull"
        case .legs: return "Legs"
        case .mixed: return "Mixed"
        }
    }

    /// "Legs day", "Push day", "Mixed day".
    public var dayName: String { "\(label) day" }

    /// Which day a primary muscle belongs to. Core and neck belong to none.
    public static func of(_ muscle: MuscleGroup) -> DayType? {
        switch muscle {
        case .upperChest, .midChest, .lowerChest, .frontDelts, .sideDelts, .triceps: return .push
        case .rearDelts, .lats, .traps, .rhomboids, .lowerBack, .biceps, .forearms: return .pull
        case .quads, .hamstrings, .glutes, .adductors, .abductors, .calves: return .legs
        case .abs, .obliques, .neck: return nil
        }
    }

    /// One group must have at least this share of the working sets to name the day.
    public static let majority = 0.6

    /// What the work was. Each exercise's working sets are split evenly across
    /// its primary muscles. `nil` when nothing counted (only core, or no sets).
    public static func classify(_ blocks: [(primary: [MuscleGroup], sets: Int)]) -> DayType? {
        var score: [DayType: Double] = [:]
        for block in blocks where block.sets > 0 {
            let groups = block.primary.compactMap(DayType.of)
            guard !groups.isEmpty else { continue }
            for g in groups { score[g, default: 0] += Double(block.sets) / Double(groups.count) }
        }
        let total = score.values.reduce(0, +)
        guard total > 0, let top = score.max(by: { $0.value < $1.value }) else { return nil }
        return top.value / total >= majority ? top.key : .mixed
    }
}

/// A finished (or finishing) workout reduced to what a comparison needs.
public struct SessionSummary: Equatable, Sendable {
    public var id: UUID
    public var start: Date
    public var volumeKg: Double
    public var type: DayType?

    public init(id: UUID, start: Date, volumeKg: Double, type: DayType?) {
        self.id = id
        self.start = start
        self.volumeKg = volumeKg
        self.type = type
    }
}

/// End-of-workout volume, against the last workout of the same kind of day, and
/// never against a different one (legs against pull is not a comparison).
public struct VolumeComparison: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        /// The last same-type session's volume and day.
        case compared(previousKg: Double, date: Date)
        /// Nothing earlier of this type.
        case first
        /// The workout has no day type (nothing but core, or nothing logged).
        case unclassified
    }

    public var type: DayType?
    public var currentKg: Double
    public var outcome: Outcome

    /// The latest earlier session of the same type that moved something. Sessions
    /// of other types are skipped even when they are more recent.
    public static func make(current: SessionSummary, history: [SessionSummary]) -> VolumeComparison {
        guard let type = current.type else {
            return VolumeComparison(type: nil, currentKg: current.volumeKg, outcome: .unclassified)
        }
        let previous = history
            .filter { $0.id != current.id && $0.start < current.start && $0.type == type && $0.volumeKg > 0 }
            .max { $0.start < $1.start }
        guard let previous else { return VolumeComparison(type: type, currentKg: current.volumeKg, outcome: .first) }
        return VolumeComparison(type: type, currentKg: current.volumeKg, outcome: .compared(previousKg: previous.volumeKg, date: previous.start))
    }

    /// "28 Nov", or "28 Nov 2025" when it isn't this year.
    public static func dayText(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        f.dateFormat = sameYear ? "d MMM" : "d MMM yyyy"
        return f.string(from: date)
    }

    /// What it was compared to: "vs last Legs day, 28 Nov". nil when it wasn't compared.
    public func label(now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let type, case .compared(_, let date) = outcome else { return nil }
        return "vs last \(type.dayName), \(Self.dayText(date, now: now, calendar: calendar))"
    }

    /// "up 1,250 lb", "down 300 lb" or "level".
    private func change(_ previousKg: Double, _ format: (Double) -> String) -> String {
        let delta = abs(currentKg - previousKg)
        let shown = format(delta)
        if delta < max(previousKg * 0.005, 0.5) || shown.hasPrefix("0 ") { return "level" }
        return currentKg > previousKg ? "up \(shown)" : "down \(shown)"
    }

    /// The Volume row's second line.
    /// "Up 1,250 lb vs last Legs day, 28 Nov (11,200 lb)" or "First Legs day logged, so this is the number to beat".
    public func detail(format: (Double) -> String, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch outcome {
        case .compared(let previousKg, _):
            let head = change(previousKg, format)
            let first = head.prefix(1).uppercased() + head.dropFirst()
            return "\(first) \(label(now: now, calendar: calendar) ?? "") (\(format(previousKg)))"
        case .first:
            return "First \(type?.dayName ?? "day") logged, so this is the number to beat"
        case .unclassified:
            return "Nothing earlier to compare it with"
        }
    }

    /// The tail of the Finish lede, after "3 of 5 targets beaten":
    /// ", 12,450 lb moved, up 1,250 lb vs last Legs day, 28 Nov."
    public func ledeTail(format: (Double) -> String, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch outcome {
        case .compared(let previousKg, _):
            return ", \(format(currentKg)) moved, \(change(previousKg, format)) \(label(now: now, calendar: calendar) ?? "")."
        case .first:
            return ", \(format(currentKg)) moved, your first \(type?.dayName ?? "day") logged."
        case .unclassified:
            return ", \(format(currentKg)) moved."
        }
    }
}
