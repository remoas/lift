import Foundation

/// A food as said: "two eggs", "protein shake, 2 scoops", "200 g chicken".
public struct SpokenFood: Hashable, Sendable {
    /// The words as the user said them (shown as the item name).
    public var phrase: String
    /// The food words only, for matching ("egg", "protein shake").
    public var foodWords: String
    public var quantity: Double?
    public var unit: SpokenUnit?
    /// Cooking cues the user gave ("fried", "with oil", "no oil").
    public var preparation: String?

    public init(phrase: String, foodWords: String, quantity: Double? = nil, unit: SpokenUnit? = nil, preparation: String? = nil) {
        self.phrase = phrase; self.foodWords = foodWords; self.quantity = quantity; self.unit = unit; self.preparation = preparation
    }
}

public enum SpokenUnit: String, Hashable, Sendable, CaseIterable {
    case gram, kilogram, ounce, pound, milliliter, fluidOunce, cup, tablespoon, teaspoon
    case slice, scoop, piece, bowl, serving, can, bottle, glass, container, bar, plate, handful
    case small, medium, large

    /// Exact mass in grams, when the unit is a weight (or ~1 g/ml for liquids).
    public var grams: Double? {
        switch self {
        case .gram: return 1
        case .kilogram: return 1000
        case .ounce: return 28.3495
        case .pound: return 453.592
        case .milliliter: return 1
        default: return nil
        }
    }

    /// Words matched against USDA portion labels ("1 scoop", "1 cup, cooked").
    public var portionWords: [String] {
        switch self {
        case .cup: return ["cup"]
        case .tablespoon: return ["tablespoon", "tbsp"]
        case .teaspoon: return ["teaspoon", "tsp"]
        case .fluidOunce: return ["fl oz"]
        case .slice: return ["slice", "piece"]
        case .scoop: return ["scoop"]
        case .piece: return ["piece", "slice"]
        case .bowl: return ["bowl"]
        case .serving: return ["serving"]
        case .can: return ["can"]
        case .bottle: return ["bottle"]
        case .glass: return ["glass", "cup"]
        case .container: return ["container"]
        case .bar: return ["bar"]
        case .plate: return ["plate"]
        case .handful: return ["handful"]
        case .small: return ["small"]
        case .medium: return ["medium"]
        case .large: return ["large"]
        case .gram, .kilogram, .ounce, .pound, .milliliter: return []
        }
    }

    static let words: [String: SpokenUnit] = [
        "g": .gram, "gram": .gram, "gr": .gram, "kg": .kilogram, "kilo": .kilogram, "kilogram": .kilogram,
        "oz": .ounce, "ounce": .ounce, "lb": .pound, "lbs": .pound, "pound": .pound,
        "ml": .milliliter, "milliliter": .milliliter, "millilitre": .milliliter,
        "cup": .cup, "mug": .cup, "tbsp": .tablespoon, "tablespoon": .tablespoon, "tsp": .teaspoon, "teaspoon": .teaspoon,
        "slice": .slice, "scoop": .scoop, "piece": .piece, "bowl": .bowl, "serving": .serving, "portion": .serving,
        "can": .can, "bottle": .bottle, "glass": .glass, "container": .container, "tub": .container, "bar": .bar,
        "plate": .plate, "plateful": .plate, "handful": .handful,
        "small": .small, "medium": .medium, "large": .large, "big": .large,
    ]
}

