#if os(tvOS)
import Foundation
import Testing
import SwiftData
import GameController
@testable import Hot_Wheels_v_Human

@MainActor
struct TVRaceDayTests {
    @Test func garageAndSelectionsDoNotOverwriteWorlds() throws {
        let world = try #require(WorldCourses.starters.first)
        var edited = world.blueprint
        edited.trackId = UUID()
        edited.worldEmpty = true
        var car = CarDesign.presets[0]
        car.id = UUID()
        car.name = "My car"
        let deck = TVRaceDeck(selectedTrack: edited, selectedCar: car,
                              savedTracks: [("My world", edited)], savedCars: [car])
        #expect(deck.tracks.first?.name == "My world")
        #expect(deck.tracks.first?.blueprint == edited)
        #expect(deck.tracks.count == TrackBlueprint.starters.count + 1)
        #expect(deck.cars.count == CarDesign.presets.count + 1)
        #expect(deck.cars.first == car)
        for course in WorldCourses.starters {
            #expect(deck.tracks.contains { $0.blueprint == course.blueprint })
        }
    }

    @Test func exactRacePicksSurviveLoginWithoutOverwritingTheGarage() throws {
        let db = try ModelContainer(for: DriverProfileRecord.self, KidProfileRecord.self,
                                    CarDesignRecord.self, TrackBlueprintRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = db.mainContext
        let owner = try KidProfileRecord(profile: KidProfile(id: UUID(), name: "Kid", colorHex: "#2266FF"))
        let other = try KidProfileRecord(profile: KidProfile(id: UUID(), name: "Sibling", colorHex: "#FFD500"))
        defer { TVRaceSelection.clear(profile: owner.id) }
        var driver = DriverProfile.presets[4]
        driver.id = UUID()
        driver.name = "My driver"
        driver.glasses = .squareShades
        var car = CarDesign.presets[2]
        car.id = UUID()
        car.driver = DriverProfile.presets[0]
        var track = WorldCourses.starters[4].blueprint
        track.trackId = UUID()
        context.insert(owner)
        context.insert(other)
        context.insert(try DriverProfileRecord(profile: driver, ownerProfileID: owner.id))
        context.insert(try CarDesignRecord(design: car))
        context.insert(try TrackBlueprintRecord(name: "Edited", blueprint: track))
        try context.save()

        let app = AppModel()
        app.selectedProfile = owner.profile
        try TVRaceSelection.remember(car: car, driver: driver, track: track, in: context, app: app)
        #expect(context.carRecord(car.id)?.design == car)
        let next = AppModel()
        next.selectedProfile = owner.profile
        next.selectedDriver = TVRaceSelection.driver(for: owner, in: context)
        TVRaceSelection.restore(profile: owner.id, in: context, app: next)
        #expect(next.selectedDriver == driver)
        #expect(next.selectedDesign == car)
        #expect(next.selectedBlueprint == track)
        let deck = TVRaceDeck(selectedTrack: track, selectedCar: car, savedTracks: [], savedCars: [car],
                              selectedDriver: driver, savedDrivers: [driver])
        #expect(deck.drivers.count == DriverProfile.presets.count + 1)
        #expect(deck.drivers.first == driver)
        let racer = PlayerInfo(id: UUID(), name: driver.name, deviceRole: .tv)
        let start = RaceCoordinator.raceEntries(players: [racer], designs: [(racer.id, next.stampedRaceDesign())],
                                                config: TVRaceDeck.config(robots: 2, skill: .easy))
        var expected = car
        expected.driver = driver
        #expect(start.entries.first?.1 == expected)
        #expect(start.entries.count == 3)

        other.lastUsedDriverID = driver.id
        #expect(TVRaceSelection.driver(for: other, in: context) == nil)
        TVRaceSelection.restore(profile: other.id, in: context, app: next)
        #expect(next.selectedDesign == nil && next.selectedBlueprint == nil)
        try TVRaceSelection.remember(car: CarDesign.presets[1], driver: DriverProfile.presets[3],
                                     track: TrackBlueprint.skyweaver.blueprint, in: context, app: app)
        TVRaceSelection.restore(profile: owner.id, in: context, app: next)
        #expect(TVRaceSelection.driver(for: owner, in: context) == DriverProfile.presets[3])
        #expect(next.selectedDesign == CarDesign.presets[1])
        #expect(next.selectedBlueprint == TrackBlueprint.skyweaver.blueprint)
    }

    @Test func editedTrackWinsOverRememberedRaceAndUsesTheLatestLibraryVersion() throws {
        let profile = UUID()
        defer { TVRaceSelection.clear(profile: profile) }
        var first = WorldCourses.starters[0].blueprint
        first.trackId = UUID()
        var second = WorldCourses.starters[1].blueprint
        second.trackId = UUID()
        TrackEditorSelection.didSave(first, profile: profile)
        TrackEditorSelection.didSave(second, profile: profile)
        let old = first
        first.worldEmpty = true
        TrackEditorSelection.didSave(first, profile: profile)
        let ids = TrackEditorSelection.recentIDs(profile: profile)
        #expect(ids == [first.trackId, second.trackId])
        #expect(TrackEditorSelection.recentIDs(profile: UUID()).isEmpty)
        let garage: [WorldCourses.Starter] = [("A", second), ("Z", first)]
        for previous in [old, second, TrackBlueprint.skyweaver.blueprint] {
            let deck = TVRaceDeck(selectedTrack: previous, selectedCar: nil, savedTracks: garage,
                                  savedCars: [], recentTrackIDs: ids)
            #expect(deck.tracks.first?.blueprint == first)
            #expect(deck.tracks.first?.name == "Z")
            #expect(deck.tracks.filter { $0.blueprint.trackId == first.trackId }.count == 1)
        }
        TVRaceSelection.clear(profile: profile)
        #expect(TrackEditorSelection.recentIDs(profile: profile).isEmpty)
    }

    @Test func missingOrBrokenEditsCannotDisplaceTheLastPlayableTrack() {
        let profile = UUID()
        defer { TVRaceSelection.clear(profile: profile) }
        var old = WorldCourses.starters[0].blueprint
        old.trackId = UUID()
        var newer = WorldCourses.starters[1].blueprint
        newer.trackId = UUID()
        var invalid = newer
        invalid.segments = []
        TrackEditorSelection.didSave(old, profile: profile)
        TrackEditorSelection.didSave(invalid, profile: profile)
        #expect(TrackEditorSelection.recentIDs(profile: profile) == [old.trackId])
        TrackEditorSelection.didSave(newer, profile: profile)
        func initial(_ library: [WorldCourses.Starter], previous: TrackBlueprint) -> TrackBlueprint? {
            TVRaceDeck(selectedTrack: previous, selectedCar: nil, savedTracks: library, savedCars: [],
                       recentTrackIDs: TrackEditorSelection.recentIDs(profile: profile)).tracks.first?.blueprint
        }
        let previousRace = TrackBlueprint.skyweaver.blueprint
        #expect(initial([("A", invalid), ("Z", old)], previous: newer) == old)
        #expect(initial([("Z", old)], previous: previousRace) == old)
        #expect(initial([("A", invalid)], previous: previousRace) == previousRace)
        #expect(initial([("A", invalid)], previous: newer) == WorldCourses.starters.first?.blueprint)
        #expect(initial([], previous: newer) == WorldCourses.starters.first?.blueprint)
    }

    @Test func browseBothDirectionsAndChooseRivals() {
        let deck = TVRaceDeck(selectedTrack: nil, selectedCar: nil, savedTracks: [], savedCars: [])
        #expect(deck.tracks.first?.name == "Sugar Twist")
        let count = deck.tracks.count
        #expect(TVRaceDeck.index(0, offset: -1, count: count) == count - 1)
        #expect(TVRaceDeck.index(count - 1, offset: 1, count: count) == 0)
        let solo = TVRaceDeck.config(robots: 0, skill: .hard)
        #expect(solo.mode == .solo && solo.aiDifficulty == nil)
        for opponents in 1...3 {
            let grid = TVRaceDeck.config(robots: opponents, skill: .hard)
            #expect(grid.mode == .onePlayer && grid.aiDifficulty == .hard)
            #expect(grid.opponentCount == opponents)
        }
    }

    @Test func couchGridHasTwoOwnedSeatsAndOnlyTheRequestedBots() throws {
        let players = ["P1", "P2"].map { PlayerInfo(id: UUID(), name: $0, deviceRole: .iPad) }
        var first = CarDesign.presets[0]
        var second = CarDesign.presets[1]
        first.driver = DriverProfile.presets[0]
        second.driver = DriverProfile.presets[1]
        let submissions = [(Optional(players[0].id), first), (Optional(players[1].id), second)]
        for count in 0...2 {
            let config = TVRaceDeck.config(robots: count, skill: .hard, twoPlayers: true)
            let result = RaceCoordinator.raceEntries(players: players, designs: submissions, config: config,
                                                     allowCouchBots: true)
            #expect(result.config.mode == .twoPlayer)
            #expect(result.config.opponentCount == count)
            #expect(result.config.aiDifficulty == (count == 0 ? nil : .hard))
            #expect(result.entries.map(\.0) == players.map(\.id) + Array(AIRoster.playerIDs.prefix(count)))
            #expect(result.entries.prefix(2).map(\.1) == [first, second])
            #expect(result.entries.dropFirst(2).allSatisfy { $0.1.driver != nil })
            let rematch = RaceCoordinator.raceEntries(players: players, designs: submissions,
                                                      config: result.config, allowCouchBots: true)
            #expect(rematch.entries.map(\.0) == result.entries.map(\.0))
            #expect(rematch.entries.map(\.1) == result.entries.map(\.1))
            let nearby = RaceCoordinator.raceEntries(players: players, designs: submissions, config: config)
            #expect(nearby.entries.count == 2)
            #expect(nearby.config.aiDifficulty == nil)
        }
        #expect(TVRaceDeck.config(robots: 3, skill: .medium, twoPlayers: true).opponentCount == 2)
        let deck = TVRaceDeck(selectedTrack: nil, selectedCar: first, savedTracks: [], savedCars: [],
                              selectedDriver: first.driver, secondDesign: second)
        #expect(deck.cars.first == first)
        #expect(deck.cars[deck.secondCarIndex].id == second.id)
        #expect(deck.drivers[deck.secondDriverIndex] == second.driver)
    }

    @Test func gamepadButtonsReachLocalSeatsAndUnplugClearsHold() async throws {
        let hub = LoopbackTransport.hub(playerCount: 2)
        let drivers = hub.players.map { DashboardModel(transport: $0, playerName: "Driver") }
        let first = GCController.withExtendedGamepad()
        let second = GCController.withExtendedGamepad()
        let pad1 = try #require(first.extendedGamepad)
        let pad2 = try #require(second.extendedGamepad)
        let input = TVRaceInput()
        defer {
            input.disconnect()
            for driver in drivers { driver.stop() }
            hub.host.stop()
        }
        hub.host.start(role: .host)
        for driver in drivers { driver.start() }
        let cars = drivers.map {
            CarSnapshot(playerID: $0.player.id, progress: 0, speed: 1, boostMeter: 1, livesLeft: 3, lane: 0)
        }
        hub.host.send(.raceSnapshot(RaceSnapshot(raceClock: 10, phase: .racing, cars: cars)), reliably: true)
        for _ in 0..<100 where drivers.contains(where: { $0.myCar == nil }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(drivers.allSatisfy { $0.myCar != nil })
        input.connect(drivers, pads: [pad1, pad2])
        let trigger = try #require(pad1.rightTrigger.pressedChangedHandler)
        trigger(pad1.rightTrigger, 1, true)
        #expect(pad2.leftShoulder.pressedChangedHandler == nil)
        for _ in 0..<100 where input.boost.seats[0] == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(input.boost.seats == [0: .trigger])
        input.refresh([pad2])
        #expect(input.pads[1] === pad2)
        #expect(input.boost.seats.isEmpty)
        #expect(pad1.rightTrigger.pressedChangedHandler == nil)
        trigger(pad1.rightTrigger, 1, true) // queued input from the old pad
        await Task.yield()
        #expect(input.boost.seats.isEmpty)
        input.disconnect()
        #expect(pad2.leftShoulder.pressedChangedHandler == nil)
    }

    @Test func triggerAndRemoteArbitrateOneBoostPerSeat() {
        var state = TVBoostState()
        #expect(state.change(.trigger, seat: 0, pressed: true, armed: false) == nil)
        #expect(state.change(.trigger, seat: 0, pressed: true, armed: true) == true)
        #expect(state.change(.trigger, seat: 0, pressed: true, armed: true) == nil)
        #expect(state.change(.remote, seat: 1, pressed: true, armed: true) == true)
        #expect(state.change(.trigger, seat: 0, pressed: false, armed: false) == false)
        #expect(state.seats == [1: .remote])
        #expect(state.change(.trigger, seat: 1, pressed: false, armed: false) == nil)
        #expect(state.change(.remote, seat: 1, pressed: true, armed: false) == false)
        #expect(state.seats.isEmpty)
    }

    @Test func remoteCanCancelAndReplaceAnExistingTriggerHold() {
        var state = TVBoostState()
        state.change(.trigger, seat: 0, pressed: true, armed: true)
        #expect(state.change(.remote, seat: 0, pressed: true, armed: false) == false)
        #expect(state.change(.remote, seat: 0, pressed: true, armed: true) == true)
        #expect(state.change(.trigger, seat: 0, pressed: false, armed: false) == nil)
        #expect(state.seats == [0: .remote])
    }
}
#endif
