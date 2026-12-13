//
//  TrackKitTests.swift
//  Hot Wheels v HumanTests
//
//  Validator rules, solver placement, and lane spline sanity — the pure
//  math half of Phase 1. Physics feel is human-tested in Test Mode.
//

import Foundation
import Testing
import RealityKit
import simd
@testable import Hot_Wheels_v_Human

private func blueprint(_ types: [PieceType]) -> TrackBlueprint {
    TrackBlueprint(trackId: UUID(), lanes: 2,
                   segments: types.enumerated().map { SegmentSpec(index: $0.offset, type: $0.element) })
}

struct ValidatorTests {

    @Test func demoBlueprintIsValid() {
        #expect(BlueprintValidator.validate(.demo).isValid)
    }

    @Test func rejectsEmptyTrack() {
        #expect(!BlueprintValidator.validate(blueprint([])).isValid)
    }

    @Test func rejectsMissingStartGate() {
        #expect(!BlueprintValidator.validate(blueprint([.straight, .finishGate])).isValid)
    }

    @Test func rejectsStartGateNotFirst() {
        #expect(!BlueprintValidator.validate(blueprint([.straight, .startGate, .finishGate])).isValid)
    }

    @Test func rejectsTwoStartGates() {
        #expect(!BlueprintValidator.validate(blueprint([.startGate, .startGate, .finishGate])).isValid)
    }

    @Test func rejectsNoFinishAndNoCircuit() {
        #expect(!BlueprintValidator.validate(blueprint([.startGate, .straight])).isValid)
    }

    @Test func rejectsFinishGateNotLast() {
        #expect(!BlueprintValidator.validate(blueprint([.startGate, .finishGate, .straight])).isValid)
    }

    @Test func rejectsSelfOverlap() {
        // Four right turns come full circle: the finish straight lands
        // exactly on the start gate straight.
        let result = BlueprintValidator.validate(blueprint(
            [.startGate, .curve90R, .curve90R, .curve90R, .curve90R, .finishGate]))
        #expect(result.reasons.contains { $0.contains("on top of each other") })
    }

    /// Underground is a FEATURE: a hillDown from ground level digs. The
    /// validator has nothing to say about it — negative levels are levels.
    @Test func acceptsUndergroundTracks() {
        #expect(BlueprintValidator.validate(
            blueprint([.startGate, .hillDown, .finishGate])).isValid)
        // A whole track underground: dive, cruise buried, race to the line.
        #expect(BlueprintValidator.validate(
            blueprint([.startGate, .hillDown, .hillDown, .straight,
                       .straight, .finishGate])).isValid)
    }

    /// Portals travel in pairs, back to back — a lone ring is rejected
    /// with a kid-readable reason.
    @Test func portalsMustComeInPairs() {
        #expect(!BlueprintValidator.validate(
            blueprint([.startGate, .portalIn, .straight, .finishGate])).isValid)
        #expect(!BlueprintValidator.validate(
            blueprint([.startGate, .portalOut, .finishGate])).isValid)
        #expect(BlueprintValidator.validate(
            blueprint([.startGate, .portalIn, .portalOut, .finishGate])).isValid)
    }

    @Test func rejectsOversizedTrack() {
        let types: [PieceType] = [.startGate]
            + Array(repeating: .straight, count: RaceTuning.maxTrackPieces)
            + [.finishGate]
        #expect(!BlueprintValidator.validate(blueprint(types)).isValid)
    }

    @Test func acceptsClosedCircuitWithoutFinishGate() {
        // Rectangle: two long sides (2 straight-lengths + corner), two short.
        let circuit = blueprint([.startGate, .straight, .curve90R, .straight, .curve90R,
                                 .straight, .straight, .curve90R, .straight, .curve90R])
        #expect(BlueprintValidator.validate(circuit).isValid)
        #expect(TrackLayoutSolver.solve(circuit).isClosedCircuit)
    }

    @Test func kidReadableReasons() {
        let result = BlueprintValidator.validate(blueprint([.straight]))
        #expect(result.reasons.allSatisfy { !$0.isEmpty && $0.count < 90 })
    }
}

struct SolverTests {

    @Test func demoPlacementsAccumulateCorrectly() {
        let layout = TrackLayoutSolver.solve(.demo)
        #expect(layout.pieces.count == 5)
        // startGate 0→0.8, straight 0.8→1.6, then two 0.8 m shoulders
        // with the same 0.2 m step to the right as a saved loop.
        #expect(layout.pieces[1].entryPosition == SIMD3<Float>(0, 0, 0.8))
        #expect(layout.pieces[2].entryPosition == SIMD3<Float>(0, 0, 1.6))
        let curveEntry = layout.pieces[3].entryPosition
        #expect(abs(curveEntry.x + 0.2) < 1e-5 && abs(curveEntry.z - 3.2) < 1e-5)
        // curve90R turns the heading −90°: finish gate runs toward −X.
        #expect(abs(layout.pieces[4].entryYaw + .pi / 2) < 1e-5)
        #expect(!layout.isClosedCircuit)
    }

