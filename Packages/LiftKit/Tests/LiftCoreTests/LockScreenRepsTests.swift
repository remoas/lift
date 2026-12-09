import XCTest
@testable import LiftCore

/// Lock-screen reps bug (Ben, 9 Dec 2026): planned 5, stepped to 6 on the Lock
/// Screen, Log set saved 5.
final class LockScreenRepsTests: XCTestCase {
    func testLogSavesStepperValueEvenWhenActivityLags() {
        // Stepper wrote 6 onto the due set; the Activity still says 5.
        XCTAssertEqual(LockScreenReps.repsToLog(dueReps: 6, dueEdited: true, activityReps: 5), 6)
    }

    func testLogUsesActivityWhenDueSetWasNotEdited() {
        XCTAssertEqual(LockScreenReps.repsToLog(dueReps: 5, dueEdited: false, activityReps: 5), 5)
        XCTAssertEqual(LockScreenReps.repsToLog(dueReps: 5, dueEdited: false, activityReps: 6), 6)
    }

    func testLogFallsBackToDueSetWithoutActivity() {
        XCTAssertEqual(LockScreenReps.repsToLog(dueReps: 8, dueEdited: false, activityReps: nil), 8)
        XCTAssertNil(LockScreenReps.repsToLog(dueReps: nil, dueEdited: false, activityReps: nil))
    }

    func testRapidStepperTapsCountFromSavedChoice() {
        // Two quick + taps: the second starts from the saved 6, not the stale 5.
        let first = LockScreenReps.clamp(LockScreenReps.stepperBase(dueReps: 5, dueEdited: false, activityReps: 5) + 1)
        XCTAssertEqual(first, 6)
        let second = LockScreenReps.clamp(LockScreenReps.stepperBase(dueReps: first, dueEdited: true, activityReps: 5) + 1)
        XCTAssertEqual(second, 7)
    }

    func testStepperClamps() {
        XCTAssertEqual(LockScreenReps.clamp(LockScreenReps.stepperBase(dueReps: nil, dueEdited: false, activityReps: 1) - 1), 1)
        XCTAssertEqual(LockScreenReps.clamp(LockScreenReps.stepperBase(dueReps: nil, dueEdited: false, activityReps: 99) + 1), 99)
    }

    func testRebuildKeepsEditedRepsInEveryPhase() {
        // Rest ended while Lift was suspended: stored phase is still resting, so the
        // old "keep stepper" check (phase != .resting) did not apply.
        XCTAssertEqual(LockScreenReps.displayedReps(ruleReps: 5, dueReps: 6, dueEdited: true,
                                                    activityReps: 5, activityShowsSameDueSet: true), 6)
        XCTAssertEqual(LockScreenReps.displayedReps(ruleReps: 5, dueReps: 6, dueEdited: true,
                                                    activityReps: 5, activityShowsSameDueSet: false), 6)
    }

    func testRebuildKeepsActivityStepperForSameDueSetAndUsesRuleOtherwise() {
        XCTAssertEqual(LockScreenReps.displayedReps(ruleReps: 5, dueReps: 5, dueEdited: false,
                                                    activityReps: 6, activityShowsSameDueSet: true), 6)
        XCTAssertEqual(LockScreenReps.displayedReps(ruleReps: 8, dueReps: 8, dueEdited: false,
                                                    activityReps: 6, activityShowsSameDueSet: false), 8)
    }
}
