import XCTest
@testable import LiftCore

final class LiveWorkoutTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func bench(last: [SetTarget] = [.init(weight: 185, reps: 8), .init(weight: 185, reps: 7)]) -> LiveExercise {
        LiveExercise(id: UUID(), name: "Bench Press", unit: .lb, repGoal: 10, restSeconds: 150, last: last, lastDate: t0)
    }

    func testTargetAndPrefillUseTheTargetRule() {
        let ex = bench()
        XCTAssertEqual(ex.target, SetTarget(weight: 185, reps: 9))
        XCTAssertEqual(ex.nextSet.weight, 185)
        XCTAssertEqual(ex.nextSet.reps, 9)
        let first = LiveExercise(id: UUID(), name: "New", unit: .kg)
        XCTAssertNil(first.target)
        XCTAssertEqual(first.prefill, SetTarget(weight: 0, reps: 10))
    }

    func testAtGoalStepsUp() {
        XCTAssertEqual(bench(last: [.init(weight: 100, reps: 10)]).target, SetTarget(weight: 105, reps: 8))
    }

    func testLogHitsTargetAndNextSetTakesLastTimeReps() {
        var w = LiveWorkout(exercises: [bench()])
        let ex = w.exercises[0]
        LiveReducer.apply(.logSet(exerciseID: ex.id, set: LiveSet(weight: 185, unit: .lb, reps: 9)), to: &w, now: t0)
        XCTAssertTrue(w.exercises[0].targetHit)
        // Weight stays the 185 just logged. Reps are last time's set 2 (7), not the 9 just logged.
        XCTAssertEqual(w.exercises[0].prefill, SetTarget(weight: 185, reps: 7))
        XCTAssertEqual(w.startedAt, t0, "clock starts at the first logged set")
        XCTAssertEqual(w.targetsBeaten.beaten, 1)
        XCTAssertEqual(w.targetsBeaten.of, 1)
    }

    func testLogIsIdempotentBySetID() {
        var w = LiveWorkout(exercises: [bench()])
        let set = LiveSet(weight: 185, unit: .lb, reps: 6)
        let cmd = LiveCommand.logSet(exerciseID: w.exercises[0].id, set: set)
        LiveReducer.apply(cmd, to: &w)
        LiveReducer.apply(cmd, to: &w)
        XCTAssertEqual(w.exercises[0].sets.count, 1)
        LiveReducer.apply(.unlogSet(setID: set.id), to: &w)
        XCTAssertTrue(w.exercises[0].doneSets.isEmpty)
    }

    func testAddExerciseOnceAndCurrentIndex() {
        var w = LiveWorkout()
        XCTAssertNil(w.currentIndex)
        let ex = bench()
        LiveReducer.apply(.addExercise(ex), to: &w)
        LiveReducer.apply(.addExercise(ex), to: &w)
        XCTAssertEqual(w.exercises.count, 1)
        XCTAssertEqual(w.currentIndex, 0)
    }

    func testFinishDropsUnloggedSets() {
        var ex = bench()
        ex.sets = [LiveSet(weight: 185, unit: .lb, reps: 9, isDone: true, doneAt: t0), LiveSet(weight: 185, unit: .lb, reps: 8)]
        var w = LiveWorkout(exercises: [ex, LiveExercise(id: UUID(), name: "Row", unit: .lb, sets: [LiveSet(weight: 100, unit: .lb, reps: 8)])])
        LiveReducer.apply(.finish(at: t0), to: &w)
        XCTAssertEqual(w.exercises.count, 1)
        XCTAssertEqual(w.exercises[0].sets.count, 1)
        XCTAssertEqual(w.endedAt, t0)
    }

    func testRebaseKeepsUnappliedWatchCommands() {
        let ex = bench()
        let server = LiveWorkout(workoutID: UUID(), exercises: [ex])
        let a = LiveEnvelope(workoutID: server.workoutID, command: .logSet(exerciseID: ex.id, set: LiveSet(weight: 185, unit: .lb, reps: 9)))
        let b = LiveEnvelope(workoutID: server.workoutID, command: .logSet(exerciseID: ex.id, set: LiveSet(weight: 185, unit: .lb, reps: 8)))
        var applied = server
        applied.applied = [a.id]
        LiveReducer.apply(a.command, to: &applied)
        let r = LiveReducer.rebase(applied, pending: [a, b])
        XCTAssertEqual(r.pending.map(\.id), [b.id])
        XCTAssertEqual(r.workout.exercises[0].doneSets.count, 2)
    }

    func testRebaseDropsCommandsForTheFinishedWorkoutFromView() {
        var server = LiveWorkout(workoutID: UUID(), exercises: [bench()])
        let finished = UUID()
        server.lastFinishedID = finished
        let old = LiveEnvelope(workoutID: finished, command: .setRest(exerciseID: server.exercises[0].id, seconds: 60))
        let r = LiveReducer.rebase(server, pending: [old])
        XCTAssertEqual(r.workout, server)
        XCTAssertEqual(r.pending.count, 1, "still delivered to the phone")
    }

    func testRebaseKeepsOfflineWatchWorkoutCommands() {
        let ex = bench()
        let server = LiveWorkout(workoutID: UUID(), exercises: [])
        let offline = LiveEnvelope(workoutID: UUID(), command: .addExercise(ex))
        XCTAssertEqual(LiveReducer.rebase(server, pending: [offline]).workout.exercises.map(\.id), [ex.id])
    }

    func testFinishedElsewhere() {
        let t = Date(timeIntervalSince1970: 5)
        var w = LiveWorkout()
        let mine = UUID()
        XCTAssertNil(w.finishedElsewhere(mine))
        w.lastFinishedID = mine
        w.lastFinishedAt = t
        XCTAssertEqual(w.finishedElsewhere(mine), t)
    }

    func testRememberIsBoundedAndUnique() {
        var ids: [UUID] = []
        let first = UUID()
        ids = LiveReducer.remember(first, in: ids)
        ids = LiveReducer.remember(first, in: ids)
        XCTAssertEqual(ids.count, 1)
        for _ in 0..<300 { ids = LiveReducer.remember(UUID(), in: ids, limit: 200) }
        XCTAssertEqual(ids.count, 200)
    }

    func testRoundTripsThroughJSON() {
        var w = LiveWorkout(exercises: [bench()], rest: RestState(seconds: 90, from: t0, exercise: "Bench Press", next: "185 × 9", origin: .watch))
        w.applied = [UUID()]
        let env = LiveEnvelope(workoutID: w.workoutID, sentAt: t0, command: .logSet(exerciseID: w.exercises[0].id, set: LiveSet(weight: 185, unit: .lb, reps: 9)))
        XCTAssertEqual(LiveCoding.decode(LiveWorkout.self, from: LiveCoding.encode(w)!), w)
        XCTAssertEqual(LiveCoding.decode(LiveEnvelope.self, from: LiveCoding.encode(env)!), env)
    }

    func testTextLines() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let line = BeatItText.last([.init(weight: 185, reps: 8), .init(weight: 185, reps: 7)], date: nil, calendar: cal)
        XCTAssertEqual(line, "Last · 185×8, 185×7")
        XCTAssertNil(BeatItText.last([], date: nil))
        // CDO watch QA 3, decision 1: one weight is written once; differing weights stay whole.
        XCTAssertEqual(BeatItText.last([.init(weight: 185, reps: 8), .init(weight: 185, reps: 7), .init(weight: 185, reps: 6)], date: nil, compact: true), "Last · 185×8, 7, 6")
        XCTAssertEqual(BeatItText.last([.init(weight: 185, reps: 8), .init(weight: 190, reps: 5)], date: nil, compact: true), "Last · 185×8, 190×5")
        XCTAssertEqual(BeatItText.last([.init(weight: 185, reps: 8)], date: nil, compact: true), "Last · 185×8")
        let same = BeatItText.lastOneLine([.init(weight: 185, reps: 8), .init(weight: 185, reps: 7), .init(weight: 185, reps: 6)], date: nil)
        XCTAssertEqual(same, ["Last · 185×8, 7, 6", "Last · 185×8, 7…", "Last · 185×8…"])
        let mixed = BeatItText.lastOneLine([.init(weight: 185, reps: 8), .init(weight: 175, reps: 7), .init(weight: 175, reps: 6)], date: nil)
        XCTAssertEqual(mixed, ["Last · 185×8, 175×7, 175×6", "Last · 185×8, 175×7…", "Last · 185×8…"])
        XCTAssertEqual(BeatItText.lastOneLine([], date: nil), [])
        let dated = BeatItText.lastOneLine([.init(weight: 185, reps: 8), .init(weight: 185, reps: 7), .init(weight: 185, reps: 6)],
                                           date: Date(timeIntervalSince1970: 0), now: Date(timeIntervalSince1970: 86_400), calendar: cal)
        XCTAssertEqual(dated.count, 4)
        XCTAssertEqual(dated[1], "Last · 185×8, 7, 6")
        XCTAssertTrue(dated[0].hasSuffix(" · 185×8, 7, 6") && dated[0] != dated[1], dated[0])
        let now = Date()
        XCTAssertEqual(BeatItText.number(.init(weight: 0, reps: 12), bodyweight: true), "12 reps")
        XCTAssertEqual(BeatItText.number(.init(weight: 102.5, reps: 8), bodyweight: false), "102.5 lb × 8")
    }
}

