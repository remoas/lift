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

    private func button(_ app: XCUIApplication, containing s: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", s)).firstMatch
    }

    /// AC 124 / 125: the Food tab shows protein, meals and the "Say what you ate"
    /// pill (voice forced on, as on iOS 26), with Type a meal as a small link.
    func testFoodTabShowsProteinAndMic() {
        let app = launch("fl-01-food")
        XCTAssertTrue(app.buttons["Log a meal by voice"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Meals today"].exists)
        XCTAssertTrue(text(app, containing: "Protein today").exists)
        XCTAssertTrue(app.buttons["Type a meal"].exists)
        XCTAssertTrue(app.tabBars.buttons["Food"].isSelected)
        XCTAssertFalse(app.buttons["Add exercise"].exists)
    }

    /// AC 124: Log / Food / History; Log shows no protein, meals or mic.
    func testLogHasNoFood() {
        let app = launch("fl-16-log")
        let tabs = app.tabBars.buttons
        XCTAssertTrue(tabs["Food"].waitForExistence(timeout: 10))
        XCTAssertEqual(tabs.element(boundBy: 0).label, "Log")
        XCTAssertEqual(tabs.element(boundBy: 1).label, "Food")
        XCTAssertEqual(tabs.element(boundBy: 2).label, "History")
        XCTAssertFalse(text(app, containing: "Protein today").exists)
        XCTAssertFalse(app.staticTexts["Meals today"].exists)
        XCTAssertFalse(app.buttons["Log a meal by voice"].exists)
        XCTAssertFalse(app.buttons["Type a meal"].exists)
        tabs["Food"].tap()
        XCTAssertTrue(text(app, containing: "Protein today").waitForExistence(timeout: 5))
    }

    /// AC 125: without voice there is no mic, only Type a meal.
    func testNoMicKeepsTypeAMeal() {
        let app = launch("fl-03-food-no-mic")
        XCTAssertTrue(app.buttons["Type a meal"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Log a meal by voice"].exists)
    }

    /// AC 132 / 131: the manual form adds a meal, the toast offers Undo, Undo removes it.
    func testTypeAMealSaveAndUndo() {
        let app = launch("fl-03-food-no-mic")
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
        // The Undo toast lives 5 s and each query costs ~1 s on the CI runner (the 19:28
        // run spent the whole window on "Meal saved" + the row + a keyboard wait), so
        // tap Undo as soon as the toast exists and only then look at the list.
        // (No `hittable` predicate: XCTest on the CI runtime rejects that key path.)
        XCTAssertTrue(app.staticTexts["Meal saved"].waitForExistence(timeout: 5))
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 2), "the Meal saved toast's Undo")
        undo.tap()
        XCTAssertTrue(button(app, containing: "Oat bar").waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.alerts.count, 0)
    }

    /// AC 129 / 131: the parsed meal says "About …", shows the USDA source, and saves with Undo.
    func testParsedMealSaves() {
        let app = launch("fl-08-parsed")
        XCTAssertTrue(text(app, containing: "About ").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Source: USDA FoodData Central"].exists)
        XCTAssertTrue(app.staticTexts["Estimates, based on what you said."].exists)
        app.buttons["Save meal"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Meal saved"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Undo"].firstMatch.exists)
    }

    /// AC 128: chips answer the follow-up and go straight to the meal (no Continue).
    func testFollowUpChipGoesToMeal() {
        let app = launch("fl-07-follow-up")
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


    /// AC 131 / Decision 3–4: Settings has a Food group, both toggles off by default.
    func testSettingsShowsFoodGroup() {
        let app = launch("fl-14-settings")
        let protein = app.switches["Protein goal"]
        XCTAssertTrue(protein.waitForExistence(timeout: 10))
        XCTAssertEqual(protein.value as? String, "0")
        let health = app.switches["Save meals to Apple Health"]
        XCTAssertTrue(health.exists)
        XCTAssertEqual(health.value as? String, "0")
    }

    /// AC 133: a miss shows the transcript and “Not in the food table”, with a type path.
    func testNoMatchShowsTypePath() {
        let app = launch("fl-13-no-match")
        XCTAssertTrue(text(app, containing: "Not in the food table").waitForExistence(timeout: 10))
        XCTAssertTrue(text(app, containing: "zzqx florp").exists)
        XCTAssertTrue(app.textFields["Food name"].exists)
        XCTAssertTrue(app.buttons["Add meal"].exists)
        XCTAssertFalse(app.buttons["Stop"].exists)
    }
}
