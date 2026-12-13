import Foundation
import RealityKit
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct RaceMotionTests {
    private func route() -> TrackLayout {
        let pieces: [PieceType] = [.startGate, .straight, .curve90L, .curve90R, .curveLarge,
                                   .hillUp, .hillDown, .straight, .loop, .straight, .loopLeft,
                                   .straight, .rampJump, .straight, .finishGate]
        return TrackLayoutSolver.solve(TrackBlueprint(trackId: UUID(), lanes: 2, segments:
            pieces.enumerated().map { SegmentSpec(index: $0.offset, type: $0.element) }))
    }

    /// Probe each knot twice at exactly the same road station. Do not let a
    /// ballistic launch, traffic, or the presentation slerp hide a discontinuity.
    @Test func rideHeightAndBodyFrameMeetAtEveryWaypoint() {
        let layout = route(), road = RacingRoad(layout: layout), lane = layout.lanes
        let course = RailCourse(layout: layout)
        for slot in [0, 1] {
            func sample(_ i: Int, _ fraction: Float) -> (position: SIMD3<Float>, orientation: simd_quatf) {
                var f = LaneFollowComponent(waypoints: lane.center, nextIndex: i,
                    loopRanges: course.loopRanges, laterals: lane.laterals, fraction: fraction,
                    verticalVelocity: -10, traffic: RacingLineState(road: road, slot: slot, count: 2))
                var car = CarComponent(playerID: UUID(), design: .demoPair[slot], livesLeft: 5,
                                       rideHeight: CarFactory.rideHeight(visualHeight: 0.09))
                return DriveSystem.railStep(follow: &f, state: &car, dt: 0)
            }
            var worstKick: Float = 0, worstTurn: Float = 0
            for i in 1..<(lane.center.count - 1) {
                let inbound = sample(i, 1), outbound = sample(i + 1, 0)
                let direction = SIMD3<Float>(0,0,1)
                worstKick = max(worstKick, simd_distance(inbound.position, outbound.position))
                worstTurn = max(worstTurn, simd_distance(inbound.orientation.act(direction),
                                                       outbound.orientation.act(direction)))
            }
            #expect(worstKick < 0.00001)
            #expect(worstTurn < 0.00001)
        }
    }

    @Test func flatCurveTravelIsTangentContinuousWithinTheLane() {
        let layout = route(), lane = layout.lanes, road = RacingRoad(layout: layout)
        let i = lane.pieceStartIndices[2] + 2
        func point(_ index: Int, _ u: Float, count: Int = 1) -> SIMD3<Float> {
            var f = LaneFollowComponent(waypoints: lane.center, nextIndex: index,
                laterals: lane.laterals, fraction: u, traffic: RacingLineState(road: road, slot: 0, count: count))
            var car = CarComponent(playerID: UUID(), design: .demoPair[0], livesLeft: 5, rideHeight: 0)
            return DriveSystem.railStep(follow: &f, state: &car, dt: 0).position
        }
        let knot = lane.center[i]
        let incoming = simd_normalize(knot - point(i, 0.99))
        let outgoing = simd_normalize(point(i + 1, 0.01) - knot)
        #expect(simd_distance(incoming, outgoing) < 0.02)
        let chord = (lane.center[i - 1] + knot) / 2
        #expect(simd_distance(chord, point(i, 0.5)) <= 0.00401)

        // Where a left turn immediately becomes a right, an off-centre
        // racer must not get a step change in velocity at the shared port.
        let j = lane.pieceStartIndices[3] - 1
        let port = point(j, 1, count: 4)
        let before = (port - point(j, 0.99, count: 4)) / (road.stations[j] - road.stations[j - 1])
        let after = (point(j + 1, 0.01, count: 4) - port) / (road.stations[j + 1] - road.stations[j])
        #expect(simd_distance(before, after) / 0.01 < 0.03)
    }

    @Test func portalGapNeverSteersTheBody() {
        let lane: [SIMD3<Float>] = [[0,0,0], [0,0,1], [8,0,-5], [8,0,-4]]
        for i in [1,3] {
            var f = LaneFollowComponent(waypoints: lane, nextIndex: i, teleports: [1],
                                        fraction: i == 1 ? 1 : 0)
            var car = CarComponent(playerID: UUID(), design: .demoPair[0], livesLeft: 5)
            let pose = DriveSystem.railStep(follow: &f, state: &car, dt: 0)
            #expect(simd_distance(pose.orientation.act([0,0,1]), [0,0,1]) < 0.00001)
        }
    }

    @Test func loopFramingChangesBetweenWaypointsWithoutJumpingAtKnots() {
        let layout = route(), points = layout.lanes.center
        for ring in RailCourse(layout: layout).loopRanges {
            let i = ring.lowerBound - RaceTuning.loopCamLead / 2
            let pack = points[i]
            func focus(_ index: Int, _ f: Float) -> SIMD3<Float> {
                RaceTuning.loopFocus(points, range: ring, index: index, fraction: f, pack: pack)
            }
            #expect(simd_distance(focus(i, 1), focus(i+1, 0)) < 0.00001)
            #expect(simd_distance(focus(i, 0), focus(i, 0.5)) > 0.001)
        }
    }

    @Test func adjacentLoopShotsHandOffWithoutCuttingOrDelayingNormalTracking() {
        var shot = RaceTuning.LoopAim()
        let first = SIMD3<Float>(0, 0.4, 1), second = first + [0.3, 0, 1.65]
        #expect(shot.resolve(first, entry: 16, dt: 1/60) == first)
        let next = shot.resolve(second, entry: 100, dt: 1/60)
        #expect(simd_distance(next, first) < 0.17)
        var settled = next
        for _ in 1..<60 { settled = shot.resolve(second, entry: 100, dt: 1/60) }
        #expect(simd_distance(settled, second) < 0.005)
        #expect(shot.resolve(first, entry: nil, dt: 1/60) == first)
    }

    @Test func equalElapsedTimeGivesEquivalentFramingAndSteeringResponse() {
        for rate in [RaceTuning.chaseEaseRate, RaceTuning.escapeEaseRate] {
            let one = RaceTuning.loopEase(dt: 1/30, rate: rate)
            let half = RaceTuning.loopEase(dt: 1/60, rate: rate)
            #expect(abs(1 - (1 - half) * (1 - half) - one) < 0.00001)
        }
        let half = RaceTuning.orientationEase(dt: 1/60)
        #expect(abs(half - RaceTuning.railOrientationBlend) < 0.00001)
        #expect(abs(1 - (1 - half) * (1 - half) - RaceTuning.orientationEase(dt: 1/30)) < 0.00001)
    }
}