    @Test func splineArcLengthIsMonotonicAndDense() {
        let lanes = TrackLayoutSolver.solve(.demo).lanes
        for spline in [lanes.center, lanes.left, lanes.right] {
            #expect(spline.count > 30)
            var cumulative: Float = 0
            for i in 1..<spline.count {
                let step = simd_length(spline[i] - spline[i - 1])
                #expect(step > 0.001, "duplicate/backtracking waypoint at \(i)")
                #expect(step < 0.3, "gap too large at \(i)")
                cumulative += step
            }
            #expect(cumulative > 3.0)  // demo track is a few metres of lane
            #expect(spline.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        }
    }

    @Test func loopSplineActuallyLoops() {
        let center = TrackLayoutSolver.solve(.demo).lanes.center
        // Vertical circle radius 0.54 → top of loop ≈ 1.08 m up.
        #expect(center.map(\.y).max()! > 1.07)
        #expect(center.map(\.y).min()! > -0.01)
    }

    /// The loop is a CORKSCREW and its numbers have to match the mesh, or
    /// the seams tear. Measured off `track-narrow-looping.glb` (POSITION
    /// accessor bounds + connector-tab vertices, × the 0.2 kit scale):
    /// both connect points at z = 0, one at x = 0 and one at x = −0.2, arc
    /// spanning z ±0.398 and 0.8 m tall.
    ///
    /// It used to claim a 0.18 m advance with the step to the LEFT and the
    /// mesh offset +0.2 in x — which drove cars in through the loop's exit
    /// tab and left the spline 0.09 m off the mesh at both seams.
    @Test func legacyLoopCorkscrewsSidewaysWithoutAdvancing() throws {
        var demo = TrackBlueprint.demo
        demo.segments[2].wideLoop = nil
        let saved = try JSONEncoder().encode(demo)
        let layout = TrackLayoutSolver.solve(try JSONDecoder().decode(TrackBlueprint.self, from: saved))
        let loop = layout.pieces[2].definition
        #expect(loop.exitOffset.z == 0)      // climbs and crosses over; goes nowhere
        #expect(loop.exitOffset.x == -0.2)   // one bed width to the RIGHT (+X is left)
        #expect(loop.exitOffset.y == 0)
        #expect(loop.modelOffset.x == 0)     // mesh entry on the layout entry, not reversed
        #expect(loop.modelOffset.z == 0)
        // Two bed widths across, so the map shows the lane it lands in.
        #expect(abs((loop.footprint.maxX - loop.footprint.minX) - 0.4) < 1e-5)

        // Arc centred on the connect plane, matching the mesh's 0.8 m depth.
        let index = layout.pieces.firstIndex { $0.definition.type == .loop }!
        let lanes = layout.lanes
        let start = lanes.pieceStartIndices[index]
        let end = index + 1 < lanes.pieceStartIndices.count
            ? lanes.pieceStartIndices[index + 1] : lanes.center.count
        let arc = lanes.center[start..<end]
        let entryZ = layout.pieces[index].entryPosition.z
        #expect(abs(arc.map(\.z).min()! - (entryZ - 0.4)) < 0.02)
        #expect(abs(arc.map(\.z).max()! - (entryZ + 0.4)) < 0.02)
    }

    @Test func lanesStayOffsetFromCenter() {
        let lanes = TrackLayoutSolver.solve(blueprint([.startGate, .straight, .curve90L, .finishGate])).lanes
        for i in 0..<lanes.center.count {
            let d = simd_length(lanes.left[i] - lanes.right[i])
            #expect(d > 0.08 && d < 0.19, "lane spacing off at waypoint \(i): \(d)")
        }
    }

    @Test func randomTracksAlwaysValidate() {
        // Fuzz the shuffle button (TrackKit README: ×500).
        for i in 0..<500 {
            let track = RandomTrackGenerator.generate(pieceCount: 3 + i % 12)
            let result = BlueprintValidator.validate(track)
            #expect(result.isValid, "invalid random track at iteration \(i): \(result.reasons)")
        }
        // 8+ piece tracks guarantee a loop.
        for _ in 0..<20 {
            let track = RandomTrackGenerator.generate(pieceCount: 10)
            #expect(track.segments.contains { $0.type.isLoop })
        }
    }

    @Test func everyPieceTypeHasADefinitionAndSolves() {
        for type in PieceType.allCases {
            _ = PieceCatalog.definition(for: type)  // force-unwrap traps if missing
        }
        // A track using every piece type still solves without NaNs.
        let everything = blueprint([.startGate, .straight, .hillUp, .hillDown, .bump,
                                    .curve90L, .curve90R, .loop, .curveLarge, .rampJump])
        let layout = TrackLayoutSolver.solve(everything)
        #expect(layout.lanes.center.allSatisfy {
            $0.x.isFinite && $0.y.isFinite && $0.z.isFinite
        })
    }

    /// A jump launches you STRAIGHT — it used to be a banked corner, which is
    /// exactly the bug ("no straight-line jump"). Pin it kinematically to a
    /// straight (drops into any straightaway, no re-layout) that still gates
    /// on entry speed so it stays a launch, not a lump.
    @Test func rampJumpIsAStraightLaunch() {
        let jump = PieceCatalog.definition(for: .rampJump)
        let straight = PieceCatalog.definition(for: .straight)
        #expect(jump.headingChange == 0)                       // not a turn
        #expect(jump.exitOffset == straight.exitOffset)        // straight kinematics
        #expect(jump.minEntrySpeed != nil)                     // still a launch
        // Swappable with .bump/.straight in presets without moving anything:
        // that's what kept the locked layouts valid.
        #expect(jump.exitOffset == PieceCatalog.definition(for: .bump).exitOffset)
    }

    /// Both bump-up pieces' centrelines have to CREST — a flat spline is a
    /// flat straight in rail mode, which is the mode we ship, and the car
    /// then drives through the 0.10 m hump the mesh draws. Entry and exit
    /// stay at y = 0 so all 7 locked presets keep their layouts.
    @Test(arguments: [PieceType.rampJump, .bump])
    func bumpMeshPiecesCrestAndStillEndLevel(type: PieceType) {
        let definition = PieceCatalog.definition(for: type)
        #expect(definition.modelName == "track-wide-straight-bump-up")
        guard case .crest(let length, let height) = definition.shape else {
            Issue.record("\(type) must crest, not run flat"); return
        }
        #expect(height > 0)

        let lanes = TrackLayoutSolver.solve(blueprint([.startGate, type, .finishGate])).lanes
        let ys = lanes.center.map(\.y)
        #expect(ys.max()! >= height - 0.001)     // it really rises
        #expect(ys.first! == 0)                  // ...and both seams are level
        #expect(abs(ys.last!) < 1e-5)
        #expect(abs(length - PieceCatalog.definition(for: .straight).exitOffset.z) < 1e-5)
    }

    /// End to end on the geometry the game actually builds: a car driven
    /// down a solved lane must leave the ground over the ramp and land
    /// back on the lane. This is the check that a flat rampJump failed.
    @Test func rampJumpThrowsACarOffTheSolvedLane() {
        /// Ground distance covered while off the bed, metres (0 = never flew).
        func airDistance(_ types: [PieceType]) -> Float {
            let lanes = TrackLayoutSolver.solve(blueprint(types)).lanes
            var follow = LaneFollowComponent(waypoints: lanes.left, laterals: lanes.laterals)
            var state = CarComponent(playerID: UUID(), design: .demoPair[0],
                                     livesLeft: 5, rideHeight: 0.05)
            var takeOff: SIMD3<Float>?
            var distance: Float = 0
            for _ in 0..<1200 {
                let wasFlying = follow.airborne
                let pose = DriveSystem.railStep(follow: &follow, state: &state, dt: 1 / 60)
                if follow.airborne, !wasFlying { takeOff = pose.position }
                if !follow.airborne, let up = takeOff {
                    distance = max(distance, simd_length(SIMD3(pose.position.x - up.x, 0,
                                                               pose.position.z - up.z)))
                    takeOff = nil
                }
            }
            #expect(!follow.airborne)   // whatever went up came back down
            return distance
        }
        let runway: [PieceType] = Array(repeating: .straight, count: 5)
        // Real air, not a one-frame jitter. The bar was 0.3 before real
        // slope gravity (343aff6): climbing the ramp lip now genuinely
        // costs speed, which trimmed the measured arc to ~0.28 m.
        #expect(airDistance([.startGate] + runway + [.rampJump] + runway + [.finishGate]) > 0.25)
        // Control: the same track with a plain straight in the ramp's slot
        // must NOT launch, or the test is passing on something else.
        #expect(airDistance([.startGate] + runway + [.straight] + runway + [.finishGate]) == 0)
    }

    /// Down means DOWN: the start sits at ground level and a leading
    /// hillDown digs UNDERGROUND — negative levels, negative y. (The old
    /// solver lifted the layout so its lowest point rested on the ground;
    /// underground killed that rule.)
    @Test func aTrackThatDescendsFromTheStartDigsUnderground() {
        let layout = TrackLayoutSolver.solve(
            blueprint([.startGate, .hillDown, .straight, .finishGate]))
        #expect(layout.startPosition == .zero)
        #expect(layout.pieces[0].entryLevel == 0)
        // The pieces after the dig are genuinely below the world.
        #expect(layout.pieces[2].entryLevel == -1)
        #expect(abs(layout.pieces[2].entryPosition.y
                    + RaceTuning.elevationLevelHeight) < 1e-5)
        // Underground circuits still close (dig down, come back up).
        let ring: [PieceType] = [.startGate, .hillDown, .straight]
            + [.curve90R, .curve90R] + [.straight, .hillUp, .straight]
            + [.curve90R, .curve90R]
        let ringLayout = TrackLayoutSolver.solve(blueprint(ring))
        #expect(ringLayout.pieces.contains { $0.entryLevel < 0 })   // not vacuous
        #expect(ringLayout.isClosedCircuit)
    }

    /// A portal exit doesn't attach to the previous piece: the chain
    /// TELEPORTS to the spot on its SegmentSpec, the spline records the
    /// jump, and everything after builds from the new place.
    @Test func portalTeleportsTheChain() {
        var bp = blueprint([.startGate, .portalIn, .portalOut,
                            .straight, .finishGate])
        bp.segments[2].portalX = 5
        bp.segments[2].portalZ = 7
        let layout = TrackLayoutSolver.solve(bp)
        let out = layout.pieces[2]
        #expect(out.entryPosition == SIMD3<Float>(5, 0, 7))
        // The next piece attaches to the portal exit, not to the entry ring.
        #expect(simd_length(layout.pieces[3].entryPosition
                            - SIMD3<Float>(5, 0, 7.8)) < 1e-5)
        // The spline knows the gap segment — the follower crosses it
        // instantly rather than driving 8 metres of thin air.
        #expect(layout.lanes.teleports.count == 1)
        let jump = layout.lanes.teleports.first!
        let gap = simd_length(layout.lanes.center[jump + 1]
                              - layout.lanes.center[jump])
        #expect(gap > 5)
        // Without coords the portalOut degrades to a plain straight.
        let plain = TrackLayoutSolver.solve(
            blueprint([.startGate, .portalIn, .portalOut, .finishGate]))
        #expect(plain.lanes.teleports.isEmpty)
        #expect(plain.pieces[2].entryPosition == SIMD3<Float>(0, 0, 1.6))
    }

    /// TrackSpawner stacks `entryLevel` cosmetic legs of one
    /// `elevationLevelHeight` each under an elevated piece, so the solver's
    /// world Y must stay exactly that product — drift and the legs either
    /// float under the bed or pierce it.
    @Test func entryHeightMatchesElevationLevel() {
        // Climb two levels, cruise, come back down.
        let pieces = TrackLayoutSolver.solve(
            blueprint([.startGate, .hillUp, .straight, .hillUp,
                       .straight, .hillDown, .straight, .hillDown])).pieces
        #expect(pieces.contains { $0.entryLevel == 2 })   // not vacuous
        for piece in pieces {
            let expected = Float(piece.entryLevel) * RaceTuning.elevationLevelHeight
            #expect(abs(piece.entryPosition.y - expected) < 1e-5)
        }
    }
}

