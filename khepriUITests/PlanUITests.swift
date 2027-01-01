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
}
