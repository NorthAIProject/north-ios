import XCTest

/// Captures the App Store screenshots from a seeded local account
/// (scripts/seed-screenshots.sh → TEST_RUNNER_SHOTS_*). Runs only when
/// TEST_RUNNER_SHOTS_DIR names a folder on the host; each screen is written
/// there as a PNG, prefixed with the device name.
///
/// The import shot reads scripts/screenshot-plan.csv through the Files picker,
/// so the simulator needs a copy of it, named winter-plan.csv, under On My
/// iPhone (or iPad). An iPad's status bar shows the app's name: build with
/// APP_DISPLAY_NAME=Rumosol, or the shots say Rumosol Dev.
final class ScreenshotUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCaptureStoreScreens() throws {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["SHOTS_EMAIL"], let password = env["SHOTS_PASSWORD"], let dir = env["SHOTS_DIR"] else {
            throw XCTSkip("seed with scripts/seed-screenshots.sh and pass TEST_RUNNER_SHOTS_EMAIL/PASSWORD/DIR")
        }
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        // US English for the en-US store listing, and demo Apple Health data
        // because the simulator's Health store is empty.
        let app = launchSignedIn(email: email, password: password,
                                 arguments: ["-uitest-demo-health", "-quickCoach.hasHeld", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"])

        func shoot(_ name: String) throws {
            // Let charts, images and the exercise loop settle, and clear the
            // save-password sheet, which can land late over the first screen.
            dismissSavePassword(app, within: 3)
            sleep(1)
            let url = URL(fileURLWithPath: dir).appending(path: "\(device)-\(name).png")
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
            attach(app, name)
        }

        go(app, "Today")
        XCTAssertTrue(app.staticTexts["Streak"].waitForExistence(timeout: 20))
        try shoot("today")

        go(app, "Coach")
        tap(app.staticTexts["Legs after the long run"])
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'warm-up'")).firstMatch.waitForExistence(timeout: 20))
        try shoot("coach")
        // The thread hides the navigation bar; the header has its own Back.
        tap(app.buttons["Back"])

        go(app, "Plan")
        tap(app.segmentedControls.buttons["Training"].firstMatch)
        XCTAssertTrue(app.staticTexts["Lower body"].firstMatch.waitForExistence(timeout: 20))
        try shoot("training")
        tap(labelled(app.buttons, "Lower body"))
        XCTAssertTrue(labelled(app.staticTexts, "Barbell Full Squat").waitForExistence(timeout: 20))
        try shoot("training-day")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        importPlan(app)
        try shoot("import-plan")
        tap(app.navigationBars["Import Plan"].buttons["Cancel"])

        go(app, "Progress")
        XCTAssertTrue(app.staticTexts["Areas"].firstMatch.waitForExistence(timeout: 30))
        let stats = app.descendants(matching: .any)["insights-training-stats"].firstMatch
        for _ in 0..<12 where !(stats.exists && stats.isHittable) { app.swipeUp() }
        tap(stats)
        XCTAssertTrue(app.staticTexts["Plan and Done"].firstMatch.waitForExistence(timeout: 30))
        sleep(2)
        try shoot("training-stats-top")
        // An iPad fits the plan's weeks above the lifts and the muscles; a phone doesn't.
        if device == "ipad" {
            scroll(app, app.staticTexts["Plan and Done"].firstMatch, toTop: 160)
        } else {
            scroll(app, app.staticTexts["Strength"].firstMatch, toTop: 118)
        }
        try shoot("training-stats")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        go(app, "Progress")
        tap(app.buttons["progress-goals"])
        let tenK = labelled(app.buttons, "Run a 10k under an hour")
        XCTAssertTrue(tenK.waitForExistence(timeout: 20))
        try shoot("goals")
        tap(tenK)
        sleep(2)
        try shoot("goal-detail")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        go(app, "More")
        tap(app.buttons["more-friends"])
        XCTAssertTrue(labelled(app.descendants(matching: .any), "7-Day Streak").waitForExistence(timeout: 20))
        try shoot("friends")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        tap(app.buttons["more-crews"])
        tap(labelled(app.buttons, env["SHOTS_CREW"] ?? "Morning runners"))
        // A crew opens on its chat; the board and its invite are under Challenge.
        let challenge = app.buttons.matching(NSPredicate(format: "label == %@", "Challenge"))
        XCTAssertTrue(challenge.firstMatch.waitForExistence(timeout: 20))
        tap(challenge.allElementsBoundByIndex.first(where: \.isHittable) ?? challenge.firstMatch)
        XCTAssertTrue(app.buttons["Invite to the Crew"].waitForExistence(timeout: 20))
        try shoot("crew")
    }

    /// Picks the sample plan in Files and waits for the review it opens.
    @MainActor
    private func importPlan(_ app: XCUIApplication) {
        tap(app.buttons["Training Options"].firstMatch)
        tap(app.buttons["Import Plan"].firstMatch)
        tap(app.buttons["Choose File or Photo"])
        tap(app.buttons["Files"].firstMatch)
        let file = app.cells.matching(NSPredicate(format: "label CONTAINS 'winter-plan'")).firstMatch
        if !file.waitForExistence(timeout: 10) {
            let browse = app.buttons.matching(NSPredicate(format: "label == 'Browse'")).firstMatch
            if browse.exists { browse.tap() }
            let device = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'On My'")).firstMatch
            if device.waitForExistence(timeout: 5) { device.tap() }
        }
        XCTAssertTrue(file.waitForExistence(timeout: 10), app.debugDescription)
        file.tap()
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 2), open.isHittable { open.tap() }
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value == 'Barbell Full Squat'")).firstMatch.waitForExistence(timeout: 20))
    }

    /// Drags the list slowly, without a fling, until the element's top sits
    /// `y` points from the top of the screen or the list ends.
    @MainActor
    private func scroll(_ app: XCUIApplication, _ element: XCUIElement, toTop y: CGFloat) {
        let reach = app.frame.height * 0.4
        for _ in 0..<12 {
            let gap = element.exists ? element.frame.minY - y : reach
            guard abs(gap) > 14 else { return }
            let from = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: gap > 0 ? 0.8 : 0.4))
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(.init(dx: 0, dy: -max(-reach, min(gap, reach)))),
                       withVelocity: .slow, thenHoldForDuration: 0.6)
            sleep(1)
        }
    }

    /// Rows read their title and details as one label, so match on part of it.
    private func labelled(_ query: XCUIElementQuery, _ text: String) -> XCUIElement {
        query.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// iPad's iOS 26 tab bar floats at the top and is not exposed as a tab
    /// bar; its tabs are plain buttons there. The phone uses the shared helper.
    @MainActor
    private func go(_ app: XCUIApplication, _ name: String) {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return openTab(app, name) }
        let deadline = Date.now.addingTimeInterval(30)
        while Date.now < deadline {
            answerSavePassword(app)
            if let tab = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex.first(where: \.isHittable) {
                tab.tap()
                return
            }
            usleep(500_000)
        }
        XCTFail("no tappable \(name) tab")
    }
}
