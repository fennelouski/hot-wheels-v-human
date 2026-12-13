import Foundation
import RealityKit
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct SkyweaverTests {
    @Test func highSideCameraCoversTheFullClimbButNotTheTunnel() {
        let layout = TrackLayoutSolver.solve(TrackBlueprint.skyweaver.blueprint)
        let weight = RaceTuning.hillCameraWeights(layout)
        #expect(weight.count == layout.lanes.center.count)
        #expect(weight.allSatisfy { (0...1).contains($0) })
        #expect(weight.contains { $0 > 0 && $0 < 1 })
        for (i,piece) in layout.pieces.enumerated() {
            let delta = piece.definition.elevationDelta
            guard delta != 0 else { continue }
            let start = layout.lanes.pieceStartIndices[i]
            let end = layout.lanes.pieceStartIndices[i+1]
            if min(piece.entryLevel,piece.entryLevel + delta) >= 0 {
                #expect(weight[start...end].allSatisfy { $0 == 1 })
            } else {
                #expect(weight[(start+end)/2] == 0)
            }
        }
    }

    @Test func everyPieceIsRealAndEditable() throws {
        let track = TrackBlueprint.skyweaver.blueprint
        let model = TrackBuilderModel()
        model.load(preset: track)
        let validation = BlueprintValidator.validate(track)
        #expect(validation.reasons == [])
        #expect(model.isRaceable && model.isDigging)
        #expect(model.types.count == 53)
        #expect(Set(model.types) == Set(PieceType.allCases))
        #expect(model.ghostIndices.count == 1)
        #expect(model.portalExits.count == 1)
        #expect(TunnelPlan.mouths(in: model.layout).count == 2)
        model.removeLast()
        #expect(!model.isRaceable)
        model.append(.curve90R)
        model.append(.finishGate)
        #expect(model.isRaceable)
        #expect(model.blueprint != track)
        let saved = try JSONEncoder().encode(model.blueprint)
        let reopened = TrackBuilderModel()
        reopened.load(preset: try JSONDecoder().decode(TrackBlueprint.self, from: saved))
        #expect(reopened.blueprint == model.blueprint)
        model.load(preset: track)
        #expect(model.blueprint == track)
        #expect(TrackBlueprint.starters.first?.blueprint == track)
    }

    @Test func levelBridgeClearsBothUnderpassesAndAllSupportsMissTheRoad() throws {
        let layout = TrackLayoutSolver.solve(TrackBlueprint.skyweaver.blueprint)
        let bridge = layout.pieces.filter { $0.entryLevel == 6 && $0.definition.type == .straight }
        #expect(bridge.count == 6)
        let z = try #require(bridge.first?.entryPosition.z)
        for x: Float in [0, -3.2] {
            let lower = try #require(layout.pieces.first { piece in
                let box = piece.worldFootprint
                return piece.entryLevel == 0 && box.minX < x && box.maxX > x && box.minZ < z && box.maxZ > z
            })
            #expect(lower.definition.type == .straight)
            #expect(abs(cos(lower.entryYaw)) > 0.999)
            let crossing = bridge.filter { abs($0.entryPosition.x - x) < 0.001 }
            let upper = try #require(crossing.first)
            #expect(abs(cos(upper.entryYaw)) < 0.001)
            #expect(upper.entryPosition.y - lower.entryPosition.y > 1.19)
            for span in bridge {
                let box = span.worldFootprint
                let postX = (box.minX + box.maxX) / 2
                #expect(abs(postX - x) > 0.39)
            }
        }
        let points = layout.lanes.center
        #expect(layout.lanes.teleports.count == 1)
        for i in points.indices.dropLast() {
            let distance = simd_distance(points[i], points[i + 1])
            if layout.lanes.teleports.contains(i) {
                #expect(distance > 0.70)
            } else {
                #expect(distance > 0.001 && distance < 0.17)
            }
        }
    }

    /// Exercise the same rail mechanics as RaceSession, including launch
    /// boundaries, downhill kicks, both corkscrews and the deliberate warp.
    @Test func traverseBothRailsAndLandBeforeTheTurn() throws {
        let route = TrackLayoutSolver.solve(TrackBlueprint.skyweaver.blueprint)
        let course = RailCourse(layout: route)
        #expect(course.loopRanges.count == 2)
        #expect(course.jumps.count == 1)
        let jump = try #require(course.jumps.first)
        let portal = try #require(route.lanes.teleports.first)
        let starts = route.lanes.pieceStartIndices
        let jumpPiece = try #require(route.pieces.firstIndex { $0.definition.type == .rampJump })
        #expect(route.pieces[jumpPiece + 1].definition.type == .straight)
        for left in [true, false] {
            let lane = DrivingLine.grid(route, left: left)
            for design in CarDesign.demoPair {
                var follow = LaneFollowComponent(waypoints: lane, loopRanges: course.loopRanges,
                    laterals: route.lanes.laterals, teleports: route.lanes.teleports,
                    jumps: course.jumps, speedKicks: course.speedKicks,
                    line: DrivingLine(layout: route, lane: lane, seed: left ? 0xFEED : 0xC0DE))
                var state = CarComponent(playerID: UUID(), design: design, livesLeft: 5, rideHeight: 0.05)
                var previous: SIMD3<Float> = .zero
                var observed: [String] = []
                func logOnce(_ key: String) {
                    if !observed.contains(key) { observed.append(key) }
                }
                for _ in 0..<3600 {
                    let index = follow.nextIndex
                    let pose = DriveSystem.railStep(follow: &follow, state: &state, dt: 1 / 60)
                    let p = pose.position
                    guard follow.nextIndex >= index && p.x.isFinite && p.y.isFinite && p.z.isFinite else {
                        Issue.record("Invalid motion at waypoint \(index)"); break
                    }
                    if index <= portal && follow.nextIndex > portal {
                        #expect(simd_distance(p, previous) > 0.70)
                        logOnce("warp")
                    } else if simd_distance(p, previous) > 0.35 {
                        Issue.record("Unexpected gap at \(index)"); break
                    }
                    previous = p
                    if abs(p.z - 2.414) < 0.10 && p.y < 0.15 {
                        if abs(p.x) < 0.15 { logOnce("under") }
                        if abs(p.x + 3.2) < 0.15 { logOnce("under again") }
                    }
                    if pose.orientation.act([0, 1, 0]).y < -0.92 {
                        logOnce(follow.nextIndex < portal ? "loop" : "return loop")
                    }
                    if abs(p.x) < 0.12 && p.y > 1.17 && abs(p.z - 2.414) < 0.15 { logOnce("over") }
                    if p.y < -0.3 { logOnce("tunnel") }
                    if jump.launch.contains(follow.nextIndex) && follow.airborne { logOnce("jump") }
                    if (starts[jumpPiece+1]...starts[jumpPiece+2]+1).contains(follow.nextIndex),
                       !follow.airborne && observed.contains("jump") { logOnce("land") }
                    if follow.nextIndex == lane.count - 1 && simd_distance(p, lane.last!) < RaceTuning.finishCatchRadius {
                        logOnce("finish")
                        break
                    }
                }
                #expect(observed == ["under", "loop", "over", "tunnel", "warp", "jump", "land",
                                     "return loop", "under again", "finish"])
            }
        }
    }
}
