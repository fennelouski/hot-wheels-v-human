#if os(tvOS)
import XCTest

@MainActor
final class TVDriverBoostAuraUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testRealBoostLightsTheDriverAndStopsWithTheBoost() {
        verifyRealBoost(reduceMotion: false)
    }

    func testReducedMotionKeepsTheSameBoostFeedbackOnTheDriver() {
        verifyRealBoost(reduceMotion: true)
    }

    private func verifyRealBoost(reduceMotion: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["--preset-track", "6", "-HWTestSession", UUID().uuidString,
                               "-game.animations", reduceMotion ? "NO" : "YES"]
        app.launch()
        defer { app.terminate() }
        let remote = XCUIRemote.shared
        let boost = app.buttons["race-boost"].firstMatch
        let portrait = app.descendants(matching: .any)["race-driver-inset"].firstMatch
        XCTAssertTrue(boost.waitForExistence(timeout: 35))
        XCTAssertTrue(portrait.waitForExistence(timeout: 10))
        XCTAssertTrue(eventually(25) { self.percent(boost) >= 70 }, "The real race must charge a usable boost")
        let name = portrait.value as? String ?? ""
        XCTAssertFalse(name.isEmpty)
        XCTAssertFalse(name.contains("Boosting"), "Being ready is not currently boosting")
        let mode = reduceMotion ? "reduced-motion" : "animated"
        capture(app, "\(mode)-01-ready-portrait")
        remote.press(.playPause)
        XCTAssertTrue(eventually(5) { portrait.value as? String == "\(name), Boosting" })
        XCTAssertTrue(boost.label == "Stop boost")
        capture(app, "\(mode)-02-live-driver-boost")
        let rematch = app.buttons["race-rematch"].firstMatch
        if !rematch.exists { remote.press(.playPause) }
        XCTAssertTrue(eventually(12) {
            if rematch.exists { return !portrait.exists }
            return portrait.exists && (portrait.value as? String)?.contains("Boosting") == false
        }, "The aura must stop when the actual boost or the race ends")
        capture(app, "\(mode)-03-driver-boost-ended")
        if !reduceMotion, rematch.waitForExistence(timeout: 25) {
            XCTAssertFalse(portrait.exists, "The finished race must not leave any portrait aura")
            capture(app, "\(mode)-04-results-no-portrait")
        }
    }

    private func percent(_ element: XCUIElement) -> Int {
        Int((element.value as? String ?? "").split(separator: " ").first ?? "") ?? -1
    }

    private func eventually(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        } while Date() < deadline
        return false
    }

    private func capture(_ app: XCUIApplication, _ title: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = title
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