/// The catalog's hand-measured geometry vs the REAL bundled models — the
/// seam where "pieces don't line up" bugs live. Kenney straights/hills have
/// 0.04 m connector tabs past each end and a 0.06 m thick bed, so:
///   run  = bounds z-span − 2 × tab
///   rise = bounds y-span − bed thickness
/// (Only meaningful for straight-family pieces; corners/loop have their own
/// shapes.) Regression for the hillUp/hillDown model mix-up: hill-BEGINNING
/// is a slope-transition piece with an angled connector; flat→flat is
/// hill-COMPLETE.
/// What TrackSpawner actually puts in the entity tree. The chase camera
/// can't see undersides, so "do the legs float / pierce the bed" is settled
/// here rather than by eye — and gate overlays are pinned because nothing
/// else covers them: a `if false,` debug experiment once disabled every
/// overlay (and with it every CheckpointComponent) and the whole suite
/// still went green.
@MainActor
struct GhostBuildingTests {

    /// Ghost mode is sticky and index-keyed, so the two things that can rot
    /// are undo (must drop the right index) and the blueprint (must carry
    /// the flag onto the wire, only for the pieces placed in ghost mode).
    @Test func ghostModeMarksOnlyThePiecesPlacedWhileItIsOn() {
        let model = TrackBuilderModel()
        model.append(.straight)             // 1, solid
        model.placingGhost = true
        model.append(.straight)             // 2, ghost
        model.append(.curve90L)             // 3, ghost
        model.placingGhost = false
        model.append(.straight)             // 4, solid

        #expect(model.ghostIndices == [2, 3])
        let ghosts = model.blueprint.segments.filter { $0.isGhost == true }.map(\.index)
        #expect(ghosts == [2, 3])

        model.removeLast()                  // the solid 4
        #expect(model.ghostIndices == [2, 3])
        model.removeLast()                  // the ghost 3
        #expect(model.ghostIndices == [2])
        model.clear()
        #expect(model.ghostIndices.isEmpty)
    }