final class RestTimerTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testCountdownAndAddThirty() {
        let r = RestState(seconds: 120, from: t0, origin: .phone)
        XCTAssertEqual(r.remaining(at: t0.addingTimeInterval(30)), 90)
        let more = r.adding(30, now: t0.addingTimeInterval(30))
        XCTAssertEqual(more.endsAt, t0.addingTimeInterval(150))
        XCTAssertFalse(more.isOver(at: t0.addingTimeInterval(149)))
        XCTAssertTrue(more.isOver(at: t0.addingTimeInterval(150)))
    }

    func testAddThirtyAfterRestEndedCountsFromNow() {
        let r = RestState(seconds: 60, from: t0, origin: .watch)
        let now = t0.addingTimeInterval(100)
        XCTAssertEqual(r.adding(30, now: now).endsAt, now.addingTimeInterval(30))
    }

    func testAlertBody() {
        XCTAssertEqual(RestState(seconds: 60, exercise: "Bench Press", next: "185 lb × 6", origin: .phone).alertBody, "Rest over. Bench Press, 185 lb × 6.")
        XCTAssertEqual(RestState(seconds: 60, origin: .phone).alertBody, "Rest over.")
    }

    func testPhoneOnlyGetsTheNotification() {
        let r = RestState(seconds: 90, from: t0, origin: .phone)
        let p = RestAlertPolicy.plan(rest: r, now: t0, watchSessionActive: false, watchReachable: false)
        XCTAssertEqual(p.phoneNotificationAt, t0.addingTimeInterval(90))
        XCTAssertNil(p.watchAlertAt)
    }

    func testActiveWatchAlertsAndPhoneStaysQuiet() {
        let r = RestState(seconds: 90, from: t0, origin: .phone)
        let p = RestAlertPolicy.plan(rest: r, now: t0, watchSessionActive: true, watchReachable: true)
        XCTAssertNil(p.phoneNotificationAt, "no duplicate buzz on the wrist")
        XCTAssertEqual(p.watchAlertAt, t0.addingTimeInterval(90))
    }

    /// CDO (qa-live-activity.md, the deviation): watch-winner rest with Lift
    /// suspended must not leave a phone notification behind, reachable or not.
    func testWatchWinnerSchedulesNoPhoneFallbackEvenWhenUnreachable() {
        for origin in [LiftDevice.watch, .phone] {
            let r = RestState(seconds: 90, from: t0, origin: origin)
            let p = RestAlertPolicy.plan(rest: r, now: t0, watchSessionActive: true, watchReachable: false)
            XCTAssertNil(p.phoneNotificationAt, "\(origin): the watch is the one buzz")
            XCTAssertEqual(p.watchAlertAt, r.endsAt)
            XCTAssertFalse(RestAlertPolicy.phoneSchedulesFallback(rest: r, now: t0, watchSessionActive: true))
        }
    }

    func testPhoneWinnerSchedulesTheFallback() {
        let r = RestState(seconds: 90, from: t0, origin: .phone)
        XCTAssertTrue(RestAlertPolicy.phoneSchedulesFallback(rest: r, now: t0, watchSessionActive: false))
        XCTAssertFalse(RestAlertPolicy.phoneSchedulesFallback(rest: nil, now: t0, watchSessionActive: false))
        // The watch session starting mid-rest removes it.
        XCTAssertFalse(RestAlertPolicy.phoneSchedulesFallback(rest: r, now: t0.addingTimeInterval(10), watchSessionActive: true))
    }

    func testSkipOrAlmostOverSchedulesNothing() {
        XCTAssertEqual(RestAlertPolicy.plan(rest: nil, now: t0, watchSessionActive: false, watchReachable: false), .init())
        let r = RestState(seconds: 60, from: t0, origin: .phone)
        XCTAssertEqual(RestAlertPolicy.plan(rest: r, now: t0.addingTimeInterval(59.5), watchSessionActive: false, watchReachable: false), .init())
    }

    func testAddThirtyMovesTheScheduledAlert() {
        let r = RestState(seconds: 60, from: t0, origin: .phone).adding(30, now: t0.addingTimeInterval(10))
        XCTAssertEqual(RestAlertPolicy.plan(rest: r, now: t0.addingTimeInterval(10), watchSessionActive: false, watchReachable: false).phoneNotificationAt, t0.addingTimeInterval(90))
    }

    func testRestChoicesIncludeCustom() {
        XCTAssertEqual(RestChoices.all(including: 120), RestChoices.base)
        XCTAssertTrue(RestChoices.all(including: 100).contains(100))
    }

    func testHealthSavedExactlyOnce() {
        XCTAssertTrue(HealthOwnership.phoneShouldSave(healthEnabled: true, watchRanSession: false, watchSaveFailed: false, alreadySaved: false))
        XCTAssertFalse(HealthOwnership.phoneShouldSave(healthEnabled: true, watchRanSession: true, watchSaveFailed: false, alreadySaved: false))
        XCTAssertTrue(HealthOwnership.phoneShouldSave(healthEnabled: true, watchRanSession: true, watchSaveFailed: true, alreadySaved: false))
        XCTAssertFalse(HealthOwnership.phoneShouldSave(healthEnabled: true, watchRanSession: false, watchSaveFailed: false, alreadySaved: true))
        XCTAssertFalse(HealthOwnership.phoneShouldSave(healthEnabled: nil, watchRanSession: false, watchSaveFailed: false, alreadySaved: false))
    }
}

