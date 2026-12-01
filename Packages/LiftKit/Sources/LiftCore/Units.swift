import Foundation

/// The units a set can be logged in. Mass units (kg, lb) are converted for
/// comparison; `plates` is a count of selectorized stack pins and is never
/// turned into kilograms.
public enum WeightUnit: String, Codable, CaseIterable, Sendable, Identifiable {
    case kg
    case lb
    case plates

    public var id: String { rawValue }

    /// kg and lb, for unit pickers that must not offer stack plates.
    public static let massUnits: [WeightUnit] = [.kg, .lb]

    public var isMass: Bool { self == .kg || self == .lb }
    public var isPlates: Bool { self == .plates }

    public var symbol: String {
        switch self {
        case .kg: return "kg"
        case .lb: return "lb"
        case .plates: return "plates"
        }
    }

    /// "plate" or "plates".
    public func symbol(for count: Double) -> String {
        guard isPlates else { return symbol }
        return abs(count - 1) < 0.001 ? "plate" : "plates"
    }

    public var other: WeightUnit {
        switch self {
        case .kg: return .lb
        case .lb: return .kg
        case .plates: return .plates
        }
    }

    /// Default ± step on the weight stepper: one small plate pair, or one stack pin.
    public var defaultStep: Double {
        switch self {
        case .kg: return 2.5
        case .lb: return 5
        case .plates: return 1
        }
    }
}

public enum UnitMath {
    public static let poundsPerKilogram = 2.20462

    /// Converts a mass to kilograms. Stack plates have no kilogram equivalent.
    public static func kilograms(_ value: Double, _ unit: WeightUnit) -> Double {
        switch unit {
        case .kg: return value
        case .lb: return value / poundsPerKilogram
        case .plates: return 0
        }
    }

    public static func convert(_ value: Double, from: WeightUnit, to: WeightUnit) -> Double {
        if from == to { return value }
        guard from.isMass, to.isMass else { return value }
        return to == .kg ? value / poundsPerKilogram : value * poundsPerKilogram
    }

    /// Rounds to the nearest multiple of `step` (the nearest weight you can load).
    public static func round(_ value: Double, toStep step: Double) -> Double {
        guard step > 0 else { return value }
        return (value / step).rounded() * step
    }

    /// Converts and snaps to a loadable increment in the target unit.
    /// Mass and stack plates are never converted into each other.
    public static func convertLoadable(_ value: Double, from: WeightUnit, to: WeightUnit, step: Double? = nil) -> Double {
        if from == to { return from.isPlates ? value.rounded() : value }
        guard from.isMass, to.isMass else { return from.isPlates || to.isPlates ? value.rounded() : value }
        return round(convert(value, from: from, to: to), toStep: step ?? to.defaultStep)
    }

    /// "100", "102.5", "1.25" – no trailing zeros, at most two decimals.
    public static func format(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        var s = String(format: "%.2f", rounded)
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }
}
