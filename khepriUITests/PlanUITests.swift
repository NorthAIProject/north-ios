import XCTest

/// Plan against a local server with a seeded plan whose first session was
/// missed this week (scripts/seed-training-uitest.sh → TEST_RUNNER_TRAINING_*,
/// run with SEED_MISSED=1).
final class PlanUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The missed session moves to a free day of this week, Training agrees,
    /// the plan keeps its own days, and Undo puts it back.
    @MainActor
    func testAMissedSessionMovesAndComesBack() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["TRAINING_MISSED"] == "1", let email = env["TRAINING_EMAIL"], let password = env["TRAINING_PASSWORD"] else {
            throw XCTSkip("seed with SEED_MISSED=1 scripts/seed-training-uitest.sh")
        }
        let token = try Server.logIn(email: email, password: password)
        let app = launchSignedIn(email: email, password: password)

        openPlan(app, "Week")
        XCTAssertTrue(app.buttons["rebalance-week"].waitForExistence(timeout: 20), "nothing offers to fix a missed week")
        attach(app, "01-week-missed")
        tap(app.buttons["Move"].firstMatch)
        tap(app.buttons["Sunday"].firstMatch)
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 20), "the move was not made")
        XCTAssertTrue(app.buttons["rebalance-week"].waitForNonExistence(timeout: 10))
        attach(app, "02-week-moved")
        let sessions = try Server.get("/api/v1/training/week", token: token)["sessions"] as? [[String: Any]] ?? []
        XCTAssertEqual(sessions.first { $0["state"] as? String == "moved" }?["movedTo"] as? String, "Sunday")

        openPlan(app, "Training")
        XCTAssertTrue(app.buttons["training-sunday"].waitForExistence(timeout: 20), "Training does not show the move")
        attach(app, "03-training")

        openPlan(app, "Week")
        tap(app.buttons["Undo"].firstMatch)
        XCTAssertTrue(app.buttons["rebalance-week"].waitForExistence(timeout: 20), "Undo did not put it back")
    }
    /// Rebalance with Coach asks in words, the coach proposes a move, and
    /// nothing changes until Apply. Needs scripts/stub-meal-ai.py behind the
    /// server, since the fake model never proposes anything: pass
    /// TEST_RUNNER_MEAL_SCAN=1 once it is up.
    @MainActor
    func testTheCoachProposesAMoveAndApplyMakesIt() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["MEAL_SCAN"] != nil, env["TRAINING_MISSED"] == "1",
              let email = env["TRAINING_EMAIL"], let password = env["TRAINING_PASSWORD"] else {
            throw XCTSkip("seed with SEED_MISSED=1, run the server against scripts/stub-meal-ai.py")
        }
        let token = try Server.logIn(email: email, password: password)
        func states() throws -> [String] {
            let sessions = try Server.get("/api/v1/training/week", token: token)["sessions"] as? [[String: Any]] ?? []
            return sessions.compactMap { $0["state"] as? String }
        }
        let app = launchSignedIn(email: email, password: password)
        openPlan(app, "Week")
        tap(app.buttons["rebalance-week"])
        let composer = app.textFields["composer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 20))
        XCTAssertTrue((composer.value as? String ?? "").contains("Lower body"))
        tap(app.buttons["Send"])

        let apply = app.buttons["Apply change"]
        XCTAssertTrue(apply.waitForExistence(timeout: 30), "no move card")
        XCTAssertFalse(try states().contains("moved"), "moved without asking")
        attach(app, "04-move-card")
        tap(apply)
        XCTAssertTrue(apply.waitForNonExistence(timeout: 30))
        expectation(for: NSPredicate { _, _ in (try? states().contains("moved")) == true }, evaluatedWith: nil)
        waitForExpectations(timeout: 20)

        openPlanAfterThread(app)
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 20), "the week does not show the move")
        XCTAssertFalse(app.buttons["rebalance-week"].exists)
        tap(app.buttons["Undo"].firstMatch)
        XCTAssertTrue(app.buttons["rebalance-week"].waitForExistence(timeout: 20))
    }

    /// A thread hides the tab bar: back to the list first.
    @MainActor
    private func openPlanAfterThread(_ app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        openPlan(app, "Week")
    }
}
