import Foundation

/// Every number the user sees is rounded and says "about" (AC 127).
public enum EstimateText {
    public static func kcal(_ v: Double) -> Int { Int((v / 10).rounded()) * 10 }
    public static func protein(_ v: Double) -> Int { Int(v.rounded()) }

    /// Shown on the meal sheet when nothing could be estimated (never a confident 0).
    public static let noEstimate = "Couldn’t estimate. Tap Edit to add numbers."

    /// "About 640 kcal, 52 g protein" (meal total).
    public static func mealTotal(kcal k: Double, protein p: Double) -> String {
        if kcal(k) == 0 && protein(p) == 0 { return noEstimate }
        return "About \(kcal(k)) kcal, \(protein(p)) g protein"
    }
    /// "about 150 kcal, 12 g protein" (one item).
    public static func item(kcal k: Double, protein p: Double) -> String {
        if kcal(k) == 0 && protein(p) == 0 { return noEstimate }
        return "about \(kcal(k)) kcal, \(protein(p)) g protein"
    }
    /// "about 18 g" (a meal row on Log).
    public static func rowProtein(_ p: Double) -> String { "about \(protein(p)) g" }

    /// "1,280" (English only in v1, so a fixed separator).
    public static func grouped(_ n: Int) -> String {
        let digits = String(abs(n))
        var out = ""
        for (i, c) in digits.reversed().enumerated() {
            if i > 0, i % 3 == 0 { out.append(",") }
            out.append(c)
        }
        return (n < 0 ? "-" : "") + String(out.reversed())
    }

    /// Cuisine and place adjectives that stay capital in a spoken food name.
    private static let proper = Set([
        "greek", "swiss", "french", "italian", "spanish", "mexican", "thai",
        "chinese", "japanese", "korean", "vietnamese", "indian", "turkish",
        "mediterranean", "caesar", "parmesan", "asiago",
    ])

    /// "a greek yogurt" → "A Greek yogurt" (QA nit: sentence-case English).
    public static func spokenName(_ phrase: String) -> String {
        let trimmed = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        return trimmed.split(separator: " ", omittingEmptySubsequences: false).enumerated().map { i, raw in
            let word = String(raw)
            guard !word.isEmpty else { return word }
            let lower = word.lowercased()
            if i == 0 || proper.contains(lower) {
                return word.prefix(1).uppercased() + word.dropFirst()
            }
            return word
        }.joined(separator: " ")
    }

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

    /// The Food tab's protein number (AC 124): "about 96 g", "about 96 of 160 g",
    /// or "0 g" for an empty day (nothing to estimate yet).
    public func value(meals: Int, kcal: Double = 0) -> String {
        guard meals > 0 else { return goal.map { "0 of \($0) g" } ?? "0 g" }
        if rounded == 0 && EstimateText.kcal(kcal) == 0 { return "no estimate" }
        if let goal { return "about \(rounded) of \(goal) g" }
        return "about \(rounded) g"
    }

    /// Grams left to the goal, nil without a goal or once it is reached.
    public var toGo: Int? {
        guard let goal else { return nil }
        let left = goal - rounded
        return left > 0 ? left : nil
    }

    /// The line under the number (F1, F2, F4): the goal remainder while a goal
    /// is set and not reached, otherwise the day's calories.
    public func caption(kcal: Double, meals: Int) -> String {
        guard meals > 0 else { return "Nothing logged yet today." }
        if rounded == 0 && EstimateText.kcal(kcal) == 0 { return "Couldn’t estimate. Open a meal to add numbers." }
        if let toGo { return "About \(toGo) g to go. Change the goal in Settings." }
        let k = EstimateText.grouped(EstimateText.kcal(kcal))
        return "About \(k) kcal across \(meals) \(meals == 1 ? "meal" : "meals")."
    }

    /// 0...1 progress for the goal line; nil without a goal.
    public var progress: Double? { goal.map { min(1, max(0, grams / Double($0))) } }
}
