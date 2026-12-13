//
//  TrackSpawner.swift
//  Hot Wheels v Human
//
//  Solved layout → RealityKit entity hierarchy with static collision.
//

import Foundation
import RealityKit

/// Tags gate pieces (and later, piece boundaries) for RaceRulesSystem.
struct CheckpointComponent: Component {
    let pieceIndex: Int
    let isFinish: Bool
}

/// Tags a spawned track VISUAL — the piece model, its gate arch, its
/// support legs — so the arena's show/hide switch can find them. Collision
/// beds are deliberately untagged: they're invisible already and must never
/// change, which is what keeps a hidden piece fully drivable.
struct TrackVisualComponent: Component {
    let isGhost: Bool
}

/// The three-way track switch, in the order it steps. String-backed
/// because it rides the wire both ways — the iPad asks for a state, the
/// host's snapshots report the one that's actually on (GameMessage).
nonisolated enum TrackVisibility: String, Codable, CaseIterable, Sendable {
    case all, hideGhosts, hideAll

    var ghostOpacity: Float { self == .all ? 1 : 0 }
    var solidOpacity: Float { self == .hideAll ? 0 : 1 }
}

@MainActor
enum TrackSpawner {

    /// Builds the whole track under one root entity. Caller adds it to the scene.
    static func spawn(layout: TrackLayout, assets: AssetStore? = nil) async throws -> Entity {
        let assets = assets ?? AssetStore.shared
        CheckpointComponent.registerComponent()
        TrackVisualComponent.registerComponent()

        let root = Entity()
        root.name = "track"

        let dressed = layout.trackFinish == "skyweaver" || layout.trackFinish == WorldCourses.finish
        let supports = TrackPiers(layout.pieces, dressed: dressed)
        for (pi, piece) in layout.pieces.enumerated() {
            let type = piece.definition.type
            let native = type == .rampJump || type == .bump || piece.definition.laneHalfWidth == 0
            let model = native ? try await assets.entity(named: piece.definition.modelName) : Entity()
            model.name = "piece-\(piece.index)-\(piece.definition.type.rawValue)"
            model.position = piece.modelPosition
            model.orientation = simd_quatf(angle: piece.modelYaw, axis: [0, 1, 0])
                * simd_quatf(angle: piece.definition.modelPitch, axis: [1, 0, 0])
            // Scale is applied before rotation (TRS), which is what the hill
            // meshes' Y stretch assumes — it has to act along the mesh's own
            // up axis, not the world's.
            model.scale = piece.definition.modelScale
            model.components.set(TrackVisualComponent(isGhost: piece.isGhost))
            // Cars collide with SOLVED geometry, not the visual meshes —
            // the models carry raised ramps/tabs/lead-ins beyond their
            // logical footprints, and cars hitting those exact meshes got
            // depenetration-launched at ~38 m/s (sim drills; the gate
            // ramps and the loop's lead-in lip were the worst). Flat
            // pieces get one bed slab; the loop gets a chain of boxes
            // riding its own centerline (the same spline DriveSystem
            // follows). Only the jump ramp keeps its exact mesh — the
            // ramp lip IS its gameplay.
            switch piece.definition.type {
            case .rampJump, .bump:
                // Both are the bump-up mesh and both crest — the lip IS the
                // gameplay, so chaos mode collides with the real hump rather
                // than a flat slab it would sink through.
                try await addStaticCollision(to: model)
                // Retain every collision component of the imported lip;
                // only replace its visible surface.
                for node in allDescendants(of: model) { node.components.remove(ModelComponent.self) }
            case .loop, .loopLeft:
                root.addChild(splineCollision(for: piece, index: pi,
                                              lanes: layout.lanes, width: WideLoop.isWide(piece.definition.modelName) ? 0.4 : 0.2))
            case _ where isProfiled(piece.definition.shape):
                // Follow the shared swept profile through both shoulders.
                root.addChild(splineCollision(for: piece, index: pi,
                                              lanes: layout.lanes, width: 0.4))
            default:
                root.addChild(bedCollision(for: piece))
            }
            let next = pi + 1 < layout.pieces.count ? layout.pieces[pi+1].definition.type : nil
            try await RoadRenderer.add(to:model, piece:piece)
            if dressed {
                try SkyweaverFinish.dress(model, pieceAt: pi, in: layout, truss: supports.trusses.contains(piece.index))
            }
            if piece.style.decal == .auto, let arrows = TrackArrows.stencil(for: piece, before: next) { model.addChild(arrows) }
            root.addChild(model)

            if let overlayName = piece.definition.overlayModelName {
                let overlay = try await assets.entity(named: overlayName)
                overlay.name = "overlay-\(piece.index)-\(overlayName)"
                overlay.position = piece.overlayPosition
                overlay.orientation = simd_quatf(angle: piece.entryYaw, axis: [0, 1, 0])
                overlay.components.set(CheckpointComponent(
                    pieceIndex: piece.index,
                    isFinish: piece.definition.type == .finishGate))
                overlay.components.set(TrackVisualComponent(isGhost: piece.isGhost))
                root.addChild(overlay)
            }

            // Visual only. A car that leaves the track must fall past them.
            for (i, pier) in (supports.legs[piece.index] ?? []).enumerated() {
                let leg = try MidwayFactory.assemble(pier.part, finish: .carnival)
                if let paint = piece.style.support {
                    SkyweaverFinish.applyTrackMaterial(to: leg, paint: paint)
                }
                leg.name = "support-\(piece.index)-\(i)"
                leg.components.set(TrackVisualComponent(isGhost: piece.isGhost))
                root.addChild(leg)
            }
        }
        // Arches at the mouths, lamps down the bore. Direct children of
        // the root, so `setOpacity` reaches their TrackVisualComponent
        // and a ghost piece's tunnel hides along with it.
        for dressing in await TunnelDressing.spawn(layout: layout) {
            root.addChild(dressing)
        }
        return root
    }