/// Keyword and unit parsing of a spoken or typed meal. No model: the same
/// result on every iPhone, and the fallback when Foundation Models is missing.
public enum MealParser {
    static let numbers: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "single": 1, "two": 2, "couple": 2, "pair": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "dozen": 12,
        "half": 0.5, "andahalf": 0.5, "quarter": 0.25, "both": 2,
    ]
    static let filler: Set<String> = ["i", "had", "have", "ate", "eaten", "eat", "for", "my", "some", "of", "the", "just", "about", "around",
                                      "roughly", "like", "maybe", "also", "um", "uh", "breakfast", "lunch", "dinner", "snack", "today", "this", "morning",
                                      "then", "plus", "drank", "drink", "in", "on", "at", "and", "with", "a", "an", "piece", "pieces", "serving"]
    static let prepWords: Set<String> = ["fried", "grilled", "baked", "boiled", "poached", "scrambled", "roasted", "steamed", "raw", "toasted", "broiled", "oil", "butter"]

    /// Phrases that contain a splitter but are one food.
    public static let compounds = ["mac and cheese", "macaroni and cheese", "peanut butter and jelly", "pb and j", "fish and chips",
                                   "rice and beans", "beans and rice", "salt and pepper", "biscuits and gravy", "chicken and waffles",
                                   "spaghetti and meatballs", "bread and butter", "cookies and cream", "half and half"]

    public static func parse(_ text: String) -> [SpokenFood] {
        var s = " " + text.lowercased()
            .replacingOccurrences(of: "½", with: " half ")
            .replacingOccurrences(of: "¼", with: " quarter ")
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "\n", with: ", ") + " "
        s = s.replacingOccurrences(of: " and a half ", with: " andahalf ")
        for (i, c) in compounds.enumerated() { s = s.replacingOccurrences(of: " \(c) ", with: " ⟦\(i)⟧ ") }
        var parts: [String] = []
        for chunk in s.components(separatedBy: CharacterSet(charactersIn: ",;.")) {
            var rest = " " + chunk + " "
            for sep in [" and then ", " and ", " with ", " plus ", " then ", " also "] {
                rest = rest.replacingOccurrences(of: sep, with: sep.contains("with") ? " ¦with " : " ¦ ")
            }
            parts += rest.components(separatedBy: "¦").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        var items: [SpokenFood] = []
        for raw in parts {
            var p = raw
            for (i, c) in compounds.enumerated() { p = p.replacingOccurrences(of: "⟦\(i)⟧", with: c) }
            let isWith = p.hasPrefix("with ")
            if isWith { p = String(p.dropFirst(5)) }
            guard let item = parseItem(p) else { continue }
            let cueOnly = ["oil", "butter", "olive oil", "fat"].contains(item.foodWords)
            // "protein shake, 2 scoops" / "shake with 2 scoops" / "eggs with oil": a
            // fragment with no food of its own belongs to the item before it.
            if var last = items.last, item.foodWords.isEmpty || (isWith && cueOnly) {
                items.removeLast()
                if last.quantity == nil, let q = item.quantity { last.quantity = q; last.unit = item.unit ?? last.unit }
                let cue = cueOnly ? item.foodWords : item.preparation
                if let cue { last.preparation = [last.preparation, cue].compactMap { $0 }.joined(separator: " ") }
                last.phrase += (isWith ? " with " : ", ") + item.phrase
                items.append(last)
                continue
            }
            if item.foodWords.isEmpty { continue }
            items.append(item)
        }
        return items
    }

    static func parseItem(_ phrase: String) -> SpokenFood? {
        let words = phrase.split(whereSeparator: { $0 == " " })
            .map { String($0).trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return nil }
        var quantity: Double?
        var unit: SpokenUnit?
        var food: [String] = []
        var prep: [String] = []
        var i = 0
        while i < words.count {
            let raw = words[i]
            let t = Text.singular(raw)
            let next = i + 1 < words.count ? Text.singular(words[i + 1]) : nil
            if let n = number(t), unit == nil || quantity == nil {
                if let q = quantity, n == 0.5 { quantity = q + 0.5 }          // "one and a half"
                else if quantity == nil {
                    quantity = (n == 1 && next == "half") ? 0.5 : n          // "a half"
                    if n == 1, next == "half" { i += 1 }
                }
                i += 1
                continue
            }
            if t == "fl", next == "oz" { unit = .fluidOunce; if quantity == nil { quantity = 1 }; i += 2; continue }
            // "protein bar", "burrito bowl", "2 protein bars": a unit word that ends
            // the phrase right after food words names the food, not an amount.
            if SpokenUnit.words[t] != nil, i == words.count - 1, !food.isEmpty, unit == nil,
               ![.small, .medium, .large].contains(SpokenUnit.words[t]!) {
                food.append(t); i += 1; continue
            }
            if unit == nil, let u = SpokenUnit.words[t] {
                let size = [.small, .medium, .large].contains(u)
                // A size word only counts as the unit when no other unit is given.
                if !size || unit == nil {
                    unit = u
                    if quantity == nil, !size { quantity = 1 }
                    i += 1
                    if i < words.count, words[i] == "of" { i += 1 }
                    continue
                }
            }
            if let g = gramsToken(t) { quantity = g.0; unit = g.1; i += 1; continue }
            if t == "no" || t == "without", let n = next, ["oil", "butter", "fat"].contains(n) { prep.append("no " + n); i += 2; continue }
            if prepWords.contains(t) { prep.append(t) }
            if !filler.contains(t) { food.append(t) }
            i += 1
        }
        return SpokenFood(phrase: phrase.trimmingCharacters(in: .whitespaces),
                          foodWords: food.joined(separator: " "),
                          quantity: quantity, unit: unit,
                          preparation: prep.isEmpty ? nil : prep.joined(separator: " "))
    }

    static func number(_ t: String) -> Double? {
        if let n = numbers[t] { return n }
        if let d = Double(t), d > 0, d < 5000 { return d }
        if t.contains("/") {
            let f = t.split(separator: "/")
            if f.count == 2, let a = Double(f[0]), let b = Double(f[1]), b > 0 { return a / b }
        }
        return nil
    }

    /// "200g", "6oz" written as one token.
    static func gramsToken(_ t: String) -> (Double, SpokenUnit)? {
        guard let split = t.firstIndex(where: { $0.isLetter }), split != t.startIndex,
              let n = Double(t[..<split]), let u = SpokenUnit.words[String(t[split...])] else { return nil }
        return (n, u)
    }
}
