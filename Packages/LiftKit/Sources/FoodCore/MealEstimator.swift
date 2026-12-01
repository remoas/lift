import Foundation

/// One estimated food. Numbers always come from USDA per-100 g values times grams.
public struct EstimatedItem: Hashable, Sendable, Identifiable {
    public var id: Int
    public var spoken: SpokenFood
    public var food: Food?
    public var grams: Double
    public var portionLabel: String?
    /// 0...1. Below `MealEstimator.askBelow` the item is worth a follow-up.
    public var confidence: Double

    public var kcal: Double { spoken.resolvedKcal ?? food?.kcal(grams: grams) ?? 0 }
    public var protein: Double { spoken.resolvedProtein ?? food?.protein(grams: grams) ?? 0 }
    public var isEstimated: Bool { food != nil || spoken.hasNutrition }

    /// "Protein shake, 2 scoops": the words as said, first letter capitalized.
    public var displayName: String {
        return EstimateText.spokenName(spoken.phrase)
    }
}

public struct FollowUp: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable { case portion, oil }
    public struct Option: Hashable, Sendable, Identifiable {
        public var id: String { label }
        public let label: String
        public let grams: Double?
        public let fdcId: Int?
        public init(label: String, grams: Double?, fdcId: Int?) { self.label = label; self.grams = grams; self.fdcId = fdcId }
    }
    public var id: String { "\(itemID)-\(kind)" }
    public let itemID: Int
    public let kind: Kind
    public let title: String
    public let options: [Option]
    /// What "Not sure" means (AC 138): USDA's default household portion for the
    /// food ("Quantity not specified"), or the USDA "NS as to fat" food for oil.
    public let notSure: Option
    /// kcal at stake between the options; questions are asked biggest first.
    public let impact: Double
}

public struct MealEstimate: Hashable, Sendable {
    public var items: [EstimatedItem]
    public var followUps: [FollowUp]
    public var kcal: Double { items.reduce(0) { $0 + $1.kcal } }
    public var protein: Double { items.reduce(0) { $0 + $1.protein } }
    public var hasEstimate: Bool { items.contains { $0.isEstimated } }
}

public struct MealEstimator: Sendable {
    public static let askBelow = 0.7
    public static let maxFollowUps = 2

    public let matcher: FoodMatcher
    public init(table: FoodTable = .bundled) { matcher = FoodMatcher(table: table) }

    public func estimate(_ text: String) -> MealEstimate { estimate(MealParser.parse(text)) }

    public func estimate(_ spoken: [SpokenFood]) -> MealEstimate {
        var items: [EstimatedItem] = []
        for (n, s) in spoken.enumerated() {
            guard var food = matcher.match(s) else {
                items.append(EstimatedItem(id: n, spoken: s, food: nil, grams: 0, portionLabel: nil, confidence: 0))
                continue
            }
            if let prep = s.preparation, let v = oilVariants(of: food) {
                if prep.contains("no ") { food = v.without } else if prep.contains("oil") || prep.contains("butter") || prep.contains("fried") { food = v.with }
            }
            let p = Portions.resolve(s, food: food)
            items.append(EstimatedItem(id: n, spoken: s, food: food, grams: p.grams, portionLabel: p.label, confidence: p.confidence))
        }
        return MealEstimate(items: items, followUps: followUps(for: items))
    }

    // MARK: Follow-ups (AC 128: at most two, biggest kcal first)

    func followUps(for items: [EstimatedItem]) -> [FollowUp] {
        var qs: [FollowUp] = []
        for item in items {
            guard let food = item.food else { continue }
            if item.confidence < Self.askBelow, let q = portionQuestion(item, food) { qs.append(q) }
            if item.spoken.preparation == nil, let v = oilVariants(of: food), v.ns == food {
                let a = v.without.kcal(grams: item.grams), b = v.with.kcal(grams: item.grams)
                if abs(b - a) >= 20 {
                    qs.append(FollowUp(itemID: item.id, kind: .oil, title: "Was the \(Self.shortName(item)) cooked with oil?",
                                       options: [.init(label: "No oil", grams: nil, fdcId: v.without.fdcId),
                                                 .init(label: "With oil", grams: nil, fdcId: v.with.fdcId)],
                                       notSure: .init(label: "Not sure", grams: nil, fdcId: food.fdcId), impact: abs(b - a)))
                }
            }
        }
        return Array(qs.sorted { $0.impact > $1.impact }.prefix(Self.maxFollowUps))
    }

