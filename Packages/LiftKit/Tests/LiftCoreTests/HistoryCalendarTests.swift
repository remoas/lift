import XCTest
@testable import LiftCore

final class HistoryCalendarTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Atlantic/Bermuda")!
        c.locale = Locale(identifier: "en_US")   // Sunday-first locale: the grid must still be Monday-first
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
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

    func testLastSessionSentence() {
        let now = date(2026, 11, 28, 12)
        XCTAssertEqual(HistoryCalendar.lastSession(date(2026, 11, 26), minutes: 48, now: now, calendar: cal), "Last trained Thursday, 48 min.")
        XCTAssertEqual(HistoryCalendar.lastSession(date(2026, 11, 27), minutes: 0, now: now, calendar: cal), "Last trained yesterday.")
        XCTAssertTrue(HistoryCalendar.lastSession(date(2026, 11, 2), minutes: 50, now: now, calendar: cal).hasPrefix("Last trained on 2 November")
                      || HistoryCalendar.lastSession(date(2026, 11, 2), minutes: 50, now: now, calendar: cal).hasPrefix("Last trained on November 2"))
    }
}