    /// Tapping a placed piece flips it either way — the thing ghost MODE
    /// can't do, because most of building is changing your mind about one
    /// piece you already put down.
    @Test func tappingAPlacedPieceFlipsItBothWays() {
        let model = TrackBuilderModel()
        model.append(.straight)
        model.append(.curve90R)

        model.toggleGhost(at: 1)
        #expect(model.blueprint.segments[1].isGhost == true)
        model.toggleGhost(at: 1)
        #expect(model.blueprint.segments[1].isGhost == nil)
        #expect(model.ghostIndices.isEmpty)

        // Out of range is a miss, not a crash — taps come from a hit test.
        model.toggleGhost(at: 99)
        #expect(model.ghostIndices.isEmpty)
    }

    /// Round trip: a saved/received track rebuilds with its ghosts intact.
    @Test func loadingATrackRestoresItsGhosts() {
        var bp = blueprint([.startGate, .straight, .straight, .finishGate])
        bp.segments[2].isGhost = true
        let model = TrackBuilderModel()
        model.load(preset: bp)
        #expect(model.ghostIndices == [2])
        #expect(model.blueprint.segments[2].isGhost == true)
        #expect(model.blueprint.segments[1].isGhost == nil)
    }
}

@MainActor
struct TrackSpawnerTests {

