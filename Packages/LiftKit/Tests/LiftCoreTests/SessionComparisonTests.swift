import XCTest
@testable import LiftCore

final class SessionComparisonTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 9))! }
    private func summary(_ d: Date, _ kg: Double, _ t: DayType?) -> SessionSummary { SessionSummary(id: UUID(), start: d, volumeKg: kg, type: t) }
    private let fmt: (Double) -> String = { "\(Int($0.rounded()).formatted(.number)) kg" }

    // MARK: Which day it was

    func testClassifiesByWhatWasTrained() {
        XCTAssertEqual(DayType.classify([([.midChest], 3), ([.frontDelts], 3), ([.triceps], 3)]), .push)
        XCTAssertEqual(DayType.classify([([.lats], 3), ([.biceps], 3), ([.rearDelts], 3)]), .pull)
        XCTAssertEqual(DayType.classify([([.quads], 3), ([.hamstrings], 3), ([.calves], 3)]), .legs)
    }

    func testMixedWhenNoGroupHasMostOfTheWork() {
        // Half push, half pull: an upper body day is its own kind.
        XCTAssertEqual(DayType.classify([([.midChest], 3), ([.lats], 3)]), .mixed)
        XCTAssertEqual(DayType.classify([([.quads], 3), ([.midChest], 3), ([.lats], 3)]), .mixed)
    }

    func testSomeAccessoriesDoNotChangeTheDay() {
        // Legs day with a few arm sets is still legs (12 of 15).
        XCTAssertEqual(DayType.classify([([.quads], 4), ([.hamstrings], 4), ([.glutes], 4), ([.biceps], 3)]), .legs)
    }

    func testCoreOnlyOrEmptyIsUnclassified() {
        XCTAssertNil(DayType.classify([([.abs], 3), ([.obliques], 3)]))
        XCTAssertNil(DayType.classify([]))
        XCTAssertNil(DayType.classify([([.quads], 0)]))
        // Core alongside real work is ignored.
        XCTAssertEqual(DayType.classify([([.quads], 3), ([.abs], 9)]), .legs)
    }

    func testPrimaryMusclesShareAnExercisesSets() {
        // Deadlift: hamstrings, glutes, lower back → 2/3 legs, 1/3 pull.
        XCTAssertEqual(DayType.classify([([.hamstrings, .glutes, .lowerBack], 3)]), .legs)
    }

    // MARK: Comparing

    func testComparesWithTheLastSameTypeDayNotTheLastDay() {
        // Ben's case: just did legs; yesterday was pull.
        let now = day(2026, 12, 6)
        let legsToday = summary(now, 20_000, .legs)
        let history = [
            summary(day(2026, 11, 28), 18_000, .legs),   // last legs
            summary(day(2026, 11, 30), 9_000, .push),
            summary(day(2026, 12, 5), 7_000, .pull),     // the day before: must not be used
            summary(day(2026, 11, 21), 15_000, .legs),
        ]
        let c = VolumeComparison.make(current: legsToday, history: history)
        XCTAssertEqual(c.type, .legs)
        XCTAssertEqual(c.outcome, .compared(previousKg: 18_000, date: day(2026, 11, 28)))
        XCTAssertEqual(c.label(now: now, calendar: cal), "vs last Legs day, 28 Nov")
        XCTAssertEqual(c.detail(format: fmt, now: now, calendar: cal), "Up 2,000 kg vs last Legs day, 28 Nov (18,000 kg)")
        XCTAssertEqual(c.ledeTail(format: fmt, now: now, calendar: cal), ", 20,000 kg moved, up 2,000 kg vs last Legs day, 28 Nov.")
    }

    func testDownAndLevel() {
        let now = day(2026, 12, 6)
        let h = [summary(day(2026, 12, 1), 10_000, .push)]
        let down = VolumeComparison.make(current: summary(now, 9_000, .push), history: h)
        XCTAssertEqual(down.detail(format: fmt, now: now, calendar: cal), "Down 1,000 kg vs last Push day, 1 Dec (10,000 kg)")
        let level = VolumeComparison.make(current: summary(now, 10_020, .push), history: h)
        XCTAssertEqual(level.ledeTail(format: fmt, now: now, calendar: cal), ", 10,020 kg moved, level vs last Push day, 1 Dec.")
    }

    func testFirstOfItsTypeSaysSoInsteadOfComparingWithAnotherType() {
        let now = day(2026, 12, 6)
        let history = [summary(day(2026, 12, 5), 7_000, .pull), summary(day(2026, 12, 4), 9_000, .push)]
        let c = VolumeComparison.make(current: summary(now, 20_000, .legs), history: history)
        XCTAssertEqual(c.outcome, .first)
        XCTAssertNil(c.label(now: now, calendar: cal))
        XCTAssertEqual(c.detail(format: fmt, now: now, calendar: cal), "First Legs day logged, so this is the number to beat")
        XCTAssertEqual(c.ledeTail(format: fmt, now: now, calendar: cal), ", 20,000 kg moved, your first Legs day logged.")
    }

    func testIgnoresItselfLaterSessionsAndEmptyOnes() {
        let now = day(2026, 12, 6)
        let current = summary(now, 20_000, .legs)
        let history = [
            current,                                          // itself
            summary(day(2026, 12, 7), 99_000, .legs),         // later, e.g. a back-logged one
            summary(day(2026, 12, 2), 0, .legs),              // nothing moved
            summary(day(2026, 11, 20), 12_000, .legs),
        ]
        let c = VolumeComparison.make(current: current, history: history)
        XCTAssertEqual(c.outcome, .compared(previousKg: 12_000, date: day(2026, 11, 20)))
    }

    func testUnclassifiedWorkoutIsNeverCompared() {
        let c = VolumeComparison.make(current: summary(day(2026, 12, 6), 500, nil), history: [summary(day(2026, 12, 1), 900, .push)])
        XCTAssertEqual(c.outcome, .unclassified)
        XCTAssertNil(c.label())
        XCTAssertEqual(c.ledeTail(format: fmt), ", 500 kg moved.")
    }

    func testOlderDatesShowTheYear() {
        let now = day(2026, 1, 10)
        XCTAssertEqual(VolumeComparison.dayText(day(2025, 12, 28), now: now, calendar: cal), "28 Dec 2025")
        XCTAssertEqual(VolumeComparison.dayText(day(2026, 1, 2), now: now, calendar: cal), "2 Jan")
    }
}
