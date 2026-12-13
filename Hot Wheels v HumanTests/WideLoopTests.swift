import Foundation
import RealityKit
import Testing
import simd
@testable import Hot_Wheels_v_Human

struct WideLoopTests {
    typealias V = SIMD3<Float>

    @Test func hitchCannotStarveRailClockOrFinishQueue() {
        #expect(RaceTuning.raceDelta(0.016, pinned: true) == 0.016)
        #expect(RaceTuning.raceDelta(0.45, pinned: true) == RaceTuning.maximumRailStep)
        #expect(RaceTuning.raceDelta(0.45, pinned: false) > RaceTuning.hitchRollbackThreshold)
    }

    @Test(arguments: [PieceType.loop, .loopLeft])
    func bothLanesUseTheFullBedAtEveryStationAndHeading(hand: PieceType) throws {
        let ring = PieceCatalog.definition(for: hand)
        let frames = try #require(WideLoop.stations(for: ring.modelName))
        #expect(ring.exitOffset.x == (hand == .loopLeft ? 0.2 : -0.2))
        #expect(simd_distance(frames.first!.forward, V(0,0,1)) < 0.000001)
        #expect(simd_distance(frames.last!.forward, V(0,0,1)) < 0.000001)
        let straight = PieceCatalog.definition(for: .straight)
        let standard = straight.footprint.maxX - straight.footprint.minX
        #expect(ring.laneHalfWidth == straight.laneHalfWidth)
        for turns in 0...3 {
            let types: [PieceType] = [.startGate] + Array(repeating: .curve90L, count: turns)
                + [.straight, hand, .straight, .finishGate]
            let bp = TrackBlueprint(trackId: UUID(), lanes: 2, segments: types.enumerated().map {
                SegmentSpec(index: $0.offset, type: $0.element)
            })
            let result = TrackLayoutSolver.solve(bp)
            let piece = result.pieces[turns+2], lanes = result.lanes
            let seam = lanes.pieceStartIndices[turns+2] - 1
            let camera = RaceTuning.loopCameraOffset(entryLeft: lanes.laterals[seam], distance: 1.6)
            let sight = simd_normalize(camera)
            #expect(abs(simd_dot(sight, lanes.laterals[seam])) > 0.93)
            #expect(camera.z <= 0)
            #expect(camera.y > 0)
            let ringRange = RailCourse(layout: result).loopRanges[0]
            for lane in [lanes.left, lanes.right] {
                let focus = RaceTuning.loopFocus(lane, range: ringRange,
                                                  index: seam + 1, pack: lane[seam])
                #expect(abs(focus.y - lane[seam].y - WideLoop.radius) < 0.001)
                let middle = seam + WideLoop.frames.count / 2
                #expect(simd_distance(focus, RaceTuning.loopFocus(lane, range: ringRange,
                     index: middle, pack: lane[middle])) < 0.0001)
            }
            for (i, frame) in frames.enumerated() {
                let left = frame.point(WideLoop.section[1]), right = frame.point(WideLoop.section[0])
                #expect(abs(simd_distance(left, right) - standard) < 0.00001)
                #expect(abs(simd_distance(frame.point(WideLoop.section[4]),
                                          frame.point(WideLoop.section[5])) - 0.36) < 0.00001)
                #expect(abs(simd_dot(frame.forward, frame.left)) < 0.00001)
                #expect(simd_dot(simd_cross(frame.forward, frame.left), frame.up) > 0.9999)
                let k = seam + i
                let center = piece.entryPosition + rotated(frame.center, by: piece.entryYaw)
                let offset = rotated(frame.left, by: piece.entryYaw) * straight.laneHalfWidth
                #expect(simd_distance(lanes.left[k], center + offset) < 0.00001)
                #expect(simd_distance(lanes.right[k], center - offset) < 0.00001)
            }
            #expect(simd_distance(result.pieces[turns+3].entryPosition,
                                  lanes.center[seam + WideLoop.frames.count - 1]) < 0.00001)
        }
        #expect(WideLoop.frames[WideLoop.frames.count / 2].up.y < -0.999)
    }

    @Test(arguments: [PieceType.loop, .loopLeft])
    func nonlocalSweepsDoNotIntersectEvenWithApproachAndRunout(hand: PieceType) throws {
        let ring = PieceCatalog.definition(for: hand)
        let frames = try #require(WideLoop.stations(for: ring.modelName))
        // Bound each mesh strip by its 16 corners. Project them on the
        // center-to-center axis to measure a conservative separating gap
        // for every nonlocal pair. This also covers triangle interiors.
        func straight(_ p: V) -> WideLoop.Frame { .init(p,[0,0,1],[0,1,0]) }
        let before = (1...12).reversed().map { straight([0,0,-0.8 * Float($0) / 12]) }
        let after = (1...12).map { straight([ring.exitOffset.x,0,WideLoop.run + 0.8 * Float($0) / 12]) }
        let stations = before + frames + after
        var length: Float = 0, clearance: Float = .infinity
        var spans: [(position: V, vertices: [V], distance: Float)] = []
        for (a,b) in zip(stations, stations.dropFirst()) {
            let half = simd_distance(a.center,b.center) / 2
            let center = (a.center+b.center) / 2
            // Locally, none of the eight profile edges may fold back.
            let direction = simd_normalize(a.forward + b.forward)
            #expect(WideLoop.section.allSatisfy { simd_dot(b.point($0) - a.point($0), direction) > 0.001 })
            let vertices = WideLoop.section.map(a.point) + WideLoop.section.map(b.point)
            for other in spans where length + half - other.distance >= 0.8 {
                let axis = simd_normalize(center - other.position)
                let near = vertices.map { simd_dot($0,axis) }.min()!
                let far = other.vertices.map { simd_dot($0,axis) }.max()!
                clearance = min(clearance, near - far)
            }
            spans.append((center,vertices,length+half))
            length += 2 * half
        }
        print("Wide loop minimum conservative nonlocal mesh clearance: \(clearance) m")
        #expect(clearance > 0.05)
        #expect(WideLoop.sweep(frames).allSatisfy { $0.z >= -0.0001 && $0.z <= WideLoop.run + 0.0001 })
    }

    @Test func aDifferentLevelIsNotEnoughToClearTheCrown() {
        var types: [PieceType] = [.startGate, .loop, .straight, .hillUp, .portalIn, .portalOut]
        func check() -> Bool {
            var segments = types.enumerated().map { SegmentSpec(index: $0.offset, type: $0.element) }
            segments[segments.count - 1].portalX = 0.1
            segments[segments.count - 1].portalZ = 1.1
            let track = TrackBlueprint(trackId: UUID(), lanes: 2, segments: segments)
            return BlueprintValidator.validate(track, requireEnding: false).isValid
        }
        #expect(!check())
        types.insert(contentsOf: Array(repeating: .hillUp, count: 4), at: 3)
        #expect(check())
    }

    @MainActor @Test func loadingAnOldLoopDoesNotMoveItAndUndoDoesNotKeepIt() {
        var legacy = TrackBlueprint.demo
        legacy.segments[2].wideLoop = nil
        let model = TrackBuilderModel()
        model.load(preset: legacy)
        #expect(model.blueprint == legacy)
        #expect(model.layout.pieces[2].definition.modelName == PieceCatalog.legacyRing.modelName)
        for _ in 0..<3 { model.removeLast() }
        model.append(.loop)
        #expect(model.layout.pieces[2].definition.modelName == WideLoop.model)
        model.append(.loopLeft)
        #expect(model.layout.pieces.last?.definition.modelName == WideLoop.leftModel)
        let copy = model.blueprint
        model.load(preset: copy)
        #expect(model.blueprint == copy)
        #expect(model.layout.pieces.last?.definition.modelName == WideLoop.leftModel)
        model.clear()
        #expect(model.blueprint.trackFinish == nil)
    }

    @MainActor @Test func realCarsAndStraightFitTheMould() async throws {
        let track = try await AssetStore.shared.entity(named: "track-wide-straight")
        let width = track.visualBounds(relativeTo: nil).extents.x
        #expect(abs(width - 0.4) < 0.001)
        for design in CarDesign.demoPair {
            let model = try await AssetStore.shared.entity(named: design.modelName)
            let size = model.visualBounds(relativeTo: nil).extents
            let margin = Float(0.18) - RaceTuning.laneOffsetWide - size.x / 2
            print("Loop \(design.modelName): \(size), lane edge clearance \(margin) m")
            #expect(margin > 0.01)
            #expect(size.y < WideLoop.radius / 2)
        }
    }
}