final class PrefillAndCountableTests: XCTestCase {
    func testFirstSetAtTargetLaterSetsTakeLastTimeReps() {
        let last = [SetTarget(weight: 185, reps: 8), SetTarget(weight: 175, reps: 6)]
        let t = SetTarget(weight: 185, reps: 9)
        XCTAssertEqual(Prefill.next(loggedThisSession: [], target: t, lastSets: last, repGoal: 10), t)
        let logged = [SetTarget(weight: 180, reps: 7)]
        // Set 2: weight is what was just logged; reps are last time's set 2.
        XCTAssertEqual(Prefill.next(loggedThisSession: logged, target: t, lastSets: last, repGoal: 10, setIndex: 1), SetTarget(weight: 180, reps: 6))
        XCTAssertEqual(Prefill.next(loggedThisSession: [], target: nil, lastSets: [], repGoal: 12), SetTarget(weight: 0, reps: 12))
    }

    /// Same set number, a shorter last session, no history, and a rep count the user already changed.
    func testLaterSetRepsFollowLastTimeUnlessEdited() {
        let last = [SetTarget(weight: 185, reps: 8), SetTarget(weight: 185, reps: 7), SetTarget(weight: 175, reps: 6)]
        let target = SetTarget(weight: 185, reps: 9)
        let logged = [SetTarget(weight: 190, reps: 5)]
        XCTAssertEqual(Prefill.next(loggedThisSession: logged, target: target, lastSets: last, repGoal: 10, setIndex: 1), SetTarget(weight: 190, reps: 7), "set 2 uses last time's set 2")
        XCTAssertEqual(Prefill.next(loggedThisSession: logged, target: target, lastSets: last, repGoal: 10, setIndex: 2), SetTarget(weight: 190, reps: 6), "set 3 uses last time's set 3")
        // Last time stopped at set 3. Set 5 still takes that final set's reps. Weight stays what was just logged.
        let further = [SetTarget(weight: 190, reps: 5), SetTarget(weight: 185, reps: 4)]
        XCTAssertEqual(Prefill.next(loggedThisSession: further, target: target, lastSets: last, repGoal: 10, setIndex: 4), SetTarget(weight: 185, reps: 6))
        // Never done: later sets still copy the set just logged, and a first set with no target uses the rep goal.
        XCTAssertEqual(Prefill.next(loggedThisSession: logged, target: nil, lastSets: [], repGoal: 10, setIndex: 2), SetTarget(weight: 190, reps: 5))
        XCTAssertEqual(Prefill.next(loggedThisSession: [], target: nil, lastSets: [], repGoal: 12, setIndex: 3), SetTarget(weight: 0, reps: 12))
        // A rep count already entered this session is not replaced. Weight still follows the set just logged.
        XCTAssertEqual(Prefill.next(loggedThisSession: logged, target: target, lastSets: last, repGoal: 10, setIndex: 1, editedReps: 4), SetTarget(weight: 190, reps: 4))
    }

