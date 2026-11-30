import XCTest

/// Review capture only (scripts/build8-qa-screenshots.sh): starts the DEBUG demo
/// Activity, goes Home and long-presses the real Dynamic Island so it expands.
/// The script takes the screenshot with simctl while this test holds.
final class IslandCapture: XCTestCase {
    func testExpandIsland() throws {
        guard ProcessInfo.processInfo.environment["LIFT_ISLAND"] == "1" else {
            throw XCTSkip("Review capture only (TEST_RUNNER_LIFT_ISLAND=1)")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-LiftLiveActivityDemo"]
        app.launch()
        sleep(4)
        XCUIDevice.shared.press(.home)
        sleep(2)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // The Island sits centred at the top (iPhone 16 Pro: about 30 pt down).
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            .withOffset(CGVector(dx: 0, dy: 30))
            .press(forDuration: 1.2)
        sleep(12)
    }
}
