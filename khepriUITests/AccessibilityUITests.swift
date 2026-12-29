import XCTest

/// Runs Apple's accessibility audit over the main screens, at the default text
/// size and the largest one, from a seeded local account
/// (scripts/seed-screenshots.sh → TEST_RUNNER_SHOTS_*).
///
/// The simulator's appearance is set from outside (`xcrun simctl ui <id>
/// appearance dark`) and named in TEST_RUNNER_A11Y_APPEARANCE; the test fails
/// if the app is drawn the other way.
///
/// The audit already reports things on `main`, so a run is compared instead of
/// having to be empty:
///
/// - TEST_RUNNER_A11Y_REPORT names the file the findings are written to.
/// - TEST_RUNNER_A11Y_BASELINE names an earlier report, from `main`. Findings
///   that are not in it fail the test. Without it, the test only reports.
///
/// The audit's contrast check is a guess: it flags white text on dark grey when
/// a glass bar covers part of it. So each contrast finding is measured in the
/// screenshot, and only one that really is under 4.5:1 is kept.
final class AccessibilityUITests: XCTestCase {
    /// Opened by link: finding a button in a long screen's tree is slow.
    private static let screens: [(name: String, link: String, pages: Int)] = [
        ("today", "khepri://today", 4), ("coach", "khepri://coach", 1), ("training", "khepri://training", 2),
        ("progress", "khepri://insights", 3), ("goals", "khepri://goals", 1), ("nutrition", "khepri://nutrition", 2),
        ("care", "khepri://care", 1), ("check-ins", "khepri://check-ins", 1), ("awards", "khepri://awards", 1),
        ("horizon", "khepri://horizon", 1), ("settings", "khepri://settings", 2)
    ]

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testMainScreens() throws {
        try audit(suffix: "", size: [])
    }

    @MainActor
    func testMainScreensAtTheLargestTextSize() throws {
        try audit(suffix: "-largest", size: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    }

    // MARK: - The walk

    @MainActor
    private func audit(suffix: String, size: [String]) throws {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["SHOTS_EMAIL"], let password = env["SHOTS_PASSWORD"], let report = env["A11Y_REPORT"],
              let appearance = env["A11Y_APPEARANCE"] else {
            throw XCTSkip("seed with scripts/seed-screenshots.sh and pass TEST_RUNNER_SHOTS_EMAIL/PASSWORD, A11Y_REPORT and A11Y_APPEARANCE")
        }
        let mode = appearance + suffix
        var findings: Set<String> = []

        let english = ["-uitest-skip-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + size
        let signedOut = XCUIApplication()
        signedOut.launchArguments = ["-uitest-reset"] + english
        signedOut.launch()
        XCTAssertTrue(signedOut.textFields["Email address"].waitForExistence(timeout: 30))
        // What is asked for and what is drawn can differ: a simulator can get
        // stuck in the other appearance and still report this one.
        let isDark = try XCTUnwrap(Pixels(XCUIScreen.main.screenshot().image)).isDark
        guard isDark == (appearance == "dark") else {
            return XCTFail("asked for \(appearance), drawn \(isDark ? "dark" : "light")")
        }
        check(signedOut, "sign-in", mode, pages: 1, into: &findings)

        let app = launchSignedIn(email: email, password: password, arguments: size)
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30))
        dismissSavePassword(app, within: 5)
        app.launchArguments = ["-uitest-demo-health", "-quickCoach.hasHeld", "YES"] + english
        for screen in Self.screens {
            app.open(try XCTUnwrap(URL(string: screen.link)))
            check(app, screen.name, mode, pages: screen.pages, into: &findings)
        }

        app.open(try XCTUnwrap(URL(string: "khepri://coach")))
        app.staticTexts["Legs after the long run"].firstMatch.tap()
        check(app, "coach-thread", mode, pages: 1, into: &findings)

        try write(findings, to: report, mode: mode)
        try compare(findings, with: env["A11Y_BASELINE"])
    }

