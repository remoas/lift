import Foundation

/// Turns "2 scoops", "200 g", "a large", or nothing at all into grams, using
/// only USDA's own portion weights for the matched food.
public enum Portions {
    public struct Resolved: Hashable, Sendable {
        public let grams: Double
        public let label: String?
        public let confidence: Double
    }

    /// Words that name one countable unit in USDA portion labels, best first.
    static let countWords = ["medium or regular slice", "fillet", "breast", "patty", "sandwich", "bar", "fruit", "taco", "item",
                             "regular", "medium", "slice", "piece", "scoop", "container", "serving", "cup"]

    public static func resolve(_ s: SpokenFood, food: Food) -> Resolved {
        let q = s.quantity
        if let unit = s.unit {
            if let g = unit.grams {
                return .init(grams: (q ?? 1) * g, label: nil, confidence: q == nil ? 0.8 : 1.0)
            }
            if unit == .fluidOunce {
                let per = food.portions.first { $0.label.lowercased().hasPrefix("1 fl oz") }?.grams ?? 29.57
                return .init(grams: (q ?? 1) * per, label: nil, confidence: 1.0)
            }
            if let p = portion(food, words: unit.portionWords) {
                let per = p.grams / (leadingNumber(p.label) ?? 1)
                return .init(grams: (q ?? 1) * per, label: p.label, confidence: 0.95)
            }
            // A unit USDA doesn't list for this food ("a handful of almonds"):
            // use USDA's typical amount and ask.
            if let d = food.defaultPortion { return .init(grams: (q ?? 1) * d.grams, label: d.label, confidence: 0.5) }
        }
        if let q {
            let words = Text.tokens(s.foodWords)
            if let p = nounPortion(food, words: words) {
                return .init(grams: q * p.grams / (leadingNumber(p.label) ?? 1), label: p.label, confidence: 0.95)
            }
            if let c = countPortion(food, words: words) {
                // "a shake" → 1 scoop is a guess worth asking about; "an apple" → 1 medium is not.
                let vague: Set<String> = ["scoop", "container", "serving", "cup"]
                let conf = vague.contains(c.word) ? 0.6 : 0.8
                return .init(grams: q * c.portion.grams / (leadingNumber(c.portion.label) ?? 1), label: c.portion.label, confidence: conf)
            }
            if let d = food.defaultPortion { return .init(grams: q * d.grams, label: d.label, confidence: 0.5) }
        }
        if let d = food.defaultPortion { return .init(grams: (q ?? 1) * d.grams, label: d.label, confidence: 0.5) }
        if let p = countPortion(food, words: [])?.portion ?? food.portions.first(where: { usable($0.label) }) {
            return .init(grams: (q ?? 1) * p.grams / (leadingNumber(p.label) ?? 1), label: p.label, confidence: 0.4)
        }
        return .init(grams: (q ?? 1) * 100, label: "100 g", confidence: 0.3)
    }

    /// Labels a person would recognise: no brands ("1 McDonald's side salad"),
    /// no school or guideline amounts.
    static func usable(_ label: String) -> Bool {
        guard !label.contains("'"), !label.lowercased().contains("guideline"), !label.lowercased().contains("school") else { return false }
        return !label.dropFirst(2).contains { $0.isUppercase }
    }

    /// Tokens of a label's head: "1 medium breast, NS as to…" → ["medium", "breast"].
    static func headTokens(_ label: String) -> [String] {
        let head = label.split(separator: ",").first.map(String.init) ?? label
        let cut = head.split(separator: "(").first.map(String.init) ?? head
        return Array(Text.tokens(cut).dropFirst())
    }

    /// A portion naming the food itself: "1 egg", "1 banana", "1 medium hamburger".
    static func nounPortion(_ food: Food, words: [String]) -> Food.Portion? {
        for w in words.reversed() where w.count > 2 {
            if let p = food.portions.first(where: { p in
                guard isOne(p.label), usable(p.label) else { return false }
                let h = headTokens(p.label)
                return h == [w] || (h.count == 2 && h.last == w && ["medium", "regular"].contains(h[0]))
            }) { return p }
        }
        return nil
    }

    /// The best single countable portion for the food, and the word that names it.
    public static func countPortion(_ food: Food, words: [String]) -> (portion: Food.Portion, word: String)? {
        if let p = nounPortion(food, words: words), let w = headTokens(p.label).last { return (p, w) }
        for w in countWords {
            let parts = w.split(separator: " ").map(String.init)
            if let p = food.portions.first(where: { p in
                guard isOne(p.label), usable(p.label) else { return false }
                let h = headTokens(p.label)
                return parts.count > 1 ? p.label.lowercased().dropFirst(2).hasPrefix(w) : h.contains(w)
            }) {
                return (p, parts.count > 1 ? parts.last! : w)
            }
        }
        return nil
    }

    /// The unit to offer as "1 x / 2 xs" chips: a countable portion near USDA's
    /// typical amount, so the chips are plausible ("1 oz" of almonds, not "1 cup").
    public static func questionPortion(_ food: Food, words: [String], typical: Double) -> (portion: Food.Portion, word: String)? {
        func fits(_ p: Food.Portion) -> Bool {
            let one = p.grams / (leadingNumber(p.label) ?? 1)
            return typical <= 0 || (one >= typical * 0.3 && one <= typical * 3)
        }
        if let c = countPortion(food, words: words), fits(c.portion) { return c }
        for w in countWords + ["tablespoon", "oz"] {
            if let p = food.portions.first(where: { isOne($0.label) && usable($0.label) && headTokens($0.label).first == w && fits($0) }) {
                return (p, w)
            }
        }
        return nil
    }

    static func portion(_ food: Food, words: [String]) -> Food.Portion? {
        for w in words {
            let hits = food.portions.filter { p in
                let l = p.label.lowercased()
                return (leadingNumber(l) != nil) && Text.tokens(l).contains(Text.singular(w))
                    || l.contains(" \(w)")
            }
            // Prefer "1 cup" over "1 cup, mashed" over "1 cup (8 fl oz)".
            if let best = hits.min(by: { $0.label.count < $1.label.count }) { return best }
        }
        return nil
    }

    static func isOne(_ label: String) -> Bool { label.hasPrefix("1 ") }

    static func leadingNumber(_ label: String) -> Double? {
        guard let first = label.split(separator: " ").first else { return nil }
        if let d = Double(first) { return d }
        let f = first.split(separator: "/")
        if f.count == 2, let a = Double(f[0]), let b = Double(f[1]), b > 0 { return a / b }
        return nil
    }

    /// "1 scoop" → "scoop", "1 medium or regular slice" → "slice".
    static func unitWord(_ label: String) -> String {
        let head = label.split(separator: ",").first.map(String.init) ?? label
        let words = head.split(separator: " ").dropFirst().map(String.init)
        if head.contains(" or "), let last = words.last { return last }
        return words.joined(separator: " ")
    }

    static func plural(_ w: String) -> String {
        if ["oz", "tbsp", "tsp", "g"].contains(w) { return w }
        if w.hasSuffix("ch") || w.hasSuffix("sh") || w.hasSuffix("s") || w.hasSuffix("x") { return w + "es" }
        if w.hasSuffix("y"), let c = w.dropLast().last, !"aeiou".contains(c) { return w.dropLast() + "ies" }
        return w + "s"
    }
}
