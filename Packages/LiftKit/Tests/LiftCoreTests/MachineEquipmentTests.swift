import XCTest
@testable import LiftCore

final class MachineEquipmentTests: XCTestCase {
    private let lb = PlateSet.standardLb

    // MARK: Plate breakdown, one point against two

    func testTwoPointsMatchTheBarbellPerSide() {
        // 225 on a machine with no carriage: 112.5 a side = 45 + 45 + 10 + 10 + 2.5.
        let two = PlateCalculator.load(target: 225, using: lb.withBar(0), points: 2)
        XCTAssertEqual(two.points, 2)
        XCTAssertEqual(two.perSide, [45, 45, 10, 10, 2.5])
        XCTAssertEqual(two.loaded, 225)
        XCTAssertTrue(two.isExact)
        // The default is still the barbell's two sides.
        XCTAssertEqual(PlateCalculator.load(target: 225, using: lb), PlateCalculator.load(target: 225, using: lb, points: 2))
    }

    func testOnePointPutsEveryPlateOnThePeg() {
        let one = PlateCalculator.load(target: 225, using: lb.withBar(0), points: 1)
        XCTAssertEqual(one.points, 1)
        XCTAssertEqual(one.perSide, [45, 45, 45, 45, 45])
        XCTAssertEqual(one.loaded, 225)
        XCTAssertTrue(one.isExact)
        // Two points need half as many plates for the same total.
        let two = PlateCalculator.load(target: 225, using: lb.withBar(0), points: 2)
        XCTAssertEqual(one.perSide.reduce(0, +), 2 * two.perSide.reduce(0, +))
    }

    func testCarriageIsTakenOffBeforeSharingBetweenPoints() {
        // 45 lb sled + 90 lb of plates: one 45 each side, or two 45s on one peg.
        let two = PlateCalculator.load(target: 135, using: lb.withBar(45), points: 2)
        XCTAssertEqual(two.perSide, [45])
        XCTAssertEqual(two.loaded, 135)
        let one = PlateCalculator.load(target: 135, using: lb.withBar(45), points: 1)
        XCTAssertEqual(one.perSide, [45, 45])
        XCTAssertEqual(one.loaded, 135)
    }

    func testOddWeightsAreClosestNotWrong() {
        // 5 lb can't be split into two equal sides of the smallest plate (2.5 → 5 total) but can: 2.5 a side.
        XCTAssertEqual(PlateCalculator.load(target: 5, using: lb.withBar(0), points: 2).perSide, [2.5])
        // 1 lb is below the smallest plate on either layout.
        let none = PlateCalculator.load(target: 1, using: lb.withBar(0), points: 1)
        XCTAssertFalse(none.isExact)
        XCTAssertEqual(none.loaded, 0)
        // Under the carriage: nothing to load, not exact.
        let under = PlateCalculator.load(target: 30, using: lb.withBar(45), points: 2)
        XCTAssertTrue(under.perSide.isEmpty)
        XCTAssertFalse(under.isExact)
    }

    func testBarbellLineIsUnchanged() {
        XCTAssertEqual(WeightText.plateLine(target: 185, plates: lb), "45 lb bar · 45 + 25 a side")
        XCTAssertEqual(WeightText.plateLine(target: 45, plates: lb), "Just the bar")
    }

    func testMachineLines() {
        XCTAssertEqual(WeightText.machinePlateLine(target: 270, plates: lb.withBar(0), points: 2), "45 + 45 + 45 a side · 6 plates")
        XCTAssertEqual(WeightText.machinePlateLine(target: 270, plates: lb.withBar(0), points: 1), "45 + 45 + 45 + 45 + 45 + 45 on the peg · 6 plates")
        XCTAssertEqual(WeightText.machinePlateLine(target: 315, plates: lb.withBar(0), points: 1), "45 × 7 on the peg · 7 plates")
        XCTAssertEqual(WeightText.machinePlateLine(target: 135, plates: lb.withBar(45), points: 2), "45 lb carriage · 45 a side · 2 plates")
        XCTAssertEqual(WeightText.machinePlateLine(target: 90, plates: lb.withBar(0), points: 1), "45 + 45 on the peg · 2 plates")
        XCTAssertEqual(WeightText.machinePlateLine(target: 45, plates: lb.withBar(45), points: 2), "Just the 45 lb carriage")
        XCTAssertEqual(WeightText.machinePlateLine(target: 1, plates: lb.withBar(0), points: 1), "Closest: 0 lb")
        XCTAssertEqual(WeightText.machinePlateLine(target: 2.5, plates: lb.withBar(0), points: 1), "2.5 on the peg · 1 plate")
    }

