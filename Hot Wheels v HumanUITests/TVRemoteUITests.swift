#if os(tvOS)
import XCTest

/// All interaction goes through the real Siri Remote and the TV focus engine.
/// Deep links isolate screens, but the home, car and racer cases start at the
/// normal local-profile gate. No saved data or view-model state is injected.
@MainActor
final class TVRemoteUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testTVGroundTransitionsFromEditorToRaceAndBack() throws {
        let app = launch(["--trackbuilder", "-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        for name in ["straight", "curve90L", "straight", "straight", "curve90R", "straight", "finishGate"] {
            try select(app.buttons["tvTrackAppend-\(name)"], in: app)
        }
        try select(app.buttons["tvTrackSection-Worlds"], in: app)
        try select(app.buttons["tvTrackWorld-day"], in: app)
        // Keep the floor visible instead of letting random props obscure
        // either screenshot. Auto Decorate can still sculpt an empty world.
        let empty = app.buttons["tvTrackEmptyWorld"]
        if empty.label.contains("Off") { try select(empty, in: app) }
        XCTAssertTrue(empty.label.contains("On"))
        for surface in ["Ordinary", "Sculpted"] {
            if surface == "Sculpted" {
                try select(app.buttons["tvTrackSection-Decorate"], in: app)
                try select(app.buttons["tvTrackAutoDecorate"], in: app)
                XCTAssertTrue(app.buttons["tvTrackUndoAutoDecorate"].waitForExistence(timeout: 6))
            }
            let pieces = app.staticTexts["8 pieces"]
            XCTAssertTrue(pieces.exists)
            let race = app.buttons["tvTrackRace"]
            try focus(race, in: app)
            settle(1)
            screenshot("\(surface) ground - builder")
            try select(race, in: app)
            try expect("Enter the playable scene", timeout: 35, in: app) {
                app.descendants(matching: .any)["race-driver-inset"].firstMatch.exists
            }
            settle(1)
            screenshot("\(surface) ground - start")
            settle(3)
            screenshot("\(surface) ground - race")
            try expect("Finish the course", timeout: 60, in: app) {
                app.buttons["race-rematch"].exists
            }
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(pieces.waitForExistence(timeout: 10))
            settle(1)
            screenshot("\(surface) ground - back in editor")
        }
    }

    func testTVTunnelBothEnds() throws {
        let app = launch(["--trackbuilder", "-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        for name in ["straight", "hillDown", "straight", "straight", "straight", "straight", "straight", "straight", "hillUp", "straight", "finishGate"] {
            try select(app.buttons["tvTrackAppend-\(name)"], in: app)
        }
        XCTAssertTrue(app.staticTexts["12 pieces"].exists)
        XCTAssertTrue(app.buttons["tvTrackRace"].isEnabled)
        try select(app.buttons["tvTrackSection-Camera"], in: app)
        try select(app.buttons["tvTrackTiltDown"], in: app)
        Thread.sleep(forTimeInterval: 0.8)
        screenshot("Tunnel approach")
        try focus(app.buttons["tvTrackOrbitLeft"], in: app)
        for _ in 0..<5 { XCUIRemote.shared.press(.select) }
        Thread.sleep(forTimeInterval: 0.8)
        screenshot("Tunnel return")
        // A fresh scratch ID can hash to Space (which intentionally has no
        // terrain or tunnel). Race in daylight with a real ground surface.
        try select(button("Worlds", in: app), in: app)
        try select(app.buttons["tvTrackWorld-day"], in: app)
        XCTAssertTrue(app.staticTexts["12 pieces"].exists)
        settle(2)
        screenshot("Roof proof - daylight tunnel hill exterior")
        try select(app.buttons["tvTrackRace"], in: app)
        try expect("Race the tunnel", timeout: 30, in: app) {
            app.descendants(matching: .any)["race-driver-inset"].firstMatch.exists
        }
        screenshot("Tunnel race")
        for frame in 1...14 {
            if app.buttons["race-rematch"].exists { break }
            screenshot("Roof proof - moving tunnel frame \(frame)")
            settle(0.35)
        }
        try expect("Drive out of the tunnel and finish", timeout: 60, in: app) {
            app.buttons["race-rematch"].exists
        }
        screenshot("Tunnel finish")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.staticTexts["12 pieces"].waitForExistence(timeout: 10))
    }

    func testNightCircuitShelvesWithMotionDisabled() throws {
        let app = launch(["-HWTestSession", UUID().uuidString, "-game.animations", "NO"])
        defer { app.terminate() }
        try select(app.buttons["launch-race-day"], in: app)
        let start = app.buttons["tv-grid-start"]
        try expect("Race Day start has normal initial focus in the still stage", in: app) {
            start.exists && start.hasFocus
        }
        screenshot("Night Circuit still - Race Day")
        let tracks = app.buttons["tv-grid-track-browse"]
        try select(tracks, in: app)
        let firstTrack = app.buttons["tv-browser-track-0"]
        try expect("The existing track is focused", in: app) { firstTrack.exists && firstTrack.hasFocus }
        let top = app.staticTexts["Choose a track"].frame
        screenshot("Night Circuit still - Track 1")
        settle(2)
        XCTAssertEqual(app.staticTexts["Choose a track"].frame, top)
        XCTAssertTrue(firstTrack.hasFocus)
        screenshot("Night Circuit still - Track 2")
        XCUIRemote.shared.press(.right)
        let secondTrack = app.buttons["tv-browser-track-1"]
        try expect("Moving focus does not commit the track", in: app) {
            secondTrack.hasFocus && !secondTrack.isSelected && firstTrack.isSelected
        }
        XCUIRemote.shared.press(.select)
        try expect("A second click commits the track and restores Race Day", in: app) {
            start.exists && !secondTrack.exists
        }
        XCTAssertEqual(app.staticTexts["tv-grid-track"].label, "Sunbeam Sprint")
    }

