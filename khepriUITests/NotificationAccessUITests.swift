import XCTest

/// Somebody who onboarded elsewhere signs in on an install that was never asked
/// about notifications. Needs a local server, and the app deleted from the
/// simulator first: iOS keeps the answer for as long as the app is installed.
final class NotificationAccessUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testAnOnboardedPersonIsAskedOnceAndSettingsSaysWhenTheyAreOff() throws {
        let email = "notify+\(Int(Date().timeIntervalSince1970))@example.com"
        let password = "Correct-horse-9"
        let token = try Server.signUp(email: email, password: password)
        try Server.post("/api/v1/onboarding", token: token, body: [
            "focusAreas": ["fitness"], "coachingStyle": "direct", "nearTermGoal": "Sleep better",
        ])

        let app = launchSignedIn(email: email, password: password, arguments: ["-uitest-ask-notifications"])
        let headline = app.staticTexts["A nudge before it matters"]
        guard headline.waitForExistence(timeout: 20) else {
            throw XCTSkip("This simulator already answered the prompt; delete the app and run again.")
        }
        attach(app, "01-asked")
        tap(app.buttons["Continue"])
        refuseSystemPrompt(app)
        XCTAssertTrue(headline.waitForNonExistence(timeout: 15), "the question stayed after answering")
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 15))

        app.terminate()
        app.launchArguments = ["-uitest-skip-tour", "-uitest-ask-notifications",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["Add to your day"].waitForExistence(timeout: 30), "the app did not open on Today")
        XCTAssertFalse(headline.exists, "asked again after an answer")
        openTab(app, "More")

        let settings = app.buttons["Settings"].firstMatch
        for _ in 0..<5 where !settings.isHittable { app.swipeUp() }
        tap(settings)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15))
        let row = app.buttons["Notifications"].firstMatch
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        tap(row)
        XCTAssertTrue(app.staticTexts["Notifications are off on this iPhone"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Open Settings"].exists)
        XCTAssertTrue(app.switches["Check-in reminders"].exists, "the settings themselves did not load")
        attach(app, "02-off")
    }
}