    func portionQuestion(_ item: EstimatedItem, _ food: Food) -> FollowUp? {
        var name = Self.shortName(item)
        let said = item.spoken.phrase.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        let saidPlural = !name.contains(" ") && said.contains(Portions.plural(name))
        if saidPlural { name = Portions.plural(name) }
        let title = "How big \(Self.isPlural(item) || saidPlural ? "were" : "was") the \(name)?"
        let sizes = ["small", "medium", "large"].compactMap { w in food.portions.first { $0.label.lowercased() == "1 \(w)" }.map { (w, $0.grams) } }
        if sizes.count == 3 {
            let opts = sizes.map { FollowUp.Option(label: $0.0.capitalized, grams: $0.1, fdcId: nil) }
            return FollowUp(itemID: item.id, kind: .portion, title: title, options: opts,
                            notSure: .init(label: "Not sure", grams: food.defaultPortion?.grams ?? sizes[1].1, fdcId: nil),
                            impact: food.kcal(grams: sizes[2].1 - sizes[0].1))
        }
        guard let c = Portions.questionPortion(food, words: Text.tokens(item.spoken.foodWords), typical: item.grams) else { return nil }
        let word = c.word == "regular" || c.word == "medium" ? Self.shortName(item) : c.word
        let one = c.portion.grams / max(Portions.leadingNumber(c.portion.label) ?? 1, 0.01)
        let opts = [FollowUp.Option(label: "1 \(word)", grams: one, fdcId: nil),
                    FollowUp.Option(label: "2 \(Portions.plural(word))", grams: one * 2, fdcId: nil)]
        return FollowUp(itemID: item.id, kind: .portion, title: title, options: opts,
                        notSure: .init(label: "Not sure", grams: food.defaultPortion?.grams ?? item.grams, fdcId: nil), impact: food.kcal(grams: one))
    }

    /// Applies an answer. "Not sure" is passed as `question.notSure`.
    public func apply(_ option: FollowUp.Option, to q: FollowUp, in estimate: MealEstimate) -> MealEstimate {
        var e = estimate
        guard let i = e.items.firstIndex(where: { $0.id == q.itemID }) else { return e }
        if let g = option.grams { e.items[i].grams = g; e.items[i].portionLabel = option.label.lowercased() }
        if let id = option.fdcId, let f = matcher.table.food(fdcId: id) { e.items[i].food = f }
        e.items[i].confidence = max(e.items[i].confidence, Self.askBelow)
        e.followUps.removeAll { $0.id == q.id }
        return e
    }

    /// The "shake" in "How big was the shake?": up to two food words as said,
    /// without describing words ("protein shake" → "shake", "sweet potato" stays).
    static let descriptors: Set<String> = ["protein", "chocolate", "vanilla", "whey", "homemade", "leftover"]
    static func shortName(_ item: EstimatedItem) -> String {
        var words = item.spoken.foodWords.split(separator: " ").map(String.init)
            .filter { !FoodMatcher.ignorable.contains($0) && (!MealParser.prepWords.contains($0) || $0 == "butter" || $0 == "oil") }
        while words.count > 1, descriptors.contains(words[0]) { words.removeFirst() }
        if words.count > 2 { words = [words.last!] }
        return words.isEmpty ? item.spoken.foodWords : words.joined(separator: " ")
    }

    static func isPlural(_ item: EstimatedItem) -> Bool {
        ["fries", "chips", "oats", "grits", "noodles"].contains(shortName(item))
    }

    // MARK: Oil variants ("NS as to fat" → "no added fat" / "with oil")

    struct OilVariants: Equatable { let ns: Food; let without: Food; let with: Food }

    func oilVariants(of food: Food) -> OilVariants? {
        let name = food.name
        let base: String
        if let r = name.range(of: ", NS as to fat") { base = String(name[..<r.lowerBound]) }
        else if let r = name.range(of: ", no added fat") { base = String(name[..<r.lowerBound]) }
        else if let r = name.range(of: ", fat added") { base = String(name[..<r.lowerBound]) }
        else if let r = name.range(of: " with oil") ?? name.range(of: ", made with oil") { base = String(name[..<r.lowerBound]) }
        else { return nil }
        let t = matcher.table
        let candidates = [base + ", NS as to fat", base + ", NS as to fat type", base + ", NS as to fat added in cooking"]
        let ns = candidates.lazy.compactMap { t.food(named: $0) }.first ?? food
        guard let without = t.food(named: base + ", no added fat"),
              let with = t.food(named: base + " with oil") ?? t.food(named: base + ", made with oil")
                ?? t.food(named: base + ", fat added, NS as to fat type") ?? t.food(named: base + ", fat added")
        else { return nil }
        return OilVariants(ns: ns, without: without, with: with)
    }
}
