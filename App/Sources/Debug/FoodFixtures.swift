#if DEBUG
import SwiftUI
import SwiftData
import FoodCore

/// Food log frames (`fl-…`). Every number comes from the bundled USDA table
/// run through the real estimator; nothing is typed in by hand.
enum FoodFixtures {
    static let frames = [
        "fl-01-today", "fl-01b-today-goal", "fl-01c-today-no-mic", "fl-01d-today-active", "fl-01e-real-gate",
        "fl-02-listening", "fl-02b-estimating", "fl-03-parsed", "fl-04-follow-up", "fl-05-saved", "fl-06-edit",
        "fl-07-permission", "fl-08-preparing", "fl-09-type", "fl-11-no-match", "fl-12-settings", "fl-13-meal",
    ]

    /// What the two Log rows were "said" as.
    static let earlier = ["two eggs and a greek yogurt", "chicken and rice"]
    static let spoken = "two eggs, toast and a protein shake"
    static let spokenWithAmount = "two eggs, toast and a protein shake, 2 scoops"

    static var frame: String? { Fixtures.requested.flatMap { $0.hasPrefix("fl-") ? $0 : nil } }

    /// fl-01c hides the mic as an iOS 17–25 phone would; fl-01e uses the real gate.
    static var voice: VoiceGate.Decision? {
        guard let f = frame else { return nil }
        switch f {
        case "fl-01c-today-no-mic": return .hidden(.forcedOff)
        case "fl-01e-real-gate": return nil
        default: return .available
        }
    }

    static var sheet: FoodSheetMode? {
        switch frame {
        case "fl-02-listening", "fl-02b-estimating", "fl-03-parsed", "fl-04-follow-up", "fl-06-edit", "fl-07-permission", "fl-08-preparing", "fl-11-no-match":
            return .voice
        case "fl-09-type": return .type
        default: return nil
        }
    }

    @MainActor
    static func seed(_ context: ModelContext, settings: AppSettings) {
        guard let f = frame else { return }
        if f == "fl-01b-today-goal" { settings.proteinGoal = 160 }
        let estimator = MealEstimator(table: .bundled)
        let start = Calendar.current.startOfDay(for: Date())
        for (i, text) in earlier.enumerated() {
            var e = estimator.estimate(text)
            // Answer any follow-up with "Not sure" (USDA's default portion), as a user might.
            while let q = e.followUps.first { e = estimator.apply(q.notSure, to: q, in: e) }
            let d = MealDraft(estimate: e, transcript: text)
            let meal = MealEntry(title: d.title, source: "voice", transcript: text, loggedAt: start.addingTimeInterval(Double(8 + i * 5) * 3600))
            context.insert(meal)
            for (n, item) in d.items.enumerated() {
                let stored = item.make(order: n)
                context.insert(stored)
                stored.meal = meal
            }
        }
    }

    /// Saved frame (05): the real save path, toast included.
    @MainActor
    static func afterLaunch(context: ModelContext, settings: AppSettings, toasts: ToastCenter) {
        guard frame == "fl-05-saved" else { return }
        let estimator = MealEstimator(table: .bundled)
        let d = MealDraft(estimate: estimator.estimate(spokenWithAmount), transcript: spokenWithAmount)
        FoodLog.shared.save(d, context: context, settings: settings, toasts: toasts)
    }

    /// Stages the sheet for its frame; true when handled.
    @MainActor
    static func stage(_ sheet: FoodLogSheet) -> Bool {
        guard let f = frame else { return false }
        let estimator = MealEstimator(table: .bundled)
        switch f {
        case "fl-02-listening":
            sheet.debugStage(.listening, capture: spoken, estimator: estimator)
        case "fl-02b-estimating":
            sheet.debugStage(.estimating, capture: spoken, estimator: estimator)
        case "fl-03-parsed":
            sheet.debugStage(.parsed, capture: spokenWithAmount, estimate: estimator.estimate(spokenWithAmount), estimator: estimator)
        case "fl-04-follow-up":
            let e = estimator.estimate(spoken)
            sheet.debugStage(.followUp, capture: spoken, estimate: e, estimator: estimator, chip: e.followUps.first?.options.last?.label)
        case "fl-06-edit":
            sheet.debugStage(.parsed, capture: spokenWithAmount, estimate: estimator.estimate(spokenWithAmount), estimator: estimator)
            sheet.debugEditFirst { $0.name.lowercased().contains("shake") }
        case "fl-07-permission":
            sheet.debugStage(.type(.permission), estimator: estimator)
        case "fl-08-preparing":
            sheet.debugStage(.preparing(0.42), estimator: estimator)
        case "fl-11-no-match":
            let text = "a bowl of zzqx florp"
            sheet.debugStage(.listening, capture: text, estimator: estimator)
            sheet.show(estimator.estimate(text), transcript: text)
        case "fl-09-type", "fl-13-meal":
            return false
        default:
            return false
        }
        return true
    }
}
#endif
