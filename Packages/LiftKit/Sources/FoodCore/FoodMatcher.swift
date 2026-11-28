import Foundation

/// Finds the USDA food that best stands for a spoken food. Curated aliases
/// first, then a token search over the whole table.
public struct FoodMatcher: Sendable {
    public let table: FoodTable
    private let aliases: [[String]: Int]

    /// Words that size or describe a food without changing which food it is.
    static let ignorable: Set<String> = ["big", "small", "medium", "large", "plain", "homemade", "fresh", "hot", "cold", "regular", "little", "huge", "quick", "nice", "whole"]
    /// Words in USDA names that carry no food meaning.
    static let nameNoise: Set<String> = ["ns", "nfs", "as", "to", "or", "and", "with", "of", "type", "the", "a", "not", "from", "made", "added", "eaten", "any", "size", "form"]

    public init(table: FoodTable) {
        self.table = table
        var a: [[String]: Int] = [:]
        for (spoken, name) in FoodAliases.table {
            guard let i = table.foods.firstIndex(where: { $0.name == name }) else { continue }
            a[Self.keyTokens(spoken)] = i
        }
        aliases = a
    }

    static func keyTokens(_ s: String) -> [String] {
        Text.tokens(s).filter { !MealParser.filler.contains($0) }
    }

    public func match(_ spoken: SpokenFood) -> Food? {
        let q = Self.keyTokens(spoken.foodWords)
        guard !q.isEmpty else { return nil }
        let core = q.filter { !Self.ignorable.contains($0) }
        if let i = aliases[core] ?? aliases[q] { return table.foods[i] }
        if let found = search(core.isEmpty ? q : core) { return found }
        // Fall back to the longest alias inside the words ("chicken thing" → chicken).
        for len in stride(from: core.count - 1, through: 1, by: -1) {
            for start in 0...(core.count - len) {
                if let i = aliases[Array(core[start..<(start + len)])] { return table.foods[i] }
            }
        }
        return nil
    }

    /// Token search: every query word should appear in the name; words in the
    /// first comma segment count double; FNDDS and generic (NFS / "NS as to")
    /// names win ties; shorter names beat longer ones.
    public func search(_ q: [String]) -> Food? {
        guard !q.isEmpty else { return nil }
        var candidates: [Int: Int] = [:]
        for t in Set(q) { for i in table.index[t] ?? [] { candidates[i, default: 0] += 1 } }
        let need = q.count <= 2 ? q.count : Int((Double(Set(q).count) * 0.67).rounded(.up))
        var best: (score: Double, index: Int)?
        for (i, hits) in candidates where hits >= need {
            let f = table.foods[i]
            let toks = table.tokens[i]
            let head = table.headTokens[i]
            var score = Double(hits) * 3
            for t in Set(q) where head.contains(t) { score += 2 }
            if let first = q.first, toks.first == first { score += 1 }
            if head == Set(q) { score += 1.5 }            // "Blueberries, raw" over "Blueberry syrup"
            if toks.contains("raw") && hits == Set(q).count { score += 0.3 }
            let extra = Set(toks).subtracting(q).subtracting(Self.nameNoise).count
            score -= Double(extra) * 0.35
            switch f.source { case .fndds: score += 1.2; case .foundation: score += 0.4; case .srLegacy: break }
            if toks.contains("nfs") || f.name.contains("NS as to") { score += 0.8 }
            if f.portions.isEmpty { score -= 1 }
            if best == nil || score > best!.score || (score == best!.score && f.name.count < table.foods[best!.index].name.count) {
                best = (score, i)
            }
        }
        return best.map { table.foods[$0.index] }
    }
}