    /// Gate arches carry the CheckpointComponent that RaceRulesSystem
    /// counts laps and finishes with — no overlay, no finish line.
    @Test func gatesSpawnOverlaysCarryingCheckpoints() async throws {
        let layout = TrackLayoutSolver.solve(
            blueprint([.startGate, .straight, .curve90L, .finishGate]))
        let root = try await TrackSpawner.spawn(layout: layout)
        let checkpoints = root.children.compactMap {
            $0.components[CheckpointComponent.self]
        }
        #expect(checkpoints.count == 2)                       // start + finish
        #expect(checkpoints.filter(\.isFinish).count == 1)
        #expect(root.children.contains { $0.name.hasPrefix("overlay-") })
    }

    /// A hill's collision slab has to be pitched the SAME way its spline
    /// runs. It was pitched the opposite way — `simd_quatf(angle:axis:[1,0,0])`
    /// rotates +Z toward −Y, so a positive rise tipped the slab downhill —
    /// which stood the slab's high end up as a 20 cm lip right at the
    /// entry seam. That lip is what wedged cars on hills (chaos mode; rail
    /// cars are kinematic and float straight through it, which is why the
    /// rescue counter went quiet without the defect ever being fixed).
    @Test func hillBedSlabsPitchAlongTheirOwnRise() async throws {
        let layout = TrackLayoutSolver.solve(
            blueprint([.startGate, .hillUp, .straight, .hillDown, .finishGate]))
        let root = try await TrackSpawner.spawn(layout: layout)

        for piece in layout.pieces {
            guard case .line(let length, let rise) = piece.definition.shape else { continue }
            let bed = try #require(root.children.first { $0.name == "bed-\(piece.index)" })
            // Slab's own forward axis in world space = the surface it presents.
            let forward = bed.convert(direction: SIMD3<Float>(0, 0, 1), to: nil)
            let slope = forward.y / simd_length(SIMD3(forward.x, 0, forward.z))
            #expect(abs(slope - rise / length) < 0.01)
        }
        // Not vacuous: the track really does contain a rise and a drop.
        #expect(layout.pieces.contains { $0.definition.elevationDelta > 0 })
        #expect(layout.pieces.contains { $0.definition.elevationDelta < 0 })
    }

