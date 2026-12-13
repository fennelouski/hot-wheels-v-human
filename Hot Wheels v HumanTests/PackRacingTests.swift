import Foundation
import RealityKit
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct PackRacingTests {
    private func track(_ pieces: [PieceType]) -> TrackBlueprint {
        TrackBlueprint(trackId: UUID(), lanes: 2,
                       segments: ([PieceType.startGate] + pieces + [.finishGate]).enumerated().map {
            SegmentSpec(index: $0.offset, type: $0.element)
        })
    }

    private func grid(_ blueprint: TrackBlueprint, count: Int, seed: UInt64 = 123) -> [DriveSystem.RailCar] {
        let layout = TrackLayoutSolver.solve(blueprint)
        let lane = layout.lanes.center
        let course = RailCourse(layout: layout)
        let road = RacingRoad(layout: layout)
        let designs = [AIRoster.bots[1], AIRoster.bots[2], AIRoster.bots[2], AIRoster.bots[0]]
        return (0..<count).map { slot in
            let traffic = RacingLineState(road: road, slot: slot, count: count)
            let i = road.stations.firstIndex { $0 >= traffic.station }!
            var follow = LaneFollowComponent(waypoints: lane, nextIndex: i,
                loopRanges: course.loopRanges, laterals: layout.lanes.laterals, teleports: layout.lanes.teleports,
                jumps: course.jumps, speedKicks: course.speedKicks,
                line: DrivingLine(layout: layout, lane: lane, seed: seed &+ UInt64(slot), centered: true),
                traffic: traffic)
            follow.fraction = (traffic.station - road.stations[i-1]) / (road.stations[i] - road.stations[i-1])
            return DriveSystem.RailCar(state: CarComponent(playerID: UUID(), design: designs[slot], livesLeft: 5),
                                       follow: follow)
        }
    }

    @Test func elapsedNotCrossingOrderIncludingTiesAndDNFs() throws {
        var first = TimingBeams(), second = TimingBeams()
        first.advance(from: 0, to: 1, dt: 1, end: 4)
        first.advance(from: 1, to: 5, dt: 4, end: 4)
        second.advance(from: 0, to: 0, dt: 1, end: 4)
        #expect(second.elapsed == nil)
        second.advance(from: 0, to: 1, dt: 1, end: 4)
        second.advance(from: 1, to: 5, dt: 3, end: 4)
        #expect(try #require(first.finish) < #require(second.finish))
        #expect(abs(try #require(second.elapsed) - 2.55) < 0.00001)
        let frozen = second.elapsed
        second.advance(from: 5, to: 6, dt: 1, end: 4)
        #expect(second.elapsed == frozen)
        let racers = [first.elapsed, second.elapsed, nil, second.elapsed].map {
            RaceSession.Racer(id: UUID(), design: CarDesign.demoPair[0], livesLeft: 5, finishTime: $0, isOut: $0 == nil)
        }
        let result = RaceSession.freezeResult(id: UUID(), trackID: UUID(), name: "Course", clock: 7, racers: racers)
        #expect(result.rankedEntries.map(\.id) == [racers[1].id, racers[3].id, racers[0].id, racers[2].id])
        #expect(result.winner?.id == racers[1].id)
        #expect(RaceSession.freezeResult(id: UUID(), trackID: UUID(), name: "Course", clock: 7,
                                         racers: [racers[2]]).winner == nil)
    }

    @Test func seedVariesCenteredLinesAndOrderDoesNotMatter() {
        let course = track([.straight, .curve90R, .hillUp, .hillDown, .straight])
        func trace(_ seed: UInt64) -> [Float] {
            var cars = grid(course, count: 1, seed: seed)
            return (0..<120).map { _ in
                DriveSystem.stepPack(&cars, dt: 1/60)
                return cars[0].line.offset
            }
        }
        let solo = trace(123)
        #expect(solo == trace(123))
        #expect(solo != trace(456))
        #expect(solo.contains { abs($0) > 0.005 })
        #expect(solo.allSatisfy { abs($0) <= 0.023 })
        var a = grid(course, count: 4)
        var b = Array(a.reversed())
        for _ in 0..<120 {
            DriveSystem.stepPack(&a, dt: 1/60)
            DriveSystem.stepPack(&b, dt: 1/60)
        }
        #expect(a.map { $0.line.station } == b.reversed().map { $0.line.station })
        #expect(a.map { $0.line.offset } == b.reversed().map { $0.line.offset })
    }

    @Test func rearCarChangesLanesAcrossPiecesToOvertake() {
        let straight = track(Array(repeating: .straight, count: 28))
        for count in 3...4 {
            var cars = grid(straight, count: count)
            cars[0].state.paceScale = 0.73
            cars[1].state.paceScale = 1.25
            if count == 4 { cars[3].state.paceScale = 0.5 }
            var crossedPieces = Set<Int>()
            var passed = false
            var previous = cars[2].line.offset
            for _ in 0..<1000 {
                DriveSystem.stepPack(&cars, dt: 1/60)
                let car = cars[2]
                if car.line.pass != nil { crossedPieces.insert(car.follow.line!.activePiece) }
                if abs(car.line.offset - previous) > 0.011 { Issue.record("Lane switch snapped"); break }
                previous = car.line.offset
                if car.line.station > cars[0].line.station + RaceTuning.noseGap {
                    passed = true
                    break
                }
            }
            #expect(crossedPieces.count >= 3)
            #expect(passed)
        }
    }

    @Test func everyWorldAndLegacyRingAcceptOneThroughFourCars() {
        var legacy = track([.straight, .loop, .straight, .straight])
        legacy.segments[2].wideLoop = nil
        for (name, blueprint) in WorldCourses.starters + [("Legacy", legacy)] {
            for count in 1...4 {
                var cars = grid(blueprint, count: count)
                var finished = 0
                for _ in 0..<4000 {
                    let before = cars.map { $0.line.station }
                    DriveSystem.stepPack(&cars, dt: 1/20)
                    for i in cars.indices {
                        let a = cars[i].line
                        if !simd_length(cars[i].pose!.position).isFinite || a.station < before[i] - 0.0001 ||
                            abs(a.offset) > 0.086 {
                            Issue.record("Bad pose on \(name), slot \(i)"); return
                        }
                        for j in cars.indices where j < i {
                            let b = cars[j].line
                            if abs(a.station-b.station) < 0.31 && abs(a.offset-b.offset) < 0.125 {
                                Issue.record("Unsafe merge \(name), \(a.slot) at \(a.station), \(b.slot) at \(b.station)"); return
                            }
                        }
                    }
                    cars.removeAll {
                        if $0.line.timing.finish == nil { return false }
                        finished += 1
                        return true
                    }
                    if cars.isEmpty { break }
                }
                #expect(finished == count, "\(name) \(count)-car field stalled")
            }
        }
    }

    @Test func botLineupAndIdenticalSavedCarsKeepEntrantIDs() throws {
        let car = CarDesign.demoPair[0]
        let players = (1...4).map { PlayerInfo(id: UUID(), name: "Player \($0)", deviceRole: .iPad) }
        for n in 1...4 {
            let config = MatchConfig(mode: .onePlayer, aiDifficulty: .hard, opponentCount: n-1)
            let race = RaceCoordinator.raceEntries(players: [players[0]], designs: [(players[0].id, car)], config: config)
            #expect(Set(race.entries.map { $0.0 }).count == n)
            #expect(race.entries.first?.0 == players.first?.id)
            if n > 1 {
                let humans = Array(players.prefix(n))
                let mixed = RaceCoordinator.raceEntries(players: humans, designs: humans.map { ($0.id, car) }, config: config)
                #expect(mixed.entries.map { $0.0 } == humans.map(\.id))
            }
        }
        let old = Data(#"{"mode":"onePlayer","aiDifficulty":"medium","laps":1,"lives":5}"#.utf8)
        #expect(try JSONDecoder().decode(MatchConfig.self, from: old).opponentCount == nil)
    }
}
