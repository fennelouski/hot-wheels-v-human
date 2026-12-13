#if os(iOS)
//
//  RaceSetupUITests.swift
//  Hot Wheels v HumanUITests
//
//  Drives the Race-on-TV setup screen (`--race-on-tv` deep link): car
//  pick, track draft badges, the series cap, and the GO handoff to the
//  dashboard. Track cards are matched by their "N pieces" subtitle so
//  the test survives starter-roster changes. Screenshots attach at
//  each step for visual review.
//

import XCTest

final class RaceSetupUITests: XCTestCase {

    @MainActor
    func testTrackDraftFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--race-on-tv", "-HWTestSession", UUID().uuidString]
        app.launch()

        // Setup screen is up.
        XCTAssertTrue(app.staticTexts
            .containing(NSPredicate(format: "label CONTAINS 'Pick your car'"))
            .firstMatch.waitForExistence(timeout: 10))
        snap(app, "1-setup-screen")

        // Pick a car → selection is visual; verify the card is tappable.
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Banana Bolt'"))
            .firstMatch.tap()

        // Setup is a three-step wizard — car, racer, tracks — and picking a
        // car does NOT advance it. This walked straight to the track cards and
        // had been failing ever since the racer step was added.
        next(app).tap()
        XCTAssertTrue(app.staticTexts
            .containing(NSPredicate(format: "label CONTAINS 'Pick your racer'"))
            .firstMatch.waitForExistence(timeout: 10))
        next(app).tap()

        // Every track card's label ends in "N pieces".
        let tracks = app.buttons.containing(NSPredicate(format: "label CONTAINS 'pieces'"))
        XCTAssertTrue(tracks.firstMatch.waitForExistence(timeout: 10))

        // Draft three tracks in order.
        tracks.element(boundBy: 0).tap()
        tracks.element(boundBy: 1).tap()
        tracks.element(boundBy: 2).tap()
        XCTAssertTrue(goButton(app, "RACE 3 TRACKS!").exists)
        snap(app, "2-three-picks")

        // Un-pick the #2 track → later picks shift up, button says 2.
        tracks.element(boundBy: 1).tap()
        XCTAssertTrue(goButton(app, "RACE 2 TRACKS!").exists)

        // Draft past the cap: only 5 stick (roster has ≥6 starters).
        tracks.element(boundBy: 1).tap()
        tracks.element(boundBy: 3).tap()
        tracks.element(boundBy: 4).tap()
        tracks.element(boundBy: 5).tap()
        XCTAssertTrue(goButton(app, "RACE 5 TRACKS!").exists)
        snap(app, "3-capped-at-five")

        goButton(app, "RACE 5 TRACKS!").tap()
        XCTAssertTrue(app.buttons["nearby-join"].waitForExistence(timeout: 10))
        app.buttons["nearby-join"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["nearby-browser"].waitForExistence(timeout: 10))
        snap(app, "4-nearby-discovery")
    }

    @MainActor
    func testNearbyHostAndJoinFromLaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-HWTestSession", UUID().uuidString]
        app.launch()
        let nearby = app.buttons["launch-nearby"]
        XCTAssertTrue(nearby.waitForExistence(timeout: 12))
        nearby.tap()
        XCTAssertTrue(app.buttons["nearby-host"].waitForExistence(timeout: 12))
        snap(app, "nearby-setup")
        app.buttons["nearby-host"].tap()
        let code = app.staticTexts["nearby-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 12))
        XCTAssertEqual(code.label.filter(\.isNumber).count, 6)
        XCTAssertTrue(app.staticTexts["Waiting for a racer…"].waitForExistence(timeout: 6))
        snap(app, "nearby-host")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(nearby.waitForExistence(timeout: 8))
        nearby.tap()
        XCTAssertTrue(app.buttons["nearby-join"].waitForExistence(timeout: 12))
        app.buttons["nearby-join"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["nearby-browser"].waitForExistence(timeout: 8))
        snap(app, "nearby-join")
    }

    @MainActor func testNearbyRaceWithEncryptedSecondDashboard() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-HWTestSession", UUID().uuidString, "-HWNearbyPeer"]
        app.launch()
        defer { app.terminate() }
        let launch = app.buttons["launch-nearby"]
        XCTAssertTrue(launch.waitForExistence(timeout: 12))
        launch.tap()
        app.buttons["nearby-host"].tap()
        let ready = app.buttons["nearby-ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 20))
        snap(app, "nearby-two-seat-grid")
        ready.tap()
        XCTAssertTrue(app.buttons["race-camera"].waitForExistence(timeout: 25))
        XCTAssertTrue(ready.waitForNonExistence(timeout: 15))
        let clock = app.staticTexts["nearby-clock"]
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(clock.frame.minY, app.frame.height * 0.6)
        XCTAssertFalse(app.buttons["Radio on"].exists)
        snap(app, "nearby-arena")
        app.buttons["race-camera"].tap()
        snap(app, "nearby-chase")
        XCTAssertTrue(ready.waitForExistence(timeout: 100))
        XCTAssertTrue(ready.label.contains("Race again"))
        snap(app, "nearby-timed-result")
    }

    /// The wizard's forward button. It becomes the GO button on the last
    /// step, so it's only "Next" while there's a step left.
    @MainActor
    private func next(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Next'")).firstMatch
    }

    @MainActor
    private func goButton(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private func snap(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
