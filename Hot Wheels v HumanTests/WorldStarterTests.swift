import Foundation
import RealityKit
import SwiftData
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct WorldStarterTests {
    @Test func everyWorldStartsWithItsOwnRace() throws {
        let all = WorldCourses.starters
        #expect(all.compactMap(\.blueprint.worldTheme) == ArenaEnvironment.themes.map(\.name))
        #expect(Set(all.map(\.name)).count == all.count)
        #expect(Set(all.map { $0.blueprint.segments.map(\.type) }).count == all.count)
        let ids = TrackBlueprint.starters.map(\.blueprint.trackId)
        #expect(Set(ids).count == ids.count)
        #expect(Set(all.flatMap { $0.blueprint.segments.map(\.type) }) == Set(PieceType.allCases))
        let editor = TrackBuilderModel()
        for (name, track) in all {
            editor.selectWorld(track.worldTheme)
            #expect(editor.blueprint == track, "\(name) not loaded")
            #expect(editor.activeCourseName == name)
            #expect(editor.isRaceable, "\(name): \(BlueprintValidator.validate(track).reasons)")
            #expect(Set(editor.layout.pieces.map(\.style)).count == 1)
            #expect(editor.roadStyle.road == editor.roadStyle.guardrail)
            #expect(!editor.scenery.isEmpty)
        }
        editor.selectWorld(nil)
        #expect(editor.isRaceable && RaceTuning.hashedThemeNames.contains(editor.worldTheme ?? ""))
        editor.startBlankWorld()
        editor.selectWorld("castle")
        #expect(editor.worldEmpty && editor.types == [.startGate])
        editor.append(.straight)
        editor.toggleWorldEmpty()
        editor.selectWorld("golf")
        #expect(editor.types == [.startGate, .straight] && editor.worldTheme == "golf")
        editor.load(preset: TrackBlueprint.skyweaver.blueprint)
        editor.selectWorld("camp")
        #expect(editor.types.count == 53)
    }

    @Test func worldPaintEditsSurviveRethemingAndForkedSaves() throws {
        let db = try ModelContainer(for: TrackBlueprintRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let app = AppModel()
        for (name, track) in WorldCourses.starters {
            let editor = TrackBuilderModel()
            editor.selectWorld(track.worldTheme)
            let custom = RoadStyle(road: .ink, guardrail: .mint, support: .cherry, lines: .twin, decal: .arrows)
            editor.paintTrack(custom)
            editor.paintPiece(1, RoadStyle(road: .chalk))
            editor.paintPiece(track.segments.count - 2, RoadStyle(road: .lemon))
            editor.selectWorld(track.worldTheme == "day" ? "town" : "day")
            #expect(editor.types == track.segments.map(\.type))
            #expect(editor.scenery == track.scenery)
            #expect(editor.roadStyle == custom && editor.pieceStyle(1).road == .chalk)
            #expect(editor.save(named: name, into: db.mainContext, appModel: app))
            let copies = try ModelContext(db).fetch(FetchDescriptor<TrackBlueprintRecord>())
            let saved = try #require(copies.first { $0.name == name }?.blueprint)
            #expect(editor.blueprint == saved && saved.trackId != track.trackId)
            editor.load(preset: saved)
            #expect(editor.blueprint == saved && !editor.offersWorldTracks)
            #expect(editor.pieceStyle(track.segments.count - 2).road == .lemon)
            editor.removeLast()
            #expect(!editor.isRaceable)
            editor.append(.finishGate)
            #expect(editor.isRaceable)
        }
    }

    @Test func oldSugarTwistIsNotReplacedWhenSwitchingWorlds() throws {
        // First release, including the same factory UUID. A cached original
        // is not the new starter, even if the user never painted the road.
        let old: [PieceType] = [
            .startGate, .straight, .straight, .loopLeft, .straight, .curveLarge,
            .straight, .straight, .curveLarge, .straight, .loop, .straight,
            .curve90L, .straight, .curve90L, .straight, .straight, .straight,
            .curve90R, .straight, .straight, .finishGate
        ]
        var original = try #require(WorldCourses.starter(for: "candy")?.blueprint)
        original.segments = old.enumerated().map { SegmentSpec(index: $0.offset, type: $0.element) }
        original.scenery = [
            SceneryItem(model: "food-cupcake", x: -1.4, z: 3.8, yaw: 0),
            SceneryItem(model: "food-donut", x: -1.4, z: 2.7, yaw: 0),
            SceneryItem(model: "winter-cane-red", x: -0.7, z: 1.4, yaw: 0),
            SceneryItem(model: "winter-cane-green", x: -2.3, z: 1.4, yaw: 0),
            SceneryItem(model: "food-popsicle", x: -5.1, z: 3.3, yaw: 0)
        ]
        let editor = TrackBuilderModel()
        let wire = try JSONEncoder().encode(original)
        editor.load(preset: try JSONDecoder().decode(TrackBlueprint.self, from: wire))
        #expect(editor.isRaceable && !editor.offersWorldTracks)
        editor.selectWorld("space")
        original.worldTheme = "space"
        #expect(editor.blueprint == original)
    }

    /// Commit 778ba29, measured from the solved centre rail, NOT segment
    /// count. Ignore the discontinuity between paired portal rings.
    @Test func worldTourDrivingDistances() {
        let before: [Float] = [
            26.708187, 19.992098, 25.689299, 30.677748, 26.587450, 20.417568, 17.960041,
            21.050169, 21.502693, 22.160109, 24.780895, 24.264175, 18.929304, 27.078978,
            23.414510, 20.533047, 29.361994
        ]
        #expect(before.count == WorldCourses.starters.count)
        for (i, pair) in zip(before, WorldCourses.starters).enumerated() {
            let (old, (name, track)) = pair
            let line = TrackLayoutSolver.solve(track).lanes
            var distance: Float = 0
            for j in line.center.indices.dropFirst() where !line.teleports.contains(j - 1) {
                distance += simd_distance(line.center[j], line.center[j - 1])
            }
            let ratio = distance / old
            #expect((i == 0 ? 1.95...2.05 : 3...9).contains(ratio), "\(name): \(distance)m / \(old)m")
            print("DRIVABLE \(name): \(distance) m / \(old) m = \(ratio)x")
        }
    }

    @Test func flyoversLeaveTheRoadOpen() async throws {
        let expected = [1,0,1,2,1,1,0,2,1,0,0,0,1,1,2,0,2]
        for (preset, count) in zip(WorldCourses.starters, expected) {
            let (name, track) = preset
            let layout = TrackLayoutSolver.solve(track)
            let tiles = layout.pieces
            var crossings = Set<SIMD2<Int>>()
            let scene = count > 0 ? try await TrackSpawner.spawn(layout: layout) : nil
            for (i, first) in tiles.enumerated() {
                for next in tiles.dropFirst(i + 2) {
                    let (span, road) = first.entryLevel > next.entryLevel ? (first, next) : (next, first)
                    let a = span.worldFootprint, b = road.worldFootprint
                    guard a.minX < b.maxX - 0.01, a.maxX > b.minX + 0.01,
                          a.minZ < b.maxZ - 0.01, a.maxZ > b.minZ + 0.01 else { continue }
                    #expect(span.definition.type == .straight && road.definition.type == .straight)
                    #expect(abs(cos(road.entryYaw - span.entryYaw)) < 0.001)
                    let gap = span.entryPosition.y - road.entryPosition.y
                    #expect(gap >= 0.79 && road.entryLevel == 0)
                    // A crossing can straddle two seams in each direction.
                    // Deduplicate on the intersection of the two infinite axes.
                    let alongX = abs(sin(span.entryYaw)) > 0.99
                    let x = alongX ? road.entryPosition.x : span.entryPosition.x
                    let z = alongX ? span.entryPosition.z : road.entryPosition.z
                    crossings.insert([Int((x * 100).rounded()), Int((z * 100).rounded())])
                    let upper = try #require(scene?.findEntity(named: "piece-\(span.index)-straight"))
                    let box = upper.visualBounds(relativeTo: scene)
                    // Allow 20 cm above the rail for cars and 5 cm for
                    // guards. Measure under the whole truss, not just the deck.
                    #expect(box.min.y - road.entryPosition.y > 0.25, "\(name) truss too low")
                    let posts = try #require(scene?.children.filter { $0.name.hasPrefix("support-\(span.index)-") })
                    #expect(!posts.isEmpty)
                    for post in posts {
                        let bounds = post.visualBounds(relativeTo: scene)
                        let margin = alongX ? max(bounds.min.x - b.maxX, b.minX - bounds.max.x)
                                            : max(bounds.min.z - b.maxZ, b.minZ - bounds.max.z)
                        #expect(margin > 0.02, "\(name) support in roadway: \(margin) m")
                    }
                }
            }
            let shots = RaceTuning.underpasses(layout)
            #expect(shots.count == count)
            for shot in shots {
                #expect(shot.weight(at: shot.center + [0, 0.1, 0]) == 1)
                #expect(shot.weight(at: shot.center + [0, 0.8, 0]) == 0)
                #expect(shot.eyeOffset.y < 0.35)
            }
            #expect(crossings.count == count, "\(name): \(crossings)")
        }
    }

    @Test func landmarkCutawayOnlyAffectsTheSightline() {
        let eye = SIMD3<Float>(0, 1, -2)
        let target = SIMD3<Float>(0, 0.1, 0)
        func opacity(_ x: Float, _ z: Float) -> Float {
            let box = BoundingBox(min: [x-0.4, 0, z-0.4], max: [x+0.4, 1.4, z+0.4])
            return RaceSession.landmarkOpacity(box, eye: eye, target: target)
        }
        #expect(opacity(0, -1) < 0.1)
        #expect(opacity(0, -2) < 0.1)
        #expect(opacity(1.1, -1) > 0.1 && opacity(1.1, -1) < 1)
        #expect(opacity(0, -4) == 1 && opacity(0, 2) == 1 && opacity(2, -1) == 1)
        let trim = BoundingBox(min: [-0.4, 0.53, -1.21], max: [0.4, 0.86, -0.79])
        #expect(RaceSession.landmarkOpacity(trim, eye: eye, target: target, structure: true) < 0.1)
        #expect(RaceSession.landmarkOpacity(trim, eye: eye, target: [0, 0.88, 0], structure: true) == 1)
        #expect(RaceSession.landmarkOpacity(trim, eye: [0, 0.25, -2], target: target, structure: true) == 1)
    }

    @Test func worldTrayNeverCoversTheRoad() {
        for (name, track) in WorldCourses.starters {
            let layout = TrackLayoutSolver.solve(track)
            for (aspect, reserved): (Float, Float) in [(2.1, 0.23), (1.35, 0), (0.85, 0.19)] {
                let pose = TrackBuilder3DView.cameraPose(layout: layout, azimuth: 2.5, elevation: 0.55,
                                                       zoom: 1, aspect: aspect, reserved: reserved)
                let forward = -simd_normalize(pose.offset)
                let right = simd_normalize(simd_cross(forward, [0, 1, 0]))
                let up = simd_cross(right, forward)
                let points = layout.lanes.left + layout.lanes.right
                let inside = points.allSatisfy { point in
                    let delta = point - pose.target - pose.offset
                    let half = simd_dot(delta, forward) * tan(Float.pi / 6)
                    return half > 0 && abs(simd_dot(delta, right)) < half * aspect &&
                        simd_dot(delta, up) < half && simd_dot(delta, up) > half * (2 * reserved - 1)
                }
                #expect(inside, "Clipped \(name) at aspect \(aspect)")
                for tile in layout.pieces where tile.definition.type == .startGate || tile.definition.type == .finishGate {
                    let gate = tile.entryPosition + rotated([0, 0.5, 0.4], by: tile.entryYaw)
                    let delta = gate - pose.target - pose.offset
                    #expect(simd_dot(delta, right) / simd_dot(delta, forward) < aspect * 0.31)
                }
            }
        }
    }

    @Test func landmarksStayOffTheTrack() async throws {
        for (name, track) in WorldCourses.starters {
            let items = try #require(track.scenery)
            let decor = await SceneryPlacer.spawn(items)
            let tiles = TrackLayoutSolver.solve(track).pieces.map(\.worldFootprint)
            for (i, item) in items.enumerated() {
                guard let entity = decor.findEntity(named: "decor-item-\(i)") else {
                    Issue.record("Missing \(name) \(item.model)")
                    continue
                }
                let box = entity.visualBounds(relativeTo: decor)
                if tiles.contains(where: { box.min.x < $0.maxX && box.max.x > $0.minX &&
                    box.min.z < $0.maxZ && box.max.z > $0.minZ }) {
                    Issue.record("Overlap \(name) \(item.model): \(box.min) \(box.max)")
                }
            }
        }
    }

    @Test func groundClearsPortsAndLeavesLandmarksLevel() async throws {
        var scenes = Set<String>()
        #expect(WorldCourses.starters.count == 17)
        for (name, track) in WorldCourses.starters {
            let layout = TrackLayoutSolver.solve(track)
            let rects = layout.pieces.map(\.worldFootprint)
            let bounds = FootprintRect(minX: rects.map(\.minX).min()!, minZ: rects.map(\.minZ).min()!,
                                       maxX: rects.map(\.maxX).max()!, maxZ: rects.map(\.maxZ).max()!)
            let theme = try #require(track.worldTheme)
            guard let mat = WorldRelief(theme: theme, bounds: bounds, layout: layout, props: track.scenery ?? []) else { continue }
            scenes.insert(name)
            if theme == "space" {
                let env = await ArenaEnvironment.make(for: track.trackId, theme: theme, relief: mat, around: bounds)
                #expect(env.findEntity(named: "terrain") == nil)
                for label in ["space-planet-rings", "space-moon"] {
                    let entity = try #require(env.findEntity(named: "orbital-" + label))
                    let box = entity.visualBounds(relativeTo: env)
                    #expect(box.max.y < -0.35 && box.extents.max() > 3)
                }
                continue
            }
            // Masking is tested without the intentionally raised tunnel roof;
            // TunnelPlan tests the roof separately. Check the actual triangles.
            let flat = FootprintRect(minX: bounds.minX - 6, minZ: bounds.minZ - 6,
                                     maxX: bounds.maxX + 6, maxZ: bounds.maxZ + 6)
            let field = mat.bake(flat: flat, mounds: [])
            #expect(field.ink != nil && field.triangles.count < 180_000)
            #expect(field.points.allSatisfy { $0.y.isFinite } && field.points.count < 30_000)
            if theme == "pirate" {
                #expect(field.points.allSatisfy { p in
                    abs(p.x) < 35 && abs(p.z) < 35 || p.y == 0
                })
            }
            let rails = layout.lanes.left + layout.lanes.right
            #expect(rails.allSatisfy { field.height($0.x,$0.z) == 0 }, "\(name) rail buried")
            for f in rects {
                #expect(field.height(f.minX,f.minZ) == 0 && field.height(f.maxX,f.maxZ) == 0)
            }
            #expect((track.scenery ?? []).allSatisfy { field.height($0.x,$0.z) == 0 })
            #expect(field.points.contains { p in
                p.y > 0.21 && p.x >= flat.minX && p.x <= flat.maxX && p.z >= flat.minZ && p.z <= flat.maxZ
            }, "\(name) should not be a flat checkerboard")
        }
        #expect(scenes == ["Treasure Hook", "Snowdrift", "Mesa Plunge", "Firefly Trail", "Binary Orbit"])
    }

    @Test func bothCarsFinishEveryRouteOnBothRails() {
        for (name, track) in WorldCourses.starters {
            let route = TrackLayoutSolver.solve(track)
            let course = RailCourse(layout: route)
            for left in [true, false] {
                let lane = DrivingLine.grid(route, left: left)
                for design in CarDesign.demoPair {
                    var follow = LaneFollowComponent(waypoints: lane, loopRanges: course.loopRanges,
                        laterals: route.lanes.laterals, teleports: route.lanes.teleports,
                        jumps: course.jumps, speedKicks: course.speedKicks,
                        line: DrivingLine(layout: route, lane: lane, seed: left ? 0xFEED : 0xC0DE))
                    var state = CarComponent(playerID: UUID(), design: design, livesLeft: 5, rideHeight: 0.05)
                    var previous = lane[0], finished = false, flew = false, inverted = false
                    for _ in 0..<10_800 {
                        let i = follow.nextIndex
                        let pose = DriveSystem.railStep(follow: &follow, state: &state, dt: 1 / 60)
                        let p = pose.position
                        let warp = route.lanes.teleports.contains { i <= $0 && follow.nextIndex > $0 }
                        guard i <= follow.nextIndex, simd_length(p).isFinite,
                              warp || simd_distance(p, previous) < 0.35 else {
                            Issue.record("Gap in \(name) at \(i)")
                            break
                        }
                        previous = p
                        if pose.orientation.act([0, 1, 0]).y < -0.92 { inverted = true }
                        if follow.airborne { flew = true }
                        if follow.nextIndex == lane.count - 1 && simd_distance(p, lane.last!) < RaceTuning.finishCatchRadius {
                            finished = true
                            break
                        }
                    }
                    #expect(finished && !follow.airborne, "\(name) failed to land and finish")
                    #expect(course.jumps.isEmpty || flew, "\(name) missed jump")
                    #expect(course.loopRanges.isEmpty || inverted, "\(name) missed loop")
                }
            }
        }
    }
}
