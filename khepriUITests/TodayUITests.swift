import XCTest

/// Today against a local server: the day fits above the tab bar, and a log
/// shows in every place that counts it without a manual refresh.
final class TodayUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTheDayFitsOnOneScreenAndFollowsEachLog() throws {
        let email = "today+\(Int(Date().timeIntervalSince1970))@example.com"
        let password = "Correct-horse-9"
        let token = try Server.signUp(email: email, password: password)
        try Server.post("/api/v1/onboarding", token: token, body: [
            "focusAreas": ["fitness"], "coachingStyle": "direct", "nearTermGoal": "Get stronger",
        ])
        try Server.post("/api/v1/care/habits", token: token, body: ["name": "Stretch", "domain": "health", "daysOfWeek": Array(0...6)])

        let app = launchSignedIn(email: email, password: password)
        openTab(app, "Today")
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 20))
        let tiles = ["tile-nutrition", "tile-water", "tile-sleep", "tile-check-in"].map { app.buttons[$0] }
        for tile in tiles { XCTAssertTrue(tile.waitForExistence(timeout: 20), "missing \(tile)") }
        sleep(3) // the slot above the cards arrives after them and pushes them down
        attach(app, "01-new-account")
        let bar = app.tabBars.firstMatch.frame
        for tile in tiles {
            XCTAssertLessThanOrEqual(tile.frame.maxY, bar.minY, "\(tile.identifier) is under the tab bar")
        }

        // Water: three quick taps, none lost, and the tile agrees with the server.
        for _ in 0..<3 { app.buttons["tile-water-add"].tap() }
        expectation(for: NSPredicate(format: "label CONTAINS '0.75'"), evaluatedWith: app.buttons["tile-water"])
        wait(for: [waterOnServer(token, 750)], timeout: 20)
        waitForExpectations(timeout: 20)

        // A meal from the strip.
        tap(app.buttons["quick-meal"])
        type(app.searchFields.firstMatch, "chicken breast")
        tap(app.buttons.containing(NSPredicate(format: "label BEGINSWITH[c] 'chicken breast'")).firstMatch)
        tap(app.buttons["Log It"])
        expectation(for: NSPredicate(format: "label CONTAINS 'kcal' AND NOT label CONTAINS '—'"), evaluatedWith: app.buttons["tile-nutrition"])
        waitForExpectations(timeout: 20)

        // The check-in from its tile.
        tap(app.buttons["tile-check-in"])
        let save = app.buttons["Check In"]
        for _ in 0..<5 where !(save.exists && save.isHittable) { app.swipeUp() }
        tap(save)
        tap(app.navigationBars.buttons["Done"])
        expectation(for: NSPredicate(format: "label CONTAINS 'Mood'"), evaluatedWith: app.buttons["tile-check-in"])
        waitForExpectations(timeout: 20)
        attach(app, "02-logged")

        // Further down: a habit ticked where it stands.
        let habit = app.buttons["Stretch"]
        for _ in 0..<4 where !(habit.exists && habit.isHittable) { app.swipeUp() }
        tap(habit)
        expectation(for: NSPredicate(format: "value == 'Done'"), evaluatedWith: habit)
        waitForExpectations(timeout: 20)
        attach(app, "03-below")

        // Plan counts the same meal.
        openPlan(app, "Meals")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] 'chicken breast'")).firstMatch.waitForExistence(timeout: 15),
                      "the meal is not in Plan")
    }

    /// Another date shows that date, and offers nothing that only today can log.
    @MainActor
    func testYesterdayAndBackAgain() throws {
        let email = "yesterday+\(Int(Date().timeIntervalSince1970))@example.com"
        let password = "Correct-horse-9"
        let token = try Server.signUp(email: email, password: password)
        try Server.post("/api/v1/onboarding", token: token, body: [
            "focusAreas": ["fitness"], "coachingStyle": "direct", "nearTermGoal": "Get stronger",
        ])
        let app = launchSignedIn(email: email, password: password)
        openTab(app, "Today")
        XCTAssertTrue(app.buttons["quick-water"].waitForExistence(timeout: 20))

        tap(app.buttons["Previous day"])
        XCTAssertTrue(app.buttons["quick-water"].waitForNonExistence(timeout: 20), "yesterday still offers today's logging")
        XCTAssertFalse(app.buttons["tile-water-add"].exists)
        attach(app, "04-yesterday")
        tap(app.buttons["Next day"])
        XCTAssertTrue(app.buttons["quick-water"].waitForExistence(timeout: 20))

        tap(app.buttons["today-settings"])
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), "settings did not open over Today")
    }

    private func waterOnServer(_ token: String, _ ml: Int) -> XCTestExpectation {
        expectation(for: NSPredicate { _, _ in
            let care = try? Server.get("/api/v1/care", token: token)
            return (care?["water"] as? [String: Any])?["totalMl"] as? Int == ml
        }, evaluatedWith: nil)
    }
}
