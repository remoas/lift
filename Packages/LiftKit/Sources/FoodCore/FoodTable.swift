import Foundation

/// One USDA FoodData Central food, per 100 g, with USDA's own household portions.
public struct Food: Hashable, Sendable {
    public enum Source: String, Sendable { case fndds = "s", foundation = "f", srLegacy = "r" }
    public struct Portion: Hashable, Sendable {
        public let label: String
        public let grams: Double
        public init(label: String, grams: Double) { self.label = label; self.grams = grams }
    }

    public let fdcId: Int
    public let source: Source
    public let name: String
    public let kcalPer100g: Double
    public let proteinPer100g: Double
    public let portions: [Portion]

    public init(fdcId: Int, source: Source, name: String, kcalPer100g: Double, proteinPer100g: Double, portions: [Portion]) {
        self.fdcId = fdcId; self.source = source; self.name = name
        self.kcalPer100g = kcalPer100g; self.proteinPer100g = proteinPer100g; self.portions = portions
    }

    public func kcal(grams: Double) -> Double { kcalPer100g * grams / 100 }
    public func protein(grams: Double) -> Double { proteinPer100g * grams / 100 }

    /// USDA's "Quantity not specified" portion (FNDDS), the survey's typical amount.
    public var defaultPortion: Portion? {
        portions.first { $0.label.lowercased() == "quantity not specified" }
    }
}

/// The bundled slim table (`usda-foods.tsv`), built by `tools/usda/build_food_table.py`
/// from the official FoodData Central downloads. Nothing here is estimated.
public final class FoodTable: @unchecked Sendable {
    public let foods: [Food]
    private let byName: [String: Int]
    private let byID: [Int: Int]
    /// Normalized token → indices of foods whose name contains it.
    let index: [String: [Int]]
    /// Normalized tokens of each food's name, and of its first comma segment.
    let tokens: [[String]]
    let headTokens: [Set<String>]

    public init(foods: [Food]) {
        self.foods = foods
        var byName: [String: Int] = [:], byID: [Int: Int] = [:], index: [String: [Int]] = [:]
        var tokens: [[String]] = [], heads: [Set<String>] = []
        tokens.reserveCapacity(foods.count); heads.reserveCapacity(foods.count)
        for (i, f) in foods.enumerated() {
            if byName[f.name.lowercased()] == nil { byName[f.name.lowercased()] = i }
            byID[f.fdcId] = i
            let t = Text.tokens(f.name)
            tokens.append(t)
            heads.append(Set(Text.tokens(String(f.name.split(separator: ",").first ?? ""))))
            for tok in Set(t) { index[tok, default: []].append(i) }
        }
        self.byName = byName; self.byID = byID; self.index = index
        self.tokens = tokens; self.headTokens = heads
    }

    public func food(named name: String) -> Food? { byName[name.lowercased()].map { foods[$0] } }
    public func food(fdcId: Int) -> Food? { byID[fdcId].map { foods[$0] } }

    /// Parses the TSV (one food per line; `#` comments).
    public static func parse(_ tsv: String) -> FoodTable {
        var foods: [Food] = []
        foods.reserveCapacity(14_000)
        for line in tsv.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasPrefix("#") { continue }
            let c = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard c.count >= 5, let id = Int(c[0]), let src = Food.Source(rawValue: String(c[1])),
                  let kcal = Double(c[3]), let prot = Double(c[4]) else { continue }
            var portions: [Food.Portion] = []
            if c.count > 5, !c[5].isEmpty {
                for p in c[5].split(separator: "|") {
                    guard let eq = p.lastIndex(of: "="), let g = Double(p[p.index(after: eq)...]), g > 0 else { continue }
                    portions.append(.init(label: String(p[..<eq]), grams: g))
                }
            }
            foods.append(Food(fdcId: id, source: src, name: String(c[2]), kcalPer100g: kcal, proteinPer100g: prot, portions: portions))
        }
        return FoodTable(foods: foods)
    }

    /// The table shipped in the app bundle. Loaded once, off the main thread by callers.
    public static let bundled: FoodTable = {
        guard let url = Bundle.module.url(forResource: "usda-foods", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return FoodTable(foods: []) }
        return parse(text)
    }()

    /// In-screen source line (AC 129) and the full USDA citation for Settings.
    public static let sourceLine = "Source: USDA FoodData Central"
    public static let citation = "U.S. Department of Agriculture, Agricultural Research Service. FoodData Central, 2026. fdc.nal.usda.gov."
}

/// Lowercasing, punctuation stripping and light singularizing, shared by the
/// parser and the matcher so both sides tokenize the same way.
enum Text {
    static func tokens(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        for ch in s.lowercased() {
            if ch.isLetter || ch.isNumber { cur.append(ch) } else if !cur.isEmpty { out.append(singular(cur)); cur = "" }
        }
        if !cur.isEmpty { out.append(singular(cur)) }
        return out
    }

    static let keepS: Set<String> = ["ns", "nfs", "hummus", "couscous", "asparagus", "molasses", "oats", "grits", "swiss", "bass", "glass", "chips", "fries", "lentils", "less", "brussels", "cress", "citrus", "octopus", "species", "series", "plus", "us", "is", "as", "its", "has", "was", "this", "yes"]

    static let ieWords: Set<String> = ["cookie", "brownie", "smoothie", "pie", "veggie", "hoagie", "calorie", "potpie", "pastie", "beanie", "goodie", "rotie"]

    static func singular(_ w: String) -> String {
        if w.count <= 3 || keepS.contains(w) { return w }
        if w.hasSuffix("ies") {
            let ie = String(w.dropLast())
            return ieWords.contains(ie) ? ie : String(w.dropLast(3)) + "y"
        }
        if w.hasSuffix("oes") || w.hasSuffix("ches") || w.hasSuffix("shes") || w.hasSuffix("xes") || w.hasSuffix("sses") { return String(w.dropLast(2)) }
        if w.hasSuffix("ves"), w != "olives", w != "chives" { return String(w.dropLast(3)) + "f" }
        if w.hasSuffix("s"), !w.hasSuffix("ss"), !w.hasSuffix("us") { return String(w.dropLast()) }
        return w
    }
}
