import XCTest
@testable import LiftCore

final class StackPlatesTests: XCTestCase {

    // MARK: Units

    func testPlatesIsACountNotAMass() {
        XCTAssertTrue(WeightUnit.plates.isPlates)
        XCTAssertFalse(WeightUnit.plates.isMass)
        XCTAssertEqual(WeightUnit.massUnits, [.kg, .lb])
        XCTAssertFalse(WeightUnit.massUnits.contains(.plates))
        XCTAssertEqual(WeightUnit.plates.defaultStep, 1)
        XCTAssertEqual(WeightUnit.plates.symbol, "plates")
        XCTAssertEqual(WeightUnit.plates.symbol(for: 1), "plate")
        XCTAssertEqual(WeightUnit.plates.symbol(for: 7), "plates")
        XCTAssertEqual(WeightUnit.plates.other, .plates)
    }

    func testNeverConvertsPlatesIntoKilograms() {
        XCTAssertEqual(UnitMath.kilograms(7, .plates), 0)
        XCTAssertEqual(UnitMath.convert(7, from: .plates, to: .lb), 7)
        XCTAssertEqual(UnitMath.convert(7, from: .plates, to: .kg), 7)
        XCTAssertEqual(UnitMath.convert(185, from: .lb, to: .plates), 185)
        XCTAssertEqual(UnitMath.convertLoadable(7.4, from: .plates, to: .plates), 7)
        XCTAssertEqual(UnitMath.convertLoadable(7, from: .plates, to: .lb), 7)
    }

    func testCableAndStackMachinesAllowPlatesMode() {
        XCTAssertTrue(Equipment.cable.allowsStackPlates)
        XCTAssertTrue(Equipment.machine.allowsStackPlates)
        XCTAssertFalse(Equipment.smithMachine.allowsStackPlates)
        XCTAssertFalse(Equipment.barbell.allowsStackPlates)
        XCTAssertFalse(Equipment.plate.allowsStackPlates)
        XCTAssertFalse(Equipment.dumbbell.allowsStackPlates)
        XCTAssertFalse(Equipment.cable.usesPlates)
    }

    // MARK: Formatting

    func testLoadTextShowsPlatesTimesReps() {
        XCTAssertEqual(LoadText.plates(7), "7 plates")
        XCTAssertEqual(LoadText.plates(1), "1 plate")
        XCTAssertEqual(LoadText.plates(7, style: .tightest), "7p")
        XCTAssertEqual(LoadText.pair(weight: 7, unit: .plates, reps: 10, kind: .loaded), "7 plates × 10")
        XCTAssertEqual(LoadText.pair(weight: 1, unit: .plates, reps: 10, kind: .loaded), "1 plate × 10")
        XCTAssertEqual(LoadText.pair(weight: 7, unit: .plates, reps: 10, kind: .loaded, style: .tightest), "7p×10")
        XCTAssertEqual(LoadText.loadOnly(weight: 7, unit: .plates, kind: .loaded), "7 plates")
        XCTAssertEqual(LoadText.beat(weight: 7, unit: .plates, reps: 10, kind: .loaded), "Beat 7 plates × 10")
        XCTAssertEqual(LoadText.compactTrailing(weight: 7, unit: .plates, reps: 10, kind: .loaded), "7p×10")
        XCTAssertEqual(LoadText.voiceOver(weight: 7, unit: .plates, reps: 10, kind: .loaded), "7 plates by 10")
        XCTAssertEqual(LoadText.voiceOver(weight: 1, unit: .plates, reps: 10, kind: .loaded), "1 plate by 10")
        XCTAssertEqual(LoadText.addLoad(unit: .plates), "Add plates")
        XCTAssertEqual(LoadText.addLoad(unit: .lb), "Add weight")
        XCTAssertEqual(LoadText.addLoad(unit: .plates, inLift: true), "Add plates in Lift")
    }

    func testPairDoesNotConvertPlatesIntoPounds() {
        let set = SetSnapshot(workoutID: UUID(), weight: 7, unit: .plates, reps: 10, date: Date())
        XCTAssertEqual(LoadText.pair(set, in: .lb, step: 5, kind: .loaded), "7 plates × 10")
        XCTAssertEqual(LoadText.pair(set, in: .kg, step: 2.5, kind: .loaded), "7 plates × 10")
        XCTAssertEqual(LoadText.pair(set), "7 plates × 10")
    }

    func testLiveActivityLadderShowsPlates() {
        XCTAssertEqual(RestActivityText.load(weight: 7, unit: .plates, reps: 10, kind: .loaded), "7 plates × 10")
        XCTAssertEqual(RestActivityText.ladder(setNumber: 3, weight: 7, unit: .plates, reps: 10, kind: .loaded),
                       ["Set 3 · 7 plates × 10", "7 plates × 10", "7p×10"])
        XCTAssertEqual(RestActivityText.ladder(setNumber: nil, weight: 7, unit: .plates, reps: 10, kind: .loaded),
                       ["7 plates × 10", "7p×10"])
    }

    // MARK: Stats stay in their family

