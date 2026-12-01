import XCTest
@testable import LiftCore

final class BarWeightTests: XCTestCase {
    func testBarbellDefaultsAndOptions() {
        XCTAssertEqual(BarWeight.standard(for: .barbell, unit: .lb), 45)
        XCTAssertEqual(BarWeight.standard(for: .barbell, unit: .kg), 20)
        XCTAssertEqual(BarWeight.options(for: .barbell, unit: .lb), [45, 35, 25, 15])
        XCTAssertEqual(BarWeight.options(for: .barbell, unit: .kg), [20, 15, 10])
    }

    func testTrapBarSharesBarbellDefaults() {
        XCTAssertEqual(BarWeight.standard(for: .trapBar, unit: .lb), 45)
        XCTAssertEqual(BarWeight.standard(for: .trapBar, unit: .kg), 20)
        XCTAssertTrue(Equipment.trapBar.usesPlates)
    }

    func testEZBarHasItsOwnLighterDefault() {
        XCTAssertEqual(BarWeight.standard(for: .ezBar, unit: .lb), 25)
        XCTAssertEqual(BarWeight.standard(for: .ezBar, unit: .kg), 10)
        XCTAssertEqual(BarWeight.options(for: .ezBar, unit: .lb), [25, 15])
        XCTAssertTrue(Equipment.ezBar.usesPlates)
    }

    func testMachinesAndSmithDoNotUsePlates() {
        XCTAssertFalse(Equipment.machine.usesPlates)
        XCTAssertFalse(Equipment.smithMachine.usesPlates)
        XCTAssertFalse(Equipment.dumbbell.usesPlates)
        XCTAssertEqual(BarWeight.startingWeight(equipment: .machine, unit: .lb), 0)
        XCTAssertEqual(BarWeight.startingWeight(equipment: .dumbbell, unit: .lb), 0)
        XCTAssertEqual(BarWeight.startingWeight(equipment: .bodyweight, unit: .lb), 0)
    }

    func testStartingWeightIsTheBarAndNeverBelowIt() {
        XCTAssertEqual(BarWeight.startingWeight(equipment: .barbell, unit: .lb), 45)
        XCTAssertEqual(BarWeight.startingWeight(equipment: .barbell, unit: .kg), 20)
        XCTAssertEqual(BarWeight.startingWeight(equipment: .barbell, unit: .lb, chosen: 35, chosenUnit: .lb), 35)
        XCTAssertEqual(BarWeight.startingWeight(equipment: .barbell, unit: .lb, settingsBar: 35), 35)
        // A chosen bar wins over Settings.
        XCTAssertEqual(BarWeight.startingWeight(equipment: .barbell, unit: .lb, chosen: 25, chosenUnit: .lb, settingsBar: 35), 25)
        // EZ bars ignore the Olympic settings bar unless the user picked one.
        XCTAssertEqual(BarWeight.startingWeight(equipment: .ezBar, unit: .lb, settingsBar: 45), 25)
    }

    func testFloorNeverGoesBelowTheBar() {
        XCTAssertEqual(BarWeight.floor(40, bar: 45, usesPlates: true), 45)
        XCTAssertEqual(BarWeight.floor(135, bar: 45, usesPlates: true), 135)
        XCTAssertEqual(BarWeight.floor(0, bar: 45, usesPlates: true), 45)
        XCTAssertEqual(BarWeight.floor(0, bar: 45, usesPlates: false), 0)
        XCTAssertEqual(BarWeight.floor(-5, bar: 45, usesPlates: false), 0)
    }

