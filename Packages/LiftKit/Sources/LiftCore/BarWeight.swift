import Foundation

/// Standard and lighter training bars, plus the first-time default for a
/// plate-loaded lift. The default is never below the bar.
public enum BarWeight {
    /// Common Olympic and training bars in pounds.
    public static let barbellLb: [Double] = [45, 35, 25, 15]
    /// Common Olympic and training bars in kilograms.
    public static let barbellKg: [Double] = [20, 15, 10]

    /// Typical EZ-bar weights. An Olympic EZ bar is usually 25 lb / 10 kg, not 45.
    public static let ezBarLb: [Double] = [25, 15]
    public static let ezBarKg: [Double] = [10]

    public static func options(for equipment: Equipment, unit: WeightUnit, including current: Double? = nil) -> [Double] {
        var opts: [Double]
        switch equipment {
        case .barbell, .trapBar:
            opts = unit == .kg ? barbellKg : barbellLb
        case .ezBar:
            opts = unit == .kg ? ezBarKg : ezBarLb
        default:
            opts = []
        }
        if let current, !opts.contains(where: { abs($0 - current) < 0.001 }) {
            opts.append(current)
            opts.sort(by: >)
        }
        return opts
    }

    /// Empty standard bar: 45 lb / 20 kg for a barbell or trap bar, 25 lb / 10 kg for an EZ bar.
    public static func standard(for equipment: Equipment, unit: WeightUnit) -> Double? {
        options(for: equipment, unit: unit).first
    }

    /// Paired bar in the other unit (45 lb ↔ 20 kg, 35 lb ↔ 15 kg, 25 lb ↔ 10 kg).
    /// 15 lb has no listed kilogram counterpart.
    public static func counterpart(of weight: Double, from unit: WeightUnit) -> Double? {
        let pairs: [(Double, Double)] = [(45, 20), (35, 15), (25, 10)]
        let rounded = (weight * 100).rounded() / 100
        for (lb, kg) in pairs {
            if unit == .lb, abs(rounded - lb) < 0.001 { return kg }
            if unit == .kg, abs(rounded - kg) < 0.001 { return lb }
        }
        return nil
    }

    /// Bar weight in `unit`. A chosen bar is converted (using the listed
    /// counterpart when there is one); otherwise the standard or settings bar.
    public static func resolved(equipment: Equipment, unit: WeightUnit, chosen: Double? = nil, chosenUnit: WeightUnit? = nil, settingsBar: Double? = nil) -> Double {
        if let chosen {
            let from = chosenUnit ?? unit
            if from == unit { return chosen }
            return counterpart(of: chosen, from: from) ?? UnitMath.convert(chosen, from: from, to: unit)
        }
        if equipment == .ezBar { return standard(for: .ezBar, unit: unit) ?? 0 }
        if let settingsBar, equipment.usesPlates { return settingsBar }
        return standard(for: equipment, unit: unit) ?? 0
    }

    /// First-time default for an unlogged set. 0 when the exercise isn't a
    /// loaded bar (machines, dumbbells, and so on stay blank until you type).
    public static func startingWeight(equipment: Equipment, unit: WeightUnit, chosen: Double? = nil, chosenUnit: WeightUnit? = nil, settingsBar: Double? = nil) -> Double {
        guard equipment.loadsPlates else { return 0 }
        return resolved(equipment: equipment, unit: unit, chosen: chosen, chosenUnit: chosenUnit, settingsBar: settingsBar)
    }

    /// Carriage or sled weights to pick from for a plate-loaded machine. 0 is
    /// the default: most carry nothing until plates go on.
    public static let carriageLb: [Double] = [0, 10, 20, 25, 35, 45, 55, 65]
    public static let carriageKg: [Double] = [0, 5, 10, 15, 20, 25, 30]

    public static func carriageOptions(unit: WeightUnit, including current: Double? = nil) -> [Double] {
        var opts = unit == .kg ? carriageKg : carriageLb
        if let current, !opts.contains(where: { abs($0 - current) < 0.001 }) {
            opts.append(current)
            opts.sort()
        }
        return opts
    }

    /// Floor a weight at the bar (or carriage) for plate-loaded exercises. Never goes below 0.
    public static func floor(_ weight: Double, bar: Double, usesPlates: Bool) -> Double {
        usesPlates ? max(weight, bar) : max(weight, 0)
    }
}

extension PlateSet {
    /// The same plates on a different bar (per-exercise or a lighter bar).
    public func withBar(_ bar: Double) -> PlateSet {
        PlateSet(unit: unit, bar: bar, plates: plates)
    }
}