    // MARK: Equipment rules

    func testWhatEachEquipmentAllows() {
        XCTAssertTrue(Equipment.plateMachine.loadsPlates)
        XCTAssertFalse(Equipment.plateMachine.usesPlates, "the barbell bar logic must not apply")
        XCTAssertFalse(Equipment.plateMachine.allowsStackPlates)
        XCTAssertTrue(Equipment.machine.allowsStackPlates, "pin-stack keeps the log-by-plates option")
        XCTAssertTrue(Equipment.cable.allowsStackPlates)
        XCTAssertFalse(Equipment.fixedMachine.allowsStackPlates)
        XCTAssertFalse(Equipment.fixedMachine.loadsPlates)
        XCTAssertTrue(Equipment.barbell.loadsPlates)
        XCTAssertEqual(Equipment.machine.setupLabel, "Pin-stack machine")
    }

    func testSearchStillSeesOneMachineWord() {
        XCTAssertEqual(Equipment.plateMachine.searchFamily, .machine)
        XCTAssertEqual(Equipment.fixedMachine.searchFamily, .machine)
        XCTAssertEqual(Equipment.barbell.searchFamily, .barbell)
        XCTAssertFalse(Equipment.filterCases.contains(.plateMachine))
        XCTAssertFalse(Equipment.filterCases.contains(.fixedMachine))
        XCTAssertEqual(Equipment.filterCases.count, Equipment.allCases.count - 2)
        let entry = SearchEntry(id: UUID(), name: "Leg Press", variant: "", aliases: [], primary: [.quads], secondary: [], equipment: .plateMachine)
        XCTAssertEqual(Search.run([entry], query: "", equipment: [.machine]).count, 1)
    }

    func testPickerKeepsTheCurrentChoice() {
        XCTAssertEqual(Equipment.setupChoices(including: .barbell), [.barbell, .plateMachine, .machine, .fixedMachine, .dumbbell, .cable, .bodyweight])
        XCTAssertEqual(Equipment.setupChoices(including: .kettlebell).last, .kettlebell)
        XCTAssertEqual(Set(Equipment.creationChoices), Set(Equipment.allCases))
    }

    func testPlateMachineStartsAtItsCarriage() {
        XCTAssertEqual(BarWeight.startingWeight(equipment: .plateMachine, unit: .lb), 0)
        XCTAssertEqual(BarWeight.startingWeight(equipment: .plateMachine, unit: .lb, chosen: 45, chosenUnit: .lb), 45)
        XCTAssertEqual(BarWeight.resolved(equipment: .plateMachine, unit: .lb, settingsBar: 35), 0, "Settings' bar is for barbells")
        XCTAssertEqual(BarWeight.startingWeight(equipment: .fixedMachine, unit: .lb, chosen: 45, chosenUnit: .lb), 0)
        XCTAssertEqual(BarWeight.floor(20, bar: 45, usesPlates: Equipment.plateMachine.loadsPlates), 45)
        XCTAssertEqual(BarWeight.carriageOptions(unit: .lb).first, 0)
        XCTAssertEqual(BarWeight.carriageOptions(unit: .kg, including: 12.5), [0, 5, 10, 12.5, 15, 20, 25, 30])
    }

    // MARK: Library defaults

    func testLibraryMachinesGetSensibleDefaults() {
        func kind(_ id: String) -> Equipment {
            let e = ExerciseLibrary.bundled.exercise(id)!
            return MachineDefaults.suggested(equipment: e.equipment, id: e.id, name: e.name, variant: e.variant)
        }
        XCTAssertEqual(kind("leg-press"), .plateMachine)
        XCTAssertEqual(kind("hack-squat"), .plateMachine)
        XCTAssertEqual(kind("pendulum-squat"), .plateMachine)
        XCTAssertEqual(kind("leverage-chest-press"), .plateMachine)
        XCTAssertEqual(kind("plate-loaded-incline-chest-press"), .plateMachine)
        XCTAssertEqual(kind("leg-curl"), .machine)
        XCTAssertEqual(kind("leg-extension"), .machine)
        XCTAssertEqual(kind("pec-deck"), .machine)
        XCTAssertEqual(kind("running-treadmill"), .machine)
        XCTAssertEqual(kind("bench-press"), .barbell)
        XCTAssertEqual(kind("seated-cable-row"), .cable)
    }

