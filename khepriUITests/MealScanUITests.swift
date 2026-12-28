import XCTest

/// Scanning a plate from Nutrition and from the coach's chat, against a local
/// server whose model is scripts/stub-meal-ai.py. That script says how to run
/// both; pass TEST_RUNNER_MEAL_SCAN=1 once they are up. The photo itself comes
/// from the simulator's library, and the stub reads any photo as the same bowl.
final class MealScanUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ProcessInfo.processInfo.environment["MEAL_SCAN"] != nil else {
            throw XCTSkip("run the server against scripts/stub-meal-ai.py and pass TEST_RUNNER_MEAL_SCAN=1")
        }
    }

    /// Halving the salmon takes its share off the plate, and what is added is
    /// what the screen said.
    @MainActor
    func testScanFromNutritionWithACorrectedWeight() throws {
        let (app, token) = try signedIn()
        openTab(app, "More")
        let nutrition = app.buttons["Nutrition"]
        for _ in 0..<6 where !nutrition.isHittable { app.swipeUp() }
        tap(nutrition)
        tap(app.buttons["nutrition-scan-meal"])
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Sends the photo to'")).firstMatch
            .waitForExistence(timeout: 15), "the provider is not named before a photo is sent")
        tap(app.buttons["meal-scan-photo"])
        tap(app.buttons["Photo Library"])
        // Not the first image: on a fresh simulator that is the icon of the
        // picker's own welcome banner.
        let photo = app.scrollViews.images.matching(NSPredicate(
            format: "identifier == 'PXGGridLayout-Info' OR label BEGINSWITH 'Photo,'"
        )).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 20), "no photo in the library")
        photo.tap()

        let salmon = app.textFields["meal-scan-grams-0"]
        XCTAssertTrue(salmon.waitForExistence(timeout: 30), "no plate")
        attach(app, "01-scan")
        // At its end: the number is on the right, and a tap in the middle puts the
        // cursor before it, where there is nothing to delete.
        salmon.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        salmon.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "70")
        app.buttons["Done"].tap()
        attach(app, "02-corrected")
        XCTAssertEqual(salmon.value as? String, "70")
        tap(app.buttons["meal-scan-add"])
        // The sheet shows the same name, so it has to be gone first.
        XCTAssertTrue(app.buttons["meal-scan-add"].waitForNonExistence(timeout: 15), "the plate was not added")

        XCTAssertTrue(app.staticTexts["Salmon bowl"].waitForExistence(timeout: 15), "the plate is not in the list")
        attach(app, "03-logged")
        // 143.5 for half the salmon, 228.5 for the rice, 72 for the oil.
        XCTAssertEqual(try calories(token), 444, accuracy: 0.5)
    }

    @MainActor
    func testAddingFromTheCoachsCard() throws {
        let (app, token) = try signedIn()
        openTab(app, "Coach")
        tap(app.buttons["new-conversation"])
        type(app.textFields["composer"], "What is on this plate?")
        tap(app.buttons["Send"])

        let add = app.buttons["Add to Today"]
        XCTAssertTrue(add.waitForExistence(timeout: 30), "no meal card")
        XCTAssertFalse(app.staticTexts["Your coach wants to"].exists)
        XCTAssertEqual(try calories(token), 0)
        attach(app, "04-card")
        // Typing past it is how a plate is corrected: a new card takes its place.
        type(app.textFields["composer"], "The plate had more rice")
        tap(app.buttons["Send"])
        XCTAssertTrue(app.staticTexts["The plate had more rice"].waitForExistence(timeout: 10))
        XCTAssertTrue(add.waitForExistence(timeout: 30), "no card for the correction")
        add.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Salmon bowl' AND label CONTAINS '588'")).firstMatch
            .waitForExistence(timeout: 20), "no answer with the numbers")
        attach(app, "05-added")
        XCTAssertEqual(try calories(token), 587.5, accuracy: 0.5)
    }

    @MainActor
    private func signedIn() throws -> (XCUIApplication, String) {
        let email = "meal+\(Int(Date().timeIntervalSince1970))@example.com"
        let password = "Correct-horse-9"
        let token = try Server.signUp(email: email, password: password)
        try Server.post("/api/v1/onboarding", token: token, body: [
            "focusAreas": ["fitness"], "coachingStyle": "direct", "nearTermGoal": "Get stronger"
        ])
        return (launchSignedIn(email: email, password: password), token)
    }

    private func calories(_ token: String) throws -> Double {
        let log = try Server.get("/api/v1/nutrition/log", token: token)
        return try XCTUnwrap((log["totals"] as? [String: Any])?["calories"] as? Double)
    }
}