    @Test func spawnedHillStripsCoverBothPorts() async throws {
        let layout = TrackLayoutSolver.solve(
            blueprint([.startGate, .hillUp, .hillUp, .hillUp, .straight,
                       .hillDown, .hillDown, .hillDown, .finishGate]))
        let root = try await TrackSpawner.spawn(layout: layout)
        var checked = 0
        for piece in layout.pieces {
            guard let frames = HillMould.stations[piece.definition.modelName] else { continue }
            checked += 1
            let model = try #require(root.children.first {
                $0.name == "piece-\(piece.index)-\(piece.definition.type.rawValue)"
            })
            #expect(model.scale == SIMD3<Float>.one)
            let bed = try #require(root.children.first { $0.name == "bed-\(piece.index)" })
            #expect(bed.children.count == frames.count - 1)
            for i in [0, frames.count - 2] {
                let slab = bed.children[i]
                let chord = frames[i+1].center - frames[i].center
                let forward = slab.convert(direction: SIMD3<Float>(0, 0, 1), to: nil)
                #expect(simd_dot(forward, simd_normalize(chord)) > 0.9999)
                let up = slab.convert(direction: SIMD3<Float>(0, 1, 0), to: nil)
                let port = i == 0 ? frames[0] : frames.last!
                let surface = slab.position + up * 0.025 + chord * (i == 0 ? -0.55 : 0.55)
                let expected = piece.entryPosition + port.center + port.up * RaceTuning.bedSurfaceHeight
                #expect(simd_distance(surface, expected) < 0.0001)
            }
        }
        #expect(checked == 6)
    }

    /// Climbs to level 2 and back down, so the top flats need two legs each.
    private static let climb: [PieceType] =
        [.startGate, .straight, .hillUp, .straight, .hillUp,
         .straight, .hillDown, .straight, .hillDown]

    @Test func elevatedFlatsGetStackedCollisionFreeLegs() async throws {
        let layout = TrackLayoutSolver.solve(blueprint(Self.climb))
        let root = try await TrackSpawner.spawn(layout: layout)
        let legs = root.children.filter { $0.name.hasPrefix("support-") }

        // One leg per level under flat elevated pieces; hills carry none.
        let expected = layout.pieces
            .filter { $0.definition.elevationDelta == 0 }
            .reduce(0) { $0 + $1.entryLevel }
        #expect(expected > 0)                       // not vacuous
        #expect(legs.count == expected)
        // A car that flies off has to fall PAST them.
        #expect(legs.allSatisfy { $0.components[CollisionComponent.self] == nil })
    }

    /// Ghost pieces: invisible on demand, drivable always. The whole point
    /// is that hiding one changes NOTHING else — collision bed, checkpoint,
    /// spline all stay put — so this pins the visuals moving and the physics
    /// not. Legs go with their ghost (a piece you can't see standing on
    /// posts you can gives it away).
    @Test func ghostPiecesHideTheirVisualsAndKeepTheirCollision() async throws {
        var bp = blueprint([.startGate, .straight, .hillUp, .straight, .finishGate])
        bp.segments[3].isGhost = true          // an elevated flat → has legs
        let layout = TrackLayoutSolver.solve(bp)
        #expect(layout.pieces[3].isGhost)
        #expect(!layout.pieces[1].isGhost)

        let root = try await TrackSpawner.spawn(layout: layout)
        func opacity(_ prefix: String) -> [Float] {
            root.children.filter { $0.name.hasPrefix(prefix) }
                .map { $0.components[OpacityComponent.self]?.opacity ?? 1 }
        }
        let beds = root.children.filter { $0.name.hasPrefix("bed-") }
        #expect(!opacity("support-3-").isEmpty)     // not vacuous: it has legs

        TrackSpawner.setOpacity(on: root, ghosts: TrackVisibility.hideGhosts.ghostOpacity,
                                solid: TrackVisibility.hideGhosts.solidOpacity)
        #expect(opacity("piece-3-").allSatisfy { $0 == 0 })
        #expect(opacity("support-3-").allSatisfy { $0 == 0 })
        #expect(opacity("piece-1-").allSatisfy { $0 == 1 })
        // Gates stay lit, and the track is still solid underneath.
        #expect(opacity("overlay-").allSatisfy { $0 == 1 })
        #expect(beds.allSatisfy { bed in
            bed.components[CollisionComponent.self] != nil
                || bed.children.contains { $0.components[CollisionComponent.self] != nil }
        })

        TrackSpawner.setOpacity(on: root, ghosts: TrackVisibility.hideAll.ghostOpacity,
                                solid: TrackVisibility.hideAll.solidOpacity)
        #expect(opacity("piece-").allSatisfy { $0 == 0 })
        #expect(opacity("overlay-").allSatisfy { $0 == 0 })

        TrackSpawner.setOpacity(on: root, ghosts: TrackVisibility.all.ghostOpacity,
                                solid: TrackVisibility.all.solidOpacity)
        #expect(opacity("piece-").allSatisfy { $0 == 1 })
        #expect(opacity("support-3-").allSatisfy { $0 == 1 })
    }

    /// The builder's tap-to-toggle rides on this: whatever the hit test
    /// returns — a bed slab, one of a spline bed's unnamed boxes, a model
    /// part, a support leg — has to name its piece. Tappability is the
    /// builder's alone; the arena has no gestures and shouldn't pay for it.
    @Test func anyTrackHitNamesItsPiece() async throws {
        // A jump keeps its exact mesh (collision on the model, no bed) and
        // a hill gets a spline bed of unnamed boxes — both odd shapes.
        let layout = TrackLayoutSolver.solve(
            blueprint([.startGate, .straight, .hillUp, .rampJump, .finishGate]))
        let root = try await TrackSpawner.spawn(layout: layout)
        TrackSpawner.makeTappable(root)

        var targeted = 0
        for child in root.children {
            for entity in [child] + child.children {
                guard entity.components[CollisionComponent.self] != nil else { continue }
                targeted += 1
                #expect(entity.components[InputTargetComponent.self] != nil)
                #expect(TrackSpawner.pieceIndex(of: entity) != nil)
            }
        }
        #expect(targeted >= layout.pieces.count)      // not vacuous
        // Names carry the index, not the position in the list.
        #expect(TrackSpawner.pieceIndex(of: root.children.first {
            $0.name.hasPrefix("piece-3-") }!) == 3)
        #expect(TrackSpawner.pieceIndex(of: Entity()) == nil)
    }

    @Test func legStackReachesTheBedItHoldsUp() async throws {
        let layout = TrackLayoutSolver.solve(blueprint(Self.climb))
        let root = try await TrackSpawner.spawn(layout: layout)
        let highest = layout.pieces
            .filter { $0.entryLevel > 0 && $0.definition.elevationDelta == 0 }
            .max { $0.entryLevel < $1.entryLevel }!
        let stack = root.children.filter { $0.name.hasPrefix("support-\(highest.index)-") }

        // Top of the stack MEETS the bed it holds up. Sinking the stack to
        // plant its foot dropped this 4 cm and left daylight under the
        // track; the foot stretches down on its own now.
        let reach = stack.max { $0.position.y < $1.position.y }!
            .visualBounds(relativeTo: nil).max.y
        #expect(reach <= highest.entryPosition.y + 0.005)
        #expect(reach >= highest.entryPosition.y - 0.005)
        // Foot of the stack plants in the mat (−0.03), not hovering over it.
        let foot = stack.min { $0.position.y < $1.position.y }!
            .visualBounds(relativeTo: nil).min.y
        #expect(foot <= -0.025)
    }

    /// Track stacked over track: a stack that starts at the ground stands its
    /// legs ON the lower deck and runs up through the orange. It has to start
    /// on top of whatever is already down there — which, for a piece sitting
    /// directly on the next deck down, means no legs at all.
    @Test func legStacksStartOnTopOfTrackTheyCrossOver() {
        let straight = PieceCatalog.definition(for: .straight)
        func piece(_ index: Int, level: Int) -> PlacedPiece {
            PlacedPiece(index: index, definition: straight,
                        entryPosition: .zero, entryYaw: 0, entryLevel: level)
        }
        let over = piece(1, level: 2)
        let rect = over.worldFootprint
        let x = (rect.minX + rect.maxX) / 2
        let z = (rect.minZ + rect.maxZ) / 2

        // Ground piece under it → the stack starts on that deck.
        #expect(TrackSpawner.deckLevel(atX: x, z: z, under: 2,
                                       in: [piece(0, level: 0), over]) == 1)
        // Bare ground → all the way down to the mat.
        #expect(TrackSpawner.deckLevel(atX: x, z: z, under: 2, in: [over]) == 0)
        // Track ABOVE holds nothing up.
        #expect(TrackSpawner.deckLevel(atX: x, z: z, under: 2,
                                       in: [piece(2, level: 3), over]) == 0)
        // Off to the side is not underneath.
        #expect(TrackSpawner.deckLevel(atX: x + 10, z: z, under: 2,
                                       in: [piece(0, level: 0), over]) == 0)
    }
}