    /// Repaint a spawned track's visuals. Ghost pieces get `ghosts`,
    /// everything else gets `solid` — the arena switch maps its three states
    /// onto 0/1 (`TrackVisibility`), the builder fades ghosts part-way so the
    /// kid can still see what they placed. Nothing else is touched, so the
    /// track drives exactly the same whatever you can see of it.
    static func setOpacity(on track: Entity, ghosts: Float, solid: Float = 1) {
        for child in track.children {
            guard let visual = child.components[TrackVisualComponent.self] else { continue }
            let opacity = visual.isGhost ? ghosts : solid
            if opacity >= 1 {
                child.components.remove(OpacityComponent.self)
            } else {
                child.components.set(OpacityComponent(opacity: opacity))
            }
        }
    }

    /// Which piece a hit entity belongs to — walks up to the named holder
    /// this spawner parented it under (`bed-3`, `piece-3-straight`,
    /// `support-3-1`, `overlay-3-…`). The builder taps pieces with it.
    static func pieceIndex(of entity: Entity) -> Int? {
        var node: Entity? = entity
        while let current = node {
            for prefix in ["bed-", "piece-", "overlay-", "support-"]
            where current.name.hasPrefix(prefix) {
                let digits = current.name.dropFirst(prefix.count).prefix(while: \.isNumber)
                if let index = Int(digits) { return index }
            }
            node = current.parent
        }
        return nil
    }

    /// Builder only: let taps hit the track. Targets the COLLISION, not the
    /// models — collision is where a ghost piece still exists, and it's the
    /// only hit test that stays honest at elevation (a ground-plane cast
    /// lands past a raised piece and picks the wrong one).
    static func makeTappable(_ track: Entity) {
        for entity in allDescendants(of: track)
        where entity.components[CollisionComponent.self] != nil {
            entity.components.set(InputTargetComponent())
        }
    }

    /// Invisible drivable slab matching the piece's logical footprint,
    /// top at the bed surface. Hills pitch the slab along their rise.
    /// No side rails: the lane magnet holds cars on the bed, and flying
    /// off IS the game.
    private static func bedCollision(for piece: PlacedPiece) -> Entity {
        let rect = piece.definition.footprint
        let bedTop = RaceTuning.bedSurfaceHeight
        let thickness: Float = 0.1
        var size = SIMD3<Float>(rect.maxX - rect.minX, thickness, rect.maxZ - rect.minZ)
        var pitch: Float = 0
        var centerY = bedTop - thickness / 2
        if case .line(let length, let rise) = piece.definition.shape, rise != 0 {
            // NEGATIVE: a right-handed rotation about +X carries +Z toward
            // −Y, so `atan(rise/length)` tipped every hill's slab the
            // opposite way to its own spline. On a hillUp that stood the
            // slab's high end up at the ENTRY seam — a ~20 cm lip across
            // the track, exactly where cars arrive. That lip is the hill
            // wedge the stuck-rescue has been papering over; rail cars are
            // kinematic and float through it, so it went quiet rather than
            // away. Pinned by hillBedSlabsPitchAlongTheirOwnRise.
            pitch = -atan(rise / length)
            size.z = (length * length + rise * rise).squareRoot()
            centerY += rise / 2
        }
        let slab = Entity()
        slab.name = "bed-\(piece.index)"
        let local = SIMD3<Float>((rect.minX + rect.maxX) / 2, centerY,
                                 (rect.minZ + rect.maxZ) / 2)
        slab.position = piece.entryPosition + rotated(local, by: piece.entryYaw)
        slab.orientation = simd_quatf(angle: piece.entryYaw, axis: [0, 1, 0])
            * simd_quatf(angle: pitch, axis: [1, 0, 0])
        slab.components.set(CollisionComponent(
            shapes: [.generateBox(size: size)], isStatic: true))
        slab.components.set(PhysicsBodyComponent(
            massProperties: .default, material: nil, mode: .static))
        return slab
    }

