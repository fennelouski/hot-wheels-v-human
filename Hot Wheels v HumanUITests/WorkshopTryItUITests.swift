#if os(iOS)
//
//  WorkshopTryItUITests.swift
//  Hot Wheels v HumanUITests
//
//  The three workshops all promise the same thing: see the thing you just
//  made, without backing out. This drives that promise on each of them —
//  track builder, customizer, character editor — through the race cover
//  and back to the workbench with the build still there. Screenshots
//  attach at each step for visual review.
//

import XCTest

final class WorkshopTryItUITests: XCTestCase {
    @MainActor
    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }


    /// Track builder: load a starter track, drive it, come back still holding it.
    @MainActor
    func testTrackBuilderRaceIt() throws {
        let app = launch("--trackbuilder")

        // Fresh canvas offers the starter tracks — take one so the build is
        // raceable (a lone start gate isn't, and the button stays disabled).
        let starter = app.buttons
            .containing(NSPredicate(format: "label CONTAINS 'Wiggle Worm'")).firstMatch
        XCTAssertTrue(starter.waitForExistence(timeout: 10))
        starter.tap()
        snap(app, "track-1-loaded")

        let raceIt = button(app, "Race it")
        XCTAssertTrue(raceIt.isEnabled, "A loaded starter track must be raceable")
        raceIt.tap()

        assertRaceIsRunning(app, named: "track-2-racing")
        closeCover(app)

        // Back on the workbench with the track intact — not a fresh canvas.
        XCTAssertTrue(button(app, "Race it").waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["1 piece"].exists, "The build should survive the race")
        snap(app, "track-3-back-on-workbench")
    }

    @MainActor
    func testDressWholeWorldWithOneTapAndUndo() throws {
        let app = launch("--trackbuilder")
        app.buttons["worldChip"].tap()
        let candy = app.buttons["world-candy"]
        XCTAssertTrue(candy.waitForExistence(timeout: 8))
        candy.tap()
        app.buttons["worldChip"].tap()
        XCTAssertTrue(app.staticTexts["54 pieces"].waitForExistence(timeout: 8))
        app.buttons["decorateToggle"].tap()
        let dress = app.buttons["trackAutoDecorate"]
        XCTAssertTrue(dress.waitForExistence(timeout: 8))
        settle(seconds: 2)
        snap(app, "World dressing iPad - before")
        dress.tap()
        let undo = app.buttons["trackUndoAutoDecorate"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["trackDecorationStatus"].label, "World dressed")
        settle(seconds: 3)
        snap(app, "World dressing iPad - after")
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["54 pieces"].exists)
        XCTAssertTrue(button(app, "Race it").isEnabled)
    }

    @MainActor
    func testWorldTour() throws {
        let app = launch("--trackbuilder")
        app.buttons["worldChip"].tap()
        let row = app.scrollViews["worldPicker"]
        let themes = ["candy", "day", "sunset", "space", "city", "town", "park", "speedway", "castle",
                      "winter", "pirate", "spooky", "golf", "snacks", "construction", "camp", "canyon"]
        try tour(themes, app: app, row: row)
    }

    @MainActor
    func testTerrainTour() throws {
        let app = launch("--trackbuilder")
        app.buttons["worldChip"].tap()
        try tour(["space", "winter", "pirate", "camp", "canyon"], app: app, row: app.scrollViews["worldPicker"])
    }

    @MainActor
    private func tour(_ themes: [String], app: XCUIApplication, row: XCUIElement, capture: Bool = true) throws {
        for theme in themes {
            let tile = app.buttons["world-" + theme]
            XCTAssertTrue(tile.waitForExistence(timeout: 5))
            for _ in 0..<8 where !app.frame.contains(tile.frame) {
                let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.5))
                let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.5))
                start.press(forDuration: 0.12, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
            }
            tile.tap()
            XCTAssertTrue(button(app, "Race it").isEnabled)
            if capture {
                settle(seconds: 3)
                snap(app, "World " + theme)
            }
        }
    }

    @MainActor
    func testWorldRaceSave() throws { try raceSave("candy", pieces: "54 pieces") }
    @MainActor
    func testTerrainRaceSave() throws { try raceSave("pirate", pieces: "121 pieces") }
    @MainActor
    func testCanyonRaceSave() throws { try raceSave("canyon", pieces: "219 pieces") }

    @MainActor
    private func raceSave(_ world: String, pieces: String) throws {
        let title = world == "canyon" ? "World Mesa" : "World iPad"
        let app = launch("--trackbuilder")
        let query = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'saved-'"))
        let prior = Set(query.allElementsBoundByIndex.map(\.identifier))
        app.buttons["worldChip"].tap()
        try tour([world], app: app, row: app.scrollViews["worldPicker"], capture: false)
        app.buttons["worldChip"].tap()
        XCTAssertTrue(app.staticTexts[pieces].waitForExistence(timeout: 5))
        settle(seconds: 3)
        snap(app, "\(title) full")
        button(app, "Race it").tap()
        assertRaceIsRunning(app, named: "\(title) start")
        let camera = app.buttons["race-camera"]
        if camera.value as? String == "Driver View" { camera.tap() }
        if world == "canyon" {
            settle(seconds: 41)
            snap(app, "\(title) race 6")
        } else {
            for shot in 1...6 {
                settle(seconds: 3)
                snap(app, "\(title) race \(shot)")
            }
        }
        XCTAssertTrue(app.buttons["race-rematch"].waitForExistence(timeout: world == "canyon" ? 620 : 180))
        XCTAssertTrue(app.staticTexts["Top speed"].exists)
        snap(app, "\(title) finish")
        closeCover(app)
        XCTAssertTrue(app.staticTexts[pieces].waitForExistence(timeout: 10))
        app.buttons["roadStyle"].tap()
        app.buttons[world == "pirate" ? "style-Road-cherry" : "style-Road-ocean"].tap()
        app.buttons["style-apply"].tap()
        app.buttons["roadStyle"].tap()
        button(app, "Save it").tap()
        XCTAssertTrue(button(app, "Saved!").waitForExistence(timeout: 6))
        button(app, "Clear").tap()
        let saved = try XCTUnwrap(Set(query.allElementsBoundByIndex.map(\.identifier)).subtracting(prior).first)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons[saved].waitForExistence(timeout: 10))
        app.buttons[saved].tap()
        XCTAssertTrue(app.staticTexts[pieces].waitForExistence(timeout: 6))
        XCTAssertTrue(button(app, "Race it").isEnabled)
        settle(seconds: 3)
        snap(app, "\(title) reopened")
    }

    @MainActor
    func testSkyweaverStyle() throws {
        let app = launch("--trackbuilder")
        tap(app, "Skyweaver")
        XCTAssertTrue(app.staticTexts["53 pieces"].waitForExistence(timeout: 8))
        settle(seconds: 3)
        snap(app, "Skyweaver iPad orange")
        app.buttons["roadStyle"].tap()
        for id in ["Road-ocean","Guards-lemon","Supports-cherry","lines-edges","decal-arrows","apply"] {
            app.buttons["style-" + id].tap()
        }
        settle(seconds: 2)
        snap(app, "Skyweaver iPad paint")
        app.buttons["style-next"].tap()
        app.buttons["style-Road-cherry"].tap()
        XCTAssertTrue(app.staticTexts["Custom"].exists)
        app.buttons["style-reset"].tap()
        XCTAssertTrue(app.staticTexts["Track style"].exists)
        app.buttons["style-undo"].tap()
        XCTAssertTrue(app.staticTexts["Custom"].exists)
        app.buttons["style-undo"].tap()
        app.buttons["style-inspect"].tap()
        for i in 2...28 {
            app.buttons["style-next"].tap()
            if [10,11,13,17,24,28].contains(i) {
                settle(seconds: 1)
                snap(app, "Skyweaver iPad joint " + String(i))
            }
        }
        app.buttons["roadStyle"].tap()
        settle(seconds: 2)
        snap(app, "Skyweaver iPad blue")
        runShowcase(app)
    }

    @MainActor
    func testSkyweaverRace() throws {
        let app = launch("--trackbuilder")
        tap(app, "Skyweaver")
        XCTAssertTrue(app.staticTexts["53 pieces"].waitForExistence(timeout: 8))
        settle(seconds: 4)
        snap(app, "Skyweaver iPad overview")
        runShowcase(app)
    }

    @MainActor
    private func runShowcase(_ app: XCUIApplication) {
        let race = button(app, "Race it")
        XCTAssertTrue(race.isEnabled)
        race.tap()
        let speed = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'm/s'")).firstMatch
        XCTAssertTrue(speed.waitForExistence(timeout: 25))
        let camera = app.buttons["race-camera"]
        if camera.value as? String == "Driver View" { camera.tap() }
        for shot in 1...10 {
            settle(seconds: shot == 1 ? 5 : 2)
            snap(app, "Skyweaver iPad race \(shot)")
        }
        XCTAssertTrue(app.buttons["race-rematch"].waitForExistence(timeout: 420))
        XCTAssertTrue(app.staticTexts["Top speed"].exists)
        snap(app, "Skyweaver iPad finish")
        closeCover(app)
        XCTAssertTrue(app.staticTexts["53 pieces"].waitForExistence(timeout: 10))
        settle(seconds: 2)
        snap(app,"Skyweaver iPad returned")
    }

    @MainActor
    func testMidwayWorkshopAndRace() throws {
        let app = launch("--trackbuilder")
        tap(app, "Midway Dash")
        XCTAssertTrue(app.staticTexts["13 pieces"].waitForExistence(timeout: 10))
        app.buttons["decorateToggle"].tap()
        tap(app, "Midway")
        XCTAssertTrue(app.buttons["midway-ferris-wheel"].waitForExistence(timeout: 5))
        settle(seconds: 3)
        snap(app, "Midway iPad workshop")
        app.buttons["midway-balloon"].tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.24, dy: 0.44)).tap()
        settle(seconds: 1)
        snap(app, "Midway iPad balloon")
        button(app, "Race it").tap()
        let camera = app.buttons["race-camera"]
        XCTAssertTrue(camera.waitForExistence(timeout: 10))
        camera.tap()
        let speed = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'm/s'")).firstMatch
        let moving = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            speed.exists && (Double(speed.label.prefix { $0.isNumber || $0 == "." }) ?? 0) > 0.2
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [moving], timeout: 25), .completed)
        settle(seconds: 6)
        snap(app, "Midway iPad on track")
        closeCover(app)
        XCTAssertTrue(app.staticTexts["13 pieces"].waitForExistence(timeout: 10))
    }

    /// Customizer: repaint, test drive the unsaved car, come back to it.
    @MainActor
    func testCustomizerTestDrive() throws {
        let app = launch("--customizer")

        let testDrive = button(app, "Test Drive")
        XCTAssertTrue(testDrive.waitForExistence(timeout: 10))

        // Change the car first: the point is that the *unsaved* edit races.
        // Chassis is its own tab now — the customizer opens on Body (the car
        // types added in 8162f23), and only the selected tab's chips are
        // built, so "Muscle" isn't in the hierarchy until Chassis is up.
        button(app, "Chassis").tap()
        let muscle = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Muscle'")).firstMatch
        XCTAssertTrue(muscle.waitForExistence(timeout: 10))
        muscle.tap()
        snap(app, "car-1-chassis-changed")

        testDrive.tap()
        assertRaceIsRunning(app, named: "car-2-racing")
        closeCover(app)

        XCTAssertTrue(button(app, "Test Drive").waitForExistence(timeout: 10))
        snap(app, "car-3-back-in-shop")
    }

    /// Character editor: the PiP rides along with the edits, and the racer
    /// can be driven without leaving the wardrobe.
    @MainActor
    func testCharacterEditorPiPAndTestDrive() throws {
        let app = launch("--character-editor")

        let testDrive = button(app, "Test Drive")
        XCTAssertTrue(testDrive.waitForExistence(timeout: 10))

        // The PiP bust streams in behind the editor; give it room to arrive so
        // the edit below is provably a *repaint*, not a first paint.
        settle(seconds: 12)
        snap(app, "racer-1-pip-loaded")

        // Restyle the hair on a bust that's already on screen — the PiP has to
        // follow, otherwise it's frozen on whoever it loaded with. Two very
        // different styles, because the editor picks a random starting racer
        // and one of them could have been a no-op. Visual evidence: compare
        // the PiP circle across racer-1 / -2 / -3.
        tap(app, "Hair")
        tap(app, "Bald")
        settle(seconds: 3)
        snap(app, "racer-2-pip-after-bald")

        // "Top Bun", not "Curly": 4406c57 lifted the hairstyles off the
        // roster's own heads and renamed them, and this tap has been failing
        // ever since. Any style with an actual mesh works — the point is that
        // the PiP changes again, from bald to something.
        tap(app, "Top Bun")
        settle(seconds: 3)
        snap(app, "racer-3-pip-after-bun")

        testDrive.tap()
        assertRaceIsRunning(app, named: "racer-4-racing")
        closeCover(app)

        XCTAssertTrue(button(app, "Test Drive").waitForExistence(timeout: 10))
        snap(app, "racer-5-back-in-wardrobe")
    }

    // MARK: Helpers

    @MainActor
    private func launch(_ argument: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [argument]
        app.launch()
        return app
    }

    @MainActor
    private func button(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Tap a button by label, waiting for it to arrive and scrolling its row
    /// across if it starts off-screen. Two ways this bites in the character
    /// editor: bare `firstMatch.tap()` resolves its query in the same run
    /// loop, so a chip that only exists after a tab swap reads as "no matches
    /// found" rather than "not yet"; and the style rows are wider than the
    /// iPad, so an end-of-row chip like `Bald` has no hit point until its
    /// scroll view is dragged. A finger can reach it either way.
    @MainActor
    private func tap(_ app: XCUIApplication, _ text: String) {
        let target = button(app, text)
        XCTAssertTrue(target.waitForExistence(timeout: 10), "No button labelled \(text)")
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let row = app.scrollViews.containing(predicate).firstMatch
        // Frame, not `isHittable`: asking a fully off-screen element whether
        // it's hittable throws ("Activation point invalid"), so the check that
        // decides whether to scroll can't be the one that needs the scroll.
        // Both directions: the style row is wide enough that scrolling to
        // its far end (Bald) pushes the middle of the row off the left edge,
        // so the next tap has to come back the other way.
        var swipes = 0
        while swipes < 8, row.exists, !app.frame.contains(target.frame) {
            if target.frame.minX < app.frame.minX { row.swipeRight() }
            else { row.swipeLeft() }
            swipes += 1
        }
        XCTAssertTrue(app.frame.contains(target.frame),
                      "\(text) never scrolled into reach")
        target.tap()
    }

    /// The cover is up AND a real race is behind it: the arena HUD only draws
    /// a speed readout once snapshots are actually flowing from the
    /// coordinator, so "m/s" means the loopback rig came up, not just a sheet.
    ///
    /// Matched with CONTAINS. This used to be the exact label `"m/s"`, which
    /// is `DashboardView`'s standalone unit label — the cover shows
    /// `SoloArenaView`, whose HUD formats the whole thing as "1.3 m/s", so the
    /// exact match could never hit and these tests failed on every run.
    @MainActor
    private func assertRaceIsRunning(_ app: XCUIApplication, named name: String) {
        let speed = app.staticTexts
            .containing(NSPredicate(format: "label CONTAINS 'm/s'")).firstMatch
        XCTAssertTrue(speed.waitForExistence(timeout: 30),
                      "Race cover should present a live Solo Arena rig")
        snap(app, name)
    }

    @MainActor
    private func closeCover(_ app: XCUIApplication) {
        app.buttons["Close"].tap()
    }

    /// Let async asset loads land. Nothing to poll for — the bust is a
    /// RealityKit entity, invisible to XCUITest — so this waits on the clock.
    @MainActor
    private func settle(seconds: TimeInterval) {
        _ = XCTWaiter.wait(for: [expectation(description: "settle")], timeout: seconds)
    }

    @MainActor
    private func snap(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
