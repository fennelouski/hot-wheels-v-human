import Foundation
import RealityKit
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct ClimbBoostTests {
    private func lane(_ rise: Float, loop: Bool = false) -> LaneFollowComponent {
        let run = sqrt(max(0, 1 - rise * rise))
        let points: [SIMD3<Float>] = [.zero, [0, rise, run], [0, rise, run+1], [0, rise, run+2]]
        return LaneFollowComponent(waypoints: points, nextIndex: 1,
                                   loopRanges: loop ? [1...3] : [], speed: 1.35)
    }

    /// Subtract a coast at the very same station. Gravity, drive and drag
    /// are deliberately different on climbs, so raw speeds can't be compared.
    private func shove(_ lane: LaneFollowComponent, charge: Float = 1) -> Float {
        let dt: Float = 1 / 120
        func step(_ boosting: Bool) -> Float {
            var car = CarComponent(playerID: UUID(), design: .demoPair[0], livesLeft: 5, boostMeter: charge)
            var follow = lane
            if boosting { DriveSystem.requestBoost(&car, phase: .racing) }
            _ = DriveSystem.railStep(follow: &follow, state: &car, dt: dt)
            if boosting {
                #expect(abs(car.boostMeter - (charge - dt / RaceTuning.boostDrainTime)) < 0.00001)
            }
            return follow.speed
        }
        return (step(true) - step(false)) / dt
    }

    @Test func addedThrustBelongsOnlyToTheCurrentClimb() {
        let flat = shove(lane(0))
        let normal = RaceTuning.boostAccel[CarDesign.demoPair[0].chassis]! * (0.5 + 0.5 / 120 / RaceTuning.boostRampTime)
        #expect(abs(flat - normal) < 0.0001)
        var approach = lane(0.5)
        approach.loopRanges = [2...3]
        approach.fraction = 0.65
        let hill = shove(lane(0.5)), near = shove(approach), ring = shove(lane(1, loop: true))
        #expect(flat < shove(lane(0.25)) && shove(lane(0.25)) < hill)
        #expect(hill < near && near <= ring && ring <= flat * 2.001)
        for track in [lane(0.5), approach, lane(1, loop: true)] {
            let full = shove(track)
            #expect(abs(shove(track, charge: 0.5) - full / 2) < 0.0001)
            #expect(abs(shove(track, charge: 2) - full) < 0.0001)
        }
        var flight = approach, jump = approach
        flight.airborne = true
        jump.jumps = [.init(launch: 1...3, landBy: 3)]
        for track in [lane(-0.5), lane(-1, loop: true), lane(0, loop: true),
                      lane(0.04, loop: true), flight, jump] {
            #expect(abs(shove(track) - flat) < 0.0001)
        }
        approach.loopRanges = [3...3]
        approach.teleports = [1]
        #expect(abs(shove(approach) - hill) < 0.0001)
    }

    @Test func noFreeClimbingPowerAndNoBonusLeftOnTheDescent() {
        let dt: Float = 1/60
        for (rise, charge): (Float, Float) in [(0.92, 0), (-0.85, 1), (0, 1)] {
            var follow = lane(rise, loop: true)
            var car = CarComponent(playerID: UUID(), design: .demoPair[0], livesLeft: 5, boostMeter: charge)
            let chassis = car.design.chassis
            let speed = follow.speed
            DriveSystem.requestBoost(&car, phase: .racing)
            var control = car
            let regular = DriveSystem.stepBoost(&control, dt: dt)
            let drag = chassis.dragCoefficient * speed * speed / chassis.mass
            _ = DriveSystem.railStep(follow: &follow, state: &car, dt: dt)
            #expect(abs(follow.speed - (speed + (regular - drag) * dt)) < 0.000001)
        }
    }

    @Test func aHitchCannotCatapultABoostingCarAcrossTheRing() {
        for design in CarDesign.demoPair + AIRoster.bots {
            for power: Float in [0.25, 0.5, 1] {
                var follow = lane(1, loop: true)
                follow.speed = RaceTuning.loopSpeedCap * RaceTuning.railSpeedScale
                var car = CarComponent(playerID: UUID(), design: design, livesLeft: 5, boostMeter: power)
                DriveSystem.requestBoost(&car, phase: .racing)
                car.boostSeconds = RaceTuning.boostRampTime
                let limit = follow.speed + RaceTuning.boostLoopHeadroom * power
                _ = DriveSystem.railStep(follow: &follow, state: &car, dt: Float(RaceTuning.maximumRailStep))
                #expect(follow.speed <= limit && !follow.airborne)
            }
        }
    }

    @Test func timingOneTapOnTheAscentBeatsSpendingItAfterTheCrest() throws {
        for type in [PieceType.loop, .loopLeft] {
            let pieces: [PieceType] = [.startGate, .straight, .hillUp, type, .straight, .hillDown, .finishGate]
            let track = TrackBlueprint(trackId: UUID(), lanes: 2, segments:
                pieces.enumerated().map { SegmentSpec(index: $0.offset, type: $0.element) })
            let layout = TrackLayoutSolver.solve(track), road = RacingRoad(layout: layout)
            let lane = layout.lanes.center, course = RailCourse(layout: layout)
            let ring = try #require(course.loopRanges.first)
            for dt: Float in [1/60, 1/30, 1/20] {
                // Same design and charge; swap lanes to rule out a seat advantage.
                for early in 0...1 {
                    var active = (0...1).map { slot in
                        let traffic = RacingLineState(road: road, slot: slot, count: 2)
                        let i = road.stations.firstIndex { $0 >= traffic.station }!
                        var follow = LaneFollowComponent(waypoints: lane, nextIndex: i, loopRanges: course.loopRanges,
                            laterals: layout.lanes.laterals, line: DrivingLine(layout: layout, lane: lane,
                            seed: UInt64(slot), centered: true), traffic: traffic)
                        follow.fraction = (traffic.station - road.stations[i-1]) / (road.stations[i] - road.stations[i-1])
                        let state = CarComponent(playerID: UUID(), design: .demoPair[0], livesLeft: 5,
                                                 boostMeter: RaceTuning.boostMaxCharge)
                        return DriveSystem.RailCar(state: state, follow: follow)
                    }
                    var fired = Set<Int>(), times = [Int: TimeInterval]()
                    for _ in 0..<1200 {
                        for i in active.indices {
                            let f = active[i].follow, slot = active[i].line.slot
                            guard ring.contains(f.nextIndex), !fired.contains(slot) else { continue }
                            let slope = simd_normalize(lane[f.nextIndex] - lane[f.nextIndex-1]).y
                            if slot == early ? slope > 0.15 : slope < -0.15 {
                                #expect(DriveSystem.requestBoost(&active[i].state, phase: .racing))
                                fired.insert(slot)
                            }
                        }
                        DriveSystem.stepPack(&active, dt: dt)
                        for car in active {
                            let f = car.follow
                            if ring.contains(f.nextIndex) && f.airborne { Issue.record("Left the loop"); return }
                            if car.line.timing.finish != nil, let time = car.line.timing.elapsed { times[car.line.slot] = time }
                        }
                        active.removeAll { $0.line.timing.finish != nil }
                        if active.isEmpty { break }
                    }
                    #expect(fired.count == 2)
                    let uphill = try #require(times[early]), downhill = try #require(times[1-early])
                    print("Climb QA: \(type), \(1/dt) Hz, uphill seat \(early) \(uphill)s, downhill \(downhill)s")
                    #expect(uphill + 0.05 < downhill)
                }
            }
        }
    }
}