    func testWatchNextSetKeepsThePhoneRowIDAndBeatItStaysOnTarget() {
        let open = LiveSet(weight: 135, unit: .lb, reps: 3, source: "phone")
        var ex = LiveExercise(id: UUID(), name: "Bench Press", unit: .lb, last: [.init(weight: 185, reps: 8)], sets: [open])
        XCTAssertEqual(ex.nextSet.id, open.id)
        XCTAssertEqual(ex.nextSet.reps, 9, "first set prefills at the target")
        XCTAssertEqual(ex.nextSet.weight, 185)
        ex.sets.insert(LiveSet(weight: 190, unit: .lb, reps: 7, isDone: true, doneAt: Date()), at: 0)
        XCTAssertEqual(ex.nextSet.reps, 8, "last time had one set, so set 2 uses it")
        XCTAssertEqual(ex.nextSet.weight, 190, "weight stays what was just logged")
        XCTAssertEqual(ex.target, SetTarget(weight: 185, reps: 9))
        XCTAssertFalse(ex.targetHit)
    }

    func testEditedRepsOnTheOpenSetAreKept() {
        var ex = LiveExercise(id: UUID(), name: "Bench Press", unit: .lb, last: [.init(weight: 185, reps: 8), .init(weight: 185, reps: 7)])
        ex.sets = [
            LiveSet(weight: 185, unit: .lb, reps: 9, isDone: true, doneAt: Date()),
            LiveSet(weight: 100, unit: .lb, reps: 4, repsEdited: true),
        ]
        XCTAssertEqual(ex.prefill, SetTarget(weight: 185, reps: 4))
        XCTAssertEqual(ex.nextSet.reps, 4)
        XCTAssertTrue(ex.nextSet.repsEdited)
    }

