#if DEBUG
import SwiftUI
import SwiftData
import FoodCore

/// Food log frames (`fl-…`). Every number comes from the bundled USDA table
/// run through the real estimator; nothing is typed in by hand.
enum FoodFixtures {
    /// Named after CDO's Food tab frames F1–F11 (`design/redesign-v2/renders/`).
    static let frames = [
        "fl-00-real-gate", "fl-01-food", "fl-02-food-goal", "fl-03-food-no-mic", "fl-04-food-empty",
        "fl-05-listening", "fl-05b-estimating", "fl-06-preparing", "fl-07-follow-up", "fl-08-parsed",
        "fl-09-saved", "fl-10-edit", "fl-11-permission", "fl-12-type", "fl-13-no-match",
        "fl-14-settings", "fl-15-meal", "fl-16-log",
    ]

    /// What the earlier meals were "said" as, and when (8:10 am, 12:40 pm, 3:15 pm).
    static let earlier: [(text: String, minutes: Int)] = [
        ("two eggs and a greek yogurt", 8 * 60 + 10),
        ("chicken and rice", 12 * 60 + 40),
        ("a protein bar", 15 * 60 + 15),
    ]
    static let spoken = "two eggs, toast and a protein shake"
    static let spokenWithAmount = "two eggs, toast and a protein shake, 2 scoops"

    static var frame: String? { Fixtures.requested.flatMap { $0.hasPrefix("fl-") ? $0 : nil } }

    /// fl-03 hides the mic as an iOS 17–25 phone would; fl-00 uses the real gate.
    static var voice: VoiceGate.Decision? {
        // Redesign 04c (QA N9): rest on Food keeps the mic pill above the accessory.
        if Fixtures.requested == "04c-rest-food" { return .available }
        guard let f = frame else { return nil }
        switch f {
        case "fl-03-food-no-mic": return .hidden(.forcedOff)
        case "fl-00-real-gate": return nil
        default: return .available
        }
    }

    static var sheet: FoodSheetMode? {
        switch frame {
        case "fl-05-listening", "fl-05b-estimating", "fl-06-preparing", "fl-07-follow-up", "fl-08-parsed",
             "fl-10-edit", "fl-11-permission", "fl-13-no-match":
            return .voice
        case "fl-12-type": return .type
        default: return nil
        }
    }

    /// Frames that open on the Food tab (the rest are Settings or the Log).
    static var opensFood: Bool { frame != nil && frame != "fl-14-settings" && frame != "fl-16-log" }

    @MainActor
    static func seed(_ context: ModelContext, settings: AppSettings) {
        guard let f = frame else { return }
        if f == "fl-02-food-goal" { settings.proteinGoal = 160 }
        if f == "fl-04-food-empty" { return }
        let estimator = MealEstimator(table: .bundled)
        let start = Calendar.current.startOfDay(for: Date())
        for (text, minutes) in earlier {
            var e = estimator.estimate(text)
            // Answer any follow-up with "Not sure" (USDA's default portion), as a user might.
            while let q = e.followUps.first { e = estimator.apply(q.notSure, to: q, in: e) }
            let d = MealDraft(estimate: e, transcript: text)
            let meal = MealEntry(title: d.title, source: "voice", transcript: text, loggedAt: start.addingTimeInterval(Double(minutes) * 60))
            context.insert(meal)
            for (n, item) in d.items.enumerated() {
                let stored = item.make(order: n)
                context.insert(stored)
                stored.meal = meal
            }
        }
    }

    /// Saved frame (F9): the real save path, toast included.
    @MainActor
    static func afterLaunch(context: ModelContext, settings: AppSettings, toasts: ToastCenter) {
        guard frame == "fl-09-saved" else { return }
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
        case "fl-05-listening":
            sheet.debugStage(.listening, capture: spoken, estimator: estimator)
        case "fl-05b-estimating":
            sheet.debugStage(.estimating, capture: spoken, estimator: estimator)
        case "fl-08-parsed":
            sheet.debugStage(.parsed, capture: spokenWithAmount, estimate: estimator.estimate(spokenWithAmount), estimator: estimator)
        case "fl-07-follow-up":
            let e = estimator.estimate(spoken)
            sheet.debugStage(.followUp, capture: spoken, estimate: e, estimator: estimator, chip: e.followUps.first?.options.last?.label)
        case "fl-10-edit":
            sheet.debugStage(.parsed, capture: spokenWithAmount, estimate: estimator.estimate(spokenWithAmount), estimator: estimator)
            sheet.debugEditFirst { $0.name.lowercased().contains("shake") }
        case "fl-11-permission":
            sheet.debugStage(.type(.permission), estimator: estimator)
        case "fl-06-preparing":
            sheet.debugStage(.preparing(0.42), estimator: estimator)
        case "fl-13-no-match":
            let text = "a bowl of zzqx florp"
            sheet.debugStage(.type(.noMatch), capture: text, estimate: estimator.estimate(text), estimator: estimator)
        case "fl-12-type", "fl-15-meal":
            return false
        default:
            return false
        }
        return true
    }
}
#endif
