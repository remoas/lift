import XCTest
@testable import LiftCore

final class CoachHealthTests: XCTestCase {
    let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Atlantic/Bermuda")!
        c.firstWeekday = 2
        return c
    }()

    var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 12))! }
    var t0: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 10))! }

    // MARK: Timestamp to heart-rate matching

    func testWindowIsBeforeAndJustAfterTheTap() {
        let w = HeartRateMatch.window(completedAt: t0, previous: nil)
        XCTAssertEqual(w.start, t0.addingTimeInterval(-45))
        XCTAssertEqual(w.end, t0.addingTimeInterval(30))
    }

    func testWindowNeverReachesIntoThePreviousSet() {
        let w = HeartRateMatch.window(completedAt: t0, previous: t0.addingTimeInterval(-60))
        XCTAssertEqual(w.start, t0.addingTimeInterval(-30), "starts where the previous set's after-window ends")
        let back2back = HeartRateMatch.window(completedAt: t0, previous: t0.addingTimeInterval(-10))
        XCTAssertEqual(back2back.start, t0)
    }

    func testSetHeartRateAverageAndPeak() {
        let samples = [
            HeartRateSample(date: t0.addingTimeInterval(-120), bpm: 90),   // before the window
            HeartRateSample(date: t0.addingTimeInterval(-40), bpm: 120),
            HeartRateSample(date: t0.addingTimeInterval(-20), bpm: 130),
            HeartRateSample(date: t0.addingTimeInterval(10), bpm: 141),
            HeartRateSample(date: t0.addingTimeInterval(60), bpm: 100),    // after the window
        ]
        let hr = HeartRateMatch.setHeartRate(samples, completedAt: t0, previous: nil)
        XCTAssertEqual(hr, .init(average: 130, peak: 141, samples: 3))
        XCTAssertNil(HeartRateMatch.setHeartRate(samples, completedAt: t0.addingTimeInterval(3600), previous: nil))
    }

    func testRecoveryIsLowestBetweenWindows() {
        let next = t0.addingTimeInterval(180)
        let samples = [
            HeartRateSample(date: t0.addingTimeInterval(20), bpm: 140),    // in set 1's after-window
            HeartRateSample(date: t0.addingTimeInterval(60), bpm: 118),
            HeartRateSample(date: t0.addingTimeInterval(120), bpm: 104),
            HeartRateSample(date: next.addingTimeInterval(-30), bpm: 95),  // in set 2's window, not rest
        ]
        XCTAssertEqual(HeartRateMatch.recovery(samples, from: t0, toNext: next), .init(lowest: 104, rest: 180))
        XCTAssertNil(HeartRateMatch.recovery(samples, from: t0, toNext: t0.addingTimeInterval(60)), "no rest gap")
    }

    func testSleepMergesOverlappingSources() {
        let a = SleepSegment(start: t0, end: t0.addingTimeInterval(3600))
        let b = SleepSegment(start: t0.addingTimeInterval(1800), end: t0.addingTimeInterval(5400))
        let c = SleepSegment(start: t0.addingTimeInterval(7200), end: t0.addingTimeInterval(9000))
        XCTAssertEqual(HeartRateMatch.asleep([c, b, a]), 5400 + 1800)
    }

    // MARK: Evidence text

    func legPress(timed: Bool = true) -> CoachHistory {
        let w = UUID()
        let reps = [10, 9, 8]
        let sets = reps.enumerated().map { i, r in
            let done = t0.addingTimeInterval(Double(i) * 150)
            return CoachSet(exercise: "Leg Press", primary: [.quads],
                            snapshot: SetSnapshot(workoutID: w, weight: 230, unit: .lb, reps: r, date: done),
                            completedAt: timed ? done : nil)
        }
        return CoachHistory(sets: sets, unit: .lb, now: now, calendar: cal)
    }

    func hr() -> CoachHealth {
        var s: [HeartRateSample] = []
        for i in 0..<3 {
            let done = t0.addingTimeInterval(Double(i) * 150)
            s.append(HeartRateSample(date: done.addingTimeInterval(-15), bpm: Double(125 + i * 5)))
            s.append(HeartRateSample(date: done.addingTimeInterval(5), bpm: Double(140 + i * 5)))
            s.append(HeartRateSample(date: done.addingTimeInterval(80), bpm: Double(105 + i * 2)))
        }
        return CoachHealth(heartRate: s)
    }

    func testEvidenceShowsRepDropOffWithHeartRate() {
        let text = legPress().heartRateEvidence("How did my heart rate look on leg press?", health: hr())
        XCTAssertTrue(text.contains("Set 1: 230 lb × 10, heart rate avg 133, peak 140 bpm"), text)
        XCTAssertTrue(text.contains("Rest 2:30, heart rate down to 105 bpm"), text)
        XCTAssertTrue(text.contains("Reps fell 2 across 3 sets: 10 → 9 → 8."), text)
        XCTAssertTrue(text.contains("Peak heart rate, first to last timed set: 140 → 150 bpm."), text)
        XCTAssertTrue(text.contains(CoachHistory.healthFooter), text)
    }

    func testEvidenceWithoutHealthOrTimesSaysSo() {
        let none = legPress().heartRateEvidence("leg press heart rate", health: nil)
        XCTAssertTrue(none.contains("Apple Health isn't connected"), none)
        XCTAssertTrue(none.contains("Reps fell 2"), none)
        let untimed = legPress(timed: false).heartRateEvidence("leg press heart rate", health: hr())
        XCTAssertTrue(untimed.contains("no set time"), untimed)
        XCTAssertTrue(untimed.contains("can't be matched"), untimed)
        let noWatch = legPress().heartRateEvidence("leg press heart rate", health: CoachHealth())
        XCTAssertTrue(noWatch.contains("Apple Watch"), noWatch)
    }

    func testEvidenceFallsBackToLastWorkout() {
        let text = legPress().heartRateEvidence("How was my heart rate last workout?", health: hr())
        XCTAssertTrue(text.hasPrefix("Leg Press, "), text)
    }

    func testRecoveryContextTrends() {
        var resting: [HealthReading] = []
        var hrv: [HealthReading] = []
        var sleep: [SleepSegment] = []
        for d in 1...14 {
            let day = cal.date(byAdding: .day, value: -d, to: now)!
            resting.append(HealthReading(date: day, value: d <= 7 ? 58 : 61))
            hrv.append(HealthReading(date: day, value: d <= 7 ? 52 : 48))
            let wake = cal.date(bySettingHour: 7, minute: 0, second: 0, of: day)!
            sleep.append(SleepSegment(start: wake.addingTimeInterval(-7 * 3600), end: wake))
        }
        let text = legPress().recoveryContext(health: CoachHealth(restingHeartRate: resting, hrv: hrv, sleep: sleep,
                                                                 workouts: [HealthWorkout(start: t0, end: t0.addingTimeInterval(3000), activity: "Running")]))
        XCTAssertTrue(text.contains("Resting heart rate: 58 bpm average over 7 days (61 bpm the 7 days before)."), text)
        XCTAssertTrue(text.contains("Heart rate variability (SDNN): 52 ms"), text)
        XCTAssertTrue(text.contains("Sleep: 7 h a night"), text)
        XCTAssertTrue(text.contains("Workouts in Apple Health: 1 (1 Running)."), text)
        XCTAssertTrue(text.contains("not a medical reading"), text)
        XCTAssertTrue(legPress().recoveryContext(health: nil).contains("isn't connected"))
    }

    // MARK: Routing and the number guard

    func testHealthQuestionsRoute() {
        XCTAssertEqual(CoachComposer.kind(for: "How did my heart rate look across my leg press sets?"), .heartRate)
        XCTAssertEqual(CoachComposer.kind(for: "Why do my reps drop off on the last set?"), .heartRate)
        XCTAssertEqual(CoachComposer.kind(for: "How's my resting heart rate?"), .recovery)
        XCTAssertEqual(CoachComposer.kind(for: "How has my sleep been?"), .recovery)
        XCTAssertEqual(CoachComposer.kind(for: "What's my HRV doing?"), .recovery)
        XCTAssertNil(CoachComposer.kind(for: "How long should I rest between sets?"))
        XCTAssertTrue(CoachFactKind.heartRate.needsHealth)
        XCTAssertFalse(CoachFactKind.trend.needsHealth)
    }

    func testGuardDropsHeartRateNumbersTheAppDidNotWrite() {
        let facts = CoachComposer.facts(for: "leg press heart rate", in: legPress(), health: hr())!
        XCTAssertTrue(facts.contains("peak 140 bpm"), facts)
        let invented = CoachComposer.finish(facts: facts, coaching: "Your heart rate hit 175 bpm, so rest 3 minutes.")
        XCTAssertFalse(invented.contains("175"), invented)
        XCTAssertTrue(invented.hasSuffix(CoachComposer.defaultCoaching), invented)
        let honest = CoachComposer.finish(facts: facts, coaching: "Peak heart rate climbed as reps fell, so take the full rest before the last set.")
        XCTAssertTrue(honest.hasSuffix("take the full rest before the last set."), honest)
        let quoted = CoachComposer.finish(facts: facts, coaching: "Reps fell from 10 to 8 while peak climbed to 150 bpm.")
        XCTAssertTrue(quoted.hasSuffix("150 bpm."), "numbers already in the facts are allowed: \(quoted)")
    }

    func testGuardDropsMedicalClaims() {
        let facts = legPress().recoveryContext(health: CoachHealth(restingHeartRate: [HealthReading(date: t0, value: 58)]))
        let medical = CoachComposer.finish(facts: facts, coaching: "A resting heart rate like that could mean bradycardia.")
        XCTAssertTrue(medical.hasSuffix(CoachComposer.defaultCoaching), medical)
        let claim = CoachComposer.finish(facts: facts, coaching: "Your heart looks healthy, keep lifting.")
        XCTAssertTrue(claim.hasSuffix(CoachComposer.defaultCoaching), claim)
    }
}

final class CoachHealthWindowTests: XCTestCase {
    func testWindowsOnlyCoverTimedWorkouts() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let timed = UUID(), untimed = UUID()
        let sets = [
            CoachSet(exercise: "Squat", snapshot: SetSnapshot(workoutID: timed, weight: 100, unit: .kg, reps: 5, date: t), completedAt: t),
            CoachSet(exercise: "Squat", snapshot: SetSnapshot(workoutID: timed, weight: 100, unit: .kg, reps: 5, date: t + 300), completedAt: t + 300),
            CoachSet(exercise: "Squat", snapshot: SetSnapshot(workoutID: untimed, weight: 100, unit: .kg, reps: 5, date: t - 86400)),
        ]
        let h = CoachHistory(sets: sets, unit: .kg, now: t + 3600)
        XCTAssertEqual(h.heartRateWindows(), [DateInterval(start: t - 120, end: t + 420)])
        XCTAssertTrue(h.suggestions.contains(CoachHistory.heartRateSuggestion))
        XCTAssertEqual(CoachComposer.kind(for: CoachHistory.heartRateSuggestion), .heartRate)
    }
}
