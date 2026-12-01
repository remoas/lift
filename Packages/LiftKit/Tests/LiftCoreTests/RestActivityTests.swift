import XCTest
@testable import LiftCore

final class RestActivityTests: XCTestCase {
    func testLongNamesTruncateAtAWordBoundary() {
        let c = RestActivityText.nameCandidates("Single-Arm Dumbbell Incline Bench Press")
        XCTAssertEqual(c, ["Single-Arm Dumbbell Incline Bench Press", "Single-Arm Dumbbell Incline Bench…",
                           "Single-Arm Dumbbell Incline…", "Single-Arm Dumbbell…", "Single-Arm…"])
        XCTAssertFalse(c.contains { $0.hasSuffix("Ben…") })
        XCTAssertEqual(RestActivityText.nameCandidates("Squat"), ["Squat"])
        // CDO build 8 S2: the Beat line cuts at a word, never inside "plates", and no dangling ×.
        let beat = RestActivityText.nameCandidates("Beat 7 plates × 10")
        XCTAssertEqual(beat, ["Beat 7 plates × 10", "Beat 7 plates…", "Beat 7…", "Beat…"])
    }

    func testLoadFollowsTheExerciseUnit() {
        XCTAssertEqual(RestActivityText.load(weight: 185, unit: .lb, reps: 9, bodyweight: false), "185 lb × 9")
        XCTAssertEqual(RestActivityText.load(weight: 80, unit: .kg, reps: 8, bodyweight: false), "80 kg × 8")
    }

    func testBodyweightReadsBodyweightWord() {
        XCTAssertEqual(RestActivityText.load(weight: 0, unit: .lb, reps: 9, bodyweight: true), "Bodyweight × 9")
        XCTAssertEqual(RestActivityText.load(weight: 25, unit: .lb, reps: 9, bodyweight: true), "BW + 25 lb × 9")
        XCTAssertEqual(RestActivityText.load(weight: 40, unit: .lb, reps: 8, kind: .assisted), "BW − 40 lb × 8")
    }

    func testLadderDropsSetFirstThenCompacts() {
        XCTAssertEqual(RestActivityText.ladder(setNumber: 3, weight: 185, unit: .lb, reps: 9, bodyweight: false),
                       ["Set 3 · 185 lb × 9", "185 lb × 9", "185×9"])
        XCTAssertEqual(RestActivityText.ladder(setNumber: 3, weight: 0, unit: .lb, reps: 9, bodyweight: true),
                       ["Set 3 · Bodyweight × 9", "Bodyweight × 9", "9 reps"])
        XCTAssertEqual(RestActivityText.ladder(setNumber: 3, weight: 25, unit: .lb, reps: 8, kind: .bodyweight),
                       ["Set 3 · BW + 25 lb × 8", "BW + 25 lb × 8", "BW+25×8"])
        XCTAssertEqual(RestActivityText.ladder(setNumber: nil, weight: 185, unit: .lb, reps: 7, bodyweight: false),
                       ["185 lb × 7", "185×7"])
    }

    func testLastLinePrefixesTheLoad() {
        XCTAssertEqual(RestActivityText.last("Bodyweight × 12"), "Last: Bodyweight × 12")
        XCTAssertEqual(RestActivityText.last("BW + 25 lb × 8"), "Last: BW + 25 lb × 8")
        XCTAssertEqual(RestActivityText.last("185 lb × 9"), "Last: 185 lb × 9")
    }

    func testRestOverAndFallbackCopy() {
        XCTAssertEqual(RestActivityText.restOver(setNumber: 3), "Rest over · Set 3")
        XCTAssertEqual(RestActivityText.notificationBody(exercise: "Barbell Bench Press", next: "185 lb × 9"),
                       "Rest over. Barbell Bench Press, 185 lb × 9.")
    }

    func testOnlyThePhoneWinnerAlertsAndOnlyOffScreen() {
        XCTAssertEqual(RestActivityPolicy.atRestEnd(watchAlerts: true, appActive: false), .quiet)
        XCTAssertEqual(RestActivityPolicy.atRestEnd(watchAlerts: true, appActive: true), .quiet)
        XCTAssertEqual(RestActivityPolicy.atRestEnd(watchAlerts: false, appActive: true), .quiet)
        XCTAssertEqual(RestActivityPolicy.atRestEnd(watchAlerts: false, appActive: false), .alert)
    }

    func testStaleAndDismissal() {
        let end = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(RestActivityPolicy.staleDate(end: end).timeIntervalSince(end), 120)
        XCTAssertEqual(RestActivityPolicy.dismissAt(end: end).timeIntervalSince(end), 300)
    }

    // Watch Live Activity v2: "Set X of Y" on every surface.
    func testSetOf() {
        XCTAssertEqual(RestActivityText.setOf(setNumber: 3, setCount: 4), "Set 3 of 4")
        XCTAssertEqual(RestActivityText.setOf(setNumber: 3, setCount: nil), "Set 3")
        XCTAssertEqual(RestActivityText.setOf(setNumber: 5, setCount: 4), "Set 5", "an extra set never reads 5 of 4")
        XCTAssertEqual(RestActivityText.setOf(setNumber: 1, setCount: 1), "Set 1")
        XCTAssertNil(RestActivityText.setOf(setNumber: nil, setCount: 4))
    }

    func testLadderWithSetCount() {
        XCTAssertEqual(RestActivityText.ladder(setNumber: 3, setCount: 4, weight: 185, unit: .lb, reps: 9, kind: .loaded),
                       ["Set 3 of 4 · 185 lb × 9", "Set 3 · 185 lb × 9", "185 lb × 9", "185×9"])
        XCTAssertEqual(RestActivityText.ladder(setNumber: 2, setCount: 3, weight: 80, unit: .kg, reps: 8, kind: .loaded).first,
                       "Set 2 of 3 · 80 kg × 8")
        // No count: unchanged from v1.
        XCTAssertEqual(RestActivityText.ladder(setNumber: 3, setCount: nil, weight: 185, unit: .lb, reps: 9, kind: .loaded),
                       RestActivityText.ladder(setNumber: 3, weight: 185, unit: .lb, reps: 9, kind: .loaded))
    }
}