@MainActor
struct PieceModelGeometryTests {

    private static let tab: Float = 0.04
    private static let bedThickness: Float = 0.06

    private func measured(_ modelName: String) async throws -> (run: Float, rise: Float) {
        let entity = try await Entity(named: modelName)
        let bounds = entity.visualBounds(relativeTo: nil)
        return (run: (bounds.max.z - bounds.min.z) - 2 * Self.tab,
                rise: (bounds.max.y - bounds.min.y) - Self.bedThickness)
    }

    @Test func straightModelMatchesCatalog() async throws {
        let def = PieceCatalog.definition(for: .straight)
        let m = try await measured(def.modelName)
        #expect(abs(m.run - def.exitOffset.z) < 0.005)
        #expect(abs(m.rise - def.exitOffset.y) < 0.005)
    }

    @Test func hillModelMatchesCatalog() async throws {
        let def = PieceCatalog.definition(for: .hillUp)
        let mesh = try await AssetStore.shared.entity(named: def.modelName)
        let size = mesh.visualBounds(relativeTo: nil).extents
        #expect(abs(size.z - def.exitOffset.z) < 0.0001)
        #expect(abs(size.y - Self.bedThickness - def.exitOffset.y) < 0.0001)
        #expect(abs(size.x - 0.4) < 0.0001)
    }

    @Test func hillDownMirrorsHillUp() throws {
        for role in HillRole.allCases {
            let up = try #require(HillMould.stations[HillMould.key(true, role)])
            let down = try #require(HillMould.stations[HillMould.key(false, role)])
            #expect(up.count == down.count)
            for (a,b) in zip(up, down) {
                #expect(a.center * SIMD3<Float>(1,-1,1) == b.center)
                #expect(a.forward * SIMD3<Float>(1,-1,1) == b.forward)
            }
        }
    }
}

/// Hills as real Hot Wheels track: one piece bends into the slope, straight
/// track rides down the middle, one piece flattens out at the bottom.
struct HillRunTests {

    /// Centreline y of every waypoint, in order.
    private func heights(_ types: [PieceType]) -> [Float] {
        TrackLayoutSolver.solve(blueprint(types)).lanes.center.map(\.y)
    }

