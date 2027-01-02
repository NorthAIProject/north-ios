import XCTest

/// What every flow test needs: signing in, getting past the system's password
/// prompts, finding the real tab, and tapping only once something is ready.
extension XCTestCase {
    /// Launches from a clean install (no session, no saved progress, tour
    /// done) and signs in through the UI.
    @MainActor
    func launchSignedIn(email: String, password: String, arguments: [String] = [],
                        file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        let app = XCUIApplication()
        // Pinned to English: the tests find controls by their English labels,
        // and the simulator may be set to another language.
        app.launchArguments = ["-uitest-reset", "-uitest-skip-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + arguments
        app.launch()
        type(app.textFields["Email address"], email, file: file, line: line)
        type(app.secureTextFields["Password"], password, file: file, line: line)
        app.buttons.matching(NSPredicate(format: "label == 'Sign In'")).element(boundBy: 1).tap()
        // The prompt comes a few seconds after the first screen, and would
        // take the first tap of a test that does not look for it.
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 20)
        dismissSavePassword(app)
        return app
    }

    /// iOS offers to save the password after sign-in, as it would for anyone,
    /// sometimes seconds later. On iOS 26 the prompt is system UI outside the
    /// app's own tree, so both the app and SpringBoard are searched. Answer it
    /// the way a person would.
    @MainActor
    func dismissSavePassword(_ app: XCUIApplication, within seconds: TimeInterval = 10) {
        let deadline = Date.now.addingTimeInterval(seconds)
        while Date.now < deadline {
            if answerSavePassword(app) { return }
            usleep(250_000)
        }
    }

