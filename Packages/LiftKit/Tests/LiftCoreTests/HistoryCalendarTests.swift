import XCTest
@testable import LiftCore

final class HistoryCalendarTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Atlantic/Bermuda")!
        c.locale = Locale(identifier: "en_US")   // Sunday-first locale: the grid must still be Monday-first
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func entry(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, _ min: Int = 0) -> HistoryCalendar.Entry {
        .init(start: date(y, m, d, h, min), minutes: 40, volumeKg: 1000, sets: 8, bests: 0)
    }

    func testMonthGridIsMondayFirst() {
        // 1 Nov 2026 is a Sunday: six blanks, then the 1st.
        let grid = HistoryCalendar.monthGrid(containing: date(2026, 11, 28), calendar: cal)
        XCTAssertEqual(grid.prefix(6).filter { $0 == nil }.count, 6)
        XCTAssertEqual(grid[6].map { cal.component(.day, from: $0) }, 1)
        XCTAssertEqual(grid.compactMap { $0 }.count, 30)
    }

    func testWeekStripRunsMondayToSunday() {
        let week = HistoryCalendar.week(containing: date(2026, 11, 28), calendar: cal)
        XCTAssertEqual(week.map { cal.component(.day, from: $0) }, [23, 24, 25, 26, 27, 28, 29])
    }

    func testTwoWorkoutsOnOneDayAreSummed() {
        let days = HistoryCalendar.days([
            .init(start: date(2026, 11, 3, 7), minutes: 40, volumeKg: 1000, sets: 10, bests: 1),
            .init(start: date(2026, 11, 3, 18), minutes: 20, volumeKg: 500, sets: 5, bests: 0),
        ], calendar: cal)
        XCTAssertEqual(days.count, 1)
        let d = days.values.first!
        XCTAssertEqual(d.workouts, 2); XCTAssertEqual(d.minutes, 60); XCTAssertEqual(d.sets, 15); XCTAssertEqual(d.bests, 1)
    }

    func testAWorkoutCountsOnItsStartDay() {
        // Started 23:00, auto-finished after midnight: it is the 3rd's.
        let days = HistoryCalendar.days([.init(start: date(2026, 11, 3, 23), minutes: 180, volumeKg: 1, sets: 1, bests: 0)], calendar: cal)
        XCTAssertEqual(days.keys.first, cal.startOfDay(for: date(2026, 11, 3)))
    }

    func testOneOrTwoDaysAreAllHeat2() {
        let days = HistoryCalendar.days([
            .init(start: date(2026, 11, 3), minutes: 40, volumeKg: 100, sets: 3, bests: 0),
            .init(start: date(2026, 11, 5), minutes: 40, volumeKg: 9000, sets: 20, bests: 0),
        ], calendar: cal)
        XCTAssertEqual(Set(HistoryCalendar.levels(Array(days.values)).values), [2])
    }

    func testTercilesByVolumeAndBodyweightIsNotBlank() {
        let entries: [HistoryCalendar.Entry] = [
            .init(start: date(2026, 11, 2), minutes: 50, volumeKg: 3000, sets: 15, bests: 0),
            .init(start: date(2026, 11, 4), minutes: 50, volumeKg: 6000, sets: 15, bests: 0),
            .init(start: date(2026, 11, 6), minutes: 50, volumeKg: 9000, sets: 15, bests: 0),
            .init(start: date(2026, 11, 9), minutes: 30, volumeKg: 0, sets: 12, bests: 0),   // pull-ups only
        ]
        let levels = HistoryCalendar.levels(Array(HistoryCalendar.days(entries, calendar: cal).values))
        XCTAssertEqual(levels[cal.startOfDay(for: date(2026, 11, 2))], 1)
        XCTAssertEqual(levels[cal.startOfDay(for: date(2026, 11, 6))], 3)
        XCTAssertGreaterThan(levels[cal.startOfDay(for: date(2026, 11, 9))] ?? 0, 0)
    }

    func testStartOfMonthIsTheLocalFirst() {
        let start = HistoryCalendar.startOfMonth(date(2026, 11, 28, 23, 45), calendar: cal)
        XCTAssertEqual(cal.component(.year, from: start), 2026)
        XCTAssertEqual(cal.component(.month, from: start), 11)
        XCTAssertEqual(cal.component(.day, from: start), 1)
        XCTAssertEqual(cal.component(.hour, from: start), 0)
        XCTAssertEqual(cal.component(.minute, from: start), 0)
    }

    func testALateWorkoutStaysInItsLocalMonthAndDay() {
        let late = entry(2026, 11, 30, 23, 30)
        let bounds = HistoryCalendar.monthBounds(entries: [late], now: date(2026, 12, 2), calendar: cal)
        XCTAssertEqual(cal.component(.month, from: bounds.earliest), 11)
        XCTAssertEqual(cal.component(.year, from: bounds.earliest), 2026)
        XCTAssertTrue(HistoryCalendar.isSameDay(late.start, as: date(2026, 11, 30, 8), calendar: cal))
        XCTAssertFalse(HistoryCalendar.isSameDay(late.start, as: date(2026, 12, 1, 0, 1), calendar: cal))
    }

    func testTheSameInstantCanBeDifferentLocalDays() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        // 03:00 UTC on 1 Dec is 23:00 on 30 Nov in Bermuda (AST, UTC−4).
        let instant = utc.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 3))!
        let entry = HistoryCalendar.Entry(start: instant, minutes: 30, volumeKg: 100, sets: 4, bests: 0)

        XCTAssertTrue(HistoryCalendar.hasWorkout(on: date(2026, 11, 30, 23), in: [entry], calendar: cal))
        XCTAssertFalse(HistoryCalendar.hasWorkout(on: date(2026, 12, 1, 12), in: [entry], calendar: cal))
        let bermuda = HistoryCalendar.monthBounds(entries: [entry], now: date(2026, 12, 15), calendar: cal)
        XCTAssertEqual(cal.component(.month, from: bermuda.earliest), 11)
        XCTAssertEqual(cal.component(.month, from: bermuda.latest), 12)

        let utcDay = utc.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        let utcNow = utc.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12))!
        XCTAssertTrue(HistoryCalendar.hasWorkout(on: utcDay, in: [entry], calendar: utc))
        let utcBounds = HistoryCalendar.monthBounds(entries: [entry], now: utcNow, calendar: utc)
        XCTAssertEqual(utc.component(.month, from: utcBounds.earliest), 12)
        XCTAssertFalse(HistoryCalendar.canStepForward(from: utcBounds.latest, within: utcBounds, calendar: utc))
    }

    func testDayBoundarySurvivesADaylightSavingFallback() {
        // US clocks fall back at 02:00 on 1 Nov 2026. 00:30 and 03:30 are both 1 Nov.
        var ny = Calendar(identifier: .gregorian)
        ny.timeZone = TimeZone(identifier: "America/New_York")!
        func nyDate(_ d: Int, _ h: Int, _ min: Int = 0, month: Int = 11) -> Date {
            ny.date(from: DateComponents(year: 2026, month: month, day: d, hour: h, minute: min))!
        }
        let before = HistoryCalendar.Entry(start: nyDate(31, 23, 30, month: 10), minutes: 20, volumeKg: 1, sets: 1, bests: 0)
        let early = HistoryCalendar.Entry(start: nyDate(1, 0, 30), minutes: 20, volumeKg: 1, sets: 1, bests: 0)
        let after = HistoryCalendar.Entry(start: nyDate(1, 3, 30), minutes: 20, volumeKg: 1, sets: 1, bests: 0)
        XCTAssertTrue(HistoryCalendar.hasWorkout(on: nyDate(31, 12, month: 10), in: [before], calendar: ny))
        XCTAssertFalse(HistoryCalendar.hasWorkout(on: nyDate(1, 12), in: [before], calendar: ny))
        XCTAssertTrue(HistoryCalendar.hasWorkout(on: nyDate(1, 12), in: [early, after], calendar: ny))
        XCTAssertEqual(HistoryCalendar.entries(on: nyDate(1, 15), from: [before, early, after], calendar: ny).count, 2)
        let bounds = HistoryCalendar.monthBounds(entries: [before], now: nyDate(2, 9), calendar: ny)
        XCTAssertEqual(ny.component(.month, from: bounds.earliest), 10)
    }

    func testTodayIncludesALateWorkoutAndExcludesTheNextMidnight() {
        let today = date(2026, 11, 28, 15)
        let entries = [
            entry(2026, 11, 28, 7),
            entry(2026, 11, 28, 23, 59),
            entry(2026, 11, 29, 0, 0),
            entry(2026, 11, 27, 23, 59),
        ]
        XCTAssertTrue(HistoryCalendar.hasWorkout(on: today, in: entries, calendar: cal))
        XCTAssertFalse(HistoryCalendar.hasWorkout(on: today, in: [], calendar: cal))
        let found = HistoryCalendar.entries(on: today, from: entries, calendar: cal)
        XCTAssertEqual(found.map { cal.component(.hour, from: $0.start) }, [7, 23])
        XCTAssertFalse(HistoryCalendar.hasWorkout(on: date(2026, 11, 29, 1), in: [entries[0], entries[1]], calendar: cal))
        XCTAssertTrue(HistoryCalendar.hasWorkout(on: date(2026, 11, 29, 1), in: [entries[2]], calendar: cal))
        XCTAssertTrue(HistoryCalendar.hasWorkout(on: date(2026, 11, 27, 12), in: [entries[3]], calendar: cal))
    }

    func testEmptyHistoryStaysOnTheCurrentMonth() {
        let now = date(2026, 12, 2, 10)
        let bounds = HistoryCalendar.monthBounds(entries: [], now: now, calendar: cal)
        XCTAssertEqual(bounds.earliest, bounds.latest)
        XCTAssertEqual(cal.component(.year, from: bounds.latest), 2026)
        XCTAssertEqual(cal.component(.month, from: bounds.latest), 12)
        XCTAssertFalse(HistoryCalendar.canStepBack(from: bounds.latest, within: bounds, calendar: cal))
        XCTAssertFalse(HistoryCalendar.canStepForward(from: bounds.latest, within: bounds, calendar: cal))
    }

    func testASingleMonthHasNowhereToMove() {
        let now = date(2026, 11, 28)
        let bounds = HistoryCalendar.monthBounds(entries: [entry(2026, 11, 3)], now: now, calendar: cal)
        XCTAssertEqual(bounds.earliest, bounds.latest)
        XCTAssertFalse(HistoryCalendar.canStepBack(from: now, within: bounds, calendar: cal))
        XCTAssertFalse(HistoryCalendar.canStepForward(from: now, within: bounds, calendar: cal))
    }

    func testFutureWorkoutsDoNotOpenAMonthPastNow() {
        let now = date(2026, 11, 15)
        let bounds = HistoryCalendar.monthBounds(entries: [entry(2026, 10, 2), entry(2026, 12, 2)], now: now, calendar: cal)
        XCTAssertEqual(cal.component(.month, from: bounds.earliest), 10)
        XCTAssertEqual(cal.component(.month, from: bounds.latest), 11)
        XCTAssertEqual(HistoryCalendar.stepping(bounds.latest, by: 1, within: bounds, calendar: cal), bounds.latest)
        XCTAssertEqual(HistoryCalendar.stepping(now, by: 8, within: bounds, calendar: cal), bounds.latest)
        XCTAssertFalse(HistoryCalendar.canStepForward(from: now, within: bounds, calendar: cal))
        XCTAssertTrue(HistoryCalendar.canStepBack(from: now, within: bounds, calendar: cal))
    }

    func testSteppingReachesTheEarliestMonthAndNoFurther() {
        // 31 Jan must still step to 1 Dec and 1 Nov, not skip a short month.
        let now = date(2026, 1, 31, 18)
        let bounds = HistoryCalendar.monthBounds(entries: [entry(2025, 11, 2, 23, 30)], now: now, calendar: cal)
        XCTAssertEqual(cal.component(.year, from: bounds.earliest), 2025)
        XCTAssertEqual(cal.component(.month, from: bounds.earliest), 11)
        XCTAssertEqual(cal.component(.day, from: bounds.latest), 1)
        var month = bounds.latest
        var steps = 0
        while HistoryCalendar.canStepBack(from: month, within: bounds, calendar: cal) {
            let previous = month
            month = HistoryCalendar.stepping(month, by: -1, within: bounds, calendar: cal)
            XCTAssertLessThan(month, previous)
            XCTAssertEqual(cal.component(.day, from: month), 1)
            steps += 1
            XCTAssertLessThan(steps, 6)
        }
        XCTAssertEqual(steps, 2)
        XCTAssertEqual(month, bounds.earliest)
        XCTAssertEqual(HistoryCalendar.stepping(month, by: -3, within: bounds, calendar: cal), bounds.earliest)
        let back = HistoryCalendar.stepping(bounds.earliest, by: 2, within: bounds, calendar: cal)
        XCTAssertEqual(back, bounds.latest)
        XCTAssertFalse(HistoryCalendar.canStepForward(from: back, within: bounds, calendar: cal))
        XCTAssertFalse(HistoryCalendar.canStepBack(from: bounds.earliest, within: bounds, calendar: cal))
    }

    func testLastSessionSentence() {
        let now = date(2026, 11, 28, 12)
        XCTAssertEqual(HistoryCalendar.lastSession(date(2026, 11, 26), minutes: 48, now: now, calendar: cal), "Last trained Thursday, 48 min.")
        XCTAssertEqual(HistoryCalendar.lastSession(date(2026, 11, 27), minutes: 0, now: now, calendar: cal), "Last trained yesterday.")
        XCTAssertTrue(HistoryCalendar.lastSession(date(2026, 11, 2), minutes: 50, now: now, calendar: cal).hasPrefix("Last trained on 2 November")
                      || HistoryCalendar.lastSession(date(2026, 11, 2), minutes: 50, now: now, calendar: cal).hasPrefix("Last trained on November 2"))
    }
}
