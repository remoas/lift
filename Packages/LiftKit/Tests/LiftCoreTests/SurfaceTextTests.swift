import XCTest
@testable import LiftCore

/// Spec v2 AC 157: the Lock Screen Ready line is "{load} · Beat {target}".
final class SurfaceTextTests: XCTestCase {
    func testLoadOnly() {
        XCTAssertEqual(LoadText.loadOnly(weight: 185, unit: .lb, kind: .loaded), "185 lb")
        XCTAssertEqual(LoadText.loadOnly(weight: 0, unit: .lb, kind: .bodyweight), "Bodyweight")
        XCTAssertEqual(LoadText.loadOnly(weight: 25, unit: .lb, kind: .bodyweight), "BW + 25 lb")
        XCTAssertEqual(LoadText.loadOnly(weight: 40, unit: .kg, kind: .assisted), "BW − 40 kg")
    }

    func testReadyLine() {
        let beat = LoadText.beat(weight: 0, unit: .lb, reps: 13, kind: .bodyweight)
        XCTAssertEqual(RestActivityText.ready(weight: 0, unit: .lb, kind: .bodyweight, beat: beat), "Bodyweight · Beat 13 reps")
        XCTAssertEqual(RestActivityText.ready(weight: 185, unit: .lb, kind: .loaded, beat: nil), "185 lb")
    }

    func testSurfaceThumbNames() {
        XCTAssertEqual(SurfaceMedia.thumbName(mediaRef: "still:ab-wheel-rollout"), "still-ab-wheel-rollout")
        XCTAssertNil(SurfaceMedia.thumbName(mediaRef: "video:../x"))
        XCTAssertNil(SurfaceMedia.thumbName(mediaRef: nil))
        XCTAssertEqual(SurfaceMedia.regionSymbol("Back"), "figure.rower")
        XCTAssertEqual(SurfaceMedia.regionSymbol(nil), "figure.flexibility")
    }
}
