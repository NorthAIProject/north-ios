import XCTest

/// A progress check against a local server: measurements saved from More →
/// Progress check reach the history, and Today's figure takes its shape from
/// them.
final class ProgressCheckUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testAMeasuredCheckShapesTodaysFigure() throws {
        let email = "progress+\(Int(Date().timeIntervalSince1970))@example.com"
        let password = "Correct-horse-9"
        let token = try Server.signUp(email: email, password: password)
        try Server.post("/api/v1/onboarding", token: token, body: [
            "focusAreas": ["fitness"], "coachingStyle": "direct", "nearTermGoal": "Get stronger"
        ])
        // The shape is read against height.
        try Server.post("/api/v1/calculator/biometrics", token: token, body: [
            "weightKg": 92, "heightCm": 175, "dateOfBirth": "1990-04-02", "sex": "male"
        ], method: "PUT")

        let app = launchSignedIn(email: email, password: password)
        dismissSavePassword(app)
        scrollToFigure(app)
        sleep(3)
        attach(app, "00-today-modelled")
        attachFigure(app, "00-figure-modelled")

        openRow(app, "Progress", "progress-progress-check")
        XCTAssertTrue(app.navigationBars["Progress check"].waitForExistence(timeout: 10))
        attach(app, "01-progress-empty")
        startCheck(app)
        XCTAssertTrue(app.navigationBars["New check"].waitForExistence(timeout: 5))
        attach(app, "02-new-check")
        // Hips and chest are not in the men's equation, so they wait below.
        type(app.textFields["progress-waist"], "112")
        typeInNextField(app, "progress-neck", "41")
        app.buttons["Done"].firstMatch.tap()
        for (field, value) in [("hips", "114"), ("chest", "118")] {
            if field == "hips" {
                let more = app.buttons["More measurements"].firstMatch
                for _ in 0..<6 where !more.isHittable { app.swipeUp() }
                tap(more)
            }
            let input = app.textFields["progress-\(field)"]
            for _ in 0..<6 where !input.isHittable { app.swipeUp() }
            type(input, value)
            app.buttons["Done"].firstMatch.tap()
        }
        attach(app, "03-new-check-filled")
        for _ in 0..<6 where !app.buttons["progress-save"].isHittable { app.swipeUp() }
        attach(app, "03a-new-check-live")
        tap(app.buttons["progress-save"])
        // The result opens by itself, as a range with what it rests on.
        let range = app.staticTexts["result-range"]
        XCTAssertTrue(range.waitForExistence(timeout: 15), "the result did not open")
        XCTAssertTrue(range.label.contains("–"), "body fat is one number: \(range.label)")
        XCTAssertTrue(app.staticTexts["fat-confidence"].exists)
        attach(app, "04-result")
        let slider = app.sliders["target-slider"]
        for _ in 0..<6 where !slider.isHittable { app.swipeUp() }
        let weight = app.staticTexts["target-weight"]
        let before = weight.label
        // Dragged, not adjusted: its spoken value carries the weight too, and
        // `adjust` can only read a plain number.
        slider.swipeLeft()
        XCTAssertNotEqual(weight.label, before, "the slider changed nothing")
        attach(app, "05-result-slider")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["progress-latest"].firstMatch.waitForExistence(timeout: 10))
        attach(app, "06-progress-saved")
        tap(app.buttons["progress-trends"])
        XCTAssertTrue(app.descendants(matching: .any)["trend-chart"].firstMatch.waitForExistence(timeout: 10))
        attach(app, "07-trends")

        let body = try Server.get("/api/v1/body/current", token: token)
        let waist = (body["morph"] as? [String: Any])?["waist"] as? Double ?? 0
        XCTAssertGreaterThan(waist, 0.5, "the check did not shape the figure")

        openTab(app, "Today")
        scrollToFigure(app)
        sleep(3)
        attach(app, "08-today-shaped")
        attachFigure(app, "08-figure-shaped")
    }

    /// Photos against scripts/stub-meal-ai.py, which says how to run it: one
    /// is read and then dropped, two are refused and nothing is saved.
    @MainActor
    func testPhotosAreReadThenDroppedAndRefusedOnesSaveNothing() throws {
        guard ProcessInfo.processInfo.environment["PROGRESS_PHOTOS"] != nil else {
            throw XCTSkip("run the server against scripts/stub-meal-ai.py and pass TEST_RUNNER_PROGRESS_PHOTOS=1")
        }
        let (app, token) = try signedInAdult()
        openTab(app, "More")
        tap(app.buttons["Progress check"].firstMatch)
        startCheck(app)
        type(app.textFields["progress-waist"], "89")
        typeInNextField(app, "progress-neck", "39.5")
        app.buttons["Done"].firstMatch.tap()
        scrollSlowly(app, to: app.buttons["progress-next"])
        tap(app.buttons["progress-next"])

        // Who reads the photos is said on the screen that sends them.
        let consent = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Estimating sends these photos'")).firstMatch
        scrollSlowly(app, to: consent)
        XCTAssertTrue(consent.exists, "the reader is not named before a photo is sent")
        scrollSlowly(app, to: app.buttons["pose-front"], up: true)
        addPhoto(app, "front")
        attach(app, "10-front-masked")
        checkBoxOnlyMovesWhenHeld(app)
        scrollSlowly(app, to: app.buttons["pose-side"])
        addPhoto(app, "side")
        attach(app, "11-side-masked")
        scrollSlowly(app, to: app.buttons["progress-read"])
        attach(app, "12-before-reading")
        tap(app.buttons["progress-read"])
        XCTAssertTrue(app.buttons["progress-retake"].waitForExistence(timeout: 30), "the refusal is not shown")
        attach(app, "13-refused")
        XCTAssertEqual(try checks(token).count, 0, "a refused photo saved a check")

        scrollSlowly(app, to: app.buttons["progress-retake"])
        tap(app.buttons["progress-retake"])
        scrollSlowly(app, to: app.buttons["pose-front"], up: true)
        addPhoto(app, "front")
        scrollSlowly(app, to: app.buttons["progress-read"])
        tap(app.buttons["progress-read"])
        XCTAssertTrue(app.staticTexts["result-range"].waitForExistence(timeout: 30), "the result did not open")
        attach(app, "14-result-with-photos")
        let saved = try XCTUnwrap(try checks(token).first)
        XCTAssertNotNil(saved["photoEstimate"])
        XCTAssertEqual((saved["photos"] as? [Any])?.count ?? 0, 0, "a photo was kept without being asked")
    }

    @MainActor
    private func signedInAdult() throws -> (XCUIApplication, String) {
        let email = "photos+\(Int(Date().timeIntervalSince1970))@example.com"
        let password = "Correct-horse-9"
        let token = try Server.signUp(email: email, password: password)
        try Server.post("/api/v1/onboarding", token: token, body: [
            "focusAreas": ["fitness"], "coachingStyle": "direct", "nearTermGoal": "Get stronger"
        ])
        try Server.post("/api/v1/calculator/biometrics", token: token, body: [
            "weightKg": 97, "heightCm": 182, "dateOfBirth": "1990-04-02", "sex": "male"
        ], method: "PUT")
        return (launchSignedIn(email: email, password: password), token)
    }

    /// "New check" waits for the person and their units.
    @MainActor
    private func startCheck(_ app: XCUIApplication) {
        let new = app.buttons["progress-new"]
        XCTAssertTrue(new.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: new)
        waitForExpectations(timeout: 20)
        tap(new)
        XCTAssertTrue(app.navigationBars["New check"].waitForExistence(timeout: 10))
    }

    /// The button over the number pad has to move the keyboard by itself.
    @MainActor
    private func typeInNextField(_ app: XCUIApplication, _ identifier: String, _ text: String) {
        let field = app.textFields[identifier]
        tap(app.buttons["progress-next-field"])
        expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: field)
        waitForExpectations(timeout: 5)
        field.typeText(text)
    }

    /// Held, the face box follows the finger, and again from where it was
    /// left. A swipe that starts on it scrolls the page and leaves it alone:
    /// were it to move, scrolling past a photo would uncover the face.
    @MainActor
    private func checkBoxOnlyMovesWhenHeld(_ app: XCUIApplication) {
        let button = app.buttons["pose-front"]
        let box = app.descendants(matching: .any)["face-box"].firstMatch
        XCTAssertTrue(box.exists, "no face box")
        // Against the button under the photo, so that scrolling does not count.
        func place() -> CGPoint { CGPoint(x: box.frame.midX, y: box.frame.midY - button.frame.minY) }
        func drag(hold: TimeInterval, _ x: CGFloat, _ y: CGFloat) {
            let from = box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: hold, thenDragTo: from.withOffset(CGVector(dx: x, dy: y)))
            sleep(1)
        }

        let start = place()
        let page = button.frame.minY
        drag(hold: 0.8, 40, 30)
        drag(hold: 0.8, 20, 30)
        let moved = place()
        XCTAssertEqual(moved.x - start.x, 60, accuracy: 12, "two holds did not add up")
        XCTAssertEqual(moved.y - start.y, 60, accuracy: 12, "two holds did not add up")
        XCTAssertEqual(button.frame.minY, page, accuracy: 2, "holding the box scrolled the page")
        attach(app, "10a-box-moved")

        drag(hold: 0, 0, -150)
        XCTAssertLessThan(button.frame.minY, page - 50, "a swipe on the box did not scroll the page")
        XCTAssertEqual(place().x, moved.x, accuracy: 1, "a swipe moved the box")
        XCTAssertEqual(place().y, moved.y, accuracy: 1, "a swipe moved the box")
        attach(app, "10b-page-scrolled")
    }

    private func checks(_ token: String) throws -> [[String: Any]] {
        try XCTUnwrap(try Server.get("/api/v1/progress/checks", token: token)["checks"] as? [[String: Any]])
    }

    @MainActor
    private func scrollSlowly(_ app: XCUIApplication, to element: XCUIElement, up: Bool = false) {
        for _ in 0..<10 where !(element.exists && element.isHittable) {
            if up { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
        }
    }

    /// The first photo in the simulator's library, and its preview on screen.
    @MainActor
    private func addPhoto(_ app: XCUIApplication, _ pose: String) {
        tap(app.buttons["pose-\(pose)"])
        tap(app.buttons["Photo Library"])
        let photo = app.scrollViews.images.matching(NSPredicate(
            format: "identifier == 'PXGGridLayout-Info' OR label BEGINSWITH 'Photo,'"
        )).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 20), "no photo in the library")
        photo.tap()
        // The button says "Preparing…" until the face has been looked for.
        let ready = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == 'Change'", "pose-\(pose)")).firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: 20), "no preview")
    }

    /// The body card sits below the day's cards; scroll until the whole
    /// figure clears the tab bar.
    @MainActor
    private func scrollToFigure(_ app: XCUIApplication) {
        let figure = app.descendants(matching: .any).matching(identifier: "body-map").firstMatch
        let tabBar = app.tabBars.firstMatch
        for _ in 0..<12 where !(figure.exists && figure.frame.maxY < tabBar.frame.minY) {
            _ = answerSavePassword(app)
            app.swipeUp(velocity: .slow)
            usleep(600_000)
        }
        XCTAssertTrue(figure.exists, "no body figure on Today")
    }

    /// The figure alone, at full resolution.
    @MainActor
    private func attachFigure(_ app: XCUIApplication, _ name: String) {
        let figure = app.descendants(matching: .any).matching(identifier: "body-map").firstMatch
        let shot = XCTAttachment(screenshot: figure.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
