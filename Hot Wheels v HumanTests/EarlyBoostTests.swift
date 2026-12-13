import Foundation
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct EarlyBoostTests {
    private func car(_ charge: Float, player: UUID = UUID()) -> CarComponent {
        CarComponent(playerID: player, design: CarDesign.demoPair[0], livesLeft: 5, boostMeter: charge)
    }

    @Test func onlyLiveEntrantsWithChargeCanStart() {
        for value: Float in [0, -0.01, .infinity, .nan] {
            var empty = car(value)
            #expect(!DriveSystem.requestBoost(&empty, phase: .racing))
            #expect(!empty.boosting && empty.boostHoldGrace == 0)
        }
        var human = car(0.001)
        #expect(BoostButtonView.percent(human.boostMeter) == 1)
        for phase: RacePhase in [.lobby, .buildingTrack, .countdown, .paused, .finished, .results] {
            #expect(!DriveSystem.requestBoost(&human, phase: phase))
        }
        #expect(!DriveSystem.requestBoost(&human, phase: .racing, computer: true))
        #expect(DriveSystem.requestBoost(&human, phase: .racing))
        #expect(DriveSystem.stepBoost(&human, dt: 0.1) > 0)
        #expect(human.boostMeter == 0 && !human.boosting)
        for _ in 0..<3 {
            #expect(!DriveSystem.requestBoost(&human, phase: .racing))
            #expect(DriveSystem.stepBoost(&human, dt: 0.1) == 0)
        }
        human.boostMeter = 1
        human.livesLeft = 0
        #expect(!DriveSystem.requestBoost(&human, phase: .racing))
        human.livesLeft = 1
        human.finished = true
        #expect(!DriveSystem.requestBoost(&human, phase: .racing))
        for id in AIRoster.playerIDs {
            var robot = car(1, player: id)
            #expect(!DriveSystem.requestBoost(&robot, phase: .racing))
            #expect(DriveSystem.requestBoost(&robot, phase: .racing, computer: true))
        }
    }

    @Test func halfPowerStaysProportionalAndOverchargingAddsDurationOnly() {
        var half = car(0.5), full = car(1), extra = car(2)
        let dt: Float = 0.025
        for _ in 0..<40 {
            DriveSystem.requestBoost(&half, phase: .racing)
            DriveSystem.requestBoost(&full, phase: .racing)
            DriveSystem.requestBoost(&extra, phase: .racing)
            let a = DriveSystem.stepBoost(&half, dt: dt)
            let b = DriveSystem.stepBoost(&full, dt: dt)
            let c = DriveSystem.stepBoost(&extra, dt: dt)
            #expect(a > 0 && a == b * 0.5 && b == c)
            #expect(half.boostPower == 0.5 && full.boostPower == 1 && extra.boostPower == 1)
        }
        #expect(abs(half.boostSeconds - 1) < 0.001)
        for _ in 0..<65 {
            DriveSystem.requestBoost(&full, phase: .racing)
            DriveSystem.requestBoost(&extra, phase: .racing)
            _ = DriveSystem.stepBoost(&full, dt: dt)
            _ = DriveSystem.stepBoost(&extra, dt: dt)
        }
        #expect(!full.boosting && extra.boosting && extra.boostMeter > 0.9)
    }

    @Test func dashboardIgnoresEmptyAndStartsEvenForShortTaps() async throws {
        let wire = BoostTestWire()
        let driver = DashboardModel(transport: wire, playerName: "P1")
        driver.start()
        defer { driver.stop() }
        func update(_ charge: Float, _ phase: RacePhase) async throws {
            let snapshot = CarSnapshot(playerID: driver.player.id, progress: 0, speed: 1,
                                       boostMeter: charge, livesLeft: 5, lane: 0)
            wire.input.yield(.message(.raceSnapshot(RaceSnapshot(raceClock: 1, phase: phase, cars: [snapshot]))))
            for _ in 0..<100 where driver.phase != phase || driver.myCar != snapshot {
                try await Task.sleep(for: .milliseconds(5))
            }
            try #require(driver.phase == phase && driver.myCar == snapshot)
        }
        try await update(1, .countdown)
        driver.beginBoost()
        try await update(0, .racing)
        driver.beginBoost()
        #expect(wire.boosts.isEmpty)
        try await update(0.25, .racing)
        driver.beginBoost()
        driver.beginBoost()
        driver.endBoost()
        #expect(wire.boosts == [driver.player.id])
        #if os(tvOS)
        let input = TVRaceInput()
        input.connect([driver], pads: []) {}
        defer { input.disconnect() }
        input.command(.trigger, seat: 0)
        #expect(input.boost.seats[0] == .trigger)
        input.command(.remote, seat: 0)
        #expect(input.boost.seats.isEmpty)
        input.command(.remote, seat: 0)
        input.command(.trigger, seat: 0, pressed: false)
        #expect(input.boost.seats[0] == .remote)
        #expect(wire.boosts.count == 3)
        #endif
        try await update(0, .racing)
        let stopped = wire.boosts.count
        try await Task.sleep(for: .milliseconds(100))
        #expect(wire.boosts.count == stopped)
    }
}

@MainActor
private final class BoostTestWire: GameTransport {
    let state = TransportState.connected
    let (events, input) = AsyncStream<TransportEvent>.makeStream()
    var boosts: [UUID] = []
    func start(role: TransportRole) {}
    func stop() { input.finish() }
    func send(_ message: GameMessage, reliably: Bool) {
        if case .boost(let playerID, _) = message { boosts.append(playerID) }
    }
}