    func testLiveSetWithoutRepsEditedDecodesAsNotEdited() {
        let id = UUID()
        let json = #"{"id":"\#(id.uuidString)","weight":185,"unit":"lb","reps":8,"kind":"working","isDone":false,"source":"phone"}"#
        let set = LiveCoding.decode(LiveSet.self, from: Data(json.utf8))
        XCTAssertEqual(set?.reps, 8)
        XCTAssertEqual(set?.repsEdited, false)
        XCTAssertEqual(set?.id, id)
    }

    func testCountableFamilies() {
        XCTAssertTrue(RepCountable.isCountable(name: "Barbell Bench Press", equipment: .barbell))
        XCTAssertTrue(RepCountable.isCountable(name: "Dumbbell Curl", equipment: .dumbbell))
        XCTAssertTrue(RepCountable.isCountable(name: "Face Pull", equipment: .cable))
        XCTAssertFalse(RepCountable.isCountable(name: "Leg Press", equipment: .machine))
        XCTAssertFalse(RepCountable.isCountable(name: "Barbell Squat", equipment: .barbell))
        XCTAssertFalse(RepCountable.isCountable(name: "Seated Calf Raise", equipment: .other))
        XCTAssertFalse(RepCountable.isCountable(name: "Farmer's Walk", equipment: .dumbbell))
    }

