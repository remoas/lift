import XCTest
@testable import LiftCore

final class ClipPacksTests: XCTestCase {
    func testCoreAndLibraryPartitionAllGrokClips() {
        XCTAssertEqual(ClipPacks.core.count, 25)
        XCTAssertEqual(ClipPacks.library.count, 106)
        XCTAssertTrue(ClipPacks.core.isDisjoint(with: ClipPacks.library))
        XCTAssertEqual(ClipPacks.core.union(ClipPacks.library), LicensedMedia.grok)
    }

    func testTopFiftyGrokStemsAreInTheCorePack() {
        for stem in ["bench-press", "deadlift", "pullups", "incline-dumbbell-press", "goblet-squat"] {
            XCTAssertEqual(ClipPacks.packID(for: stem), ClipPacks.coreID, stem)
        }
        XCTAssertEqual(ClipPacks.packID(for: "zercher-squat"), ClipPacks.libraryID)
        XCTAssertNil(ClipPacks.packID(for: "barbell-squat")) // CC0, bundled
        XCTAssertNil(ClipPacks.packID(for: "not-a-clip"))
    }

    func testAppleHostedFlagDefaultsOff() {
        XCTAssertFalse(MediaPolicy.appleHostedPacks)
    }
}