    func testRaceDayBrowseAndRememberExactGrid() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        let profile = try enterWorkshop(app)
        try select(app.buttons["tv-home-robot"], in: app)
        try expect("Robot should start with a rival", in: app) {
            app.buttons["tv-grid-robots-1"].isSelected
        }
        try select(app.buttons["tv-grid-track-browse"], in: app)
        let track = app.buttons["tv-browser-track-2"]
        XCTAssertTrue(track.waitForExistence(timeout: 8))
        XCTAssertEqual(track.label, "Afterglow")
        screenshot("TV track shelf")
        try select(track, in: app)
        try select(app.buttons["tv-grid-car-next"], in: app)
        try select(app.buttons["tv-grid-driver-browse"], in: app)
        try select(app.buttons["tv-browser-driver-2"], in: app)
        func checkGrid() throws {
            try expect("The exact race picks must be shown", in: app) {
                app.staticTexts["tv-grid-track"].label == "Afterglow" &&
                app.staticTexts["tv-grid-car"].label == "Banana Bolt" &&
                app.staticTexts["tv-grid-driver"].label == "Nova"
            }
        }
        try checkGrid()
        try focus(app.buttons["tv-grid-start"], in: app)
        settle(1)
        screenshot("TV driver car and course")
        try select(app.buttons["tv-grid-start"], in: app)
        try expect("Race with the chosen car", timeout: 40, in: app) {
            app.buttons["race-boost"].firstMatch.exists && app.staticTexts["Banana Bolt"].exists
        }
        app.terminate()
        app.launch()
        try enterWorkshop(app, profileID: profile)
        let quick = app.buttons["tv-home-quickPlay"]
        XCTAssertTrue(quick.label.contains("Nova") && quick.label.contains("Banana Bolt"))
        try select(app.buttons["tv-home-raceDay"], in: app)
        try checkGrid()
        try select(app.buttons["tv-grid-driver-next"], in: app)
        try returnHome(app)
        XCTAssertTrue(quick.label.contains("Nova"), "Browsing without starting must not replace the chosen driver")
    }

    func testRaceDayPrefersLatestPlayableWorkshopEditAfterRelaunch() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        let profile = try enterWorkshop(app)
        // Deliberately save in alphabetical order: sorting the library by
        // name or falling back to the first World Tour course must fail.
        for (world, title) in [("sunset", "Afterglow"), ("day", "Sunbeam Sprint")] {
            try select(app.buttons["tv-home-track"], in: app)
            try select(app.buttons["tvTrackSection-Worlds"], in: app)
            try select(app.buttons["tvTrackWorld-" + world], in: app)
            try select(app.buttons["tvTrackEmptyWorld"], in: app)
            try select(app.buttons["tvTrackSave"], in: app)
            XCTAssertTrue(app.staticTexts["Saved " + title].waitForExistence(timeout: 8))
            try returnHome(app)
        }
        app.terminate()
        app.launch()
        try enterWorkshop(app, profileID: profile)
        try select(app.buttons["tv-home-raceDay"], in: app)
        let track = app.staticTexts["tv-grid-track"]
        try expect("The last edit should be ready for solo play", in: app) {
            track.exists && track.label == "Sunbeam Sprint" && app.buttons["tv-grid-start"].exists
        }
        try select(app.buttons["tv-grid-track-browse"], in: app)
        let first = app.buttons["tv-browser-track-0"]
        try require(first.waitForExistence(timeout: 8), "Show the most recent workshop edit first", in: app)
        XCTAssertTrue(first.isSelected)
        XCTAssertEqual(first.value as? String, "From your workshop", "Not the starter with the same title")
        screenshot("Race Day - latest saved edit after launch")
        try select(app.buttons["tv-browser-track-1"], in: app)
        try expect("Allow choosing another track", in: app) { track.exists && track.label == "Afterglow" }
        try select(app.buttons["tv-grid-car-next"], in: app)
        XCTAssertEqual(track.label, "Afterglow", "Changing the car must not reset the explicit choice")
        try select(app.buttons["tv-grid-start"], in: app)
        try expect("Start the chosen custom race without a companion", timeout: 40, in: app) {
            app.buttons["race-boost"].firstMatch.exists && app.staticTexts["Banana Bolt"].exists
        }
        try leaveRace(in: app)
        try expect("Return to the explicit race choice", in: app) { track.exists && track.label == "Afterglow" }
        try returnHome(app)
        try select(app.buttons["tv-home-raceDay"], in: app)
        try expect("Only a fresh visit should reapply the default", in: app) {
            track.exists && track.label == "Sunbeam Sprint"
        }
    }

    func testRaceDayStandaloneFromWorkshop() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        _ = try enterWorkshop(app)
        screenshot("TV Workshop")
        try select(app.buttons["tv-home-raceDay"], in: app)
        let track = app.staticTexts["tv-grid-track"]
        try expect("World Tour should open first", in: app) { track.exists && track.label == "Sugar Twist" }
        try select(app.buttons["tv-grid-track-next"], in: app)
        XCTAssertEqual(track.label, "Sunbeam Sprint")
        try select(app.buttons["tv-grid-car-next"], in: app)
        XCTAssertEqual(app.staticTexts["tv-grid-car"].label, "Banana Bolt")
        try select(app.buttons["tv-grid-robots-3"], in: app)
        try select(app.buttons["tv-grid-skill-hard"], in: app)
        XCTAssertTrue(app.buttons["tv-grid-skill-hard"].isSelected)
        screenshot("TV Race Day grid")
        try select(app.buttons["tv-grid-robots-0"], in: app)
        try select(app.buttons["tv-grid-start"], in: app)
        let boost = app.buttons["race-boost"].firstMatch
        try expect("Standalone race needs no companion", timeout: 40, in: app) {
            boost.exists && boostPercent(boost) >= 100
        }
        try assertDriverInset(in: app)
        XCUIRemote.shared.press(.playPause)
        try expect("Play Pause must boost without using camera controls", timeout: 2, in: app) {
            boost.label == "Stop boost"
        }
        XCUIRemote.shared.press(.playPause)
        try expect("Second Play Pause releases boost", in: app) { boost.label == "Boost" }
        screenshot("TV Race Day solo")
        try expect("Solo can finish without a second player", timeout: 180, in: app) {
            app.buttons["race-rematch"].exists
        }
        screenshot("TV Race Day result")
        try select(app.buttons["race-rematch"], in: app)
        try expect("Rematch returns to the starting grid", timeout: 25, in: app) { boost.exists }
        try leaveRace(in: app)
        try expect("Back preserves the grid", in: app) { track.exists && track.label == "Sunbeam Sprint" }
        XCTAssertEqual(app.staticTexts["tv-grid-car"].label, "Banana Bolt")
        try returnHome(app)
    }

    func testRaceDayFourCarGridFromWorkshop() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        _ = try enterWorkshop(app)
        try select(app.buttons["tv-home-raceDay"], in: app)
        try select(app.buttons["tv-grid-robots-3"], in: app)
        try select(app.buttons["tv-grid-start"], in: app)
        try expect("The selected grid must have a human and three distinct bots", timeout: 30, in: app) {
            ["Fire Chief", "Crusher", "Zapp", "Oobi-Bot"].allSatisfy { app.staticTexts[$0].exists }
        }
        let camera = app.buttons["race-camera"]
        try assertDriverInset(in: app)
        let carEdges = ["Fire Chief", "Crusher", "Zapp", "Oobi-Bot"].map { app.staticTexts[$0].frame.maxX }
        XCTAssertLessThan((carEdges.max() ?? 0) + 16, camera.frame.minX)
        screenshot("TV Race Day four-car launch")
        try leaveRace(in: app)
        try expect("Back keeps the selected race size", in: app) {
            app.buttons["tv-grid-robots-3"].exists && app.buttons["tv-grid-robots-3"].isSelected
        }
        try returnHome(app)
    }

    func testRaceDayTwoLocalPlayersCanAddUpToTwoBots() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        _ = try enterWorkshop(app)
        try select(app.buttons["tv-home-raceDay"], in: app)
        try select(app.buttons["tv-grid-player-count-2"], in: app)
        XCTAssertTrue(app.buttons["tv-grid-player-count-2"].isSelected)
        XCTAssertFalse(app.buttons["tv-grid-robots-3"].exists)
        XCTAssertTrue(app.buttons["tv-grid-robots-0"].isSelected)
        let car = app.staticTexts["tv-grid-car"]
        let firstChoice = car.label
        try select(app.buttons["tv-grid-player-2-setup"], in: app)
        try select(app.buttons["tv-grid-car-next"], in: app)
        let secondChoice = car.label
        XCTAssertNotEqual(firstChoice, secondChoice)
        try select(app.buttons["tv-grid-player-1-setup"], in: app)
        XCTAssertEqual(car.label, firstChoice)
        try select(app.buttons["tv-grid-player-2-setup"], in: app)
        XCTAssertEqual(car.label, secondChoice)
        try select(app.buttons["tv-grid-robots-1"], in: app)
        XCTAssertTrue(app.buttons["tv-grid-robots-1"].isSelected)
        try select(app.buttons["tv-grid-robots-2"], in: app)
        XCTAssertTrue(app.buttons["tv-grid-robots-2"].isSelected)
        screenshot("Race Day selects two local seats and two bots")
        try select(app.buttons["tv-grid-start"], in: app)
        let botNames = ["Crusher", "Zapp", "Oobi-Bot"]
        try expect("Both local boost controls and two bot cars appear on the grid", timeout: 60, in: app) {
            app.buttons["race-boost"].exists
                && app.descendants(matching: .any)["race-boost-2"].firstMatch.exists
                && app.staticTexts[firstChoice].exists && app.staticTexts[secondChoice].exists
                && botNames.filter { app.staticTexts[$0].exists }.count == 2
        }
        screenshot("Race Day four-car grid with two local players")
    }

    func testTVLobbyShowcaseKeepsLobbyResponsive() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        _ = try enterWorkshop(app)
        try select(app.buttons["tv-home-iPad"], in: app)
        let guide = app.staticTexts["nearby-host-guide"]
        try expect("The empty lobby must remain usable while tracks are showcased", timeout: 15, in: app) {
            guide.exists
        }
        screenshot("Scoped lobby - first showcase")
        settle(11) // exceeds the 9-second showcase dwell
        XCTAssertTrue(guide.exists)
        screenshot("Scoped lobby - next showcase")
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(guide.exists, "Play/pause without a player/design must leave the lobby open")
        try returnHome(app)
        XCTAssertTrue(app.buttons["tv-home-iPad"].exists)
        try select(app.buttons["tv-home-iPad"], in: app)
        try expect("Reopening must create a responsive fresh lobby", timeout: 15, in: app) { guide.exists }
        screenshot("Scoped lobby - reopened")
    }

    func testPitLaneLaunchRoutesAndRacerManagement() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        let play = app.buttons["launch-play"]
        let manage = app.buttons["tv-profile-manage"]
        let add = app.buttons["tv-new-profile"]
        let racers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv-profile-pick-'"))
        try expect("Play should be the default on a fresh Apple TV", in: app) { play.exists && play.hasFocus }
        XCTAssertFalse(manage.exists)
        screenshot("Pit lane 1 - first run")

        try select(app.buttons["launch-settings"], in: app)
        XCTAssertTrue(app.buttons["game-setting-followMyCar"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        try select(app.buttons["launch-race-day"], in: app)
        XCTAssertTrue(app.buttons["tv-grid-player-count-2"].waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.menu)

        // These are real sheet-created throwaway profiles in a private store.
        for count in 1...2 {
            try select(add, in: app)
            try select(app.buttons["tv-profile-create"], in: app)
            try select(app.buttons["tv-switch-profile"], in: app)
            try expect("Every saved profile is available on the next visit", in: app) {
                racers.count == count && play.hasFocus
            }
        }
        settle(0.35)
        screenshot("Pit lane 2 - local racers")
        let recent = racers.element(boundBy: 0).identifier
        let other = racers.element(boundBy: 1).identifier
        let card = app.buttons[recent]
        XCTAssertEqual(card.value as? String, "Last played")
        try focus(app.buttons[other], in: app)
        XCTAssertFalse(app.buttons["Remove Profile"].exists)
        screenshot("Pit lane 3 - remote focus")

        try select(manage, in: app)
        XCTAssertFalse(add.exists)
        try select(card, in: app)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 4))
        screenshot("Pit lane 4 - removal requires confirmation")
        XCUIRemote.shared.press(.menu)
        // The native alert leaves AX before its dismissal animation restores
        // focus. Don't send the next Back command to the departing alert.
        try expect("Cancel leaves the roster intact and returns focus", in: app) {
            !app.alerts.firstMatch.exists && racers.count == 2 && card.hasFocus
        }
        settle(0.45)
        XCUIRemote.shared.press(.menu)
        try expect("Back exits management rather than leaving the app", in: app) { add.exists }

        try select(manage, in: app)
        try select(card, in: app)
        try expect("The alert defaults to Cancel", in: app) {
            app.alerts.firstMatch.exists && focusedControl(in: app)?.label == "Cancel"
        }
        try confirmAlert(in: app, safe: "Cancel", action: "Remove")
        try expect("The confirmed profile alone is removed", in: app) {
            racers.count == 1 && !card.exists && app.buttons[other].exists && add.exists
        }
        app.terminate()
        app.launch()
        try select(app.buttons[other], in: app)
        XCTAssertTrue(app.buttons["tv-home-car"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["tv-home-iPad"].exists)
    }

    func testPitLaneGuestPlayWithRemote() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        let play = app.buttons["launch-play"]
        try expect("A guest can start by pressing Select", in: app) { play.exists && play.hasFocus }
        XCUIRemote.shared.press(.select)
        try expect("The guest goes straight to a real race", timeout: 45, in: app) {
            app.buttons["race-boost"].exists
        }
    }

    func testPocketLandingAnimatedPreviewsAndRemoteFocus() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        let play = app.buttons["launch-play"]
        try expect("The ordinary guest launch starts on Play", in: app) {
            play.exists && play.hasFocus && app.buttons["launch-race-day"].exists
        }
        screenshot("Landing - cold launch")
        try select(app.buttons["tv-new-profile"], in: app)
        XCTAssertTrue(app.textFields["tv-profile-name"].waitForExistence(timeout: 8))
        // The native text field uses word capitalization as its input trait;
        // saving the generated name must not require opening the keyboard.
        try select(app.buttons["tv-profile-create"], in: app)
        try expect("Creating a racer opens the workshop", in: app) {
            app.buttons["tv-home-quickPlay"].exists && app.buttons["tv-home-quickPlay"].isHittable
        }
        settle(0.6) // profile sheet dismissal must finish before measuring frames
        let ids = ["quickPlay", "raceDay", "iPad", "robot", "car", "track", "twoPlayer", "garage", "racers"]
        let screen = app.frame
        let buttons = ids.map { app.buttons["tv-home-\($0)"] }
        for (index, target) in buttons.enumerated() {
            XCTAssertTrue(target.exists && target.isHittable, ids[index])
            XCTAssertTrue(screen.contains(target.frame), ids[index])
            for other in buttons.dropFirst(index + 1) {
                XCTAssertFalse(target.frame.intersects(other.frame))
            }
        }
        let byID = Dictionary(uniqueKeysWithValues: zip(ids, buttons))
        func area(_ id: String) -> CGFloat {
            let frame = byID[id]!.frame
            return frame.width * frame.height
        }
        let largestSecondary = ["raceDay", "iPad", "robot", "twoPlayer", "garage", "racers"]
            .map(area).max()!
        XCTAssertGreaterThan(area("quickPlay"), 2 * largestSecondary,
                             "The immediate play entrance must visually lead the menu")
        for id in ["car", "track"] {
            XCTAssertGreaterThan(area(id), 1.25 * largestSecondary,
                                 "Frequently used creative actions must outweigh supporting routes")
        }
        try focus(buttons[0], in: app)
        screenshot("Landing - full workshop first previews")
        settle(10)
        XCTAssertTrue(buttons[0].hasFocus, "Rotating the art must not move the remote focus")
        screenshot("Landing - full workshop next previews")
        for target in buttons { try focus(target, in: app) }
        try focus(app.buttons["home-settings"], in: app)
        try select(app.buttons["tv-switch-profile"], in: app)
        XCTAssertTrue(play.waitForExistence(timeout: 8))
    }

    func testPocketStuntLabHomeMenu() throws {
        let app = launch(["-HWTestSession", UUID().uuidString, "-game.animations", "NO"])
        defer { app.terminate() }
        let profile = try enterWorkshop(app)
        let ids = ["quickPlay", "raceDay", "car", "track", "robot", "garage", "twoPlayer", "racers", "iPad"]
        let buttons = ids.map { app.buttons["tv-home-\($0)"] }
        let bounds = app.frame
        for (index, button) in buttons.enumerated() {
            XCTAssertTrue(button.exists && button.isHittable, ids[index])
            XCTAssertTrue(bounds.contains(button.frame), ids[index])
        }
        for (i, left) in buttons.enumerated() {
            for right in buttons.dropFirst(i + 1) {
                XCTAssertFalse(left.frame.intersects(right.frame), "Menu actions may not overlap")
            }
        }

        try focus(app.buttons["tv-home-raceDay"], in: app)
        settle(2)
        screenshot("Pocket Stunt Lab — home menu")
        try select(app.buttons["home-settings"], in: app)
        XCTAssertTrue(app.buttons["game-setting-followMyCar"].waitForExistence(timeout: 8))
        try returnHome(app)
        try select(app.buttons["tv-switch-profile"], in: app)
        try enterWorkshop(app, profileID: profile)
        try select(app.buttons["tv-home-quickPlay"], in: app)
        try expect("Quick Play starts the existing race", timeout: 30, in: app) {
            app.descendants(matching: .any)["race-driver-inset"].firstMatch.exists
        }
        try leaveRace(in: app)
        try expect("Back returns to the workshop", in: app) { app.buttons["tv-home-quickPlay"].exists }
    }

    func testTV01WorkshopRoutesAndLocalProfile() throws {
        let app = launch()
        screenshot("TV01 - Choose a local player")
        _ = try enterWorkshop(app)
        screenshot("TV02 - Apple TV workshop")
        for tile in ["quickPlay", "raceDay", "car", "track", "robot", "garage", "twoPlayer", "racers", "iPad"] {
            XCTAssertTrue(app.buttons["tv-home-\(tile)"].exists, "The TV workshop is missing \(tile)")
        }

        try select(app.buttons["tv-home-track"], in: app)
        try expect("Build a Track must open the native TV builder", in: app) {
            app.buttons["tvTrackAppend-straight"].exists
        }
        try returnHome(app)
        try select(app.buttons["tv-home-robot"], in: app)
        for difficulty in ["Easy", "Medium", "Hard"] {
            XCTAssertTrue(button(difficulty, in: app).exists)
        }
        try returnHome(app)
        try select(app.buttons["tv-home-iPad"], in: app)
        try expect("The TV must advertise its local iPad race lobby", in: app) {
            app.staticTexts["nearby-host-guide"].exists
        }
        screenshot("TV03 - Race with a nearby iPad")
        try returnHome(app)
        try select(app.buttons["tv-home-quickPlay"], in: app)
        try expect("Quick Play must create a playable local race", timeout: 30, in: app) {
            app.descendants(matching: .any)["race-driver-inset"].firstMatch.exists
        }
        try leaveRace(in: app)
        try expect("Menu must return Quick Play to the workshop", in: app) {
            app.buttons["tv-home-quickPlay"].exists
        }
    }

    func testTV02CarToolsSaveAndColdGarageReopen() throws {
        let session = ["-HWTestSession", UUID().uuidString, "-game.animations", "NO"]
        let app = launch(session)
        _ = try enterWorkshop(app)
        try select(app.buttons["tv-home-garage"], in: app)
        let oldCars = identifiers(prefix: "tv-garage-car-", in: app)
        try returnHome(app)
        try select(app.buttons["tv-home-car"], in: app)

        try select(app.buttons["tv-car-tab-paint"], in: app)
        try select(button("Color, Red", in: app), in: app)
        XCTAssertTrue(button("Color, Red", in: app).isSelected, "Selecting red must change the car paint")
        try select(button("Metallic", in: app), in: app)
        XCTAssertTrue(button("Metallic", in: app).isSelected)
        screenshot("TV04 - Paint a car with the remote")

        try select(app.buttons["tv-car-tab-livery"], in: app)
        try select(button("Flames", in: app), in: app)
        try expect("Choosing a livery must reveal its editable pattern size", in: app) {
            button("Increase Pattern Size", in: app).exists
        }
        try select(button("Increase Pattern Size", in: app), in: app)
        XCTAssertTrue(app.staticTexts["Pattern Size, 1.1×"].exists)
        screenshot("TV05 - Flame livery and its inspector")

        try select(app.buttons["tv-car-tab-stickers"], in: app)
        XCTAssertTrue(button("Sticker Color, Black", in: app).isSelected, "The first decal should contrast with white flames")
        try select(button("Star", in: app), in: app)
        XCTAssertTrue(app.staticTexts["Sticker, 1 / 1"].exists, "Select must place the sticker without a second Add step")
        try select(button("Increase Position Across", in: app), in: app)
        XCTAssertTrue(app.staticTexts["Position Across, 52%"].exists)
        screenshot("TV06 - Place and move a sticker")

        try select(app.buttons["tv-car-tab-driver"], in: app)
        XCTAssertTrue(button("Edit My Racer", in: app).exists)
        XCTAssertFalse(app.buttons["tv-car-tab-draw"].exists)
        screenshot("TV07 - Driver follows Stickers in the car workshop")

        try select(saveButton("Save Car", in: app), in: app)
        try expect("Save Car must report a successful persistent save", in: app) {
            saveButton("Save Car", in: app).label.contains("Saved")
        }
        try returnHome(app)
        try select(app.buttons["tv-home-garage"], in: app)
        let newCars = identifiers(prefix: "tv-garage-car-", in: app).subtracting(oldCars)
        try require(newCars.count == 1, "Save must create exactly one new personal garage car, found \(newCars)", in: app)
        let savedID = try XCTUnwrap(newCars.first)
        screenshot("TV08 - Saved car in the garage")

        app.terminate()
        app.launchArguments = ["--garage"] + session
        app.launch()
        try select(app.buttons[savedID], in: app)
        try select(app.buttons["tv-garage-edit-car"], in: app)
        try select(app.buttons["tv-car-tab-paint"], in: app)
        XCTAssertFalse(app.buttons["tv-car-tab-draw"].exists)
        XCTAssertTrue(button("Color, Red", in: app).isSelected, "Body paint must survive a cold launch")
        XCTAssertTrue(button("Metallic", in: app).isSelected, "Paint finish must survive a cold launch")
        try select(app.buttons["tv-car-tab-livery"], in: app)
        XCTAssertTrue(app.staticTexts["Pattern Size, 1.1×"].exists, "Livery size must survive a cold launch")
        try select(app.buttons["tv-car-tab-stickers"], in: app)
        XCTAssertTrue(app.staticTexts["Sticker, 1 / 1"].exists)
        XCTAssertTrue(app.staticTexts["Position Across, 52%"].exists, "Sticker position must survive a cold launch")
        XCTAssertTrue(button("Star", in: app).isSelected)
        try select(app.buttons["tv-remove-sticker"], in: app)
        try focus(button("Heart", in: app), in: app)
        try select(saveButton("Save Car", in: app), in: app)
        try expect("Save after removal must succeed", in: app) {
            saveButton("Save Car", in: app).label.contains("Saved")
        }
        app.terminate()
        app.launch()
        try select(app.buttons[savedID], in: app)
        try select(app.buttons["tv-garage-edit-car"], in: app)
        try select(app.buttons["tv-car-tab-stickers"], in: app)
        XCTAssertTrue(app.buttons["tv-no-sticker"].exists, "Removal must persist without saving a preview")
        XCTAssertFalse(app.buttons["tv-remove-sticker"].exists)
    }

    func testTVStickerFocus() throws {
        let app = launch(["--customizer", "-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        let tab = app.buttons["tv-car-tab-stickers"]
        let none = app.buttons["tv-no-sticker"]
        let star = button("Star", in: app)
        let heart = button("Heart", in: app)
        let preview = app.staticTexts["tv-sticker-preview"]
        let undo = button("Undo", in: app)
        try select(tab, in: app)
        try focus(none, in: app)
        settle(0.65)
        screenshot("Sticker 1 - No Sticker")
        try focus(star, in: app)
        try expect("Focus should preview the star", in: app) { preview.exists && preview.label.contains("Star") }
        settle(0.65)
        screenshot("Sticker 2 - Star before Select")
        try focus(heart, in: app)
        XCTAssertTrue(preview.label.contains("Heart"))
        XCTAssertFalse(undo.isEnabled)
        XCTAssertFalse(app.buttons["tv-add-sticker"].exists)
        try select(none, in: app)
        XCTAssertFalse(preview.exists)
        XCTAssertFalse(undo.isEnabled)
        try focus(star, in: app)
        try select(app.buttons["tv-car-tab-driver"], in: app)
        try select(tab, in: app)
        XCTAssertTrue(none.exists)
        XCTAssertFalse(undo.isEnabled)
        try select(star, in: app)
        XCTAssertTrue(star.isSelected)
        XCTAssertTrue(undo.isEnabled)
        XCTAssertFalse(preview.exists)
        settle(0.65)
        screenshot("Sticker 3 - Star after Select")
        try focus(heart, in: app)
        XCTAssertTrue(star.isSelected && !heart.isSelected)
        try focus(tab, in: app)
        XCTAssertTrue(star.isSelected && !preview.exists)
        try select(heart, in: app)
        XCTAssertTrue(heart.isSelected && app.staticTexts["Sticker, 1 / 1"].exists)
        try select(undo, in: app)
        XCTAssertTrue(star.isSelected)
        try select(app.buttons["tv-new-sticker"], in: app)
        try expect("New starts a separate preview", in: app) { preview.exists && preview.label.contains("Star") }
        XCUIRemote.shared.press(.right)
        try expect("Right previews the next sticker", in: app) { preview.exists && preview.label.contains("Heart") }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Sticker, 2 / 2"].exists)
        try select(app.buttons["tv-remove-sticker"], in: app)
        XCTAssertTrue(star.isSelected && app.staticTexts["Sticker, 1 / 1"].exists)
        try select(app.buttons["tv-remove-sticker"], in: app)
        XCTAssertTrue(none.exists)
        try select(undo, in: app)
        XCTAssertTrue(star.isSelected)
    }

    func testTVSelectedChassisAndTireStats() throws {
        let app = launch(["--customizer", "-game.animations", "NO"])
        try select(app.buttons["tv-car-tab-chassis"], in: app)
        let formula = app.buttons["tv-chassis-balancedFormula"]
        try select(formula, in: app)
        XCTAssertTrue(formula.hasFocus && formula.isSelected)
        screenshot("TV - Selected Formula speed and weight")
        try select(app.buttons["tv-car-tab-tires"], in: app)
        let standard = app.buttons["tv-tire-standard"]
        try select(standard, in: app)
        XCTAssertTrue(standard.hasFocus && standard.isSelected)
        screenshot("TV - Selected Standard speed and grip")
    }

    func testTVWindowsColorAndTintDoNotRepaintBody() throws {
        let app = launch(["--customizer", "--demo-design", "-game.animations", "NO"])
        try select(app.buttons["tv-car-tab-paint"], in: app)
        try select(app.buttons["Windows"], in: app)
        try select(button("Color, Purple", in: app), in: app)
        try select(app.buttons["window-tint-light"], in: app)
        XCTAssertTrue(button("Color, Purple", in: app).isSelected)
        XCTAssertTrue(app.buttons["window-tint-light"].isSelected)
        screenshot("TV - Violet glass, light")
        try select(app.buttons["window-tint-dark"], in: app)
        XCTAssertTrue(app.buttons["window-tint-dark"].isSelected)
        screenshot("TV - Violet glass, dark")
        // The Body tab has the same text; select the paint chip by identifier.
        try select(app.buttons.matching(NSPredicate(format: "identifier == 'Body'")).firstMatch, in: app)
        XCTAssertTrue(button("Color, Blue", in: app).isSelected)
        XCTAssertTrue(button("Sparkle", in: app).isSelected)
    }

    func testTVTrackBackUndoesOnlyAdditionsAndThenReturnsHome() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        try enterWorkshop(app)
        try select(app.buttons["tv-home-track"], in: app)
        try select(app.buttons["tvTrackAppend-straight"], in: app)
        try select(app.buttons["tvTrackAppend-curve90R"], in: app)
        XCTAssertTrue(app.staticTexts["3 pieces"].exists)
        screenshot("TV Editor - two additions")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.staticTexts["2 pieces"].waitForExistence(timeout: 5))
        screenshot("TV Editor - Back removed the bend")
        try select(app.buttons["tvTrackClose"], in: app)
        XCTAssertTrue(app.buttons["Keep building"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["Keep building"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["2 pieces"].exists)
        try select(app.buttons["tvTrackAppendPortal"], in: app)
        try select(app.buttons["tvTrackMoveCursor"], in: app)
        try focus(app.buttons["tvTrackRemoteCursor"], in: app)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tvTrackCancelPortal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["4 pieces"].exists)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["tvTrackAppendPortal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["4 pieces"].exists)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.staticTexts["2 pieces"].waitForExistence(timeout: 5))
        try select(app.buttons["tvTrackSection-Camera"], in: app)
        try select(app.buttons["tvTrackOrbitLeft"], in: app)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.staticTexts["1 piece"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tvTrackOrbitLeft"].exists)
        try returnHome(app)
    }

    func testTVTrackSaveUpdatesOnlyTheEditedLibraryRecord() throws {
        let app = launch(["--trackbuilder", "-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        try select(app.buttons["tvTrackSection-Worlds"], in: app)
        try select(app.buttons["tvTrackWorld-candy"], in: app)
        XCTAssertTrue(app.staticTexts["54 pieces"].exists)
        XCTAssertFalse(app.buttons["race-share"].exists)
        XCTAssertEqual(app.buttons["tvTrackSave"].label, "Save")
        try select(app.buttons["tvTrackSave"], in: app)
        XCTAssertTrue(app.staticTexts["Saved Sugar Twist"].waitForExistence(timeout: 5))
        try select(app.buttons["tvTrackSection-Library"], in: app)
        XCTAssertEqual(app.buttons["tvTrackLibrarySave"].label, "Save")
        let original = identifiers(prefix: "tvTrackLoad-", in: app)
        XCTAssertEqual(original.count, 1)
        let saved = try XCTUnwrap(original.first)
        try select(app.buttons["tvTrackLibrarySave"], in: app)
        XCTAssertEqual(identifiers(prefix: "tvTrackLoad-", in: app), original)
        try select(app.buttons[saved], in: app)
        try select(app.buttons["tvTrackSection-Worlds"], in: app)
        try select(app.buttons["tvTrackEmptyWorld"], in: app)
        XCTAssertTrue(app.buttons["tvTrackEmptyWorld"].label.contains("On"))
        try select(app.buttons["tvTrackSave"], in: app)
        XCTAssertTrue(app.staticTexts["Saved Sugar Twist"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        try select(app.buttons["tvTrackSection-Library"], in: app)
        XCTAssertEqual(identifiers(prefix: "tvTrackLoad-", in: app), original)
        try select(app.buttons[saved], in: app)
        XCTAssertTrue(app.staticTexts["54 pieces"].exists)
        XCTAssertFalse(app.buttons["race-share"].exists)
        try select(app.buttons["tvTrackSection-Worlds"], in: app)
        XCTAssertTrue(app.buttons["tvTrackEmptyWorld"].label.contains("On"))
        screenshot("TV Editor - one saved Sugar Twist after relaunch")
    }

    func testTV03GhostTrackWorldSaveAndColdLibraryLoad() throws {
        let app = launch(["--trackbuilder"])
        try require(app.buttons["tvTrackSave"].waitForExistence(timeout: 8), "The track footer must expose Save", in: app)
        XCTAssertFalse(app.buttons["tvTrackSave"].isEnabled, "An unfinished track must not be saved as raceable")
        try select(app.buttons["tvTrackGhostMode"], in: app)
        XCTAssertTrue(app.buttons["tvTrackGhostMode"].label.contains("On"))
        try select(app.buttons["tvTrackAppend-straight"], in: app)
        try select(app.buttons["tvTrackGhostMode"], in: app)
        for _ in 0..<3 { try select(app.buttons["tvTrackAppend-straight"], in: app) }
        try select(app.buttons["tvTrackAppend-finishGate"], in: app)
        XCTAssertTrue(app.staticTexts["6 pieces"].exists)
        XCTAssertFalse(app.buttons["tvTrackAppend-straight"].exists, "A finished sprint must reject another piece")
        XCTAssertTrue(app.buttons["tvTrackRemoveFinish"].isEnabled)
        screenshot("TV09 - Build a finished track with a ghost stretch")

        try select(button("Worlds", in: app), in: app)
        XCTAssertTrue(button("Worlds", in: app).isSelected)
        try select(app.buttons["tvTrackWorld-candy"], in: app)
        try select(app.buttons["tvTrackEmptyWorld"], in: app)
        XCTAssertTrue(app.buttons["tvTrackEmptyWorld"].label.contains("On"))
        screenshot("TV10 - Choose a world and its scenery mode")
        try select(button("Camera", in: app), in: app)
        try select(app.buttons["tvTrackOrbitLeft"], in: app)
        try select(app.buttons["tvTrackZoomIn"], in: app)
        try select(app.buttons["tvTrackPanRight"], in: app)
        screenshot("TV11 - Look around the track with the remote")

        try select(app.buttons["tvTrackSave"], in: app)
        try expect("Saving must report the saved track name", in: app) {
            status(prefix: "Saved ", in: app).exists
        }
        let savedName = String(status(prefix: "Saved ", in: app).label.dropFirst("Saved ".count))
        try select(button("Library", in: app), in: app)
        let savedTrack = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tvTrackLoad-' AND label CONTAINS %@", savedName)).firstMatch
        try require(savedTrack.exists, "The saved track must appear in the library", in: app)
        let savedID = savedTrack.identifier
        screenshot("TV14 - Saved tracks and starter tracks")
        app.terminate()
        app.launchArguments = ["--trackbuilder"]
        app.launch()
        try select(button("Library", in: app), in: app)
        try select(app.buttons[savedID], in: app)
        XCTAssertTrue(app.staticTexts["6 pieces"].exists, "Loading must restore the complete saved path")
        XCTAssertTrue(app.staticTexts["Loaded \(savedName)"].exists)
        try select(button("Worlds", in: app), in: app)
        XCTAssertTrue(app.buttons["tvTrackEmptyWorld"].label.contains("On"), "World options must survive a cold launch")
        try select(button("Pieces", in: app), in: app)
        try select(app.buttons["tvTrackPiece-1"], in: app)
        XCTAssertEqual(app.buttons["tvTrackSelectedGhost"].label, "Make solid", "The saved ghost flag must load on its original piece")
    }

    func testWorldRaceSave() throws { try raceSave("day", title: "Sunbeam Sprint", pieces: "72 pieces") }
    func testTerrainRaceSave() throws { try raceSave("space", title: "Binary Orbit", pieces: "102 pieces") }
    func testCandyRaceSave() throws { try raceSave("candy", title: "Sugar Twist", pieces: "54 pieces") }
    func testCanyonRaceSave() throws { try raceSave("canyon", title: "Mesa Plunge", pieces: "219 pieces") }

    /// Focused real workshop/race entry for the clearance fix. Long full
    /// races remain covered by testCanyonRaceSave and testSkyweaverRace.
    func testTerrainClearanceWorkshopRaceEntry() throws {
        let app = launch(["--trackbuilder"])
        try select(button("Worlds", in: app), in: app)
        let canyon = app.buttons["tvTrackWorld-canyon"]
        if !canyon.exists {
            try focus(app.buttons["tvTrackWorld-candy"], in: app)
            for _ in 0..<16 {
                if canyon.exists { break }
                XCUIRemote.shared.press(.down)
                settle(0.24)
            }
        }
        try select(canyon, in: app)
        XCTAssertTrue(app.staticTexts["219 pieces"].waitForExistence(timeout: 10))
        settle(4)
        screenshot("Terrain clearance - Mesa Plunge workshop")
        try select(button("Race it!", in: app), in: app)
        try expect("Mesa Plunge must enter a real moving race", timeout: 40, in: app) {
            let speed = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'm/s'")).firstMatch
            return speed.exists && (Double(speed.label.prefix { $0.isNumber || $0 == "." }) ?? 0) > 0.2
        }
        let camera=app.buttons["race-camera"]
        if camera.value as? String == "Driver View" { try select(camera, in: app) }
        settle(8)
        screenshot("Terrain clearance - actual Mesa Plunge chase")
        settle(8)
        screenshot("Terrain clearance - continued Mesa Plunge race")
        XCUIRemote.shared.press(.menu)
        try expect("Menu returns to the exact editable course", timeout: 15, in: app) {
            app.staticTexts["219 pieces"].exists && button("Race it!", in: app).isEnabled
        }
    }


    private func raceSave(_ world: String, title: String, pieces: String) throws {
        let caption = world == "canyon" ? "World Mesa TV" : "World TV"
        let app = launch(["--trackbuilder"])
        try select(button("Library", in: app), in: app)
        let previous = identifiers(prefix: "tvTrackLoad-", in: app)
        try select(button("Worlds", in: app), in: app)
        // Later rows of the world grid are lazy. Scroll with the remote
        // until a real target exists instead of querying unloaded buttons.
        let choice = app.buttons["tvTrackWorld-" + world]
        if !choice.exists {
            try focus(app.buttons["tvTrackWorld-candy"], in: app)
            for _ in 0..<16 {
                if choice.exists { break }
                XCUIRemote.shared.press(.down)
                settle(0.24)
            }
        }
        try select(choice, in: app)
        XCTAssertTrue(app.staticTexts[pieces].waitForExistence(timeout: 6))
        settle(3)
        screenshot(caption + " " + title)
        try select(button("Race it!", in: app), in: app)
        try expect("Race is moving", timeout: 30, in: app) {
            let speed = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'm/s'")).firstMatch
            return speed.exists && (Double(speed.label.prefix { $0.isNumber || $0 == "." }) ?? 0) > 0.2
        }
        try assertDriverInset(in: app)
        for shot in 1...(world == "canyon" ? 12 : 6) {
            settle(world == "canyon" ? 6 : 3)
            screenshot("\(caption) race \(shot)")
        }
        try expect("Finish the race", timeout: world == "canyon" ? 620 : 180, in: app) { app.buttons["race-rematch"].exists }
        XCTAssertTrue(app.staticTexts["Top speed"].exists)
        screenshot("\(caption) finish")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.staticTexts[pieces].waitForExistence(timeout: 10))
        try select(button("Style", in: app), in: app)
        try select(app.buttons["style-Road-ocean"], in: app)
        try select(app.buttons["style-apply"], in: app)
        try select(app.buttons["tvTrackSave"], in: app)
        try expect("Saved starter copy", in: app) {
            status(prefix: "Saved " + title, in: app).exists
        }
        try select(button("Library", in: app), in: app)
        let saved = try XCTUnwrap(identifiers(prefix: "tvTrackLoad-", in: app).subtracting(previous).first)
        app.terminate()
        app.launch()
        try select(button("Library", in: app), in: app)
        try select(app.buttons[saved], in: app)
        XCTAssertTrue(app.staticTexts[pieces].exists)
        XCTAssertTrue(app.staticTexts["Loaded " + title].exists)
        XCTAssertTrue(button("Race it!", in: app).isEnabled)
        settle(3)
        screenshot("\(caption) reopened")
    }

    func testSkyweaverStyle() throws {
        let app = launch(["--trackbuilder"])
        try select(button("Library", in: app), in: app)
        try select(app.buttons["tvTrackPreset-534B5957-4541-4000-8000-000000000001"], in: app)
        try select(button("Style", in: app), in: app)
        for id in ["Road-ocean","Guards-lemon","Supports-cherry","lines-edges","decal-arrows","apply"] {
            try select(app.buttons["style-" + id], in: app)
        }
        settle(2)
        screenshot("Skyweaver TV paint")
        try select(app.buttons["style-undo"], in: app)
        XCTAssertTrue(app.staticTexts["Custom"].exists)
    }

    func testSkyweaverRace() throws {
        let app = launch(["--trackbuilder"])
        try select(button("Library", in: app), in: app)
        try select(app.buttons["tvTrackPreset-534B5957-4541-4000-8000-000000000001"], in: app)
        XCTAssertTrue(app.staticTexts["53 pieces"].exists)
        settle(4)
        screenshot("Skyweaver TV overview")
        try select(button("Race it!", in: app), in: app)
        try expect("Race is moving", timeout: 25, in: app) {
            let speed = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'm/s'")).firstMatch
            return speed.exists && (Double(speed.label.prefix { $0.isNumber || $0 == "." }) ?? 0) > 0.2
        }
        try assertDriverInset(in: app)
        for shot in 1...10 {
            settle(2)
            screenshot("Skyweaver TV race \(shot)")
        }
        try expect("Finish the whole race", timeout: 420, in: app) { app.buttons["race-rematch"].exists }
        XCTAssertTrue(app.staticTexts["Top speed"].exists)
        screenshot("Skyweaver TV finish")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.staticTexts["53 pieces"].waitForExistence(timeout: 10))
        settle(2)
        screenshot("Skyweaver TV returned")
    }

    func testMidwayRemotePlacementAndRace() throws {
        let app = launch(["--trackbuilder"])
        try select(button("Library", in: app), in: app)
        try select(app.buttons["tvTrackPreset-4D494457-4159-4000-8000-000000000001"], in: app)
        XCTAssertTrue(app.staticTexts["13 pieces"].exists)
        try select(button("Decorate", in: app), in: app)
        try select(button("Midway", in: app), in: app)
        settle(2)
        screenshot("Midway Apple TV workshop")
        try select(app.buttons["tvTrackDecoration-midway-star-gate"], in: app)
        try select(app.buttons["tvTrackMoveCursor"], in: app)
        try focus(app.buttons["tvTrackRemoteCursor"], in: app)
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.select)
        try expect("Place a Midway gate from the remote", in: app) {
            app.staticTexts["Decoration placed"].exists
        }
        try select(app.buttons["tvTrackRotateDecoration"], in: app)
        try select(app.buttons["tvTrackPaint"], in: app)
        XCTAssertTrue(app.buttons["tvTrackPaint"].label.contains("Lagoon"))
        try select(button("Race it!", in: app), in: app)
        try expect("Midway must launch a race", in: app) {
            app.descendants(matching: .any)["race-driver-inset"].firstMatch.exists
        }
        try assertDriverInset(in: app)
        let speed = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'm/s'")).firstMatch
        try expect("Race through the Midway in chase view", timeout: 25, in: app) {
            speed.exists && (Double(speed.label.prefix { $0.isNumber || $0 == "." }) ?? 0) > 0.2
        }
        settle(6)
        screenshot("Midway Apple TV race")
    }

    func testTV04PortalAndDecorationUseDirectionalCursor() throws {
        let app = launch(["--trackbuilder"])
        try select(app.buttons["tvTrackAppend-straight"], in: app)
        try select(app.buttons["tvTrackAppendPortal"], in: app)
        try require(app.buttons["tvTrackSave"].waitForExistence(timeout: 8), "The portal editor must retain Save", in: app)
        XCTAssertFalse(app.buttons["tvTrackSave"].isEnabled, "A pending portal exit must block saving")
        try select(app.buttons["tvTrackMoveCursor"], in: app)
        let cursor = app.buttons["tvTrackRemoteCursor"]
        try focus(cursor, in: app)
        XCUIRemote.shared.press(.left)
        XCUIRemote.shared.press(.left)
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(cursor.hasFocus, "Directional cursor input must keep focus on Place here")
        screenshot("TV13 - Position a portal exit with the remote")
        XCUIRemote.shared.press(.select)
        try expect("Select must place the portal exit", in: app) {
            app.staticTexts["Portal exit placed"].exists
        }
        XCTAssertTrue(app.staticTexts["4 pieces"].exists, "Portal placement must retain its paired entry and exit")

        try select(button("Decorate", in: app), in: app)
        try select(app.buttons["tvTrackDecoration-street-straight"], in: app)
        try select(app.buttons["tvTrackMoveCursor"], in: app)
        try focus(cursor, in: app)
        XCUIRemote.shared.press(.left)
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(cursor.hasFocus)
        XCUIRemote.shared.press(.select)
        try expect("The decoration must be placed, rather than only selected in the box", in: app) {
            app.staticTexts["Decoration placed"].exists
        }
        try select(app.buttons["tvTrackRotateDecoration"], in: app)
        screenshot("TV12 - Place and rotate world decorations")
        try select(app.buttons["tvTrackCancelDecoration"], in: app)
        XCTAssertTrue(app.buttons["tvTrackPlacedDecoration-0"].exists)
        try select(app.buttons["tvTrackPlacedDecoration-0"], in: app)
        try select(app.buttons["tvTrackRemoveDecoration"], in: app)
        XCTAssertFalse(app.buttons["tvTrackPlacedDecoration-0"].exists, "Removing the selected decoration must update the placed list")
    }

    func testTVTrackAutoDecorateAndUndoWithRemote() throws {
        let app = launch(["--trackbuilder", "-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        try select(app.buttons["tvTrackSection-Worlds"], in: app)
        try select(app.buttons["tvTrackWorld-candy"], in: app)
        try select(app.buttons["tvTrackEmptyWorld"], in: app)
        XCTAssertTrue(app.buttons["tvTrackEmptyWorld"].label.contains("On"))
        try select(app.buttons["tvTrackSection-Decorate"], in: app)
        let decorate = app.buttons["tvTrackAutoDecorate"]
        let undo = app.buttons["tvTrackUndoAutoDecorate"]
        try focus(decorate, in: app)
        Thread.sleep(forTimeInterval: 1)
        screenshot("TV Auto Decorate - before")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(status(prefix: "Added ", in: app).exists)
        Thread.sleep(forTimeInterval: 1)
        screenshot("TV Auto Decorate - after")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(undo.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["54 pieces"].exists)
        try select(decorate, in: app)
        try select(undo, in: app)
        XCTAssertTrue(undo.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["54 pieces"].exists)
        XCTAssertTrue(app.buttons["tvTrackRace"].isEnabled)
    }

    func testTV05RaceSavesTheTrackAndRetainsBackHistory() throws {
        let app = launch(["--trackbuilder", "-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        for _ in 0..<4 { try select(app.buttons["tvTrackAppend-straight"], in: app) }
        try select(app.buttons["tvTrackAppend-finishGate"], in: app)
        try select(button("Race it!", in: app), in: app)
        try expect("Race it must present the current track", timeout: 30, in: app) {
            app.descendants(matching: .any)["race-driver-inset"].firstMatch.exists
        }
        screenshot("TV15 - Race the new track")
        try leaveRace(in: app)
        try expect("Menu must close the preview and retain the track draft", in: app) {
            button("Race it!", in: app).exists && app.staticTexts["6 pieces"].exists
        }
        XCTAssertTrue(app.buttons["tvTrackSave"].isEnabled)
        let stamp = status(prefix: "Saved ", in: app)
        XCTAssertTrue(stamp.waitForExistence(timeout: 5))
        let savedName = String(stamp.label.dropFirst("Saved ".count))
        XCTAssertFalse(savedName.isEmpty)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.staticTexts["5 pieces"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tvTrackSave"].isEnabled)
        app.terminate()
        app.launch()
        try select(app.buttons["tvTrackSection-Library"], in: app)
        let saved = identifiers(prefix: "tvTrackLoad-", in: app)
        XCTAssertEqual(saved.count, 1)
        try select(app.buttons[try XCTUnwrap(saved.first)], in: app)
        XCTAssertTrue(app.staticTexts["6 pieces"].exists)
        XCTAssertTrue(app.staticTexts["Loaded \(savedName)"].exists)
        XCTAssertTrue(app.buttons["tvTrackRace"].isEnabled)
    }

    func testTVTrackClearRecoversUnfinishedTwelveAfterRelaunch() throws {
        let app = launch(["--trackbuilder", "-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        try focus(app.buttons["tvTrackAppend-straight"], in: app)
        for _ in 0..<11 { XCUIRemote.shared.press(.select) }
        XCTAssertTrue(app.staticTexts["12 pieces"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tvTrackRace"].isEnabled)
        try select(app.buttons["tvTrackClear"], in: app)
        XCTAssertTrue(app.buttons["Keep building"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["Keep building"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["12 pieces"].exists)
        try select(app.buttons["tvTrackSection-Library"], in: app)
        XCTAssertTrue(identifiers(prefix: "tvTrackLoad-", in: app).isEmpty)
        try select(app.buttons["tvTrackClear"], in: app)
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Clear' AND identifier != 'tvTrackClear'")).firstMatch
        try select(confirm, in: app)
        XCTAssertTrue(app.staticTexts["1 piece"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        try select(app.buttons["tvTrackSection-Library"], in: app)
        let saved = identifiers(prefix: "tvTrackLoad-", in: app)
        XCTAssertEqual(saved.count, 1)
        let id = try XCTUnwrap(saved.first)
        XCTAssertTrue(app.buttons[id].label.contains("Continue building"))
        try select(app.buttons[id], in: app)
        XCTAssertTrue(app.staticTexts["12 pieces"].exists)
        XCTAssertFalse(app.buttons["tvTrackRace"].isEnabled)
        screenshot("TV Editor - recovered draft before adding a finish")
        try select(app.buttons["tvTrackSection-Pieces"], in: app)
        try select(app.buttons["tvTrackAppend-finishGate"], in: app)
        try select(app.buttons["tvTrackSave"], in: app)
        XCTAssertTrue(status(prefix: "Saved ", in: app).waitForExistence(timeout: 5))
        // Move back up through the finished course without a disabled-control gap.
        try select(app.buttons["tvTrackSection-Library"], in: app)
        XCTAssertEqual(identifiers(prefix: "tvTrackLoad-", in: app), saved)
        app.terminate()
        app.launch()
        try select(app.buttons["tvTrackSection-Library"], in: app)
        XCTAssertEqual(identifiers(prefix: "tvTrackLoad-", in: app), saved)
        XCTAssertTrue(app.buttons[id].label.contains("Load track"))
        try select(app.buttons[id], in: app)
        XCTAssertTrue(app.staticTexts["13 pieces"].exists)
        XCTAssertTrue(app.buttons["tvTrackRace"].isEnabled)
    }

    func testTV06RacerWardrobeSaveAndColdReopen() throws {
        let app = launch()
        let profileID = try enterWorkshop(app)
        try select(app.buttons["tv-home-racers"], in: app)
        let oldRacers = identifiers(prefix: "tv-racer-card-", in: app)
        try select(button("Make a New Racer", in: app), in: app)
        try select(button("Boy", in: app), in: app)
        XCTAssertTrue(button("Boy", in: app).isSelected)
        try select(app.buttons["tv-racer-tab-hair"], in: app)
        try select(button("Crop", in: app), in: app)
        XCTAssertTrue(button("Crop", in: app).isSelected)
        try select(app.buttons["tv-racer-tab-clothes"], in: app)
        try select(button("Shirt, Red", in: app), in: app)
        XCTAssertTrue(button("Shirt, Red", in: app).isSelected)
        XCTAssertFalse(app.buttons["tv-racer-tab-extras"].exists)
        screenshot("TV16 - Dress and save a personal racer")
        try select(saveButton("Save Racer", in: app), in: app)
        try expect("Save Racer must report a successful save", in: app) {
            saveButton("Save Racer", in: app).label.contains("Saved")
        }
        XCUIRemote.shared.press(.menu)
        try expect("Menu must return the racer editor to My Racers", in: app) {
            button("Make a New Racer", in: app).exists
        }
        let newRacers = identifiers(prefix: "tv-racer-card-", in: app).subtracting(oldRacers)
        try require(newRacers.count == 1, "Saving must add one personal racer, found \(newRacers)", in: app)
        let savedID = try XCTUnwrap(newRacers.first)
        app.terminate()
        app.launchArguments = []
        app.launch()
        _ = try enterWorkshop(app, profileID: profileID)
        try select(app.buttons["tv-home-racers"], in: app)
        try select(app.buttons[savedID], in: app)
        try select(app.buttons["tv-racer-edit"], in: app)
        XCTAssertTrue(button("Boy", in: app).isSelected)
        try select(app.buttons["tv-racer-tab-hair"], in: app)
        XCTAssertTrue(button("Crop", in: app).isSelected)
        try select(app.buttons["tv-racer-tab-clothes"], in: app)
        XCTAssertTrue(button("Shirt, Red", in: app).isSelected)
        XCTAssertFalse(app.buttons["tv-racer-tab-extras"].exists)
    }

    func testPocketStuntLabCarStudio() throws {
        let app = launch(["--demo-design", "-HWTestSession", UUID().uuidString, "-game.animations", "NO"])
        defer { app.terminate() }
        _ = try enterWorkshop(app)
        try select(app.buttons["tv-home-twoPlayer"], in: app)
        let body = app.buttons["tv-car-tab-body"]
        try focus(body, in: app)
        settle(4.5)
        screenshot("Pocket Stunt Lab - Player 1 car studio")
        if ProcessInfo.processInfo.environment["POCKET_CAR_CAPTURE_BASELINE"] == "1" { return }
        let drive = button("Test Drive", in: app)
        try require(drive.exists, "Test Drive is directly discoverable in the new studio", in: app)
        let tabs = ["body", "chassis", "tires", "paint", "livery", "stickers", "driver"]
            .map { app.buttons["tv-car-tab-\($0)"] }
        let screen = app.frame
        let frames = try tabs.map { tab in
            let snapshot = try tab.snapshot()
            XCTAssertTrue(screen.contains(snapshot.frame), "\(snapshot.identifier) must fit the TV")
            XCTAssertFalse(snapshot.frame.isEmpty)
            return snapshot.frame
        }
        for i in frames.indices {
            for j in frames.indices where j > i {
                XCTAssertFalse(frames[i].intersects(frames[j]))
            }
        }
        try select(button("Look Right", in: app), in: app)
        for _ in 0..<4 { XCUIRemote.shared.press(.right) }
        try expect("The camera strip reaches Zoom In", in: app) {
            self.button("Zoom In", in: app).hasFocus
        }
        XCUIRemote.shared.press(.select)
        XCUIRemote.shared.press(.right)
        try expect("Reset is next to Zoom In", in: app) {
            self.button("Reset View", in: app).hasFocus
        }
        XCUIRemote.shared.press(.select)
        let paint = app.buttons["tv-car-tab-paint"]
        let nextBench = app.buttons["tv-two-player-next"]
        // Leave the camera strip upward to the car name, then cross the
        // top tool rail. An immediate Right enters the deep Body picker.
        XCUIRemote.shared.press(.up)
        let name = app.textFields["tv-car-name"]
        try expect("Up from Reset returns to the car name, not the body grid", in: app) {
            name.hasFocus
        }
        for _ in 0..<4 { XCUIRemote.shared.press(.right) }
        try expect("Four Rights from the name reach Paint through the upper tool rail", in: app) {
            paint.hasFocus
        }
        XCUIRemote.shared.press(.up)
        try expect("Up from the upper-right tool enters the bench header", in: app) {
            nextBench.hasFocus
        }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(button("Player 1", in: app).exists)
        try select(button("Player 1", in: app), in: app)
        try select(saveButton("Save Car", in: app), in: app)
        try expect("Save must confirm successful persistence", in: app) { button("Saved!", in: app).exists }
    }

    func testPocketStuntLabWorkshopGarageRoute() throws {
        let app = launch(["-HWTestSession", UUID().uuidString, "-game.animations", "NO"])
        defer { app.terminate() }
        _ = try enterWorkshop(app)
        try select(app.buttons["tv-home-garage"], in: app)
        try expect("The workshop opens the actual Garage shelf", in: app) {
            !app.buttons["tv-home-garage"].exists
                && app.staticTexts["Starter Cars"].exists
                && self.button("Build a New Car", in: app).exists
        }
        screenshot("Pocket Stunt Lab - Garage shelf")
        try returnHome(app)
    }

    func testPocketStuntLabStudioTestDriveFromCleanProfile() throws {
        let app = launch(["--demo-design", "-HWTestSession", UUID().uuidString, "-game.animations", "NO"])
        defer { app.terminate() }
        _ = try enterWorkshop(app)
        try select(app.buttons["tv-home-twoPlayer"], in: app)
        let drive = button("Test Drive", in: app)
        try select(drive, in: app)
        try expect("Test Drive opens a live race", timeout: 30, in: app) { app.buttons["race-boost"].exists }
        screenshot("Pocket Stunt Lab - live Test Drive")
        try leaveRace(in: app)
        XCTAssertTrue(drive.waitForExistence(timeout: 10))
    }

    func testTV07TwoPlayerDraftsStayIndependentAndRaceTogether() throws {
        let app = launch()
        _ = try enterWorkshop(app)
        try select(app.buttons["tv-home-twoPlayer"], in: app)
        try select(app.buttons["tv-car-tab-paint"], in: app)
        try select(button("Color, Red", in: app), in: app)
        try select(app.buttons["tv-two-player-next"], in: app)
        try select(app.buttons["tv-car-tab-paint"], in: app)
        XCTAssertFalse(button("Color, Red", in: app).isSelected, "Player 2 must have a separate car draft")
        try select(button("Color, Blue", in: app), in: app)
        try select(button("Player 1", in: app), in: app)
        try select(app.buttons["tv-car-tab-paint"], in: app)
        XCTAssertTrue(button("Color, Red", in: app).isSelected, "Switching benches must retain Player 1's paint")
        screenshot("TV17 - Two players build their own cars")
        try select(app.buttons["tv-two-player-next"], in: app)
        try select(app.buttons["tv-car-tab-paint"], in: app)
        XCTAssertTrue(button("Color, Blue", in: app).isSelected, "Switching benches must retain Player 2's paint")
        try select(app.buttons["tv-two-player-next"], in: app)
        try expect("Race Together must create controls for both local players", timeout: 30, in: app) {
            app.buttons["race-boost"].exists && app.descendants(matching: .any)["race-boost-2"].firstMatch.exists
        }
        screenshot("TV18 - Race two local players on Apple TV")
        try leaveRace(in: app)
        try expect("Menu must return Race Together to both retained drafts", in: app) {
            app.buttons["tv-two-player-next"].exists && !app.buttons["race-preview-close"].exists
        }
        try select(app.buttons["tv-car-tab-paint"], in: app)
        XCTAssertTrue(button("Color, Blue", in: app).isSelected)
        try select(app.buttons["tv-two-player-next"], in: app)
        try expect("Starting Race Together again must create a fresh live rig", timeout: 30, in: app) {
            app.buttons["race-boost"].exists && app.descendants(matching: .any)["race-boost-2"].firstMatch.exists
        }
    }

    func testSharedRemoteBoostsOnlyItsOwnDriverAndPinsBothUntilTheFlag() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        try enterWorkshop(app)
        // Use a real World Tour track with time to try both keys.
        for id in ["tv-home-track", "tvTrackSection-Worlds", "tvTrackWorld-day", "tvTrackSave"] {
            try select(app.buttons[id], in: app)
        }
        try returnHome(app)
        for id in ["tv-home-twoPlayer", "tv-two-player-next", "tv-two-player-next"] {
            try select(app.buttons[id], in: app)
        }
        let remote = XCUIRemote.shared
        let first = app.buttons["race-boost"].firstMatch
        let second = app.descendants(matching: .any)["race-boost-2"].firstMatch
        let top = app.descendants(matching: .any)["race-driver-inset"].firstMatch
        let bottom = app.descendants(matching: .any)["race-driver-inset-2"].firstMatch
        try expect("The shared remote must be ready without moving focus", timeout: 35, in: app) {
            first.exists && first.hasFocus && second.exists && top.exists && bottom.exists
        }
        let one = try XCTUnwrap(top.value as? String)
        let two = try XCTUnwrap(bottom.value as? String)
        XCTAssertNotEqual(one, two)
        XCTAssertFalse(app.buttons["race-reaction-cam"].exists)
        XCTAssertEqual(top.frame.midX, bottom.frame.midX, accuracy: 1)
        XCTAssertLessThan(top.frame.maxX, app.frame.width / 3)
        XCTAssertLessThan(top.frame.maxY, bottom.frame.minY)
        XCTAssertLessThan(bottom.frame.maxY, app.frame.height * 0.65)
        settle(1) // Let both character meshes finish loading in the countdown.
        screenshot("Two players - start")
        try expect("Charge both cars", timeout: 20, in: app) {
            boostPercent(first) >= 60 && boostPercent(second) >= 60
        }
        let charge1 = boostPercent(first)
        let other2 = boostPercent(second)
        remote.press(.select)
        try expect("Center fires only the top driver", timeout: 3, in: app) {
            top.value as? String == "\(one), Boosting" && bottom.value as? String == two
        }
        screenshot("Two players - Center")
        XCTAssertLessThan(boostPercent(first), charge1)
        XCTAssertGreaterThanOrEqual(boostPercent(second), other2)
        if first.label.contains("stop") { remote.press(.select) }
        try expect("Both drivers out of boost", in: app) { top.value as? String == one }
        let charge2 = boostPercent(second)
        let other1 = boostPercent(first)
        remote.press(.playPause)
        try expect("Play Pause fires only the bottom driver", timeout: 3, in: app) {
            bottom.value as? String == "\(two), Boosting" && top.value as? String == one
        }
        screenshot("Two players - Play Pause")
        XCTAssertLessThan(boostPercent(second), charge2)
        XCTAssertGreaterThanOrEqual(boostPercent(first), other1)
        if second.label.contains("stop") { remote.press(.playPause) }
        try expect("Second driver out of boost", in: app) { bottom.value as? String == two }
        remote.press(.menu)
        XCTAssertTrue(app.buttons["Keep Racing"].firstMatch.waitForExistence(timeout: 3))
        screenshot("Two players - Back")
        remote.press(.select)
        try expect("Keep Racing handles Select without launching a boost", in: app) {
            !app.buttons["Keep Racing"].firstMatch.exists && top.value as? String == one &&
                bottom.value as? String == two && first.hasFocus && !first.label.contains("stop")
        }
        try expect("Recharge both seats for simultaneous use", timeout: 12, in: app) {
            boostPercent(first) >= 120 && boostPercent(second) >= 120
        }
        remote.press(.playPause)
        remote.press(.select)
        try expect("Both players can boost together", timeout: 2, in: app) {
            top.value as? String == "\(one), Boosting" && bottom.value as? String == "\(two), Boosting"
        }
        screenshot("Two players - simultaneous")
        remote.press(.select)
        // Check the two independent holds directly. The physics bottle
        // coasts through its minimum burn after a hold is released.
        try expect("Center releases only the first hold", timeout: 3, in: app) {
            !first.label.contains("stop") && second.label.contains("stop")
        }
        remote.press(.playPause)
        try expect("Both actual burns end after release", in: app) {
            top.value as? String == one && bottom.value as? String == two
        }
        let rematch = app.buttons["race-rematch"]
        try expect("At results the two portraits and boost controls go away", timeout: 110, in: app) {
            rematch.exists && !first.exists && !second.exists && !top.exists && !bottom.exists
        }
        try select(rematch, in: app)
        try expect("Rematch restores the same two drivers with boost ready", timeout: 30, in: app) {
            first.exists && first.hasFocus && second.exists && top.exists && bottom.exists &&
                top.value as? String == one && bottom.value as? String == two
        }
        settle(1)
        screenshot("Two players - rematch")
    }

    func testTV08BoostChargesAndTogglesWithSelectAndPlayPause() throws {
        let app = launch(["--preset-track", "6"])
        let boost = app.buttons["race-boost"].firstMatch
        try focus(boost, in: app)
        try expect("Partial boost must be available before a full charge", timeout: 25, in: app) {
            boost.exists && (25...85).contains(boostPercent(boost))
        }
        XCTAssertTrue((25...85).contains(boostPercent(boost)))
        XCUIRemote.shared.press(.select)
        try expect("Select must start a held remote boost", in: app) { boost.exists && boost.label == "Stop boost" }
        let charged = boostPercent(boost)
        try expect("A held boost must consume its real meter", timeout: 3, in: app) {
            boost.exists && boostPercent(boost) < charged
        }
        screenshot("TV19 - Siri Remote boost during a real race")
        XCTAssertTrue(boost.hasFocus)
        XCUIRemote.shared.press(.playPause)
        try expect("Play Pause must stop the boost while the control remains focused", in: app) {
            boost.exists && boost.label == "Boost"
        }
        try assertDriverInset(in: app)
        XCTAssertFalse(app.buttons["race-reaction-cam"].exists, "There must not be a second toggle for the pinned driver.")
    }

    func testTV09CameraRadioAndVolumeWithRemoteFocus() throws {
        let app = launch(["--preset-track", "6", "-HWTestSession", UUID().uuidString])
        try assertDriverInset(in: app)
        settle(5)
        let speed = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'm/s'"))
            .firstMatch
        try expect("The settled starter race must report a moving car", timeout: 15, in: app) {
            speed.exists && (Double(speed.label.prefix { $0.isNumber || $0 == "." }) ?? 0) > 0.2
        }
        screenshot("TV20 - Chase camera and race world")
        let peek = app.buttons["race-camera-peek"]
        try select(peek, in: app)
        XCTAssertEqual(peek.value as? String, "On")
        XCTAssertTrue(app.staticTexts["race-camera-peek-guide"].exists)
        XCUIRemote.shared.press(.left)
        XCUIRemote.shared.press(.up)
        XCTAssertTrue(peek.hasFocus, "Peeking must keep its explicit remote control focused")
        screenshot("Scoped camera - directional peek")
        XCUIRemote.shared.press(.select)
        try expect("Select must finish peeking and restore directional navigation", in: app) {
            peek.value as? String == "Off"
        }
        try select(peek, in: app)
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.menu)
        try expect("Back must reset Look Around without offering to leave", in: app) {
            peek.value as? String == "Off" && !app.alerts["Leave this race?"].exists
        }
        try assertDriverInset(in: app)
        try select(app.buttons["race-radio-controls"], in: app)
        try select(app.buttons["race-radio-jazz"], in: app)
        XCTAssertTrue(app.buttons["race-radio-jazz"].isSelected)
        try select(app.buttons["race-volume-down"], in: app)
        XCTAssertEqual(app.buttons["race-volume-down"].value as? String, "90%", "Volume down must change the actual music level")
        settle(2)
        screenshot("TV21 - Compact TV radio")
        try select(app.buttons["race-volume-up"], in: app)
        XCTAssertEqual(app.buttons["race-volume-up"].value as? String, "100%")
        let power = app.buttons["race-radio-power"]
        try select(power, in: app)
        XCTAssertEqual(power.value as? String, "Off")
        XCTAssertFalse(app.buttons["race-radio-jazz"].isSelected)
        try select(power, in: app)
        XCTAssertEqual(power.value as? String, "On")
        XCTAssertTrue(app.buttons["race-radio-jazz"].isSelected, "Turning the radio back on must retain its station")
    }

    func testTV10RobotResultsAndRemoteRematch() throws {
        let app = launch(["--robot-race", "-HWTestSession", UUID().uuidString])
        try assertDriverInset(in: app)
        let camera = app.buttons["race-camera"]
        try select(camera, in: app)
        try expect("Enter driver view before the flag", in: app) { camera.value as? String == "Driver View" }
        screenshot("TV flag - in car")
        let rematch = app.buttons["race-rematch"]
        try expect("A real robot race must reach results", timeout: 90, in: app) { rematch.exists }
        XCTAssertTrue(app.staticTexts["Top speed"].exists, "Results must include the actual race statistics")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Select' AND label CONTAINS 'REMATCH'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'REMATCH on your iPad'")).firstMatch.exists)
        XCTAssertFalse(app.buttons["race-share"].exists)
        XCTAssertTrue(rematch.hasFocus)
        settle(1)
        screenshot("TV22 - Robot race results")
        try select(rematch, in: app)
        try expect("Rematch must leave results and start another race", timeout: 25, in: app) {
            !rematch.exists && app.buttons["race-boost"].exists
        }
        XCTAssertEqual(camera.value as? String, "Chase Cam", "Finishing must clear the saved cockpit choice")
    }

    func testTV11BrightWorldCameraAndVisibilityFocus() throws {
        let app = try launchSunnyStarterRace()
        try assertDriverInset(in: app)
        settle(5)
        screenshot("TV24 - Bright Sunny Day with focused Chase camera")
        for mode in ["all", "hideGhosts", "hideAll", "hideGhosts"] {
            let selected = app.buttons["race-track-\(mode)"]
            try select(selected, in: app)
            XCTAssertTrue(selected.hasFocus, "Selecting visibility must retain native remote focus")
            XCTAssertTrue(selected.isSelected, "The actual chosen visibility mode must stay selected")
            for other in ["all", "hideGhosts", "hideAll"] where other != mode {
                XCTAssertFalse(app.buttons["race-track-\(other)"].isSelected)
            }
            screenshot("TV25 - Bright world focused visibility \(mode)")
        }
        try assertDriverInset(in: app)
        settle(2)
        screenshot("TV26 - Fixed driver inset and selected visibility")
    }

    func testTV12SunnyStarterRemoteBoostConsumesMeter() throws {
        let app = try launchSunnyStarterRace()
        try assertDriverInset(in: app)
        settle(5)
        let boost = app.buttons["race-boost"].firstMatch
        try expect("The Sunny Day starter race must charge its real boost", timeout: 25, in: app) {
            boost.exists && boostPercent(boost) >= 100
        }
        try focus(boost, in: app)
        XCUIRemote.shared.press(.select)
        try expect("Select must start the actual remote boost", in: app) { boost.label == "Stop boost" }
        let charged = boostPercent(boost)
        try expect("The held remote boost must consume the charged meter", timeout: 3, in: app) {
            boostPercent(boost) < charged
        }
        screenshot("TV23 - Sunny Day starter race with real remote boost active")
        XCTAssertTrue(boost.hasFocus)
        XCUIRemote.shared.press(.playPause)
        try expect("Play Pause must stop the actual remote boost", in: app) { boost.label == "Boost" }
    }

    private func launchSunnyStarterRace() throws -> XCUIApplication {
        let app = launch(["--trackbuilder"])
        try select(button("Library", in: app), in: app)
        let preset = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tvTrackPreset-' AND label CONTAINS 'The Mega Mega Track'")).firstMatch
        try select(preset, in: app)
        XCTAssertTrue(app.staticTexts["75 pieces"].exists)
        try select(button("Worlds", in: app), in: app)
        try select(app.buttons["tvTrackWorld-day"], in: app)
        XCTAssertTrue(app.buttons["tvTrackWorld-day"].hasFocus)
        XCTAssertTrue(app.buttons["tvTrackWorld-day"].label.contains("Sunny Day"))
        let emptyWorld = app.buttons["tvTrackEmptyWorld"]
        if emptyWorld.label.contains("On") { try select(emptyWorld, in: app) }
        XCTAssertTrue(emptyWorld.label.contains("Off"))
        screenshot("TV27 - Sunny Day selected through the native world picker")
        try select(button("Race it!", in: app), in: app)
        try expect("The ordinary Sunny Day library track must enter a real race", in: app) {
            app.descendants(matching: .any)["race-driver-inset"].firstMatch.exists
        }
        return app
    }

    private func startTVFourCarGrid(_ app: XCUIApplication) throws {
        try select(app.buttons["launch-race-day"], in: app)
        try select(app.buttons["tv-grid-track-next"], in: app)
        try select(app.buttons["tv-grid-robots-3"], in: app)
        try select(app.buttons["tv-grid-skill-hard"], in: app)
        try select(app.buttons["tv-grid-start"], in: app)
        let boost = app.buttons["race-boost"].firstMatch
        try require(boost.waitForExistence(timeout: 45), "Start the four-car race", in: app)
    }

    func testTVDefaultFollowMyCarIsUnclutteredOnTheSameFourCarGrid() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        try startTVFourCarGrid(app)
        let boost = app.buttons["race-boost"].firstMatch
        try focus(boost, in: app)
        settle(11)
        XCTAssertTrue(boost.hasFocus)
        XCTAssertFalse(app.descendants(matching: .any)["race-marker-seat-1"].firstMatch.exists)
        screenshot("TV default chase - follow")
        try leaveRace(in: app)
        XCTAssertTrue(app.buttons["tv-grid-start"].waitForExistence(timeout: 8))
    }

    func testTVWideFieldMarkersFollowTheActualRaceAndNeverTakeFocus() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        try select(app.buttons["launch-settings"], in: app)
        XCTAssertTrue(app.buttons["game-setting-followMyCar"].isSelected)
        try select(app.buttons["game-setting-allRacers"], in: app)
        XCTAssertEqual(app.buttons["game-setting-wide-markers"].value as? String, "On")
        XCUIRemote.shared.press(.menu)
        try startTVFourCarGrid(app)
        let pins = app.descendants(matching: .any)["race-marker-seat-1"].firstMatch
        let camera = app.buttons["race-camera"]
        XCTAssertFalse(pins.exists)
        try focus(camera, in: app)
        try expect("All four get markers on a wide shot", timeout: 80, in: app) {
            (1...4).allSatisfy { app.descendants(matching: .any)["race-marker-seat-\($0)"].firstMatch.exists }
        }
        XCTAssertTrue(camera.hasFocus)
        settle(2)
        screenshot("TV wide chase - field")
        XCUIRemote.shared.press(.select)
        try expect("The driver should see the road, not field pins", in: app) {
            camera.value as? String == "Driver View" && !pins.exists
        }
        screenshot("TV wide chase - driver")
        XCUIRemote.shared.press(.menu)
        try expect("Back restores the field camera and live markers", timeout: 40, in: app) {
            camera.value as? String == "Chase Cam" && pins.exists
        }
        settle(2)
        screenshot("TV wide chase - restored")
        try leaveRace(in: app)
        XCTAssertTrue(app.buttons["tv-grid-start"].waitForExistence(timeout: 8))
    }

    func testTVRaceCameraStackAndThreeBottomPanelStates() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        try select(app.buttons["launch-race-day"], in: app)
        // Choose a long route so the race doesn't finish mid-assertion.
        for _ in 0..<3 { try select(app.buttons["tv-grid-track-next"], in: app) }
        try select(app.buttons["tv-grid-start"], in: app)
        let boost = app.buttons["race-boost"].firstMatch
        try require(boost.waitForExistence(timeout: 45), "Start a real Race Day race", in: app)
        let camera = app.buttons["race-camera"]
        let look = app.buttons["race-camera-peek"]
        let radio = app.buttons["race-radio-controls"]
        let dash = app.buttons["race-dashboard-controls"]
        let gauge = app.descendants(matching: .any)["race-dashboard-gauge"].firstMatch
        let station = app.buttons["race-radio-jazz"]
        let quieter = app.buttons["race-volume-down"]
        XCTAssertLessThan(camera.frame.maxY, look.frame.minY)
        XCTAssertEqual(camera.frame.midX, look.frame.midX, accuracy: 3)
        XCTAssertGreaterThan(camera.frame.midX, app.frame.width * 0.75)
        XCTAssertGreaterThan(radio.frame.midY, app.frame.height * 0.80)
        XCTAssertLessThan(radio.frame.maxX, dash.frame.minX)
        XCTAssertEqual(radio.frame.midY, dash.frame.midY, accuracy: 3)
        XCTAssertFalse(station.exists || gauge.exists)
        try expect("Boost keeps initial remote focus", in: app) { boost.hasFocus }
        XCUIRemote.shared.press(.left)
        try expect("One Left from Boost reaches Dashboard", in: app) { dash.hasFocus }
        XCUIRemote.shared.press(.left)
        try expect("Radio sits one Left from Dashboard", in: app) { radio.hasFocus }
        XCUIRemote.shared.press(.right)
        try expect("One Right from Radio returns to Dashboard", in: app) { dash.hasFocus }
        try focus(camera, in: app)
        XCUIRemote.shared.press(.down)
        try expect("Look Around is immediately below Driver View", in: app) { look.hasFocus }
        screenshot("TV race controls - hidden")

        try select(radio, in: app)
        try select(station, in: app)
        try select(quieter, in: app)
        XCTAssertTrue(radio.isSelected && !dash.isSelected && !gauge.exists)
        XCTAssertEqual(quieter.value as? String, "90%")
        XCTAssertLessThan(app.buttons["race-volume-up"].frame.maxX, boost.frame.minX)
        XCTAssertLessThan(dash.frame.maxX, app.buttons["race-radio-power"].frame.minX)
        screenshot("TV race controls - radio")
        try select(dash, in: app)
        try expect("The dashboard adds a live gauge to the same station", in: app) {
            dash.isSelected && !radio.isSelected && gauge.exists && station.isSelected
        }
        XCTAssertEqual(quieter.value as? String, "90%")
        XCTAssertLessThan(dash.frame.maxX, gauge.frame.minX)
        XCTAssertLessThan(app.buttons["race-radio-chiptune"].frame.maxX, boost.frame.minX)
        screenshot("TV race controls - dashboard")
        try select(radio, in: app)
        XCTAssertTrue(station.isSelected && !gauge.exists)
        try select(radio, in: app)
        XCTAssertFalse(station.exists || gauge.exists || radio.isSelected || dash.isSelected)
        try select(dash, in: app)
        try select(app.buttons["race-volume-up"], in: app)
        XCTAssertEqual(quieter.value as? String, "100%")
        XCUIRemote.shared.press(.menu)
        try expect("Back restores the dashboard button without leaving the race", in: app) {
            dash.hasFocus && !gauge.exists && !station.exists && !app.alerts["Leave this race?"].exists
        }
        try focus(boost, in: app)
        try assertDriverInset(in: app)
        try leaveRace(in: app)
        XCTAssertTrue(app.buttons["tv-grid-start"].waitForExistence(timeout: 8))
    }

    func testTVCouchDashboardReachableFromBoostDuringRacing() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        try select(app.buttons["launch-race-day"], in: app)
        try select(app.buttons["tv-grid-player-count-2"], in: app)
        for _ in 0..<3 { try select(app.buttons["tv-grid-track-next"], in: app) }
        try select(app.buttons["tv-grid-start"], in: app)
        let boost = app.buttons["race-boost"]
        let boost2 = app.descendants(matching: .any)["race-boost-2"].firstMatch
        let dashboard = app.buttons["race-dashboard-controls"]
        let selected = app.buttons["race-radio-chiptune"]
        let jazz = app.buttons["race-radio-jazz"]
        let gauge = app.descendants(matching: .any)["race-dashboard-gauge"].firstMatch
        let remote = XCUIRemote.shared
        try expect("Both players have a charged boost and Center is ready", timeout: 45, in: app) {
            boost.exists && boost.hasFocus && boost2.exists && self.boostPercent(boost2) >= 60
        }
        remote.press(.left)
        try expect("One Left from couch Boost reaches Dashboard", in: app) { dashboard.hasFocus }
        remote.press(.select)
        try expect("Dashboard opens with its current radio station focused", in: app) {
            dashboard.isSelected && gauge.exists && selected.hasFocus
        }
        try select(jazz, in: app)
        XCTAssertTrue(jazz.isSelected)
        remote.press(.playPause)
        try expect("Player two can still boost while radio has focus", timeout: 3, in: app) {
            boost2.label.contains("stop boost") && !boost.label.contains("stop boost") && jazz.hasFocus
        }
        remote.press(.playPause)
        screenshot("Couch race - Dashboard with Jazz")
        remote.press(.menu)
        try expect("Back closes just the dashboard and restores its focus", in: app) {
            dashboard.hasFocus && !jazz.exists && !app.alerts["Leave this race?"].exists
        }
        remote.press(.right)
        try expect("One Right returns to Center boost", in: app) { boost.hasFocus }
        remote.press(.select)
        try expect("Center still boosts only Player One", timeout: 3, in: app) {
            boost.label.contains("stop boost") && !boost2.label.contains("stop boost")
        }
    }

    func testTVBackClosesRadioThenDriverViewThenConfirms() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        try select(app.buttons["launch-race-day"], in: app)
        try select(app.buttons["tv-grid-track-next"], in: app)
        try select(app.buttons["tv-grid-start"], in: app)
        let boost = app.buttons["race-boost"].firstMatch
        try require(boost.waitForExistence(timeout: 45), "Start a real Race Day race", in: app)
        let camera = app.buttons["race-camera"]
        let radio = app.buttons["race-radio-controls"]
        let preset = app.buttons["race-radio-jazz"]
        let keep = app.buttons["Keep Racing"].firstMatch
        try select(camera, in: app)
        try select(radio, in: app)
        try select(preset, in: app)
        XCTAssertTrue(preset.isSelected)
        screenshot("TV Back - radio over driver")
        XCUIRemote.shared.press(.menu)
        try expect("Close only the radio and restore radio focus", in: app) {
            !preset.exists && radio.hasFocus && camera.value as? String == "Driver View" && !keep.exists
        }
        screenshot("TV Back - still driver")
        XCUIRemote.shared.press(.menu)
        try expect("Return to chase without prompting", in: app) {
            camera.value as? String == "Chase Cam" && !keep.exists
        }
        try assertDriverInset(in: app)
        try focus(boost, in: app)
        XCUIRemote.shared.press(.menu)
        try expect("Protect the race even when focus is outside the cockpit", in: app) {
            keep.exists && focusedControl(in: app)?.label == "Keep Racing"
        }
        screenshot("TV Back - confirm")
        XCUIRemote.shared.press(.menu)
        try expect("Back on the alert resumes the same race", in: app) { !keep.exists && boost.hasFocus }
        XCUIRemote.shared.press(.menu)
        try expect("The default is safe on every visit", in: app) { keep.exists && focusedControl(in: app)?.label == "Keep Racing" }
        XCUIRemote.shared.press(.select)
        try expect("Keep Racing must not navigate", in: app) { !keep.exists && boost.hasFocus }
        try leaveRace(in: app)
        XCTAssertTrue(app.buttons["tv-grid-start"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["tv-grid-track"].label, "Sunbeam Sprint")
    }

    func testTVFinishDismissesPendingExitAndBackLeavesResults() throws {
        let app = launch(["--trackbuilder", "-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        for _ in 0..<4 { try select(app.buttons["tvTrackAppend-straight"], in: app) }
        try select(app.buttons["tvTrackAppend-finishGate"], in: app)
        try select(app.buttons["tvTrackRace"], in: app)
        try assertDriverInset(in: app)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["Keep Racing"].firstMatch.waitForExistence(timeout: 5))
        try expect("Finish must clear a pending exit and focus Rematch", timeout: 45, in: app) {
            app.buttons["race-rematch"].exists && app.buttons["race-rematch"].hasFocus && !app.buttons["Keep Racing"].firstMatch.exists
        }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.staticTexts["6 pieces"].waitForExistence(timeout: 8))
    }

    private func leaveRace(in app: XCUIApplication) throws {
        XCUIRemote.shared.press(.menu)
        let keep = app.buttons["Keep Racing"].firstMatch
        try expect("Back during a race must ask before leaving", in: app) { keep.exists && focusedControl(in: app)?.label == "Keep Racing" }
        try confirmAlert(in: app, safe: "Keep Racing", action: "Leave Race")
    }

    private func confirmAlert(in app: XCUIApplication, safe: String, action: String) throws {
        // Native tvOS alerts expose nested buttons with the same label.
        // Drive actual focus from the safe default, not an arbitrary AX node.
        let keep = app.buttons[safe].firstMatch
        let leave = app.buttons[action].firstMatch
        let dx = leave.frame.midX - keep.frame.midX
        let dy = leave.frame.midY - keep.frame.midY
        XCUIRemote.shared.press(abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up))
        try expect("\(action) is reachable", in: app) { focusedControl(in: app)?.label == action }
        XCUIRemote.shared.press(.select)
    }

    func testTVChosenDriverStaysPinnedWhenSwitchingFullScreenCamera() throws {
        let app = launch(["-HWTestSession", UUID().uuidString])
        defer { app.terminate() }
        try select(app.buttons["launch-race-day"], in: app)
        try select(app.buttons["tv-grid-driver-next"], in: app)
        try select(app.buttons["tv-grid-car-next"], in: app)
        try select(app.buttons["tv-grid-track-next"], in: app)
        XCTAssertEqual(app.staticTexts["tv-grid-driver"].label, "Nova")
        try select(app.buttons["tv-grid-start"], in: app)
        let boost = app.buttons["race-boost"].firstMatch
        try require(boost.waitForExistence(timeout: 45), "The chosen race must start", in: app)
        try assertDriverInset(in: app)
        let portrait = app.descendants(matching: .any)["race-driver-inset"].firstMatch
        XCTAssertEqual(portrait.value as? String, "Nova")
        let origin = portrait.frame
        XCTAssertLessThan(origin.maxX, app.frame.width / 3)
        XCTAssertLessThan(origin.maxY, app.frame.height / 2)
        let camera = app.buttons["race-camera"]
        try expect("Wait for a moving car and charged boost", timeout: 30, in: app) {
            boost.exists && self.boostPercent(boost) >= 85
        }
        try focus(camera, in: app)
        XCTAssertEqual(camera.value as? String, "Chase Cam")
        screenshot("TV selected driver - chase")
        XCUIRemote.shared.press(.select)
        try expect("Select must switch the full screen to the driving position", in: app) {
            camera.value as? String == "Driver View"
        }
        settle(1)
        XCTAssertTrue(camera.hasFocus)
        XCTAssertEqual(portrait.value as? String, "Nova")
        XCTAssertEqual(portrait.frame, origin)
        screenshot("TV selected driver - cockpit")
        settle(1.6)
        screenshot("TV selected driver - road")
        XCUIRemote.shared.press(.playPause)
        try expect("Camera focus must not intercept boost", timeout: 2, in: app) {
            boost.label == "Stop boost"
        }
        screenshot("TV selected driver - boost")
        XCUIRemote.shared.press(.playPause)
        XCUIRemote.shared.press(.select)
        try expect("Select switches back without hiding the portrait", in: app) {
            camera.value as? String == "Chase Cam" && portrait.value as? String == "Nova"
        }
        settle(1)
        screenshot("TV selected driver - back to chase")
        try leaveRace(in: app)
        try expect("Leaving must return to the same setup", in: app) {
            app.buttons["tv-grid-start"].exists && app.staticTexts["tv-grid-driver"].label == "Nova"
        }
    }

    func testTVLiveDriverInsetDoesNotTakeRemoteFocus() throws {
        let app = launch(["--preset-track", "6", "-HWTestSession", UUID().uuidString])
        try assertDriverInset(in: app)
        let boost = app.buttons["race-boost"].firstMatch
        try focus(boost, in: app)
        screenshot("TV-driver-inset-before")
        settle(4)
        try assertDriverInset(in: app)
        XCTAssertTrue(boost.hasFocus)
        screenshot("TV-driver-inset-after")
    }

    private func assertDriverInset(in app: XCUIApplication) throws {
        let driver = app.descendants(matching: .any)["race-driver-inset"].firstMatch
        try require(driver.waitForExistence(timeout: 15), "The selected driver must appear automatically", in: app)
        XCTAssertFalse(driver.hasFocus)
        XCTAssertTrue(app.buttons["race-camera"].exists)
        XCTAssertFalse(app.buttons["race-preview-close"].exists)
    }

    private func settle(_ seconds: TimeInterval) {
        _ = XCTWaiter.wait(for: [expectation(description: "native rendered camera settle")], timeout: seconds)
    }

    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @discardableResult
    private func enterWorkshop(_ app: XCUIApplication, profileID: String? = nil) throws -> String {
        try expect("A normal launch must show the local profile picker", in: app) {
            app.buttons["tv-new-profile"].exists
        }
        let profiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tv-profile-pick-'"))
        if let profileID {
            try select(app.buttons[profileID], in: app)
        } else if profiles.count > 0 {
            let chosen = profiles.firstMatch.identifier
            try select(app.buttons[chosen], in: app)
            try expect("Choosing a profile must open the TV workshop", in: app) { app.buttons["tv-home-car"].exists }
            return chosen
        } else {
            try select(app.buttons["tv-new-profile"], in: app)
            try select(app.buttons["tv-profile-create"], in: app)
        }
        try expect("Creating or choosing a profile must open the TV workshop", in: app) { app.buttons["tv-home-car"].exists }
        if let profileID { return profileID }
        // Learn the actual newly persisted identifier through the normal picker.
        try select(app.buttons["tv-switch-profile"], in: app)
        let created = profiles.firstMatch
        try require(created.waitForExistence(timeout: 5), "The new profile must persist in the local picker", in: app)
        let createdID = created.identifier
        try select(created, in: app)
        try expect("The persisted profile must reopen its workshop", in: app) { app.buttons["tv-home-car"].exists }
        return createdID
    }

    private func returnHome(_ app: XCUIApplication) throws {
        XCUIRemote.shared.press(.menu)
        try expect("Menu must return to the Apple TV workshop", in: app) { app.buttons["tv-home-car"].exists }
    }

    private func button(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func saveButton(_ unsavedLabel: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ OR label == 'Saved!'", unsavedLabel)).firstMatch
    }

    private func status(prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func identifiers(prefix: String, in app: XCUIApplication) -> Set<String> {
        Set(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex.map(\.identifier))
    }

    private func boostPercent(_ element: XCUIElement) -> Int {
        Int((element.value as? String ?? "").split(separator: " ").first ?? "") ?? -1
    }

    private func select(_ target: XCUIElement, in app: XCUIApplication,
                        file: StaticString = #filePath, line: UInt = #line) throws {
        try focus(target, in: app, file: file, line: line)
        try require(target.isEnabled && target.hasFocus,
                    "Select requires an enabled, focused target: \(describe(target))", in: app, file: file, line: line)
        XCUIRemote.shared.press(.select)
    }

    /// Geometry suggests the next direction. Tracking tried edges lets the
    /// remote escape a focus section when the shortest route stalls or loops.
    /// Every attempt is bounded and a failure includes the route and UI tree.
    private func focus(_ target: XCUIElement, in app: XCUIApplication,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        try require(target.waitForExistence(timeout: 8),
                    "The Siri Remote target must exist before navigation: \(target)", in: app, file: file, line: line)
        let deadline = Date().addingTimeInterval(35)
        var tried: [String: Set<Int>] = [:]
        var route: [String] = []
        var stalled = 0
        var previousKey: String?
        for _ in 0..<90 {
            if Date() > deadline { break }
            let targetSnapshot = try target.snapshot()
            if targetSnapshot.hasFocus { return }
            let focused = focusedControl(in: app)
            let key = focused.map(describeSnapshot) ?? "no focused button or text field"
            stalled = key == previousKey ? stalled + 1 : 0
            if stalled >= 4 { break }
            let directions: [XCUIRemote.Button]
            if let focused, valid(targetSnapshot.frame), valid(focused.frame) {
                directions = rankedDirections(from: focused.frame, to: targetSnapshot.frame)
            } else {
                directions = [.right, .down, .left, .up]
            }
            let used = tried[key, default: []]
            guard let direction = directions.first(where: { !used.contains(Int($0.rawValue)) }) else { break }
            tried[key, default: []].insert(Int(direction.rawValue))
            route.append("\(key) -> \(direction)")
            previousKey = key
            XCUIRemote.shared.press(direction)
            Thread.sleep(forTimeInterval: 0.12)
        }
        // The final remote press can reach the target as the deadline expires.
        if target.hasFocus { return }
        let trace = XCTAttachment(string: route.joined(separator: "\n") + "\n\n" + app.debugDescription)
        trace.name = "Siri Remote focus route and accessibility tree"
        trace.lifetime = .keepAlways
        add(trace)
        throw failure("Could not focus \(describe(target)). Final focus: \(focusedControl(in: app).map(describeSnapshot) ?? "none"). Attempted \(route.count) moves. Check directional focus sections and target visibility.", in: app, file: file, line: line)
    }

    private func focusedControl(in app: XCUIApplication) -> (any XCUIElementSnapshot)? {
        guard let tree = try? app.snapshot() else { return nil }
        return focusedControl(in: tree)
    }

    /// snapshot() is Apple's public XCUIElementSnapshotProviding API. Its
    /// local attribute reads share one AX request for the entire hierarchy,
    /// so finding focus does not re-query every individual control twice.
    private func focusedControl(in snapshot: any XCUIElementSnapshot) -> (any XCUIElementSnapshot)? {
        if (snapshot.elementType == .button || snapshot.elementType == .textField) && snapshot.hasFocus {
            return snapshot
        }
        for child in snapshot.children {
            if let focused = focusedControl(in: child) { return focused }
        }
        return nil
    }

    private func describeSnapshot(_ snapshot: any XCUIElementSnapshot) -> String {
        // An ancestor identifier can be shared by several real SwiftUI
        // buttons. Include the label so those buttons remain distinct nodes.
        "\(snapshot.identifier) | \(snapshot.label) at \(snapshot.frame)"
    }

    private func rankedDirections(from current: CGRect, to target: CGRect) -> [XCUIRemote.Button] {
        let dx = target.midX - current.midX
        let dy = target.midY - current.midY
        let horizontal: XCUIRemote.Button = dx >= 0 ? .right : .left
        let vertical: XCUIRemote.Button = dy >= 0 ? .down : .up
        let oppositeHorizontal: XCUIRemote.Button = dx >= 0 ? .left : .right
        let oppositeVertical: XCUIRemote.Button = dy >= 0 ? .up : .down
        let alignedRow = current.minY < target.maxY && target.minY < current.maxY
        let alignedColumn = current.minX < target.maxX && target.minX < current.maxX
        if alignedRow || (!alignedColumn && abs(dx) > abs(dy)) {
            return [horizontal, vertical, oppositeVertical, oppositeHorizontal]
        }
        return [vertical, horizontal, oppositeHorizontal, oppositeVertical]
    }

    private func valid(_ frame: CGRect) -> Bool {
        !frame.isEmpty && frame.minX.isFinite && frame.minY.isFinite && frame.maxX.isFinite && frame.maxY.isFinite
    }

    private func describe(_ element: XCUIElement) -> String {
        guard element.exists else { return "missing target \(element)" }
        return "\(element.identifier.isEmpty ? element.label : element.identifier) at \(element.frame)"
    }

    private func expect(_ message: String, timeout: TimeInterval = 6, in app: XCUIApplication,
                        file: StaticString = #filePath, line: UInt = #line,
                        condition: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return }
            Thread.sleep(forTimeInterval: 0.15)
        } while Date() < deadline
        throw failure(message, in: app, file: file, line: line)
    }

    private func require(_ condition: Bool, _ message: String, in app: XCUIApplication,
                         file: StaticString = #filePath, line: UInt = #line) throws {
        if !condition { throw failure(message, in: app, file: file, line: line) }
    }

    private func failure(_ message: String, in app: XCUIApplication,
                         file: StaticString, line: UInt) -> TVRemoteFailure {
        screenshot("TV failure - \(message.prefix(100))")
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "TV accessibility tree at failure"
        tree.lifetime = .keepAlways
        add(tree)
        XCTFail(message, file: file, line: line)
        return TVRemoteFailure(message: message)
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private struct TVRemoteFailure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}
#endif
