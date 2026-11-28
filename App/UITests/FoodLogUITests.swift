import XCTest

/// Food log smoke tests over DEBUG fixtures (in-memory store, USDA-derived numbers).
final class FoodLogUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ frame: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LiftFixture", frame]
        app.launch()
        return app
    }

    private func text(_ app: XCUIApplication, containing s: String) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", s)).firstMatch
    }

    /// AC 124 / 125: protein line and the mic on the Log (voice forced on, as on iOS 26).
    func testLogShowsProteinAndMic() {
        let app = launch("fl-01-today")
        XCTAssertTrue(app.buttons["Log a meal by voice"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Meals today"].exists)
        XCTAssertTrue(text(app, containing: "about").exists)
        XCTAssertTrue(app.buttons["Type a meal"].exists)
        XCTAssertTrue(app.buttons["Add exercise"].exists)
    }

    /// AC 125: without voice there is no mic, only Type a meal.
    func testNoMicKeepsTypeAMeal() {
        let app = launch("fl-01c-today-no-mic")
        XCTAssertTrue(app.buttons["Type a meal"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Log a meal by voice"].exists)
    }

    /// AC 132 / 131: the manual form adds a meal, the toast offers Undo, Undo removes it.
    func testTypeAMealSaveAndUndo() {
        let app = launch("fl-01c-today-no-mic")
        let type = app.buttons["Type a meal"]
        XCTAssertTrue(type.waitForExistence(timeout: 10))
        type.tap()
        let name = app.textFields["Food name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Oat bar")
        let optional = app.textFields.matching(identifier: "Optional")
        optional.element(boundBy: 0).tap()
        optional.element(boundBy: 0).typeText("200")
        optional.element(boundBy: 1).tap()
        optional.element(boundBy: 1).typeText("10")
        app.buttons["Add meal"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Meal saved"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Oat bar"].waitForExistence(timeout: 5))
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Oat bar"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.alerts.count, 0)
    }

    /// AC 129 / 131: the parsed meal says "About …", shows the USDA source, and saves with Undo.
    func testParsedMealSaves() {
        let app = launch("fl-03-parsed")
        XCTAssertTrue(text(app, containing: "About ").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Source: USDA FoodData Central"].exists)
        XCTAssertTrue(app.staticTexts["Estimates, based on what you said."].exists)
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Meal saved"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Undo"].firstMatch.exists)
    }

    /// AC 128: chips answer the follow-up and go straight to the meal (no Continue).
    func testFollowUpChipGoesToMeal() {
        let app = launch("fl-04-follow-up")
        XCTAssertTrue(text(app, containing: "How big").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Not sure"].exists)
        XCTAssertFalse(app.buttons["Continue"].exists)
        app.buttons["Not sure"].firstMatch.tap()
        // At most two questions, then This meal.
        if text(app, containing: "How big").waitForExistence(timeout: 2) || text(app, containing: "cooked with oil").exists {
            app.buttons["Not sure"].firstMatch.tap()
        }
        XCTAssertTrue(app.staticTexts["This meal"].waitForExistence(timeout: 5))
    }
}