    /// Audits what is on screen, then a page further down, `pages` times.
    @MainActor
    private func check(_ app: XCUIApplication, _ screen: String, _ mode: String, pages: Int,
                       into findings: inout Set<String>) {
        // Data, charts and images settle first; the audit reads the pixels.
        sleep(4)
        for page in 0..<pages {
            if page > 0 {
                app.swipeUp(velocity: .slow)
                sleep(2)
            }
            attach(app, "\(mode)-\(screen)-\(page)")
            let before = Pixels(XCUIScreen.main.screenshot().image)
            let height = app.frame.height
            var contrast: [(line: String, frame: CGRect)] = []
            var found: Set<String> = []
            let record: (XCUIAccessibilityAuditIssue) throws -> Bool = { issue in
                let element = issue.element
                let label = element.map { $0.label.isEmpty ? $0.identifier : $0.label } ?? "no element"
                let line = [mode, screen, issue.compactDescription, Self.stable(label)].joined(separator: " | ")
                if issue.auditType == .contrast, let frame = element?.frame {
                    contrast.append((line, frame))
                } else {
                    found.insert(line)
                }
                return true
            }
            // A long screen at the largest size can run out of the audit's time.
            if (try? app.performAccessibilityAudit(record)) == nil, (try? app.performAccessibilityAudit(record)) == nil {
                XCTFail("\(mode) \(screen) \(page): the audit did not finish")
            }
            let after = Pixels(XCUIScreen.main.screenshot().image)
            for (line, frame) in contrast where isClear(frame, page: page, height: height) {
                // The better of two looks: a list still settling moves the text.
                let ratio = max(before?.contrast(in: frame) ?? 0, after?.contrast(in: frame) ?? 0)
                guard ratio < 4.5 else { continue }
                print("measured \(String(format: "%.2f", ratio)) \(line) \(page) \(frame.integral)")
                found.insert(line)
            }
            findings.formUnion(found)
        }
    }

    /// Whether text is clear of the bars. Under them the glass gets measured.
    private func isClear(_ frame: CGRect, page: Int, height: CGFloat) -> Bool {
        frame.minY > (page == 0 ? 0 : 120) && frame.maxY < height - 90
    }

    /// Times and counts differ between two runs over the same account, so
    /// digits are dropped, and a long label is cut.
    private static func stable(_ label: String) -> String {
        String(label.map { $0.isNumber ? "#" : $0 }.map { $0.isNewline ? " " : $0 }.prefix(80))
    }

    // MARK: - The report

    /// Each test replaces its own mode's lines, so the runs can share a file.
    private func write(_ findings: Set<String>, to path: String, mode: String) throws {
        let others = Self.lines(at: path).filter { !$0.hasPrefix("\(mode) | ") }
        try (others.union(findings).sorted().joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    private func compare(_ findings: Set<String>, with baseline: String?) throws {
        guard let baseline else { return }
        XCTAssertTrue(FileManager.default.fileExists(atPath: baseline), "no baseline at \(baseline)")
        for finding in findings.subtracting(Self.lines(at: baseline)).sorted() {
            XCTFail("new: \(finding)")
        }
    }

    private static func lines(at path: String) -> Set<String> {
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        return Set(text.split(separator: "\n").map(String.init))
    }
}

/// A screenshot's pixels, to measure the contrast an element is drawn with.
private struct Pixels {
    private let bytes: [UInt8]
    private let width: Int
    private let height: Int
    private let scale: CGFloat

    init?(_ image: UIImage) {
        guard let cgImage = image.cgImage else { return nil }
        width = cgImage.width
        height = cgImage.height
        scale = image.scale
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &buffer, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        bytes = buffer
    }

    /// Whether the screen is mostly dark, from a grid of points.
    var isDark: Bool {
        let points = (1..<20).flatMap { row in (1..<20).map { (height * row / 20 * width + width * $0 / 20) * 4 } }
        let bright = points.count { Self.luminance(Int(bytes[$0]) << 16 | Int(bytes[$0 + 1]) << 8 | Int(bytes[$0 + 2])) > 0.4 }
        return bright * 2 < points.count
    }

    /// The box's most common colour against the colour furthest from it.
    func contrast(in frame: CGRect) -> Double? {
        let box = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
            .intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !box.isNull, !box.isEmpty else { return nil }
        let columns = Int(box.minX)..<Int(box.maxX)
        let rows = Int(box.minY)..<Int(box.maxY)
        var counts: [Int: Int] = [:]
        for row in rows {
            for column in columns {
                let index = (row * width + column) * 4
                counts[Int(bytes[index]) << 16 | Int(bytes[index + 1]) << 8 | Int(bytes[index + 2]), default: 0] += 1
            }
        }
        guard let ground = counts.max(by: { $0.value < $1.value })?.key else { return nil }
        let base = Self.luminance(ground)
        return counts.filter { $0.value >= 3 }.keys.map { colour in
            let other = Self.luminance(colour)
            return (max(base, other) + 0.05) / (min(base, other) + 0.05)
        }.max()
    }

    private static func luminance(_ colour: Int) -> Double {
        func linear(_ channel: Int) -> Double {
            let value = Double(channel & 255) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(colour >> 16) + 0.7152 * linear(colour >> 8) + 0.0722 * linear(colour)
    }
}
