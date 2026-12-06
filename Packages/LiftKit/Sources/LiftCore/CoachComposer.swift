import Foundation

/// The kinds of question where Coach already has a deterministic, number-perfect
/// answer from the log. The on-device model may add one coaching sentence; it
/// must not restate or change any of these numbers.
public enum CoachFactKind: Equatable, Sendable {
    case trend, records, volume, recent, history
    /// Rep drop-off across sets with heart rate beside each set (Apple Health).
    case heartRate
    /// Resting heart rate, HRV and sleep trends (Apple Health).
    case recovery

    /// Reads Apple Health (read-only, on the phone) before the facts are written.
    public var needsHealth: Bool { self == .heartRate || self == .recovery }
}

public enum CoachComposer: Sendable {
    public static let defaultCoaching = "Keep the top set heavy and clean, and add weight only when every rep looks like the first."

    public static func kind(for prompt: String) -> CoachFactKind? {
        let t = " " + prompt.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if has(recoveryHints, t) { return .recovery }
        if has(heartRateHints, t) { return .heartRate }
        if has(volumeHints, t) { return .volume }
        if has(recordHints, t) { return .records }
        if has(recentHints, t) { return .recent }
        if has(historyHints, t) { return .history }
        if has(trendHints, t) { return .trend }
        if has(recoveryLateHints, t) { return .recovery }
        return nil
    }

    /// The app-written factual answer, or nil when the question is general advice.
    /// `health` is nil when Apple Health isn't connected (or not asked yet); the
    /// Health kinds then still answer, saying so, and the rest never read it.
    public static func facts(for prompt: String, in history: CoachHistory, health: CoachHealth? = nil) -> String? {
        guard let kind = kind(for: prompt) else { return nil }
        switch kind {
        case .trend: return history.strengthTrend(prompt)
        case .records: return history.personalRecords(prompt)
        case .volume:
            let exercise = history.resolve(prompt)
            return history.trainingVolume(days: 28, exercise: exercise)
        case .recent: return history.recentWorkouts(3)
        case .history: return history.exerciseHistory(prompt)
        case .heartRate: return history.heartRateEvidence(prompt, health: health)
        case .recovery: return history.recoveryContext(health: health)
        }
    }

    public static func coachingPrompt(question: String, facts: String) -> String {
        """
        The user asked: \(question)

        These facts are already on the screen:
        \(facts)

        Add at most one short coaching sentence. Do not repeat the facts. Do not use any number that is not already in the facts. Never present an estimated 1RM as a weight the user lifted. Heart rate, HRV and sleep are context only: make no medical claims about them.
        """
    }

    /// Facts plus a coaching sentence, or facts plus the default sentence if the
    /// model invented a number, wandered into medical advice, or said nothing useful.
    public static func finish(facts: String, coaching: String) -> String {
        let sentence = firstSentence(coaching)
        if !sentence.isEmpty,
           inventedNumbers(in: sentence, allowedIn: facts).isEmpty,
           CoachSafety.screenReply(sentence) == nil {
            return facts + "\n\n" + sentence
        }
        return facts + "\n\n" + defaultCoaching
    }

    /// Digit sequences in `reply` that do not appear in `source` (commas and
    /// trailing zeros ignored, so "6,750" and "6750" match).
    public static func inventedNumbers(in reply: String, allowedIn source: String) -> [String] {
        let allowed = numbers(in: source)
        return numbers(in: reply).filter { !allowed.contains($0) }.sorted()
    }

    public static func numbers(in text: String) -> Set<String> {
        let pattern = #"\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+)?"#
        var result = Set<String>()
        var search = text.startIndex
        while let range = text.range(of: pattern, options: .regularExpression, range: search..<text.endIndex) {
            result.insert(normalizeNumber(String(text[range])))
            search = range.upperBound
        }
        return result
    }

    // MARK: Private

    static let volumeHints = ["hard set", "hard sets", "volume", "enough set", "sets a week", "sets per week", "sets this week"]
    static let recordHints = ["bests", "best ", " p.r", " pr", "prs", "personal record", "heaviest"]
    static let recentHints = ["last workout", "recent workout", "last session", "recent session"]
    static let historyHints = ["history", "what did i do", "which sets"]
    static let recoveryHints = ["resting heart", "resting hr", "hrv", "heart rate variability", "my sleep", "slept",
                                "sleeping", "sleep been", "sleep trend", "sleep lately"]
    static let heartRateHints = ["heart rate", "heart-rate", " hr ", " hr?", " hr.", "bpm", "pulse",
                                 "rep drop", "reps drop", "drop-off", "drop off", "dropoff"]
    static let recoveryLateHints = ["my recovery", "recovered", "am i recovering", "readiness"]
    static let trendHints = ["trend", "trending", "plateau", "progress", "improving", "how's my", "hows my", "how is my", "how are my", "how am i doing"]

    static func has(_ hints: [String], _ text: String) -> Bool {
        hints.contains(where: { text.contains($0) })
    }

    static func normalizeNumber(_ raw: String) -> String {
        let t = raw.replacingOccurrences(of: ",", with: "")
        guard let value = Double(t) else { return t }
        if value == value.rounded() { return String(Int(value)) }
        return UnitMath.format(value)
    }

    static func firstSentence(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        if let range = t.range(of: #"(?<=[.!?])\s+\S"#, options: .regularExpression) {
            return String(t[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return t
    }
}
