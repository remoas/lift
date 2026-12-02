import XCTest
@testable import LiftCore

final class ClipFramingTests: XCTestCase {
    /// The area above the controls on the captured phone frame, in pixels.
    /// Filling it with aspect-fill scaled a 1280×720 clip by about 2.8×.
    private let viewerPixels = (width: 1179.0, height: 1987.0)

    func testViewerFitsTheFullFrameToTheWidth() {
        let frame = ClipFraming.fittedFrame(width: viewerPixels.width, height: viewerPixels.height)
        let widthFitHeight = viewerPixels.width / ClipFraming.clipAspect
        XCTAssertEqual(frame.x, 0, accuracy: 0.001)
        XCTAssertEqual(frame.width, viewerPixels.width, accuracy: 0.001)
        XCTAssertEqual(frame.height, widthFitHeight, accuracy: 0.001)
        XCTAssertEqual(frame.y, (viewerPixels.height - frame.height) / 2, accuracy: 0.001)
        XCTAssertEqual(frame.width / frame.height, ClipFraming.clipAspect, accuracy: 0.0001)
        XCTAssertLessThan(frame.height, viewerPixels.height)
        // Displayed width is under the 1280 px source, so this fit does not upscale.
        XCTAssertLessThan(frame.width, 1280)
    }

    func testViewerDoesNotUseAspectFill() {
        XCTAssertEqual(ClipFraming.videoGravity, .aspectFit)
        XCTAssertNotEqual(ClipFraming.videoGravity, .aspectFill)
    }

    func testShortAreaScalesDownInsteadOfCropping() {
        let frame = ClipFraming.fittedFrame(width: 2000, height: 100)
        XCTAssertLessThan(frame.width, 2000)
        XCTAssertEqual(frame.height, 100, accuracy: 0.001)
        XCTAssertEqual(frame.width / frame.height, ClipFraming.clipAspect, accuracy: 0.0001)
        XCTAssertGreaterThan(frame.x, 0)
        XCTAssertEqual(frame.y, 0, accuracy: 0.001)
    }

    func testFramingDoesNotDependOnWhichClip() {
        let grok = ClipFraming.fittedFrame(width: 393, height: 700)
        let cc0 = ClipFraming.fittedFrame(width: 393, height: 700)
        XCTAssertEqual(grok, cc0)
        XCTAssertEqual(ClipFraming.heroPoster(stem: "bench-press"), "posters/bench-press-end.jpg")
        XCTAssertEqual(ClipFraming.heroPoster(stem: "barbell-squat"), "posters/barbell-squat-end.jpg")
        XCTAssertFalse(ClipFraming.heroPoster(stem: "bench-press").contains("frames43"))
        XCTAssertFalse(ClipFraming.heroPoster(stem: "barbell-squat").contains("frames43"))
    }

    func testHeroKeepsFourByThreeAndFitsTheSixteenByNineStill() {
        XCTAssertEqual(ClipFraming.heroOuterAspect, 4.0 / 3.0, accuracy: 0.0001)
        let outerW = 393.0
        let outerH = outerW / ClipFraming.heroOuterAspect
        let image = ClipFraming.fittedFrame(width: outerW, height: outerH)
        XCTAssertEqual(image.width, outerW, accuracy: 0.001)
        XCTAssertLessThan(image.height, outerH)
        XCTAssertEqual(image.y, (outerH - image.height) / 2, accuracy: 0.001)
        XCTAssertEqual(image.width / image.height, ClipFraming.clipAspect, accuracy: 0.0001)
        XCTAssertGreaterThan(image.y, 0)
    }
}

final class ClipPlaybackTests: XCTestCase {
    func testViewerOpensAtOneX() {
        let playback = ClipPlayback()
        XCTAssertFalse(playback.halfSpeed)
        XCTAssertEqual(playback.rate, ClipPlayback.normalRate)
        XCTAssertEqual(playback.rate, 1)
    }

    func testHalfSpeedAppliesOnlyWhileSelected() {
        var playback = ClipPlayback()
        playback.toggleHalfSpeed()
        XCTAssertTrue(playback.halfSpeed)
        XCTAssertEqual(playback.rate, 0.5)
        playback.toggleHalfSpeed()
        XCTAssertFalse(playback.halfSpeed)
        XCTAssertEqual(playback.rate, 1)
    }

    func testClosingResetsToOneX() {
        var first = ClipPlayback()
        first.toggleHalfSpeed()
        XCTAssertEqual(first.rate, 0.5)
        first.reset()
        XCTAssertEqual(first.rate, 1)
        XCTAssertFalse(first.halfSpeed)
        // The next time the viewer opens it is a new value, also 1×.
        let second = ClipPlayback()
        XCTAssertEqual(second.rate, 1)
        XCTAssertFalse(second.halfSpeed)
    }
}
