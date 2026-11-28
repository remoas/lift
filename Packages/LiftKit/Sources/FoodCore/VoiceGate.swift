import Foundation

/// Whether to show the mic (AC 136). Voice needs iOS 26's on-device
/// SpeechTranscriber in US English; everyone else keeps "Type a meal".
public enum VoiceGate {
    public enum Decision: Equatable, Sendable {
        case available
        case hidden(Reason)
    }
    public enum Reason: String, Equatable, Sendable { case osTooOld, localeUnsupported, languageNotEnglish, forcedOff }
    public enum Override: String, Sendable { case forceOn, forceOff }

    public static let locale = "en-US"
    public static let minimumOS = 26

    /// - Parameters:
    ///   - osMajor: `ProcessInfo.operatingSystemVersion.majorVersion`.
    ///   - transcriberLocales: identifiers SpeechTranscriber supports (BCP-47, any separator); ignored below iOS 26.
    ///   - preferredLanguage: the device's first preferred language, e.g. "en-US".
    public static func decide(osMajor: Int, transcriberLocales: [String], preferredLanguage: String, override: Override? = nil) -> Decision {
        switch override {
        case .forceOn: return .available
        case .forceOff: return .hidden(.forcedOff)
        case nil: break
        }
        guard osMajor >= minimumOS else { return .hidden(.osTooOld) }
        guard preferredLanguage.lowercased().hasPrefix("en") else { return .hidden(.languageNotEnglish) }
        let norm = transcriberLocales.map { $0.replacingOccurrences(of: "_", with: "-").lowercased() }
        guard norm.contains(locale.lowercased()) else { return .hidden(.localeUnsupported) }
        return .available
    }
}

extension SpokenFood {
    /// Builds a parsed item from Foundation Models' structured output (names and
    /// portions only; the model never supplies numbers we show).
    public static func fromModel(name: String, quantity: Double?, unit: String?, preparation: String?) -> SpokenFood? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return nil }
        let u = unit.flatMap { raw -> SpokenUnit? in
            let t = Text.tokens(raw)
            if t == ["fl", "oz"] { return .fluidOunce }
            return t.first.flatMap { SpokenUnit.words[$0] }
        }
        let q = quantity.flatMap { $0 > 0 && $0 < 5000 ? $0 : nil }
        var phrase = n
        if let q, let unit, !unit.isEmpty {
            let qs = q == q.rounded() ? String(Int(q)) : String(q)
            phrase = "\(n), \(qs) \(unit)"
        } else if let q, q != 1 {
            let qs = q == q.rounded() ? String(Int(q)) : String(q)
            phrase = "\(qs) \(n)"
        }
        let prep = preparation?.trimmingCharacters(in: .whitespaces).lowercased()
        return SpokenFood(phrase: phrase, foodWords: MealParser.parseItem(n)?.foodWords ?? n.lowercased(),
                          quantity: q ?? (u == nil ? nil : 1), unit: u, preparation: (prep?.isEmpty ?? true) ? nil : prep)
    }
}
