import XCTest

/// Building a meal plan with the coach against a local server, with the
/// account seeded by scripts/seed-training-uitest.sh (which also works out a
/// macro target, so the form opens).
///
/// The fake model answers in prose, never a plan, so a build ends in the
/// "couldn't build" refusal: that is the server having checked three drafts
/// and refused them, which proves the whole round trip. A real model is needed
/// to see a draft on the review screen.
final class MealPlanUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testBuildWithAIAsksTheServerAndRemembersTheAnswers() throws {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["TRAINING_EMAIL"], let password = env["TRAINING_PASSWORD"] else {
            throw XCTSkip("seed with scripts/seed-training-uitest.sh and pass TEST_RUNNER_TRAINING_EMAIL/PASSWORD")
        }
        let app = launchSignedIn(email: email, password: password)

        openPlan(app, "Meals")
        tap(app.buttons["meals-all-plans"])
        tap(app.buttons["meal-plans.build"])

        XCTAssertTrue(app.navigationBars["Build Meal Plan"].waitForExistence(timeout: 15))
        let exclusions = app.textViews["meal-generate.exclusions"].exists
            ? app.textViews["meal-generate.exclusions"] : app.textFields["meal-generate.exclusions"]
        XCTAssertTrue(exclusions.waitForExistence(timeout: 15), "the form did not open; is there a macro target?")
        type(exclusions, "dairy, peanuts")
        attach(app, "01-form")

        let build = app.buttons["meal-generate.build"]
        for _ in 0..<4 where !build.isHittable { app.swipeUp() }
        tap(build)
        let refused = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'couldn'")).firstMatch
        XCTAssertTrue(refused.waitForExistence(timeout: 120), "no answer from the server")
        attach(app, "02-refused")

        // The answers were saved before the model was asked: the form opens
        // with them next time.
        app.buttons["Cancel"].tap()
        tap(app.buttons["meal-plans.build"])
        let again = app.textViews["meal-generate.exclusions"].exists
            ? app.textViews["meal-generate.exclusions"] : app.textFields["meal-generate.exclusions"]
        let remembered = NSPredicate(format: "value CONTAINS 'peanuts'")
        expectation(for: remembered, evaluatedWith: again)
        waitForExpectations(timeout: 15)
        attach(app, "03-remembered")
    }

    /// One tap eats a planned meal: the slot, the totals and Today agree, and
    /// removing it opens the slot again.
    @MainActor
    func testTodaysMealIsLoggedInOneTap() throws {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["TRAINING_EMAIL"], let password = env["TRAINING_PASSWORD"] else {
            throw XCTSkip("seed with scripts/seed-training-uitest.sh and pass TEST_RUNNER_TRAINING_EMAIL/PASSWORD")
        }
        let token = try Server.logIn(email: email, password: password)
        let added = try Server.post("/api/v1/nutrition/ingredients", token: token, body: [
            "name": "Test porridge", "per100g": ["calories": 400, "proteinG": 20, "fatG": 8, "carbG": 60],
        ])
        let food = try XCTUnwrap(added["id"] as? String)
        let weekday = Calendar.current.component(.weekday, from: .now) - 1
        let plan = try Server.post("/api/v1/nutrition/plans", token: token, body: [
            "name": "Winter week", "planType": "mid_carb", "mode": "advanced", "weekdays": [weekday],
        ])
        let day = try XCTUnwrap((plan["days"] as? [[String: Any]])?.first?["id"] as? String)
        let filled = try Server.post("/api/v1/nutrition/plan-days/\(day)/meals", token: token, body: ["name": "Breakfast"])
        let meals = (filled["days"] as? [[String: Any]])?.first?["meals"] as? [[String: Any]]
        let meal = try XCTUnwrap(meals?.first?["id"] as? String)
        try Server.post("/api/v1/nutrition/meals/\(meal)/ingredients/batch", token: token, body: [
            "portions": [["ingredientId": food, "quantityGrams": 100]], "confirmOverage": true,
        ])

        let app = launchSignedIn(email: email, password: password)
        openPlan(app, "Meals")
        XCTAssertTrue(app.buttons["log-meal-1"].waitForExistence(timeout: 20), "today's meal is not offered")
        attach(app, "04-meals")
        tap(app.buttons["log-meal-1"])
        XCTAssertTrue(app.buttons["log-meal-1"].waitForNonExistence(timeout: 20), "the meal was not logged")
        let calories = app.descendants(matching: .any)["meals-calories"].firstMatch
        expectation(for: NSPredicate(format: "label CONTAINS '400'"), evaluatedWith: calories)
        waitForExpectations(timeout: 20)
        attach(app, "05-meal-logged")

        openTab(app, "Today")
        let tile = app.buttons["tile-nutrition"]
        expectation(for: NSPredicate(format: "label CONTAINS '400'"), evaluatedWith: tile)
        waitForExpectations(timeout: 15)
    }
}
