import Foundation

/// Whether a first-time set opens on Bodyweight or on a weight to type.
///
/// Loaded equipment (barbell, dumbbell, cable, machine, and the rest) is never
/// Bodyweight. A bar with no history opens at the empty bar; everything else
/// that takes a number opens empty, ready to type.
///
/// `.other` means no implement was chosen: a custom exercise left unspecified,
/// or an equipment string the app doesn't recognise. That opens as a typed
/// weight unless the name clearly says bodyweight (pull-up, push-up, dip,
/// plank, and the same kind of unloaded movement).
///
/// A bodyweight tag whose name is a biceps lift, and not a pull-up, chin-up,
/// or anything else that clearly says bodyweight, is treated as loaded.
/// "Seated Biceps" is that case: the source row is a partner stretch tagged
/// body only, and the name reads as a curl. Bands stay unloaded. A band has
/// no plate weight.
public enum DefaultLoad {
    public enum Opening: Equatable, Sendable {
        /// "Bodyweight" and "+ Add weight".
        case bodyweight
        /// "Bodyweight" and "+ Add assistance".
        case assisted
        /// Ready to type. 0 is an empty field; a positive number is the bar.
        case weight(Double)
    }

    public static func kind(equipment: Equipment, id: String = "", name: String = "", variant: String = "") -> LoadKind {
        if LoadText.isAssisted(id: id, name: name, variant: variant) { return .assisted }
        if equipment == .band { return .bodyweight }
        let text = folded(id, name, variant)
        if equipment == .bodyweight {
            return mislabeledAsBodyweight(text) ? .loaded : .bodyweight
        }
        if equipment == .other {
            return clearlyBodyweight(text) ? .bodyweight : .loaded
        }
        return .loaded
    }

    /// First-time load. No history. Bars use `BarWeight`; other loaded work is 0.
    public static func opening(equipment: Equipment, id: String = "", name: String = "", variant: String = "", unit: WeightUnit, chosenBar: Double? = nil, chosenBarUnit: WeightUnit? = nil, settingsBar: Double? = nil) -> Opening {
        switch kind(equipment: equipment, id: id, name: name, variant: variant) {
        case .assisted: return .assisted
        case .bodyweight: return .bodyweight
        case .loaded:
            return .weight(BarWeight.startingWeight(equipment: equipment, unit: unit, chosen: chosenBar, chosenUnit: chosenBarUnit, settingsBar: settingsBar))
        }
    }

    // MARK: Name

    /// Unloaded movements. Words of four letters or fewer match whole words
    /// only, so "dip" does not fire inside another word. Longer ones also
    /// match the joined form ("pushups", "pull-up").
    static let bodyweightTerms = [
        "pull up", "pullup", "chin up", "chinup", "chins", "chin",
        "push up", "pushup", "press up", "pressup",
        "muscle up", "muscleup", "sit up", "situp",
        "body weight", "bodyweight", "wall sit", "dead hang", "toes to bar",
        "mountain climber", "inverted row", "handstand",
        "plank", "crunch", "burpee", "dip", "dips", "bw",
    ]

    /// A bodyweight tag that names a loaded implement.
    static let loadedTerms = ["dumbbell", "barbell", "cable", "kettlebell", "smith", "machine", "ez bar", "e z bar", "trap bar"]

    static func folded(_ parts: String...) -> String {
        let raw = parts.joined(separator: " ").lowercased()
        var out = ""
        var spaced = false
        for scalar in raw.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                out.unicodeScalars.append(scalar)
                spaced = false
            } else if !spaced {
                out.append(" ")
                spaced = true
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    static func matches(_ text: String, _ term: String) -> Bool {
        if " \(text) ".contains(" \(term) ") { return true }
        let tight = text.replacingOccurrences(of: " ", with: "")
        let termTight = term.replacingOccurrences(of: " ", with: "")
        return termTight.count >= 5 && tight.contains(termTight)
    }

    static func clearlyBodyweight(_ text: String) -> Bool {
        bodyweightTerms.contains { matches(text, $0) }
    }

    static func mislabeledAsBodyweight(_ text: String) -> Bool {
        if loadedTerms.contains(where: { matches(text, $0) }) { return true }
        let biceps = text.split(separator: " ").contains { $0.hasPrefix("bicep") }
        return biceps && !clearlyBodyweight(text)
    }
}