    /// Answers the save-password prompt if it is showing. The waiting helpers
    /// call this on every poll, because the prompt can arrive at any moment
    /// after sign-in.
    @MainActor
    @discardableResult
    func answerSavePassword(_ app: XCUIApplication) -> Bool {
        for owner in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            let notNow = owner.buttons["Not Now"]
            if owner.staticTexts["Save Password?"].exists, notNow.exists, notNow.isHittable {
                notNow.tap()
                return true
            }
        }
        return false
    }

    /// Answers a permission prompt with "Don't Allow": the Health sheet, which
    /// iOS draws inside the app, or an alert, which SpringBoard draws. A
    /// simulator that has answered before shows neither, so the wait is short.
    @MainActor
    func refuseSystemPrompt(_ app: XCUIApplication, within seconds: TimeInterval = 8) {
        // iOS spells it with a curly apostrophe.
        let refuse = NSPredicate(format: "label BEGINSWITH 'Don' AND label ENDSWITH 'Allow'")
        let owners = [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")]
        let deadline = Date.now.addingTimeInterval(seconds)
        while Date.now < deadline {
            for owner in owners {
                let button = owner.buttons.matching(refuse).firstMatch
                if button.exists, button.isHittable {
                    button.tap()
                    dismissRefusalFollowUps(owners)
                    return
                }
            }
            usleep(250_000)
        }
    }

    /// What iOS shows after Health is refused, one after another: an alert
    /// that categories can be turned on later (OK), then, on an iPad without
    /// iCloud Health sync, a sheet saying so (Not Now). Answers each until
    /// nothing more arrives. A tap that lands while one is still animating in
    /// does nothing, so the same button may be tapped again.
    @MainActor
    private func dismissRefusalFollowUps(_ owners: [XCUIApplication], within seconds: TimeInterval = 15) {
        let deadline = Date.now.addingTimeInterval(seconds)
        var quietSince = Date.now
        while Date.now < deadline {
            let followUps = owners.flatMap { [$0.alerts.buttons["OK"], $0.buttons["Not Now"]] }
            if let button = followUps.first(where: \.exists) {
                quietSince = Date.now
                if button.isHittable { button.tap() }
            } else if Date.now.timeIntervalSince(quietSince) > 3 {
                return
            }
            usleep(500_000)
        }
    }

    /// The first time a simulator shows the keyboard, iOS lays a one-time
    /// "slide to type" tip over it, with its own Continue button covering the
    /// app's. Dismiss it wherever it appears.
    @MainActor
    func dismissKeyboardTip(_ app: XCUIApplication) {
        let tip = app.keyboards.buttons["Continue"]
        if tip.exists, tip.isHittable { tip.tap() }
    }

    /// The iOS 26 tab bar exposes each tab more than once to accessibility,
    /// and the first match can be an off-screen copy. Tap the one on screen.
    @MainActor
    func openTab(_ app: XCUIApplication, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date.now.addingTimeInterval(30)
        // One query, cheap even on a busy machine; walking every tab-bar
        // element to ask each whether it is hittable is not.
        let selected = app.tabBars.buttons.matching(NSPredicate(format: "label == %@ AND selected == true", name)).firstMatch
        while Date.now < deadline {
            answerSavePassword(app)
            if selected.exists { return }
            let candidates = app.tabBars.buttons.allElementsBoundByIndex.filter { $0.label == name && $0.isHittable }
            // A tap on a copy, or during a transition, can leave the tab
            // unchanged; only a selected tab counts.
            if candidates.contains(where: \.isSelected) { return }
            candidates.first?.tap()
            usleep(500_000)
        }
        // On a busy machine one pass can outlast the deadline, and its tap still
        // has to be looked at.
        if selected.waitForExistence(timeout: 5) { return }
        attach(app, "no-\(name)-tab")
        XCTFail("no tappable \(name) tab", file: file, line: line)
    }

    /// Opens one of a tab's rows by its identifier, scrolling to it first: a
    /// lazy list has no row below the fold in its tree.
    @MainActor
    func openRow(_ app: XCUIApplication, _ tab: String, _ id: String, file: StaticString = #filePath, line: UInt = #line) {
        openTab(app, tab, file: file, line: line)
        let row = app.buttons[id].firstMatch
        _ = row.waitForExistence(timeout: 5)
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        tap(row, file: file, line: line)
    }

    /// What the coach knows: Memories or Knowledge, over the Coach tab.
    @MainActor
    func openCoachContext(_ app: XCUIApplication, _ page: String, file: StaticString = #filePath, line: UInt = #line) {
        openTab(app, "Coach", file: file, line: line)
        tap(app.buttons["coach-context"], file: file, line: line)
        tap(app.segmentedControls.buttons[page].firstMatch, file: file, line: line)
    }

    /// Plan, on one of its segments.
    @MainActor
    func openPlan(_ app: XCUIApplication, _ segment: String, file: StaticString = #filePath, line: UInt = #line) {
        openTab(app, "Plan", file: file, line: line)
        tap(app.segmentedControls.buttons[segment].firstMatch, file: file, line: line)
    }

    @MainActor
    func type(_ element: XCUIElement, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "missing \(element)", file: file, line: line)
        // A tap during a sheet's or alert's entrance lands but focuses
        // nothing; tap until the field has the keyboard.
        for _ in 0..<10 {
            element.tap()
            if (element.value(forKey: "hasKeyboardFocus") as? Bool) == true { break }
            usleep(300_000)
        }
        element.typeText(text)
    }

    /// Waits out transitions: exists, then hittable, then tap.
    @MainActor
    func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let app = XCUIApplication()
        let deadline = Date.now.addingTimeInterval(20)
        while Date.now < deadline {
            answerSavePassword(app)
            dismissKeyboardTip(app)
            if element.exists, element.isHittable {
                element.tap()
                return
            }
            usleep(250_000)
        }
        XCTFail(element.exists ? "never became tappable: \(element)" : "missing \(element)", file: file, line: line)
    }

    /// Scrolls down until the element can be tapped: a lazy list builds only
    /// what is near the screen.
    @MainActor
    func scroll(_ app: XCUIApplication, to element: XCUIElement, swipes: Int = 8) {
        for _ in 0..<swipes where !(element.exists && element.isHittable) { app.swipeUp() }
    }

    @MainActor
    func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
