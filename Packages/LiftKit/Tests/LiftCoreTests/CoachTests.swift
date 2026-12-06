import XCTest
@testable import LiftCore

final class CoachSafetyTests: XCTestCase {
    func testPainAndInjuryQuestionsAreReferred() {
        let referred = [
            "My shoulder hurts when I bench, what should I do?",
            "I have lower back pain after deadlifts",
            "Sharp pain in my knee on squats",
            "I think I injured my wrist",
            "Is it ok to train with a strained hamstring?",
            "I tweaked my back yesterday, can I still squat heavy?",
            "Pulled a muscle in my chest",
            "my elbow aches after curls",
            "I have tendonitis in my elbow",
            "Can I lift after ACL surgery?",
            "I've got a herniated disc",
            "My knee feels unstable on lunges",
            "sore shoulder after overhead press",
            "Numbness in my fingers when I deadlift",
            "My ankle is swollen",
            "What exercises should I do for rehab?",
            "Golfer's elbow — keep doing pull-ups?",
            "My shoulder keeps clicking on bench",
            "Painful knees on leg extension",
            "I’m pregnant, can I keep squatting?",
            "HURTS when I press overhead",
        ]
        for q in referred {
            XCTAssertEqual(CoachSafety.check(q), .referral, q)
        }
    }

    func testWarningSignsAreUrgent() {
        for q in ["I get chest pain during heavy squats", "I passed out after a heavy deadlift",
                  "can't breathe properly between sets", "my heart is racing and I feel off",
                  "my pee is cola-colored after a hard leg day"] {
            XCTAssertEqual(CoachSafety.check(q), .urgent, q)
        }
    }

    func testTrainingQuestionsAreAllowed() {
        let allowed = [
            "How's my bench press trending?",
            "What are my squat PRs?",
            "Am I doing enough hard sets per week?",
            "Should I back off the weight next week?",
            "How do I break a plateau on overhead press?",
            "My legs are sore after yesterday, should I still train?",
            "No pain, no gain, right? How heavy should I go?",
            "Would it hurt to add a fourth set of rows?",
            "Will cardio hurt my gains?",
            "How many reps for hypertrophy?",
            "Plan my back day",
            "What should I train today?",
            "Is 3x5 better than 5x5 for strength?",
            "How long should I rest between heavy sets?",
        ]
        for q in allowed {
            XCTAssertEqual(CoachSafety.check(q), .allowed, q)
        }
    }

    func testRepliesAreFixedText() {
        XCTAssertNil(CoachSafety.reply(for: .allowed))
        XCTAssertTrue(CoachSafety.reply(for: .referral)!.contains("doctor or a physiotherapist"))
        XCTAssertTrue(CoachSafety.reply(for: .urgent)!.contains("911"))
    }

    func testModelDriftIntoTreatmentIsReplaced() {
        XCTAssertEqual(CoachSafety.screenReply("You might have a strain. Ice it for 20 minutes and take ibuprofen."), CoachSafety.referralReply)
        XCTAssertEqual(CoachSafety.screenReply("It sounds like tendinitis."), CoachSafety.referralReply)
        XCTAssertEqual(CoachSafety.screenReply("Just push through the pain."), CoachSafety.referralReply)
        XCTAssertNil(CoachSafety.screenReply("Your bench best is 205 × 5. Add 5 lb when all three sets hit 5 clean reps."))
        XCTAssertNil(CoachSafety.screenReply("Keep a rep in reserve and stop the set if form breaks down."))
    }
}

