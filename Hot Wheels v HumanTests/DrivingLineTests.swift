import Foundation
import RealityKit
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct DrivingLineTests {
    /// A small production rail trace usable by tools/plot_driving_lines.swift.
    struct Trace: Codable {
        let type: String
        let speed: Float
        let seed: UInt64
        let points: [[Float]]
    }

    @Test func realRailTracesVaryAcrossTheKit() throws {
        var traces: [Trace] = []
        for type in PieceType.allCases {
            for turns in 0..<4 {
                let types: [PieceType] = Array(repeating: .curve90L, count: turns) + [type, .straight]
                let bp = TrackBlueprint(trackId: UUID(), lanes: 2, segments: types.enumerated().map {
                    SegmentSpec(index: $0.offset, type: $0.element)
                })
                let layout = TrackLayoutSolver.solve(bp)
                let course = RailCourse(layout: layout)
                let first = max(1,layout.lanes.pieceStartIndices[turns])
                let last = layout.lanes.pieceStartIndices[turns+1]-1
                for left in [false, true] {
                    let lane = DrivingLine.grid(layout, left: left)
                    let plan = DrivingLine(layout: layout, lane: lane, seed: 0)
                    let firstSpan = try #require(plan.spans[first])
                    var apexes: [Float] = []
                    for speed: Float in [1, 1.8, 2.8] {
                        let picker = { (seed: UInt64) in
                            DrivingLine.select(firstSpan, speed: speed, seed: seed, lap: 0)
                        }
                        let choices = (0..<32).map { picker(UInt64($0)) }
                        #expect(choices.contains { $0.amplitude > 0 })
                        #expect(choices.contains { $0.amplitude < 0 })
                        #expect(picker(0) == picker(0))
                        apexes.append(picker(0).apex)
                        var excursions: [Float] = []
                        for seed in [UInt64(0), UInt64(choices.firstIndex { $0.amplitude * picker(0).amplitude < 0 }!)] {
                            var line = DrivingLine(layout: layout, lane: lane, seed: seed)
                            line.enter(index: first, speed: speed, lap: 0, airborne: false)
                            let start = line.sample(index: first, fraction: 0, airborne: false)
                            let end = line.sample(index: last, fraction: 1, airborne: false)
                            #expect(start.offset == 0 && start.steering == 0)
                            #expect(abs(end.offset) < 0.000001 && abs(end.steering) < 0.00001)
                            var follow = LaneFollowComponent(waypoints: lane, nextIndex: first,
                                loopRanges: course.loopRanges, laterals: layout.lanes.laterals,
                                teleports: layout.lanes.teleports, jumps: course.jumps,
                                speedKicks: course.speedKicks, speed: speed, line: line)
                            var car = CarComponent(playerID: UUID(), design: CarDesign.demoPair[0],
                                                   livesLeft: 3, rideHeight: 0)
                            var samples: [[Float]] = [[0,0]]
                            var peak: Float = 0
                            for _ in 0..<1600 {
                                let pose = DriveSystem.railStep(follow: &follow, state: &car, dt: 1/120)
                                let i = follow.nextIndex
                                guard i <= last, let span = line.spans[i] else { break }
                                let w = SIMD3<Float>(repeating: follow.fraction)
                                let nominal = simd_mix(lane[i-1],lane[i],w)
                                let axis = simd_normalize(simd_mix(layout.lanes.laterals[i-1],
                                                                   layout.lanes.laterals[i], w))
                                let delta = simd_dot(pose.position - nominal,axis)
                                if !delta.isFinite || abs(delta) > 0.0151 {
                                    Issue.record("Out of lane at \(type) \(delta)"); break
                                }
                                if type.isLoop && follow.airborne { Issue.record("Released in loop"); break }
                                if follow.airborne && (type == .rampJump || type == .bump) && abs(delta) > 0.0001 {
                                    Issue.record("Steering in flight at \(span.progress(follow.fraction))"); break
                                }
                                if abs(delta) > abs(peak) { peak = delta }
                                if turns == 0 && left { samples.append([span.progress(follow.fraction), delta * 1000]) }
                            }
                            #expect(follow.nextIndex > last)
                            #expect(follow.line?.activePiece == turns + 1)
                            excursions.append(peak)
                            if turns == 0 && left {
                                traces.append(Trace(type: type.rawValue, speed: speed, seed: seed, points: samples))
                            }
                        }
                        #expect(excursions[0] * excursions[1] < 0, "No distinct paths for \(type) at \(speed)")
                    }
                    #expect(apexes[0] < apexes[1] && apexes[1] < apexes[2])
                }
            }
        }
        // Export through the test result bundle, not the player's save folder.
        let data = try JSONEncoder().encode(traces)
        Attachment.record(data, named: "Driving-lines.json")
    }

    @Test func adjacentChoicesAndPortalsAreStable() throws {
        let layout = TrackLayoutSolver.solve(TrackBlueprint.skyweaver.blueprint)
        let lane = DrivingLine.grid(layout, left: true)
        var driver = DrivingLine(layout: layout, lane: lane, seed: 792)
        for portal in layout.lanes.teleports {
            #expect(driver.spans[portal+1] == nil)
            driver.enter(index: portal+2, speed: 2.4, lap: 0, airborne: false)
            let choice = driver.choice
            driver.enter(index: portal+3, speed: 0.7, lap: 0, airborne: false)
            #expect(driver.entrySpeed == 2.4)
            #expect(driver.choice == choice)
        }
    }
}