    func testPlatesSetsHaveNoKilogramStats() {
        let set = SetSnapshot(workoutID: UUID(), weight: 7, unit: .plates, reps: 10, date: Date())
        XCTAssertTrue(set.isPlates)
        XCTAssertEqual(set.weightKg, 0)
        XCTAssertNil(set.e1RMKg)
        XCTAssertEqual(set.volumeKg, 0)
        XCTAssertEqual(set.plateVolume, 70)
    }

    func testLastSessionAndSeriesStayInTheSameUnitFamily() {
        let cable = UUID(), massDay = UUID(), platesDay = UUID(), olderPlates = UUID()
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        func logged(_ w: Double, _ u: WeightUnit, workout: UUID, offset: TimeInterval, reps: Int = 10) -> LoggedSet {
            LoggedSet(snapshot: SetSnapshot(workoutID: workout, weight: w, unit: u, reps: reps, date: t0.addingTimeInterval(offset)),
                      exerciseID: cable, isDone: true)
        }
        let all = [
            logged(80, .lb, workout: massDay, offset: 300),
            logged(5, .plates, workout: olderPlates, offset: 100, reps: 8),
            logged(7, .plates, workout: platesDay, offset: 200),
            logged(6, .plates, workout: platesDay, offset: 201, reps: 12),
        ]
        let lastPlates = History.lastSession(for: cable, in: all, plates: true)
        XCTAssertEqual(lastPlates.map(\.snapshot.weight), [7, 6])
        XCTAssertTrue(lastPlates.allSatisfy { $0.snapshot.unit.isPlates })

        let lastMass = History.lastSession(for: cable, in: all, plates: false)
        XCTAssertEqual(lastMass.map(\.snapshot.weight), [80])
        XCTAssertFalse(lastMass[0].snapshot.unit.isPlates)

        let series = History.platesSeries(for: cable, in: all)
        XCTAssertEqual(series.map(\.plates), [5, 7])
        XCTAssertEqual(series.last?.set.reps, 10)

        let e1 = History.e1RMSeries(for: cable, in: all)
        XCTAssertEqual(e1.count, 1)
        XCTAssertEqual(e1[0].set.weight, 80)
        XCTAssertEqual(e1[0].set.unit, .lb)
    }

    func testPRsComparePlatesWithPlatesOnly() {
        let d = Date(timeIntervalSince1970: 0)
        let w1 = UUID(), w2 = UUID()
        func s(_ w: Double, _ u: WeightUnit, _ r: Int, workout: UUID) -> SetSnapshot {
            SetSnapshot(workoutID: workout, weight: w, unit: u, reps: r, date: d)
        }
        let massHistory = [s(185, .lb, 10, workout: w1)]
        XCTAssertEqual(PRDetector.newRecords(for: s(7, .plates, 10, workout: w2), history: massHistory), [])

        let platesHistory = [s(7, .plates, 10, workout: w1)]
        XCTAssertEqual(Set(PRDetector.newRecords(for: s(8, .plates, 10, workout: w2), history: platesHistory)),
                       [.heaviestWeight, .bestVolume])
        XCTAssertTrue(PRDetector.newRecords(for: s(7, .plates, 12, workout: w2), history: platesHistory).contains(.mostReps))
        XCTAssertFalse(PRDetector.newRecords(for: s(8, .plates, 8, workout: w2), history: platesHistory).contains(.bestE1RM))
        XCTAssertFalse(PRDetector.newRecords(for: s(200, .lb, 5, workout: w2), history: platesHistory).contains(.heaviestWeight))
    }

    func testProgressionStepsOnePlate() {
        XCTAssertEqual(
            Target.next(lastSets: [SetTarget(weight: 7, reps: 10)], repGoal: 10, step: 1, bodyweight: false),
            SetTarget(weight: 8, reps: 8)
        )
    }

    func testPRBannerKeepsPlateWording() {
        let hist = [SetSnapshot(workoutID: UUID(), weight: 7, unit: .plates, reps: 10, date: Date())]
        let set = SetSnapshot(workoutID: UUID(), weight: 8, unit: .plates, reps: 10, date: Date())
        let b = PRBannerContent.make(kinds: [.heaviestWeight, .bestE1RM], exercise: "Cable Row", set: set, history: hist, unit: .lb)!
        XCTAssertEqual(b.headline, "8 plates × 10")
        XCTAssertEqual(b.why, "Heaviest yet, up 1 plate from 7.")
        XCTAssertEqual(b.accessibility, "New best, Cable Row, 8 plates by 10")
        XCTAssertNil(b.why.range(of: "Estimated max"))
    }

    func testRowAccessibilityUsesPlateWords() {
        let empty = SetRowModel(id: UUID(), number: 1, kind: .working, lastTime: nil, weightText: nil,
                                unit: .plates, reps: 10, secondary: nil, state: .current, loadKind: .loaded, weight: 0)
        XCTAssertTrue(empty.accessibilityLabel.contains("no plates yet, 10 reps"))
        let logged = SetRowModel(id: UUID(), number: 1, kind: .working, lastTime: nil, weightText: "7",
                                 unit: .plates, reps: 10, secondary: nil, state: .current, loadKind: .loaded, weight: 7)
        XCTAssertTrue(logged.accessibilityLabel.contains("7 plates by 10"))
        XCTAssertFalse(logged.accessibilityLabel.contains("kilograms"))
    }
}
