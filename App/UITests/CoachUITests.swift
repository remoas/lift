import XCTest

/// Coach prototype. CI simulators can't run Apple's on-device model, so the
/// real gate hides the tab there; the other frames use the DEBUG mock.
final class CoachUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ frame: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LiftFixture", frame]
        app.launch()
        return app
    }

    /// No model, no Coach: the tab is absent, with no error or placeholder.
    func testCoachTabIsHiddenWithoutTheOnDeviceModel() {
        let app = launch("co-00-hidden")
        XCTAssertTrue(app.tabBars.buttons["History"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.tabBars.buttons["Coach"].exists)
        XCTAssertEqual(app.alerts.count, 0)
    }

    /// A pain question gets the fixed doctor or physio reply, not a model answer.
    func testPainQuestionIsReferredToAProfessional() {
        let app = launch("co-01-empty")
        let input = app.descendants(matching: .any).matching(identifier: "coach.input").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("My knee hurts when I squat")
        app.buttons["coach.send"].tap()
        let referral = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "doctor or a physiotherapist")).firstMatch
        XCTAssertTrue(referral.waitForExistence(timeout: 5))
    }

    /// Suggestions come from the log and answer from it (mocked replies, real tool text).
    func testSuggestionAnswersFromTheLog() {
        let app = launch("co-01-empty")
        let suggestion = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", "How's my")).firstMatch
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10))
        suggestion.tap()
        let answer = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "session")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
    }
}
