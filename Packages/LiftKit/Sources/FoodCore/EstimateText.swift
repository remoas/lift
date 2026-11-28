import Foundation

/// Every number the user sees is rounded and says "about" (AC 127).
public enum EstimateText {
    public static func kcal(_ v: Double) -> Int { Int((v / 10).rounded()) * 10 }
    public static func protein(_ v: Double) -> Int { Int(v.rounded()) }

    /// "About 640 kcal, 52 g protein" (meal total).
    public static func mealTotal(kcal k: Double, protein p: Double) -> String {
        "About \(kcal(k)) kcal, \(protein(p)) g protein"
    }
    /// "about 150 kcal, 12 g protein" (one item).
    public static func item(kcal k: Double, protein p: Double) -> String {
        "about \(kcal(k)) kcal, \(protein(p)) g protein"
    }
    /// "about 18 g" (a meal row on Log).
    public static func rowProtein(_ p: Double) -> String { "about \(protein(p)) g" }

    public static let caption = "Estimates, based on what you said."
    public static let typedCaption = "Estimates, based on what you typed."
}

/// Protein for one day, and the line at the top of the food block (AC 124, 133).
public struct DailyProtein: Hashable, Sendable {
    public let grams: Double
    public let goal: Int?

    public init(grams: Double, goal: Int?) { self.grams = grams; self.goal = goal.flatMap { $0 > 0 ? $0 : nil } }

    /// Sums meals logged on the same calendar day as `day`.
    public static func total<S: Sequence>(_ meals: S, on day: Date, calendar: Calendar = .current, goal: Int? = nil) -> DailyProtein
    where S.Element == (date: Date, protein: Double) {
        let g = meals.filter { calendar.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + $1.protein }
        return DailyProtein(grams: g, goal: goal)
    }

    public var rounded: Int { EstimateText.protein(grams) }

    /// "52 g protein today" or, with a goal, "Protein 52 of 150 g".
    public var line: String {
        if let goal { return "Protein \(rounded) of \(goal) g" }
        return "\(rounded) g protein today"
    }

    /// With a goal, the frame splits the line: a "Protein" label over "{n} of {goal} g".
    public var goalValue: String? { goal.map { "\(rounded) of \($0) g" } }

    /// 0...1 progress for the goal line; nil without a goal.
    public var progress: Double? { goal.map { min(1, max(0, grams / Double($0))) } }
}
