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
    /// Calories the user said for this item, if any. `each` is still per unit until resolved.
    public var saidKcal: Double?
    /// Protein grams the user said for this item, if any.
    public var saidProtein: Double?
    /// True when `saidKcal` / `saidProtein` are per item ("180 calories each").
    public var nutritionIsEach: Bool

    public init(phrase: String, foodWords: String, quantity: Double? = nil, unit: SpokenUnit? = nil, preparation: String? = nil,
                saidKcal: Double? = nil, saidProtein: Double? = nil, nutritionIsEach: Bool = false) {
        self.phrase = phrase; self.foodWords = foodWords; self.quantity = quantity; self.unit = unit; self.preparation = preparation
        self.saidKcal = saidKcal; self.saidProtein = saidProtein; self.nutritionIsEach = nutritionIsEach
    }

    /// Totals after applying "each" to the quantity (default 1).
    public var resolvedKcal: Double? { saidKcal.map { $0 * (nutritionIsEach ? (quantity ?? 1) : 1) } }
    public var resolvedProtein: Double? { saidProtein.map { $0 * (nutritionIsEach ? (quantity ?? 1) : 1) } }

    var hasNutrition: Bool { saidKcal != nil || saidProtein != nil }
    var hasFood: Bool { !foodWords.isEmpty }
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
                                      "then", "plus", "drank", "drink", "in", "on", "at", "and", "with", "a", "an", "piece", "pieces", "serving",
                                      "probably", "used", "were", "each", "across"]
    static let prepWords: Set<String> = ["fried", "grilled", "baked", "boiled", "poached", "scrambled", "roasted", "steamed", "raw", "toasted", "broiled", "oil", "butter"]
    /// A word at the end of "tuna and sweetcorn wraps" names the dish, not a new food.
    static let containers: Set<String> = ["wrap", "sandwich", "burrito", "taco", "salad", "bowl", "omelet", "omelette", "roll", "sub"]

    /// Phrases that contain a splitter but are one food.
    public static let compounds = ["mac and cheese", "macaroni and cheese", "peanut butter and jelly", "pb and j", "fish and chips",
                                   "rice and beans", "beans and rice", "salt and pepper", "biscuits and gravy", "chicken and waffles",
                                   "spaghetti and meatballs", "bread and butter", "cookies and cream", "half and half"]

    static let proteinNutrition = try! NSRegularExpression(
        pattern: #"(?:(?:about|around|roughly|probably)\s+)?(\d+(?:\.\d+)?)\s*(?:g|grams?)\s*(?:of\s+)?protein(?:\s+each)?"#,
        options: .caseInsensitive)
    static let kcalNutrition = try! NSRegularExpression(
        pattern: #"(?:(?:about|around|roughly|probably)\s+)?(\d+(?:\.\d+)?)\s*(?:calories|k?cals?)(?:\s+each)?"#,
        options: .caseInsensitive)
    static let rangePattern = try! NSRegularExpression(
        pattern: #"(\d+(?:\.\d+)?)\s*(?:[-–]|to)\s*(\d+(?:\.\d+)?)\s*(oz|ounces?|g|grams?|kg|lb|lbs|pounds?|ml|cups?)"#,
        options: .caseInsensitive)
    // Tight "7-8oz" with no space before the unit.
    static let tightRangePattern = try! NSRegularExpression(
        pattern: #"(\d+(?:\.\d+)?)\s*[-–]\s*(\d+(?:\.\d+)?)(oz|ounces?|g|grams?|kg|lb|lbs|pounds?|ml)"#,
        options: .caseInsensitive)
    static let acrossPattern = try! NSRegularExpression(
        pattern: #"\bacross\s+the\s+(?:\d+|two|three|four|five|six|both)\s+\w+"#,
        options: .caseInsensitive)
    static let werePattern = try! NSRegularExpression(
        pattern: #"\bthe\s+\w+\s+were\b"#,
        options: .caseInsensitive)

    /// True when the text itself states calories or protein (so those numbers
    /// must be kept, even if a language model later splits the foods).
    public static func hasExplicitNutrition(_ text: String) -> Bool {
        let s = NSRange(text.startIndex..., in: text)
        return proteinNutrition.firstMatch(in: text, range: s) != nil
            || kcalNutrition.firstMatch(in: text, range: s) != nil
    }

    public static func parse(_ text: String) -> [SpokenFood] {
        var s = " " + text.lowercased()
            .replacingOccurrences(of: "½", with: " half ")
            .replacingOccurrences(of: "¼", with: " quarter ")
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "\n", with: ", ") + " "
        s = s.replacingOccurrences(of: " and a half ", with: " andahalf ")
        s = replace(tightRangePattern, in: s, with: rangeReplacement)
        s = replace(rangePattern, in: s, with: rangeReplacement)
        s = replace(acrossPattern, in: s, with: { _, _ in " " })
        s = replace(werePattern, in: s, with: { _, _ in " " })
        for (i, c) in compounds.enumerated() { s = s.replacingOccurrences(of: " \(c) ", with: " ⟦\(i)⟧ ") }
        var parts: [String] = []
        for chunk in splitClauses(s) {
            var rest = " " + chunk + " "
            // A list of fillings that ends in a wrap / sandwich stays one phrase.
            if endingContainer(rest) != nil, rest.contains(" and ") {
                parts.append(rest.trimmingCharacters(in: .whitespaces))
                continue
            }
            for sep in [" and then ", " and ", " with ", " plus ", " then ", " also "] {
                rest = rest.replacingOccurrences(of: sep, with: sep.contains("with") ? " ¦with " : " ¦ ")
            }
            parts += rest.components(separatedBy: "¦").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        var items: [SpokenFood] = []
        for raw in parts {
            var p = raw
            for (i, c) in compounds.enumerated() { p = p.replacingOccurrences(of: "⟦\(i)⟧", with: c) }
            let (nutrition, remainder, each) = extractNutrition(p)
            let leftover = remainder.trimmingCharacters(in: .whitespaces)
            // "About 180 calories each and 2 wraps": the calories belong to
            // the previous food, not to the wraps that follow "and".
            let startsNewFood = leftover.hasPrefix("and ") || leftover.hasPrefix("plus ") || leftover.hasPrefix("then ")
            if nutrition.hasNutrition, leftover.isEmpty || startsNewFood {
                let fragment = SpokenFood(phrase: "", foodWords: "",
                                          saidKcal: nutrition.kcal, saidProtein: nutrition.protein, nutritionIsEach: each)
                items.append(contentsOf: attachOrParse(fragment, remainder: startsNewFood ? strippingConnector(leftover) : leftover, isWith: false))
                continue
            }
            let isWith = leftover.hasPrefix("with ")
            let body = isWith ? String(leftover.dropFirst(5)) : leftover
            if endingContainer(body) != nil, body.contains(" and ") || body.contains(" and") {
                var group = parseContainer(body)
                if nutrition.hasNutrition, !group.isEmpty {
                    group[0] = apply(nutrition, each: each, to: group[0])
                }
                items.append(contentsOf: group)
                continue
            }
            guard var item = parseItem(body.isEmpty ? p : body) else { continue }
            if nutrition.hasNutrition { item = apply(nutrition, each: each, to: item) }
            if !body.isEmpty { item.phrase = body.trimmingCharacters(in: .whitespaces) }
            let cueOnly = ["oil", "butter", "olive oil", "fat"].contains(item.foodWords)
            // "protein shake, 2 scoops" / "shake with 2 scoops" / "eggs with oil": a
            // fragment with no food of its own belongs to the item before it.
            if let last = items.last, item.foodWords.isEmpty || (isWith && cueOnly) {
                items.removeLast()
                items.append(merge(last, item, isWith: isWith, cueOnly: cueOnly))
                continue
            }
            if item.foodWords.isEmpty, !item.hasNutrition { continue }
            items.append(item)
        }
        return collapse(items)
    }

    /// Applies calories or protein said in `text` onto a model-produced split,
    /// so a better food split still keeps the numbers the user typed or said.
    public static func mergingNutrition(_ spoken: [SpokenFood], from text: String) -> [SpokenFood] {
        let annotated = parse(text)
        guard annotated.contains(where: \.hasNutrition) else { return spoken }
        var out = spoken
        for fact in annotated where fact.hasNutrition {
            if let i = out.lastIndex(where: { sharesFood($0, fact) }) ?? (out.isEmpty ? nil : out.index(before: out.endIndex)) {
                out[i] = apply(Nutrition(kcal: fact.saidKcal, protein: fact.saidProtein), each: fact.nutritionIsEach, to: out[i])
            }
        }
        return out
    }

    // MARK: Nutrition and ranges

    struct Nutrition { var kcal: Double?; var protein: Double?; var hasNutrition: Bool { kcal != nil || protein != nil } }

    static func extractNutrition(_ text: String) -> (Nutrition, remainder: String, each: Bool) {
        var s = text
        var nutr = Nutrition()
        var each = false
        func pull(_ re: NSRegularExpression, into key: WritableKeyPath<Nutrition, Double?>) {
            let matches = re.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed()
            for m in matches {
                guard m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: s), let n = Double(s[r]) else { continue }
                nutr[keyPath: key] = n
                let full = String(s[Range(m.range, in: s)!])
                if full.lowercased().contains("each") { each = true }
                s.replaceSubrange(Range(m.range, in: s)!, with: " ")
            }
        }
        pull(proteinNutrition, into: \.protein)
        pull(kcalNutrition, into: \.kcal)
        s = s.replacingOccurrences(of: "  ", with: " ")
        return (nutr, s, each)
    }

    static func apply(_ n: Nutrition, each: Bool, to item: SpokenFood) -> SpokenFood {
        var item = item
        if let k = n.kcal { item.saidKcal = k }
        if let p = n.protein { item.saidProtein = p }
        if n.hasNutrition, each { item.nutritionIsEach = true }
        return item
    }

    static func rangeReplacement(_ m: NSTextCheckingResult, _ s: String) -> String {
        guard m.numberOfRanges > 3,
              let aR = Range(m.range(at: 1), in: s), let bR = Range(m.range(at: 2), in: s),
              let uR = Range(m.range(at: 3), in: s),
              let a = Double(s[aR]), let b = Double(s[bR]) else { return String(s[Range(m.range, in: s)!]) }
        let mid = (a + b) / 2
        let unit = String(s[uR])
        let tenths = (mid * 10).rounded() / 10
        let shown = tenths == tenths.rounded() ? String(Int(tenths)) : String(tenths)
        return " \(shown)\(unit) "
    }

    /// Commas, semicolons, and sentence-ending periods. A decimal like 7.5
    /// is not a sentence break.
    static func splitClauses(_ s: String) -> [String] {
        let re = try! NSRegularExpression(pattern: #"[;,]|\.(?:\s+|$)"#)
        var parts: [String] = []
        var last = s.startIndex
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let r = Range(m.range, in: s) else { continue }
            parts.append(String(s[last..<r.lowerBound]))
            last = r.upperBound
        }
        parts.append(String(s[last...]))
        return parts
    }

    static func replace(_ re: NSRegularExpression, in text: String, with sub: (NSTextCheckingResult, String) -> String) -> String {
        var s = text
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            guard let r = Range(m.range, in: s) else { continue }
            s.replaceSubrange(r, with: sub(m, s))
        }
        return s
    }

    // MARK: Container dishes and merging

    static func endingContainer(_ text: String) -> String? {
        let words = text.split(whereSeparator: { $0 == " " })
            .map { Text.singular(String($0).trimmingCharacters(in: .punctuationCharacters)) }
            .filter { !$0.isEmpty }
        guard let last = words.last, containers.contains(last) else { return nil }
        return last
    }

    /// "2 big tuna and sweetcorn and low fat mayo wraps" → 2 wraps + the fillings.
    static func parseContainer(_ phrase: String) -> [SpokenFood] {
        let words = phrase.split(whereSeparator: { $0 == " " })
            .map { String($0).trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
        guard let last = words.last, containers.contains(Text.singular(last)) else {
            return parseItem(phrase).map { [$0] } ?? []
        }
        var i = 0
        var quantity: Double?
        var unit: SpokenUnit?
        while i < words.count - 1 {
            let t = Text.singular(words[i])
            if let n = number(t) { quantity = n; i += 1; continue }
            if let u = SpokenUnit.words[t], [.small, .medium, .large].contains(u) { unit = u; i += 1; continue }
            break
        }
        let filling = words[i..<(words.count - 1)].joined(separator: " ")
        let containerWord = Text.singular(last)
        var qtyWords: [String] = []
        if let quantity { qtyWords.append(quantity == quantity.rounded() ? String(Int(quantity)) : String(quantity)) }
        if let unit { qtyWords.append(unit == .large ? "big" : unit.rawValue) }
        qtyWords.append(Portions.plural(containerWord))
        var items = [SpokenFood(phrase: qtyWords.joined(separator: " "), foodWords: containerWord, quantity: quantity, unit: unit)]
        for part in filling.components(separatedBy: " and ").map({ $0.trimmingCharacters(in: .whitespaces) }).filter({ !$0.isEmpty }) {
            if let item = parseItem(part), item.hasFood { items.append(item) }
        }
        return items
    }

    static func strippingConnector(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        for p in ["and ", "plus ", "then ", "also "] {
            if t.hasPrefix(p) { return String(t.dropFirst(p.count)).trimmingCharacters(in: .whitespaces) }
        }
        return t
    }

    static func attachOrParse(_ fragment: SpokenFood, remainder: String, isWith: Bool) -> [SpokenFood] {
        var out: [SpokenFood] = [fragment]
        let rest = remainder.trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return out }
        if endingContainer(rest) != nil, rest.contains(" and ") {
            out.append(contentsOf: parseContainer(rest))
            return out
        }
        if let item = parseItem(rest), item.hasFood { out.append(item) }
        return out
    }

    static func merge(_ last: SpokenFood, _ item: SpokenFood, isWith: Bool, cueOnly: Bool) -> SpokenFood {
        var last = last
        if last.quantity == nil, let q = item.quantity { last.quantity = q; last.unit = item.unit ?? last.unit }
        else if item.unit?.grams != nil, item.quantity != nil {
            // A later "7.5 oz of tuna" replaces a vague count on the same food.
            last.quantity = item.quantity
            last.unit = item.unit
        }
        if let k = item.saidKcal { last.saidKcal = k }
        if let p = item.saidProtein { last.saidProtein = p }
        if item.nutritionIsEach { last.nutritionIsEach = true }
        let cue = cueOnly ? item.foodWords : item.preparation
        if let cue { last.preparation = [last.preparation, cue].compactMap { $0 }.joined(separator: " ") }
        if last.foodWords.isEmpty { last.foodWords = item.foodWords; last.phrase = item.phrase }
        else if item.hasFood, item.foodWords.count > last.foodWords.count, sharesFood(last, item) {
            last.foodWords = item.foodWords
            last.phrase = item.phrase
        } else if (item.hasFood || item.quantity != nil || item.preparation != nil), !item.phrase.isEmpty {
            last.phrase += (isWith ? " with " : ", ") + item.phrase
        }
        return last
    }

    /// Later sentences that name an earlier food ("7.5 oz of tuna", "keto wraps")
    /// update that food instead of adding a second copy.
    static func collapse(_ items: [SpokenFood]) -> [SpokenFood] {
        var out: [SpokenFood] = []
        for item in items {
            if !item.hasFood, item.hasNutrition || item.quantity != nil, let last = out.indices.last {
                out[last] = merge(out[last], item, isWith: false, cueOnly: false)
                continue
            }
            if item.hasFood, let i = out.lastIndex(where: { sharesFood($0, item) }) {
                out[i] = merge(out[i], item, isWith: false, cueOnly: false)
                continue
            }
            if item.hasFood || item.hasNutrition { out.append(item) }
        }
        return out
    }

    static func sharesFood(_ a: SpokenFood, _ b: SpokenFood) -> Bool {
        let ignore: Set<String> = FoodMatcher.ignorable.union(filler).union(["keto", "low", "fat", "light"])
        let wa = Set(a.foodWords.split(separator: " ").map(String.init)).subtracting(ignore)
        let wb = Set(b.foodWords.split(separator: " ").map(String.init)).subtracting(ignore)
        return !wa.isEmpty && !wb.isEmpty && !wa.isDisjoint(with: wb)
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