    func testSeedIsStillEquipmentVocabularyOnly() throws {
        // The seed never says plate_machine or fixed_machine; those are per-exercise choices.
        let words = Set(ExerciseLibrary.bundled.exercises.map(\.equipment))
        XCTAssertFalse(words.contains(.plateMachine))
        XCTAssertFalse(words.contains(.fixedMachine))
    }

    // MARK: Migration (rows saved before this change)

    func testOldRowsKeepTheirEquipment() {
        // A row saved before: only the stored word, no choice.
        for old in ["barbell", "machine", "cable", "dumbbell", "bodyweight", "sled", "smith_machine"] {
            XCTAssertEqual(EquipmentSetup.effective(stored: old, chosen: nil).rawValue, old)
        }
        XCTAssertEqual(EquipmentSetup.effective(stored: "machine", chosen: nil), .machine)
        XCTAssertTrue(EquipmentSetup.effective(stored: "machine", chosen: nil).allowsStackPlates, "a logged-by-plates stack stays a stack")
        XCTAssertEqual(EquipmentSetup.effective(stored: "who_knows", chosen: nil), .other)
    }

    func testAChoiceWinsAndSurvivesASeedRefresh() {
        XCTAssertEqual(EquipmentSetup.effective(stored: "machine", chosen: "plate_machine"), .plateMachine)
        // A refresh rewrites only the stored word; the choice is a separate field.
        XCTAssertEqual(EquipmentSetup.effective(stored: "cable", chosen: "plate_machine"), .plateMachine)
        // A garbled choice falls back to the stored word rather than hiding the exercise.
        XCTAssertEqual(EquipmentSetup.effective(stored: "machine", chosen: "nonsense"), .machine)
        // Choosing what the seed already says clears the choice.
        XCTAssertNil(EquipmentSetup.chosenRaw(.machine, stored: "machine"))
        XCTAssertEqual(EquipmentSetup.chosenRaw(.plateMachine, stored: "machine"), "plate_machine")
    }

    func testNewCasesRoundTripThroughCodable() throws {
        let data = try JSONEncoder().encode([Equipment.plateMachine, .fixedMachine])
        XCTAssertEqual(String(data: data, encoding: .utf8), "[\"plate_machine\",\"fixed_machine\"]")
        XCTAssertEqual(try JSONDecoder().decode([Equipment].self, from: data), [.plateMachine, .fixedMachine])
    }

    func testChangingEquipmentResetsWhatNoLongerMeansTheSame() {
        // Pin stack logged as plates → plate-loaded: pin count off, no bar to keep.
        let toPlates = EquipmentSetup.change(from: .machine, to: .plateMachine, logAsPlates: true)
        XCTAssertTrue(toPlates.clearsLogAsPlates)
        // Barbell bar (45) is not a carriage.
        XCTAssertTrue(EquipmentSetup.change(from: .barbell, to: .plateMachine, logAsPlates: false).clearsBar)
        XCTAssertTrue(EquipmentSetup.change(from: .plateMachine, to: .barbell, logAsPlates: false).clearsBar)
        // Stack to stack keeps the pin count.
        XCTAssertEqual(EquipmentSetup.change(from: .cable, to: .machine, logAsPlates: true), EquipmentSetup.Change(clearsBar: false, clearsLogAsPlates: false))
        XCTAssertTrue(EquipmentSetup.change(from: .machine, to: .fixedMachine, logAsPlates: true).clearsLogAsPlates)
        XCTAssertEqual(EquipmentSetup.clampPoints(1), 1)
        XCTAssertEqual(EquipmentSetup.clampPoints(0), 2)
        XCTAssertEqual(EquipmentSetup.clampPoints(3), 2)
    }
}