    /// THE bug. A lone hill's bed is an S-curve — level at both ends,
    /// steepest in the middle — but its spline was a straight chord across
    /// it, so a car floated ~26 mm over the bed through the first third and
    /// sank ~29 mm through the last. Pin the spline to the mesh's shape:
    /// a quarter of the way along, an S is far below its own chord.
    @Test func soloHillFollowsItsSCurvedBedNotTheChord() {
        let layout = TrackLayoutSolver.solve(blueprint([.startGate, .hillUp, .straight]))
        // The solver drops the duplicate joint between pieces, so a piece's
        // OWN entry waypoint is the last one the previous piece contributed.
        let hill = Array(layout.lanes.center[
            (layout.lanes.pieceStartIndices[1] - 1)..<layout.lanes.pieceStartIndices[2]])
        let base = hill[0].y
        let last = Float(hill.count - 1)

        for (i, point) in hill.enumerated() {
            let t = Float(i) / last
            let chord = base + t * RaceTuning.elevationLevelHeight
            // Never ABOVE the chord — an S-curve's first half is below it
            // and its second half above, but this is a rise, so...
            if t < 0.5 { #expect(point.y <= chord + 1e-4) }
            else { #expect(point.y >= chord - 1e-4) }
        }
        // Not vacuous: a quarter of the way along, the S sits ~29 mm below
        // its own chord — which is exactly how far cars used to float.
        let quarter = hill[hill.count / 4]
        #expect(base + 0.25 * RaceTuning.elevationLevelHeight - quarter.y > 0.02)
        // Ends still land exactly on the connectors.
        #expect(abs(hill[0].y - base) < 1e-5)
        #expect(abs(hill.last!.y - (base + RaceTuning.elevationLevelHeight)) < 1e-4)
    }

    /// The reported symptom: chained hills each read as "a tiny bump"
    /// because hill-complete returns to LEVEL at both seams, so four of
    /// them climbed in a staircase of humps instead of one slope. A run
    /// must descend monotonically — no waypoint ever higher than the one
    /// before it.
    @Test func aRunOfHillsDescendsWithoutASingleBump() {
        let ys = heights([.startGate, .straight] + Array(repeating: .hillDown, count: 4)
                         + [.straight, .finishGate])
        let run = zip(ys, ys.dropFirst())
        #expect(run.allSatisfy { $0.1 <= $0.0 + 1e-4 })
        // Not vacuous: it really does drop, and by more than one level.
        #expect(ys.max()! - ys.min()! > 2 * RaceTuning.elevationLevelHeight)
    }

    /// A run of one is still the one-piece hill — nothing about the 7
    /// locked presets (which never chain hills) may re-lay-out.
    @Test func aLoneHillKeepsTheOnePieceGeometry() {
        let solo = PieceCatalog.definition(for: .hillUp, role: .solo)
        #expect(solo.modelName == HillMould.key(true, .solo))
        #expect(solo.exitOffset == PieceCatalog.definition(for: .hillUp).exitOffset)
        // hillUp straight into hillDown is a PEAK, not a run of two.
        let peak = TrackLayoutSolver.solve(blueprint([.startGate, .hillUp, .hillDown]))
        #expect(peak.pieces[1].definition.modelName.hasSuffix("-solo"))
        #expect(peak.pieces[2].definition.modelName.hasSuffix("-solo"))
    }

    /// The pitch is swept into the mould, not applied twice on spawn.
    @Test func aRunIsTransitionStraightsTransition() {
        let pieces = TrackLayoutSolver.solve(
            blueprint([.startGate] + Array(repeating: .hillUp, count: 4))).pieces
        let hills = pieces.dropFirst().map(\.definition)

        let roles: [HillRole] = [.entry, .middle, .middle, .exit]
        #expect(hills.map(\.modelName) == roles.map { HillMould.key(true, $0) })
        #expect(hills.allSatisfy { $0.modelPitch == 0 && $0.modelOffset == .zero })
        // sin 30° = ½ ⇒ two whole elevation levels per middle piece, so
        // every height in the track stays a whole number of support legs.
        #expect(hills[1].elevationDelta == 2)
        #expect(abs(hills[1].exitOffset.y - 2 * RaceTuning.elevationLevelHeight) < 1e-5)
        #expect(abs(hills[1].exitOffset.z - 0.8 * cos(RaceTuning.hillRunSlope)) < 1e-5)
    }

    @Test func entireCrossSectionAndTangentsMeet() throws {
        for up in [true, false] {
            for count in 1...4 {
                for turns in 0...3 {
                    for startHeight in [0, 1] {
                        let prefix: [PieceType] = [.startGate] + Array(repeating: .curve90L, count: turns)
                            + Array(repeating: .hillUp, count: startHeight) + [.straight]
                        let types: [PieceType] = prefix + Array(repeating: up ? .hillUp : .hillDown, count: count) + [.straight]
                        let layout = TrackLayoutSolver.solve(blueprint(types))
                        let flat = WideLoop.Frame(.zero,[0,0,1],[0,1,0])
                        var previous = flat
                        var origin = layout.pieces[prefix.count].entryPosition
                        for k in prefix.count...(prefix.count+count) {
                            let piece = layout.pieces[k]
                            let yaw = piece.entryYaw
                            let frames = HillMould.stations[piece.definition.modelName] ?? [flat]
                            let seam = layout.lanes.pieceStartIndices[k] - 1
                            let incoming = frames[0]
                            for uv in WideLoop.section {
                                let a = origin + rotated(previous.point(uv), by: yaw)
                                let b = piece.entryPosition + rotated(incoming.point(uv), by: yaw)
                                #expect(simd_distance(a,b) < 0.00001)
                            }
                            for lane in [layout.lanes.left, layout.lanes.right, layout.lanes.center] {
                                let before = simd_normalize(lane[seam] - lane[seam-1])
                                let after = simd_normalize(lane[seam+1] - lane[seam])
                                #expect(simd_dot(before, after) > 0.99999)
                            }
                            previous = frames.last!
                            origin = piece.entryPosition
                        }
                    }
                }
            }
        }
    }

    /// Every piece's exit has to land on the next piece's entry, whatever
    /// mix of roles the run resolved to — a transition rising one level and
    /// a middle rising two must still chain seamlessly.
    @Test func runPiecesMeetAtTheirSeams() {
        let layout = TrackLayoutSolver.solve(
            blueprint([.startGate, .straight] + Array(repeating: .hillDown, count: 5)
                      + [.straight] + Array(repeating: .hillUp, count: 3) + [.straight]))
        for (a, b) in zip(layout.pieces, layout.pieces.dropFirst()) {
            let exit = a.entryPosition + rotated(a.definition.exitOffset, by: a.entryYaw)
            #expect(simd_length(exit - b.entryPosition) < 1e-4)
        }
        // And the spline has no gap at the seams either.
        let ys = layout.lanes.center
        #expect(zip(ys, ys.dropFirst()).allSatisfy { simd_length($1 - $0) < 0.2 })
    }
}
