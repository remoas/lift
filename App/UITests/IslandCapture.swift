import XCTest

/// Review capture only (scripts/build8-qa-screenshots.sh): starts the DEBUG demo
/// Activity, goes Home, shoots the compact Dynamic Island, long-presses it so it
/// expands and shoots again. Shots are XCUIScreen attachments (simctl io misses
/// the Island's content); the script exports them from the xcresult.
final class IslandCapture: XCTestCase {
    private func shoot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testExpandIsland() throws {
        guard ProcessInfo.processInfo.environment["LIFT_ISLAND"] == "1" else {
            throw XCTSkip("Review capture only (TEST_RUNNER_LIFT_ISLAND=1)")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-LiftLiveActivityDemo"]
        app.launch()
        sleep(4)
        XCUIDevice.shared.press(.home)
        sleep(3)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        shoot("island-compact-home")
        print("ISLAND-TREE-BEGIN\n\(springboard.debugDescription)\nISLAND-TREE-END")
        // Prefer the Activity's own element; fall back to the Island's position.
        let candidates = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier CONTAINS[c] 'activity' OR identifier CONTAINS[c] 'island' OR label CONTAINS[c] 'Lift' AND frame.origin.y < 80"))
        let target: XCUICoordinate
        if candidates.count > 0, candidates.element(boundBy: 0).frame.minY < 80 {
            print("ISLAND-ELEMENT \(candidates.element(boundBy: 0).debugDescription)")
            target = candidates.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        } else {
            target = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 30))
        }
        target.press(forDuration: 1.5)
        shoot("island-expanded-a")
        sleep(1)
        shoot("island-expanded-b")
        sleep(8)
    }
}
