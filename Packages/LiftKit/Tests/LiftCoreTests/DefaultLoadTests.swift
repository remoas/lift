import XCTest
@testable import LiftCore

/// First-time load. Loaded work never opens on Bodyweight. Pull-ups, push-ups,
/// dips and planks still do.
final class DefaultLoadTests: XCTestCase {
    func testSeatedBicepsOpensReadyToType() throws {
        let e = try XCTUnwrap(ExerciseLibrary.bundled.exercise("seated-biceps"))
        XCTAssertEqual(e.equipment, .other)
        XCTAssertEqual(DefaultLoad.kind(equipment: e.equipment, id: e.id, name: e.name, variant: e.variant), .loaded)
        XCTAssertEqual(DefaultLoad.opening(equipment: e.equipment, id: e.id, name: e.name, variant: e.variant, unit: .lb), .weight(0))
        // Even the old bodyweight tag would not open on Bodyweight: the name is a biceps lift.
        XCTAssertEqual(DefaultLoad.kind(equipment: .bodyweight, id: "seated-biceps", name: "Seated Biceps", variant: "seated"), .loaded)
        XCTAssertEqual(DefaultLoad.opening(equipment: .bodyweight, id: "seated-biceps", name: "Seated Biceps", variant: "seated", unit: .lb), .weight(0))
    }

    func testLoadedEquipmentNeverOpensOnBodyweight() {
        let loaded: [Equipment] = [.barbell, .dumbbell, .machine, .cable, .kettlebell, .ezBar, .trapBar, .smithMachine, .plate, .medicineBall, .sled]
        for eq in loaded {
            XCTAssertEqual(DefaultLoad.kind(equipment: eq, name: "Curl"), .loaded, eq.rawValue)
        }
        XCTAssertEqual(DefaultLoad.opening(equipment: .barbell, id: "barbell-curl", name: "Barbell Curl", unit: .lb), .weight(45))
        XCTAssertEqual(DefaultLoad.opening(equipment: .barbell, name: "Squat", unit: .kg), .weight(20))
        XCTAssertEqual(DefaultLoad.opening(equipment: .ezBar, name: "EZ-Bar Curl", unit: .lb), .weight(25))
        XCTAssertEqual(DefaultLoad.opening(equipment: .dumbbell, id: "dumbbell-bicep-curl", name: "Dumbbell Bicep Curl", unit: .lb), .weight(0))
        XCTAssertEqual(DefaultLoad.opening(equipment: .cable, name: "Cable Curl", unit: .lb), .weight(0))
        XCTAssertEqual(DefaultLoad.opening(equipment: .machine, name: "Machine Bicep Curl", unit: .lb), .weight(0))
    }

    func testUnspecifiedEquipmentIsWeightedUnlessTheNameSaysBodyweight() {
        // Custom exercise, equipment left as Other (or an unrecognised string, which reads as Other).
        XCTAssertEqual(DefaultLoad.opening(equipment: .other, name: "Seated Biceps", unit: .lb), .weight(0))
        XCTAssertEqual(DefaultLoad.opening(equipment: .other, name: "Desk Thing", unit: .lb), .weight(0))
        XCTAssertEqual(DefaultLoad.kind(equipment: .other, name: "Pull-Up"), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .other, name: "Push-Up"), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .other, name: "Diamond Pushups"), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .other, name: "Ring Dips"), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .other, name: "Plank"), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .other, name: "Bodyweight Squat"), .bodyweight)
        XCTAssertEqual(DefaultLoad.opening(equipment: .other, name: "Pistol Squat", unit: .lb), .weight(0))
    }

    func testGenuineBodyweightAndBandsStayBodyweight() {
        XCTAssertEqual(DefaultLoad.kind(equipment: .bodyweight, id: "pullups", name: "Pull-Up"), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .bodyweight, id: "pushups", name: "Pushups"), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .bodyweight, id: "dips", name: "Dips"), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .bodyweight, id: "plank", name: "Plank"), .bodyweight)
        XCTAssertEqual(DefaultLoad.opening(equipment: .bodyweight, name: "Pull-Up", unit: .lb), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .bodyweight, id: "weighted-pull-ups", name: "Weighted Pull-Up", variant: "weighted"), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .bodyweight, id: "nordic-hamstring-curl", name: "Nordic Hamstring Curl"), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .band, id: "band-bicep-curl", name: "Band Bicep Curl"), .bodyweight)
        XCTAssertEqual(DefaultLoad.kind(equipment: .band, id: "band-assisted-pull-up", name: "Band Assisted Pull-Up", variant: "assisted"), .assisted)
        XCTAssertEqual(DefaultLoad.opening(equipment: .machine, id: "assisted-dip", name: "Assisted Dip", variant: "assisted", unit: .lb), .assisted)
    }

    func testLibraryCorrections() throws {
        let lib = ExerciseLibrary.bundled
        XCTAssertGreaterThanOrEqual(lib.version, 13)
        let nowBodyweight = [
            "dips-chest-version", "exercise-ball-crunch", "inverted-row-with-straps",
            "kipping-muscle-up", "push-ups-with-feet-on-an-exercise-ball", "ring-dips",
            "stability-ball-crunch", "table-inverted-row", "wall-handstand-hold",
        ]
        for id in nowBodyweight {
            let e = try XCTUnwrap(lib.exercise(id))
            XCTAssertEqual(e.equipment, .bodyweight, id)
            XCTAssertEqual(DefaultLoad.kind(equipment: e.equipment, id: e.id, name: e.name, variant: e.variant), .bodyweight, id)
        }
        let loadedGear: Set<Equipment> = [.barbell, .dumbbell, .machine, .cable, .kettlebell, .ezBar, .trapBar, .smithMachine, .plate, .medicineBall, .sled]
        for e in lib.exercises where loadedGear.contains(e.equipment) {
            let kind = DefaultLoad.kind(equipment: e.equipment, id: e.id, name: e.name, variant: e.variant)
            XCTAssertNotEqual(kind, .bodyweight, e.id)
        }
        for e in lib.exercises {
            let text = "\(e.id) \(e.name)".lowercased()
            guard text.contains("bicep"), e.equipment != .band else { continue }
            let kind = DefaultLoad.kind(equipment: e.equipment, id: e.id, name: e.name, variant: e.variant)
            if text.contains("pull") || text.contains("chin") || text.contains("stretch") { continue }
            XCTAssertEqual(kind, .loaded, e.id)
        }
    }
}