    func testCounterpartsAndConversion() {
        XCTAssertEqual(BarWeight.counterpart(of: 45, from: .lb), 20)
        XCTAssertEqual(BarWeight.counterpart(of: 20, from: .kg), 45)
        XCTAssertEqual(BarWeight.counterpart(of: 35, from: .lb), 15)
        XCTAssertEqual(BarWeight.counterpart(of: 15, from: .kg), 35)
        XCTAssertEqual(BarWeight.counterpart(of: 25, from: .lb), 10)
        XCTAssertNil(BarWeight.counterpart(of: 15, from: .lb))
        XCTAssertEqual(BarWeight.resolved(equipment: .barbell, unit: .kg, chosen: 35, chosenUnit: .lb), 15)
        XCTAssertEqual(BarWeight.resolved(equipment: .barbell, unit: .lb, chosen: 20, chosenUnit: .kg), 45)
    }

    func testOptionsIncludeACustomCurrentBar() {
        XCTAssertEqual(BarWeight.options(for: .barbell, unit: .lb, including: 30), [45, 35, 30, 25, 15])
        XCTAssertEqual(BarWeight.options(for: .barbell, unit: .lb, including: 45), [45, 35, 25, 15])
    }

    func testPlateMathUsesTheChosenBar() {
        let light = PlateSet.standardLb.withBar(35)
        let load = PlateCalculator.load(target: 135, using: light)
        XCTAssertTrue(load.isExact)
        XCTAssertEqual(load.perSide, [45, 5]) // 35 + 2×50 = 135
        XCTAssertEqual(WeightText.plateLine(target: 35, plates: light), "Just the bar")
        XCTAssertEqual(WeightText.plateLine(target: 135, plates: light), "35 lb bar · 45 + 5 a side")
        // Default must not sit below the bar: 30 on a 35 lb bar loads as the bar.
        let low = PlateCalculator.load(target: 30, using: light)
        XCTAssertEqual(low.loaded, 35)
        XCTAssertEqual(low.remainder, -5)
    }

    func testPrefillFirstTimeOnABarbellStartsAtTheBar() {
        let empty = Prefill.next(loggedThisSession: [], target: nil, lastSets: [], repGoal: 10, startingWeight: 45)
        XCTAssertEqual(empty, SetTarget(weight: 45, reps: 10))
        // A last-time set below the (new) bar is raised to the bar.
        let raised = Prefill.next(loggedThisSession: [], target: nil, lastSets: [SetTarget(weight: 35, reps: 8)], repGoal: 10, startingWeight: 45)
        XCTAssertEqual(raised, SetTarget(weight: 45, reps: 8))
        // History above the bar is left alone (the target still wins when present).
        let target = SetTarget(weight: 190, reps: 9)
        let kept = Prefill.next(loggedThisSession: [], target: target, lastSets: [SetTarget(weight: 185, reps: 8)], repGoal: 10, startingWeight: 45)
        XCTAssertEqual(kept, target)
    }

    func testLiveExerciseFirstTimePrefill() {
        let bench = LiveExercise(id: UUID(), name: "Barbell Bench Press", unit: .lb, equipment: .barbell)
        XCTAssertEqual(bench.prefill, SetTarget(weight: 45, reps: 10))
        let kg = LiveExercise(id: UUID(), name: "Squat", unit: .kg, equipment: .barbell)
        XCTAssertEqual(kg.prefill, SetTarget(weight: 20, reps: 10))
        let curl = LiveExercise(id: UUID(), name: "EZ-Bar Curl", unit: .lb, equipment: .ezBar)
        XCTAssertEqual(curl.prefill, SetTarget(weight: 25, reps: 10))
        let trap = LiveExercise(id: UUID(), name: "Trap Bar Deadlift", unit: .lb, equipment: .trapBar, barWeight: 35, barUnit: .lb)
        XCTAssertEqual(trap.prefill, SetTarget(weight: 35, reps: 10))
        let fly = LiveExercise(id: UUID(), name: "Dumbbell Fly", unit: .lb, equipment: .dumbbell)
        XCTAssertEqual(fly.prefill, SetTarget(weight: 0, reps: 10))
        // Existing test fixture: unknown equipment still starts at 0.
        let first = LiveExercise(id: UUID(), name: "New", unit: .kg)
        XCTAssertEqual(first.prefill, SetTarget(weight: 0, reps: 10))
    }
}