    func testRecordFrontKeepsPRDetectionIdentical() {
        let w = UUID()
        var history: [SetSnapshot] = []
        for (wt, r) in [(100.0, 5), (100.0, 8), (90.0, 10), (110.0, 3), (80.0, 9), (60.0, 15)] {
            history.append(SetSnapshot(workoutID: w, weight: wt, unit: .kg, reps: r, date: Date()))
        }
        let front = RecordFront.front(history)
        XCTAssertEqual(front.count, 4)
        for (wt, r) in [(100.0, 9), (110.0, 4), (120.0, 1), (85.0, 10), (60.0, 16), (100.0, 8)] {
            let c = SetSnapshot(workoutID: UUID(), weight: wt, unit: .kg, reps: r, date: Date())
            XCTAssertEqual(PRDetector.newRecords(for: c, history: front), PRDetector.newRecords(for: c, history: history), "\(wt)×\(r)")
        }
    }

    func testRestChoicesOffAndSteps() {
        XCTAssertEqual(RestChoices.base.first, 0)
        XCTAssertEqual(RestChoices.base[1], 30)
        XCTAssertEqual(RestChoices.base.last, 300)
        XCTAssertEqual(RestChoices.base.count, 20)
        XCTAssertEqual(RestChoices.label(0), "Off")
        XCTAssertEqual(RestChoices.label(135), "2:15")
    }

    func testFinishSummaryNumbers() {
        var a = LiveExercise(id: UUID(), name: "Bench", unit: .lb, last: [.init(weight: 185, reps: 8)])
        a.sets = [LiveSet(weight: 185, unit: .lb, reps: 9, isDone: true), LiveSet(weight: 185, unit: .lb, reps: 6)]
        let b = LiveExercise(id: UUID(), name: "Row", unit: .lb, last: [.init(weight: 135, reps: 10)],
                             sets: [LiveSet(weight: 135, unit: .lb, reps: 9, isDone: true)])
        let w = LiveWorkout(exercises: [a, b], unit: .lb)
        XCTAssertEqual(w.targetsBeaten.beaten, 1)
        XCTAssertEqual(w.targetsBeaten.of, 2)
        XCTAssertEqual(w.beaten.first?.best, SetTarget(weight: 185, reps: 9))
        XCTAssertEqual(w.unloggedCount, 1)
        XCTAssertEqual(w.volumeComparison?.today, 185 * 9 + 135 * 9)
        XCTAssertEqual(w.volumeComparison?.last, 185 * 8 + 135 * 10)
    }
}