    /// True where a flat slab can't stand in for the bed.
    private static func isProfiled(_ shape: CenterlineShape) -> Bool {
        if case .profiled = shape { true } else { false }
    }

    /// Bed collision that follows the piece's own centerline: a chain of
    /// short boxes, each oriented along the spline with its top face on the
    /// waypoints and its "up" taken from the track frame — the same
    /// `cross(tangent, lateral)` the rail follower rolls cars with. That
    /// makes the bed track the loop's ring all the way around (up points
    /// at the circle's centre, so it correctly flips to face the car at the
    /// top) and follow a hill's measured S, with none of the model mesh's
    /// stray lips either way.
    private static func splineCollision(for piece: PlacedPiece, index: Int,
                                        lanes: LaneSplines, width: Float) -> Entity {
        // The common seam belongs to the preceding piece in LaneSplines.
        // Start on it, and end on the last sample still owned by this
        // piece, or collision leaves a missing span at the inbound port.
        let wide = WideLoop.stations(for: piece.definition.modelName) != nil
        let start = max(0, lanes.pieceStartIndices[index] - (wide ? 1 : 0))
        let end = index + 1 < lanes.pieceStartIndices.count
            ? lanes.pieceStartIndices[index + 1] - (wide ? 1 : 0) : lanes.center.count - 1

        let holder = Entity()
        holder.name = "bed-\(piece.index)"
        let thickness: Float = 0.05
        for j in start..<end {
            let p0 = lanes.center[j], p1 = lanes.center[j + 1]
            let seg = p1 - p0
            let length = simd_length(seg)
            guard length > 1e-5 else { continue }
            let forward = seg / length
            var up = simd_cross(forward, lanes.laterals[j])
            // Orthogonalize against the tangent.
            up -= forward * simd_dot(up, forward)
            guard simd_length(up) > 1e-4 else { continue }
            up = simd_normalize(up)
            let right = simd_normalize(simd_cross(up, forward))
            let box = Entity()
            let surface = wide ? RaceTuning.bedSurfaceHeight : 0
            box.position = (p0 + p1) / 2 - up * (thickness / 2 - surface)
            box.orientation = simd_quatf(simd_float3x3(columns: (right, up, forward)))
            // Close cracks inside a mould only. No collision slab should
            // project beyond the port and lift a car on the next piece.
            let back: Float = wide && j == start ? 0 : length * 0.1
            let front: Float = wide && j == end - 1 ? 0 : length * 0.1
            box.position += forward * ((front - back) / 2)
            box.components.set(CollisionComponent(
                shapes: [.generateBox(size: [width, thickness, length + front + back])],
                isStatic: true))
            box.components.set(PhysicsBodyComponent(
                massProperties: .default, material: nil, mode: .static))
            holder.addChild(box)
        }
        return holder
    }

    /// Exact-mesh static collision on every model part (convex hulls would
    /// seal the loop's inside — cars must drive through it).
    private static func addStaticCollision(to entity: Entity) async throws {
        for part in allDescendants(of: entity) {
            guard let model = part.components[ModelComponent.self] else { continue }
            let shape = try await ShapeResource.generateStaticMesh(from: model.mesh)
            part.components.set(CollisionComponent(shapes: [shape], isStatic: true))
            part.components.set(PhysicsBodyComponent(
                massProperties: .default, material: nil, mode: .static))
        }
    }

    private static func allDescendants(of entity: Entity) -> [Entity] {
        entity.children.flatMap { [$0] + allDescendants(of: $0) } + [entity]
    }
}
