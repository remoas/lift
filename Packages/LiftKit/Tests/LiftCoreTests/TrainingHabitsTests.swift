import XCTest
@testable import LiftCore

final class TrainingHabitsTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Atlantic/Bermuda")!
        c.locale = Locale(identifier: "en_US")
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    // MARK: Week count

    func testTwoWorkoutsOnOneDayCountAsOneTrainedDay() {
        let now = date(2026, 12, 3, 18) // Thursday
        let n = WeekConsistency.trainedDayCount(starts: [
            date(2026, 12, 1, 7),
            date(2026, 12, 1, 18),
            date(2026, 12, 3, 12),
        ], inWeekOf: now, calendar: cal)
        XCTAssertEqual(n, 2)
    }

    func testAWorkoutOnSundayCountsInThatWeekNotTheNext() {
        // Week of Mon 30 Nov 2026 includes Sunday 6 Dec. Monday 7 Dec is the next week.
        let sunday = date(2026, 12, 6, 19)
        XCTAssertEqual(WeekConsistency.trainedDayCount(starts: [sunday], inWeekOf: date(2026, 12, 3), calendar: cal), 1)
        XCTAssertEqual(WeekConsistency.trainedDayCount(starts: [sunday], inWeekOf: date(2026, 12, 7), calendar: cal), 0)
    }

    func testLineNamesTheCountWithoutCallingRestAMiss() {
        XCTAssertEqual(WeekConsistency.line(trainedDays: 0), "No days trained this week")
        XCTAssertEqual(WeekConsistency.line(trainedDays: 1), "1 day trained this week")
        XCTAssertEqual(WeekConsistency.line(trainedDays: 2), "2 days trained this week")
        XCTAssertFalse(WeekConsistency.line(trainedDays: 0).localizedCaseInsensitiveContains("streak"))
        XCTAssertFalse(WeekConsistency.line(trainedDays: 0).localizedCaseInsensitiveContains("fail"))
    }

    func testQuietWeekLineAfterALighterWeek() {
        // Thu 3 Dec 2026. The previous Monday-start week holds Tue 24 Nov and Thu 26 Nov.
        // An older session keeps this from reading as a brand-new log.
        let starts = [date(2026, 11, 10), date(2026, 11, 24), date(2026, 11, 26)]
        let line = WeekConsistency.quietWeekLine(starts: starts, now: date(2026, 12, 3), goal: 3, calendar: cal)
        XCTAssertEqual(line, "Last week you trained 2 days. Start this week when you're ready.")
        XCTAssertFalse(line!.localizedCaseInsensitiveContains("streak"))
        XCTAssertFalse(line!.localizedCaseInsensitiveContains("miss"))
        XCTAssertFalse(line!.localizedCaseInsensitiveContains("fail"))
    }

    func testQuietWeekUsesDayNotDaysForOne() {
        let starts = [date(2026, 11, 10), date(2026, 11, 24)]
        let line = WeekConsistency.quietWeekLine(starts: starts, now: date(2026, 12, 3), goal: 3, calendar: cal)
        XCTAssertEqual(line, "Last week you trained 1 day. Start this week when you're ready.")
    }

    func testQuietWeekIsSilentWhenTheGoalWasMet() {
        let starts = [date(2026, 11, 10), date(2026, 11, 24), date(2026, 11, 26), date(2026, 11, 28)]
        XCTAssertNil(WeekConsistency.quietWeekLine(starts: starts, now: date(2026, 12, 3), goal: 3, calendar: cal))
    }

    func testQuietWeekIsSilentWithNoEarlierHistory() {
        let starts = [date(2026, 12, 1), date(2026, 12, 3)]
        XCTAssertNil(WeekConsistency.quietWeekLine(starts: starts, now: date(2026, 12, 3), goal: 3, calendar: cal))
    }

    func testZeroLastWeekStillUsesTheGentleLine() {
        let starts = [date(2026, 11, 10)]
        let line = WeekConsistency.quietWeekLine(starts: starts, now: date(2026, 12, 3), goal: 3, calendar: cal)
        XCTAssertEqual(line, "Last week you trained 0 days. Start this week when you're ready.")
    }

    func testGoalClampsToAWeek() {
        XCTAssertEqual(WeekConsistency.defaultGoal, 3)
        XCTAssertEqual(WeekConsistency.clampedGoal(0), 1)
        XCTAssertEqual(WeekConsistency.clampedGoal(3), 3)
        XCTAssertEqual(WeekConsistency.clampedGoal(9), 7)
    }

    // MARK: Widget snapshot

    func testSnapshotMarksThisWeekMondayFirst() {
        let now = date(2026, 12, 3, 18)
        let snap = TrainingWeekSnapshot.make(starts: [
            date(2026, 11, 30, 8),  // Monday this week
            date(2026, 12, 2, 18),  // Wednesday
            date(2026, 12, 2, 7),   // same day, still one dot
            date(2026, 11, 20, 9),  // previous week, not a dot
        ], now: now, calendar: cal)
        XCTAssertEqual(snap.trained, [true, false, true, false, false, false, false])
        XCTAssertEqual(snap.lastTrained, date(2026, 12, 2, 18))
        XCTAssertEqual(snap.status(now: now, calendar: cal), "Last trained yesterday")
        XCTAssertEqual(snap.accessibilitySummary(calendar: cal),
                       "Monday trained, Tuesday rest, Wednesday trained, Thursday rest, Friday rest, Saturday rest, Sunday rest")
        XCTAssertFalse(snap.accessibilitySummary(calendar: cal).localizedCaseInsensitiveContains("miss"))
    }

    func testWidgetSaysYesterdayAcrossTheWeekBoundary() {
        let sunday = date(2026, 12, 6, 18)
        let monday = date(2026, 12, 7, 8)
        let snap = TrainingWeekSnapshot.make(starts: [sunday], now: monday, calendar: cal)
        XCTAssertEqual(snap.trained, Array(repeating: false, count: 7))
        XCTAssertEqual(snap.status(now: monday, calendar: cal), "Last trained yesterday")
    }

    func testWidgetSaysNoSessionWhenTheWeekIsEmpty() {
        let now = date(2026, 12, 3, 18)
        let snap = TrainingWeekSnapshot.make(starts: [date(2026, 11, 20, 9)], now: now, calendar: cal)
        XCTAssertEqual(snap.status(now: now, calendar: cal), "No session yet this week")
        XCTAssertEqual(TrainingWeekSnapshot.make(starts: [], now: now, calendar: cal).status(now: now, calendar: cal),
                       "No session yet this week")
    }

    func testWidgetSaysTodayAndAWeekdayInsideTheWeek() {
        let now = date(2026, 12, 5, 18) // Saturday
        let snap = TrainingWeekSnapshot.make(starts: [date(2026, 12, 3, 9), date(2026, 12, 5, 11)], now: now, calendar: cal)
        XCTAssertEqual(snap.status(now: now, calendar: cal), "Last trained today")
        let earlier = TrainingWeekSnapshot.make(starts: [date(2026, 12, 3, 9)], now: now, calendar: cal)
        XCTAssertEqual(earlier.status(now: now, calendar: cal), "Last trained Thursday")
    }

    func testSnapshotRoundTripsThroughDefaults() {
        let suite = "lift.tests.snapshot.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let now = date(2026, 12, 3, 18)
        let snap = TrainingWeekSnapshot.make(starts: [date(2026, 12, 1, 9)], now: now, calendar: cal)
        TrainingSnapshotStore.save(snap, defaults: defaults)
        let loaded = TrainingSnapshotStore.load(defaults: defaults)
        XCTAssertEqual(loaded?.trained, snap.trained)
        XCTAssertEqual(loaded?.lastTrained?.timeIntervalSince1970 ?? 0, snap.lastTrained?.timeIntervalSince1970 ?? -1, accuracy: 0.001)
        XCTAssertEqual(loaded?.weekStart.timeIntervalSince1970 ?? 0, snap.weekStart.timeIntervalSince1970, accuracy: 0.001)
    }

    // MARK: Usual days

    func testUsualDaysNeedTwoSeparateWeeks() {
        // Four Thursdays and four Mondays, plus one Wednesday.
        var starts: [Date] = [date(2026, 11, 4, 16)] // Wednesday, one week only
        for week in 0..<4 {
            starts.append(date(2026, 10, 5 + week * 7, 7))  // Mondays: 5 Oct, 12 Oct, 19 Oct, 26 Oct 2026
            starts.append(date(2026, 10, 8 + week * 7, 18)) // Thursdays
        }
        // Confirm the generated dates are the weekdays we think (Oct 5 2026 is a Monday).
        XCTAssertEqual(cal.component(.weekday, from: date(2026, 10, 5)), 2)
        XCTAssertEqual(cal.component(.weekday, from: date(2026, 10, 8)), 5)
        let days = UsualTraining.usualWeekdays(starts: starts, calendar: cal)
        XCTAssertEqual(days, [2, 5]) // Monday, then Thursday (tie, Monday-first)
    }

    func testTwoSessionsInTheSameWeekAreNotAHabit() {
        let starts = [date(2026, 12, 1, 9), date(2026, 12, 1, 18)]
        XCTAssertTrue(UsualTraining.usualWeekdays(starts: starts, calendar: cal).isEmpty)
    }

    func testDailyTrainingNeverSchedulesEveryDay() {
        var starts: [Date] = []
        let monday = date(2026, 10, 5)
        for week in 0..<6 {
            for day in 0..<7 {
                starts.append(cal.date(byAdding: .day, value: week * 7 + day, to: monday)!)
            }
        }
        let days = UsualTraining.usualWeekdays(starts: starts, calendar: cal)
        XCTAssertEqual(days.count, UsualTraining.maxDays)
        XCTAssertLessThan(days.count, 7)
        XCTAssertEqual(days, [2, 3, 4]) // Mon Tue Wed, tied, Monday-first, capped at 3
    }

    func testMoreFrequentDayRanksFirst() {
        var starts: [Date] = []
        for week in 0..<4 {
            starts.append(date(2026, 10, 8 + week * 7, 18)) // Thursday every week
        }
        starts.append(date(2026, 10, 5, 7))
        starts.append(date(2026, 10, 12, 7)) // Monday only twice
        let days = UsualTraining.usualWeekdays(starts: starts, calendar: cal)
        XCTAssertEqual(days.first, 5) // Thursday
        XCTAssertTrue(days.contains(2))
    }

    func testFirstPromptUsesTheWorkoutDayBeforeAHabitExists() {
        let start = date(2026, 12, 3, 16) // Thursday
        let days = UsualTraining.promptWeekdays(starts: [start], workoutStart: start, calendar: cal)
        XCTAssertEqual(days, [5])
        XCTAssertEqual(UsualTraining.promptTitle(weekdays: days, calendar: cal), "You usually train on Thursday.")
        XCTAssertEqual(UsualTraining.explanation, "Lift can remind you on days you usually train. Never on launch, never every day.")
    }

    func testPromptListsTwoAndThreeDays() {
        XCTAssertEqual(UsualTraining.promptTitle(weekdays: [5, 2], calendar: cal), "You usually train on Thursday and Monday.")
        XCTAssertEqual(UsualTraining.list([2, 5, 7], calendar: cal), "Monday, Thursday, and Saturday")
    }

    func testScheduleKeepsTheOptInDayUntilAHabitForms() {
        let once = [date(2026, 12, 3, 16)]
        XCTAssertEqual(UsualTraining.scheduleWeekdays(starts: once, fallback: [5], calendar: cal), [5])
        var habit: [Date] = []
        for week in 0..<3 {
            habit.append(date(2026, 10, 5 + week * 7, 7))
            habit.append(date(2026, 10, 8 + week * 7, 18))
        }
        XCTAssertEqual(UsualTraining.scheduleWeekdays(starts: habit, fallback: [5], calendar: cal), [2, 5])
    }

    func testFallbackCannotBecomeEveryDay() {
        XCTAssertEqual(UsualTraining.scheduleWeekdays(starts: [], fallback: [1, 2, 3, 4, 5, 6, 7], calendar: cal).count, 3)
    }

    func testReminderHourIsTheMedianDaytimeHour() {
        XCTAssertEqual(UsualTraining.reminderHour(starts: [], calendar: cal), 9)
        XCTAssertEqual(UsualTraining.reminderHour(starts: [date(2026, 12, 1, 6), date(2026, 12, 3, 15), date(2026, 12, 5, 18)], calendar: cal), 15)
        XCTAssertEqual(UsualTraining.reminderHour(starts: [date(2026, 12, 1, 1)], calendar: cal), 7)
        XCTAssertEqual(UsualTraining.reminderHour(starts: [date(2026, 12, 1, 22)], calendar: cal), 19)
    }

    func testNotificationBodyNamesTheWeekday() {
        XCTAssertEqual(UsualTraining.notificationBody(weekday: 5, calendar: cal), "You usually train on Thursday.")
    }

    // MARK: Invite

    func testInviteHasNoPublicLinkYet() {
        XCTAssertNil(LiftInvite.url)
        XCTAssertEqual(LiftInvite.line, "I've been logging lifts in Lift.")
        XCTAssertEqual(LiftInvite.message(), LiftInvite.line)
        let later = URL(string: "https://example.com/lift")!
        XCTAssertEqual(LiftInvite.message(url: later), "I've been logging lifts in Lift. https://example.com/lift")
    }
}