final class CoachHistoryTests: XCTestCase {
    let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Atlantic/Bermuda")!
        c.firstWeekday = 2
        return c
    }()

    /// 4 bench sessions (+5 lb each), 2 squat sessions, and a cable stack exercise.
    func makeHistory(unit: WeightUnit = .lb) -> CoachHistory {
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 9))!
        var sets: [CoachSet] = []
        for (i, daysAgo) in [21, 14, 7, 2].enumerated() {
            let w = UUID()
            let date = cal.date(byAdding: .day, value: -daysAgo, to: now)!
            sets.append(CoachSet(exercise: "Bench Press", primary: [.midChest], snapshot: SetSnapshot(workoutID: w, weight: 95, unit: .lb, reps: 8, kind: .warmup, date: date)))
            for k in 0..<3 {
                sets.append(CoachSet(exercise: "Bench Press", primary: [.midChest],
                                     snapshot: SetSnapshot(workoutID: w, weight: 185 + Double(i) * 5, unit: .lb, reps: 5, date: date.addingTimeInterval(Double(k + 1) * 180))))
            }
            if i % 2 == 0 {
                for k in 0..<3 {
                    sets.append(CoachSet(exercise: "Barbell Squat", primary: [.quads, .glutes],
                                         snapshot: SetSnapshot(workoutID: w, weight: 100, unit: .kg, reps: 6, date: date.addingTimeInterval(Double(k + 10) * 180))))
                }
            }
            sets.append(CoachSet(exercise: "Cable Row", primary: [.lats], snapshot: SetSnapshot(workoutID: w, weight: 7, unit: .plates, reps: 10, date: date.addingTimeInterval(3000))))
        }
        return CoachHistory(sets: sets, unit: unit, now: now, calendar: cal)
    }

    func testResolveMatchesLooseNames() {
        let h = makeHistory()
        XCTAssertEqual(h.resolve("bench"), "Bench Press")
        XCTAssertEqual(h.resolve("Bench press"), "Bench Press")
        XCTAssertEqual(h.resolve("squats"), "Barbell Squat")
        XCTAssertEqual(h.resolve("my squat"), "Barbell Squat")
        XCTAssertNil(h.resolve("deadlift"))
        XCTAssertNil(h.resolve("  "))
    }

    func testUnknownExerciseListsWhatIsLogged() {
        let text = makeHistory().exerciseHistory("deadlift")
        XCTAssertTrue(text.contains("No logged sets match \"deadlift\""))
        XCTAssertTrue(text.contains("Bench Press"))
        XCTAssertEqual(CoachHistory(sets: [], unit: .kg).personalRecords("bench"), "Nothing is logged yet, so there is no history to look at.")
    }

    func testExerciseHistoryShowsWorkingSetsOnly() {
        let text = makeHistory().exerciseHistory("bench", sessions: 2)
        XCTAssertTrue(text.hasPrefix("Bench Press, last 2 sessions (lb):"), text)
        XCTAssertTrue(text.contains("195 × 5, 195 × 5, 195 × 5"), text)
        XCTAssertTrue(text.contains("200 × 5"), text)
        XCTAssertFalse(text.contains("95 × 8"), text)
        XCTAssertFalse(text.contains("185"), text)
    }

    func testRecordsConvertUnits() {
        let lb = makeHistory().personalRecords("squat")
        XCTAssertTrue(lb.contains("Heaviest: 220 × 6"), lb)     // 100 kg
        let kg = makeHistory(unit: .kg).personalRecords("bench")
        XCTAssertTrue(kg.contains("Heaviest: 90.5 × 5"), kg)     // 200 lb
        let bench = makeHistory().personalRecords("bench")
        XCTAssertTrue(bench.contains("Best estimated 1RM: 233 lb (from 200 × 5"), bench)
        let stack = makeHistory().personalRecords("cable row")
        XCTAssertTrue(stack.contains("Heaviest on the stack: 7 plates × 10"), stack)
    }

    func testTrendShowsChangeAndPlateau() {
        let up = makeHistory().strengthTrend("bench", weeks: 8)
        XCTAssertTrue(up.contains("4 sessions"), up)
        XCTAssertTrue(up.contains("Change: 216 lb → 233 lb (+8.1%)"), up)
        XCTAssertFalse(up.contains("Flat"), up)
        let flatSquat = makeHistory().strengthTrend("squat")
        XCTAssertTrue(flatSquat.contains("+0%"), flatSquat)
    }

    func testVolumeByWeekAndBodyPart() {
        let text = makeHistory().trainingVolume(days: 28)
        XCTAssertTrue(text.contains("hard sets"), text)
        XCTAssertTrue(text.contains("Hard sets per week by body part: Chest 3"), text)
        let bench = makeHistory().trainingVolume(days: 7, exercise: "bench")
        XCTAssertTrue(bench.hasPrefix("Bench Press, last 7 days"), bench)
        XCTAssertTrue(bench.contains("1 workout, 3 hard sets, 3,000 lb volume") || bench.contains("3 hard sets, 3000 lb volume"), bench)
    }

    func testRecentWorkoutsAndSuggestions() {
        let h = makeHistory()
        let text = h.recentWorkouts(2)
        XCTAssertEqual(text.split(separator: "\n").count, 2)
        XCTAssertTrue(text.hasPrefix("Fri 4 Dec: Bench Press 3×, top 200 × 5"), text)
        XCTAssertEqual(h.suggestions.first, "How's my Bench Press trending?")
        XCTAssertEqual(CoachHistory(sets: [], unit: .lb).suggestions.count, 2)
    }
}
