#if os(tvOS)
import Foundation
import Testing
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
        var switches = 0
        input.connect(drivers, pads: [pad1, pad2]) { switches += 1 }
        let trigger = try #require(pad1.rightTrigger.pressedChangedHandler)
        trigger(pad1.rightTrigger, 1, true)
        pad2.leftShoulder.pressedChangedHandler?(pad2.leftShoulder, 1, true)
        for _ in 0..<100 where input.boost.seats[0] == nil || switches == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(input.boost.seats == [0: .trigger])
        #expect(switches == 1)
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
