import Foundation

public struct PlateSet: Codable, Equatable, Sendable {
    public var unit: WeightUnit
    public var bar: Double
    /// Plate sizes available, any order. Unlimited pairs of each are assumed.
    public var plates: [Double]

    public init(unit: WeightUnit, bar: Double, plates: [Double]) {
        self.unit = unit
        self.bar = bar
        self.plates = plates
    }

    public static let standardKg = PlateSet(unit: .kg, bar: 20, plates: [25, 20, 15, 10, 5, 2.5, 1.25])
    public static let standardLb = PlateSet(unit: .lb, bar: 45, plates: [45, 35, 25, 10, 5, 2.5])

    public static func standard(for unit: WeightUnit) -> PlateSet {
        unit == .kg ? standardKg : standardLb
    }
}

public struct PlateLoad: Equatable, Sendable {
    /// Plates for ONE load point (one side of a bar, or the one peg), heaviest first.
    public var perSide: [Double]
    /// How many load points the plates are shared across: 2 for a bar or a
    /// two-point machine, 1 for a machine with a single peg.
    public var points: Int = 2
    /// Total weight actually loaded (bar or carriage + every point).
    public var loaded: Double
    /// Target minus loaded; non-zero when the target can't be made exactly.
    public var remainder: Double

    public var isExact: Bool { abs(remainder) < 0.001 }
}

public enum PlateCalculator {
    /// Plates per side for `target`. Exact whenever any combination of the
    /// available plates makes it (fewest plates, heaviest first); otherwise the
    /// heaviest load that doesn't go over the target. Greedy alone gave false
    /// "Closest" results for custom sets (45/25/10: 105 a side is 10 + 10 + 10,
    /// not 25 + nothing), so greedy is only the fast path.
    ///
    /// `points` is 2 for a barbell (and a two-point machine): the same plates on
    /// each side. For a machine, `set.bar` is the carriage or sled's own weight
    /// (0 when it has none). With 1, every plate goes on the one peg.
    public static func load(target: Double, using set: PlateSet, points: Int = 2) -> PlateLoad {
        let points = points == 1 ? 1 : 2
        guard target > set.bar else {
            return PlateLoad(perSide: [], points: points, loaded: set.bar, remainder: target - set.bar)
        }
        let plates = Array(Set(set.plates.filter { $0 > 0 })).sorted(by: >)
        let perSideTarget = (target - set.bar) / Double(points)

        // Fast path: greedy, which is exact for standard sets.
        var remaining = perSideTarget
        var greedy: [Double] = []
        for plate in plates {
            while remaining + 0.0001 >= plate {
                greedy.append(plate)
                remaining -= plate
            }
        }
        if abs(remaining) < 0.001 { return make(greedy, target: target, bar: set.bar, points: points) }

        // Exact search in hundredths: fewest plates for every reachable amount.
        let units = plates.map { Int(($0 * 100).rounded()) }
        let goal = Int((perSideTarget * 100).rounded(.down))
        guard goal > 0, !units.isEmpty, goal <= 200_000 else { return make(greedy, target: target, bar: set.bar, points: points) }
        var count = [Int](repeating: Int.max, count: goal + 1)
        var via = [Int](repeating: -1, count: goal + 1)
        count[0] = 0
        for amount in 1...goal {
            for (i, u) in units.enumerated() where u <= amount && count[amount - u] != Int.max {
                let c = count[amount - u] + 1
                // Plates are heaviest first, so a tie keeps the heavier plate.
                if c < count[amount] { count[amount] = c; via[amount] = i }
            }
        }
        var best = goal
        while best > 0 && count[best] == Int.max { best -= 1 }
        var perSide: [Double] = []
        var a = best
        while a > 0, via[a] >= 0 {
            perSide.append(plates[via[a]])
            a -= units[via[a]]
        }
        perSide.sort(by: >)
        // Keep greedy if the search can't do better (never "Closest" below greedy).
        if perSide.reduce(0, +) + 0.0001 < greedy.reduce(0, +) { perSide = greedy }
        return make(perSide, target: target, bar: set.bar, points: points)
    }

    private static func make(_ perSide: [Double], target: Double, bar: Double, points: Int) -> PlateLoad {
        let loaded = bar + Double(points) * perSide.reduce(0, +)
        let remainder = ((target - loaded) * 1000).rounded() / 1000
        return PlateLoad(perSide: perSide, points: points, loaded: loaded, remainder: remainder)
    }
}
