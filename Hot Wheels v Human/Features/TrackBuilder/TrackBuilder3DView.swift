//
//  TrackBuilder3DView.swift
//  Hot Wheels v Human
//
//  Live 3D view of the track being built: the real USDZ pieces via
//  TrackSpawner inside the day-theme arena world. One-finger drag orbits,
//  pinch zooms. The camera always aims at the track's center and the
//  distance auto-fits the footprint (zoom is a multiplier on top), so the
//  frame keeps up as pieces snap on and nobody gets lost.
//

import RealityKit
import SwiftUI
import simd

struct TrackBuilder3DView: View {
    let model: TrackBuilderModel
    var remote: TVTrackControls? = nil
    var browsingWorlds = false
    var previewing = false

    private func coveredBottom(_ size: CGSize) -> Float {
        browsingWorlds ? min(0.4, 118 / Float(max(size.height, 1))) : 0
    }

    @State private var azimuth: Float = 2.5
    @State private var elevation: Float = 0.55
    /// Pinch multiplier over the auto-fit distance — relative, so the
    /// track keeps fitting as it grows even after the kid has zoomed.
    @State private var zoom: Float = 1
    /// Build mode: (azimuth, elevation) at touch-down. Decorate mode:
    /// running drag translation (pan applies deltas).
    @State private var dragStart: SIMD2<Float>?
    @State private var zoomStart: Float?
    /// Decorate-mode camera-target offset — pan to reach the whole world.
    @State private var pan: SIMD3<Float> = .zero

    var body: some View {
        // Drop only the hidden Metal layer during a full-screen race.
        // Keep this view alive so returning preserves the editor orbit.
        if previewing { Color.clear }
        else { editor }
    }

    @ViewBuilder private var editor: some View {
        // The TV inspector drives the same scene through `remote`. Touch
        // gestures remain local to the iPad canvas.
        #if os(tvOS)
        GeometryReader { proxy in realityView(size: proxy.size) }
        #else
        GeometryReader { proxy in
        realityView(size: proxy.size)
            // Decorate mode: tap a placed prop to pick it up, tap the
            // ground to set it down (or to drop a new prop from the
            // palette). Tap-tap moving instead of dragging, so the orbit
            // drag keeps working everywhere. The targeted gesture supplies
            // WHICH entity was hit; the ground point comes from our own
            // camera math (iOS tap values are 2D).
            .gesture(SpatialTapGesture().targetedToAnyEntity()
                .onEnded { value in
                    if model.styleIndex != nil {
                        if let piece = TrackSpawner.pieceIndex(of: value.entity) { model.styleIndex = piece }
                        return
                    }
                    if let index = SceneryPlacer.itemIndex(of: value.entity) {
                        if model.movingIndex == index {
                            // Second tap on the held item spins it.
                            model.rotatePickedScenery()
                        } else {
                            model.movingIndex = index
                            SoundBank.shared.play("confirm_sparkle")
                        }
                        return
                    }
                    // Build mode: tap a piece to flip it ghost ↔ solid.
                    // Hit-tested against the track's collision, so it picks
                    // the right piece at any elevation and a see-through
                    // ghost is just as tappable as a solid piece.
                    if !model.decorating, model.placingPortalIndex == nil,
                       let piece = TrackSpawner.pieceIndex(of: value.entity) {
                        model.toggleGhost(at: piece)
                        return
                    }
                    guard let spot = groundPoint(tap: value.location,
                                                 size: proxy.size) else { return }
                    if model.placingPortalIndex != nil {
                        // A portal exit is waiting: this tap places it.
                        model.placePortalExit(atX: spot.x, z: spot.z)
                    } else if model.movingIndex != nil {
                        model.moveScenery(atX: spot.x, z: spot.z)
                    } else if model.placingModel != nil {
                        model.placeScenery(atX: spot.x, z: spot.z)
                    }
                })
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { value in
                    if model.decorating {
                        // Decorate mode: drag PANS across the ground —
                        // you have to reach past the track to build a
                        // town. (Orbit is a build-mode gesture.)
                        let previous = dragStart ?? .zero
                        let deltaX = Float(value.translation.width) - previous.x
                        let deltaY = Float(value.translation.height) - previous.y
                        dragStart = SIMD2(Float(value.translation.width),
                                          Float(value.translation.height))
                        let distance = simd_length(Self.cameraPose(
                            layout: model.layout, azimuth: azimuth,
                            elevation: elevation, zoom: zoom, pan: pan,
                            aspect: Float(proxy.size.width / max(proxy.size.height, 1)),
                            reserved: coveredBottom(proxy.size)).offset)
                        let scale = distance * 0.0012
                        let right = SIMD3<Float>(cos(azimuth), 0, -sin(azimuth))
                        let forward = SIMD3<Float>(-sin(azimuth), 0, -cos(azimuth))
                        pan -= right * (deltaX * scale)
                        pan += forward * (deltaY * scale)
                        let limit = Float(30)
                        pan.x = min(limit, max(-limit, pan.x))
                        pan.z = min(limit, max(-limit, pan.z))
                    } else {
                        let start = dragStart ?? SIMD2(azimuth, elevation)
                        dragStart = start
                        azimuth = start.x - Float(value.translation.width) * 0.008
                        elevation = min(1.4, max(0.1,
                            start.y + Float(value.translation.height) * 0.008))
                    }
                }
                .onEnded { _ in dragStart = nil })
            .simultaneousGesture(MagnifyGesture()
                .onChanged { value in
                    let start = zoomStart ?? zoom
                    zoomStart = start
                    zoom = min(6, max(0.25, start / Float(value.magnification)))
                }
                .onEnded { _ in zoomStart = nil })
        }
        #endif
    }

    /// Where a tap lands on the ground plane (y = 0): the camera pose is
    /// recomputed exactly as `update` places it, then the tap is cast
    /// through the perspective frustum.
    /// ponytail: assumes the camera's default 60° vertical FOV — a slight
    /// mismatch just lands the prop a touch off the fingertip, and the kid
    /// can move it.
    private func groundPoint(tap: CGPoint, size: CGSize) -> SIMD3<Float>? {
        guard size.width > 0, size.height > 0 else { return nil }
        let (target, offset) = Self.cameraPose(
            layout: model.layout, azimuth: azimuth, elevation: elevation,
            zoom: zoom, pan: pan, aspect: Float(size.width / size.height),
            reserved: coveredBottom(size))
        let camPos = target + offset
        let forward = simd_normalize(target - camPos)
        let right = simd_normalize(simd_cross(forward, SIMD3<Float>(0, 1, 0)))
        let up = simd_cross(right, forward)
        let tanY = tan(Float.pi / 6)     // half of 60°
        let tanX = tanY * Float(size.width / size.height)
        let ndcX = Float(tap.x / size.width) * 2 - 1
        let ndcY = 1 - Float(tap.y / size.height) * 2
        let sideways: SIMD3<Float> = right * (ndcX * tanX)
        let upward: SIMD3<Float> = up * (ndcY * tanY)
        let dir = simd_normalize(forward + sideways + upward)
        guard dir.y < -0.001 else { return nil }   // tapped the sky
        let t = -camPos.y / dir.y
        return camPos + dir * t
    }

    /// The one place the camera's target and offset are derived — `update`
    /// aims the camera with it, `groundPoint` casts taps through it.
    static func cameraPose(layout: TrackLayout, azimuth: Float,
                           elevation: Float, zoom: Float,
                           pan: SIMD3<Float> = .zero, aspect: Float = 1.35, reserved: Float = 0)
        -> (target: SIMD3<Float>, offset: SIMD3<Float>) {
        if layout.trackFinish == WorldCourses.finish {
            return coursePose(layout: layout, azimuth: azimuth, elevation: elevation,
                              zoom: zoom, pan: pan, aspect: aspect, reserved: reserved)
        }
        let rects = layout.pieces.map(\.worldFootprint)
        let minX = rects.map(\.minX).min() ?? 0
        let maxX = rects.map(\.maxX).max() ?? 0
        let minZ = rects.map(\.minZ).min() ?? 0
        let maxZ = rects.map(\.maxZ).max() ?? 0
        let maxY = layout.lanes.center.map(\.y).max() ?? 0
        let span = max(maxX - minX, maxZ - minZ, maxY * 2)
        // For high bridges, raise the eye to separate the lower routes and
        // aim closer to the near deck. Allow the player's full tilt range.
        let tall = layout.pieces.contains { $0.entryLevel >= 4 }
        let pitch = elevation + (tall ? 0.15 * (1.4 - elevation) : 0)
        let diagonal = simd_length(SIMD2(maxX - minX, maxZ - minZ))
        let direction = SIMD3<Float>(sin(azimuth) * cos(pitch), sin(pitch), cos(azimuth) * cos(pitch))
        let center = SIMD3<Float>((minX + maxX) / 2, maxY * 0.35, (minZ + maxZ) / 2)
        var focus = center
        var distance = max(1.2, span, 0.93 * diagonal)
        if tall {
            // Fit to the actual circuit instead of phantom corners of its
            // bounding box. Project every waypoint into our 60° view, allowing
            // one track width plus breathing room. Same transform for picking.
            let side = SIMD3<Float>(cos(azimuth), 0, -sin(azimuth))
            let up = simd_cross(direction, side)
            focus -= up * diagonal * 0.064
            distance = 1.2
            for waypoint in layout.lanes.center {
                let local = waypoint - focus
                let radius = max(abs(simd_dot(local, side)) / 1.28, abs(simd_dot(local, up)))
                distance = max(distance, simd_dot(local, direction) + (radius + 0.41) * 2.05)
            }
        }
        let target = focus + pan
        let offset = direction * distance * zoom
        return (target, offset)
    }

    /// Fit the actual footprint to a perspective frustum, not its bounding
    /// diagonal. The picker covers the lower part of the iPad viewport.
    /// Each sample constrains the available interval of camera positions.
    /// Center those intervals on the silhouette, including the tops of gates.
    private static func coursePose(layout: TrackLayout, azimuth: Float, elevation: Float,
                                   zoom: Float, pan: SIMD3<Float>, aspect: Float, reserved: Float)
        -> (target: SIMD3<Float>, offset: SIMD3<Float>) {
        let pitch = elevation + 0.24 * (1.4 - elevation)
        let eye = SIMD3<Float>(sin(azimuth) * cos(pitch), sin(pitch), cos(azimuth) * cos(pitch))
        let side = SIMD3<Float>(cos(azimuth), 0, -sin(azimuth))
        let up = simd_cross(eye, side)
        let half = tan(Float.pi / 6)
        let width = max(0.3, aspect) * half * 0.89
        let top = half * 0.87, bottom = half * (0.88 - 2 * reserved)
        var right = -Float.infinity, left = right, above = right, below = right
        func fit(_ point: SIMD3<Float>) {
            let x = simd_dot(point, side), y = simd_dot(point, up)
            let depth = simd_dot(point, eye) + 0.26
            right = max(right, x + 0.28 + width * depth)
            left = max(left, -x + 0.28 + width * depth)
            above = max(above, y + 0.28 + top * depth)
            below = max(below, -y + 0.28 + bottom * depth)
        }
        for point in layout.lanes.center { fit(point) }
        // Keep the gate silhouettes clear of the upper-right minimap.
        let gateLimit = width * 0.59
        var gateRight = -Float.infinity
        for tile in layout.pieces where tile.definition.type == .startGate || tile.definition.type == .finishGate {
            let gate = tile.entryPosition + rotated([0, 0.5, 0.4], by: tile.entryYaw)
            fit(gate)
            gateRight = max(gateRight, simd_dot(gate, side) + 0.34 + gateLimit * (simd_dot(gate, eye) + 0.3))
        }
        let distance = max(1.2, (right + left) / (2 * width), (above + below) / (top + bottom),
                           (gateRight + left) / (gateLimit + width))
        let centerX = max((right - left) / 2, gateRight - distance * gateLimit)
        let focus = side * centerX + up * ((above - below + distance * (bottom - top)) / 2)
        // Keep the zoom pivot on the track, not on a plane through the
        // start gate. The near and far ends may be many metres apart.
        let points = layout.lanes.center
        let pivot = simd_dot(points.reduce(.zero, +) / Float(max(points.count, 1)), eye)
        return (focus + eye * pivot + pan, eye * (distance - pivot) * zoom)
    }

    private static func setCutaway(on world: Entity, digging: Bool) {
        guard let terrain = world.findEntity(named: "terrain"),
              var fade = terrain.components[GroundFadeComponent.self] else { return }
        fade.forced = digging ? GroundFadeSystem.fadedOpacity : nil
        terrain.components.set(fade)
    }

    private func realityView(size: CGSize) -> some View {
        RealityView { content in
            content.camera = .virtual

            let root = Entity()
            root.name = "builder-root"
            content.add(root)

            let light = DirectionalLight()
            light.light.intensity = 4000
            light.look(at: .zero, from: [1, 3, 2], relativeTo: nil)
            root.addChild(light)

            // Track holder; its name is the respawn dedupe key (see update).
            let holder = Entity()
            holder.name = "track-empty"
            root.addChild(holder)

            let camera = PerspectiveCamera()
            camera.name = "builder-camera"
            content.add(camera)

            // World holder — filled/rebuilt in `update` when the kid picks
            // a world. (Task, not Task.detached: detached inside RealityView
            // closures silently never resumes.)
            let world = Entity()
            world.name = "world-empty"
            root.addChild(world)

            // Hand-placed decorations, rebuilt when the list changes.
            let decor = Entity()
            decor.name = "decor-empty"
            root.addChild(decor)

            // Cosmetic, collision-free remote placement target. A cross
            // and center pin remain readable over light or dark terrain.
            let cursor = Entity()
            cursor.name = "remote-cursor"
            let material = UnlitMaterial(color: .yellow)
            for size: SIMD3<Float> in [[0.5, 0.012, 0.035], [0.035, 0.012, 0.5]] {
                cursor.addChild(ModelEntity(mesh: .generateBox(size: size),
                                             materials: [material]))
            }
            let pin = ModelEntity(mesh: .generateCylinder(height: 0.12, radius: 0.025),
                                  materials: [material])
            pin.position.y = 0.06
            cursor.addChild(pin)
            cursor.isEnabled = false
            root.addChild(cursor)

            let selected = ModelEntity(mesh: .generateCylinder(height: 0.015, radius: 0.25),
                                        materials: [UnlitMaterial(color: .cyan)])
            selected.name = "remote-piece-selection"
            selected.isEnabled = false
            root.addChild(selected)
        } update: { content in
            guard let root = content.entities.first(where: { $0.name == "builder-root" }),
                  let camera = content.entities.first(where: { $0.name == "builder-camera" })
                      as? PerspectiveCamera
            else { return }

            let layout = model.layout   // reads model.types → reruns on every edit

            if let cursor = root.findEntity(named: "remote-cursor") {
                cursor.isEnabled = remote != nil
                    && (model.decorating || model.placingPortalIndex != nil)
                if let remote {
                    cursor.position = [remote.cursor.x, 0.04, remote.cursor.y]
                }
            }
            if let marker = root.findEntity(named: "remote-piece-selection") {
                if let index = model.styleIndex ?? remote?.selectedPiece, layout.pieces.indices.contains(index) {
                    let piece = layout.pieces[index]
                    marker.position = [(piece.worldFootprint.minX + piece.worldFootprint.maxX) / 2,
                                       piece.entryPosition.y + 0.055,
                                       (piece.worldFootprint.minZ + piece.worldFootprint.maxZ) / 2]
                    if model.styleIndex != nil {
                        let first = layout.lanes.pieceStartIndices[index]
                        let end = index+1 < layout.pieces.count
                            ? layout.lanes.pieceStartIndices[index+1] : layout.lanes.center.count
                        marker.position = layout.lanes.center[(first + end)/2] + [0,0.15,0]
                        marker.scale = [0.31,3,0.31]
                    } else { marker.scale = .one }
                    marker.isEnabled = !model.inspectPort
                } else {
                    marker.isEnabled = false
                }
            }

            // Respawn on change, ArenaView-style: holder's name is the
            // dedupe key, "building-" while the async spawn is in flight.
            // Groundless worlds strip the support legs (the track floats),
            // so the picked world is part of the key.
            let floating = RaceTuning.groundlessThemes.contains(
                RaceTuning.resolvedThemeName(model.worldTheme, for: nil))
            let geometryKey = TerrainClearance.layoutKey(layout)
            let compatibleTrackName = "terrain-compatible-" + geometryKey
            let key = "track-\(layout.pieces.map(\.style).hashValue)-\(geometryKey)"
                + "-\(model.ghostIndices.hashValue)-\(layout.pieces.filter { WideLoop.isWide($0.definition.modelName) }.map(\.index))-\(floating)-\(layout.trackFinish ?? "stock")"
            if let holder = root.children.first(where: {
                    $0.name.hasPrefix("track-") || $0.name.hasPrefix("building-track-") }),
               holder.name != key, holder.name != "building-\(key)" {
                holder.name = "building-\(key)"
                Task { @MainActor in
                    let track = try? await TrackSpawner.spawn(layout: layout)
                    guard holder.name == "building-\(key)" else { return }
                    if let track, floating {
                        for child in Array(track.children)
                        where child.name.hasPrefix("support-")
                            || child.name.hasPrefix("tunnel-") {
                            child.removeFromParent()
                        }
                    }
                    // Ghosts are see-through in the builder, not gone: the
                    // kid has to see what they placed to keep building on it.
                    if let track {
                        track.name = compatibleTrackName
                        TrackSpawner.setOpacity(on: track, ghosts: 0.3)
                        TrackSpawner.makeTappable(track)
                    }
                    holder.children.removeAll()
                    if let track { holder.addChild(track) }
                    holder.name = key
                }
            }

            // Aim at the track's center, auto-fit the distance, apply the
            // kid's orbit + zoom on top.
            let rects = layout.pieces.map(\.worldFootprint)
            // Changes to paint or the cursor do not require new terrain.
            // Placed decorations respawn on change (same dedupe pattern);
            // the picked-up item is part of the key so it lifts on pickup.
            let decorKey = SceneryPlacer.name(for: model.scenery)
                + "-m\(model.movingIndex ?? -1)"
            if let decor = root.children.first(where: {
                    $0.name.hasPrefix("decor-") || $0.name.hasPrefix("scenery-")
                        || $0.name.hasPrefix("building-scenery-") }),
               decor.name != decorKey, decor.name != "building-\(decorKey)" {
                decor.name = "building-\(decorKey)"
                let items = model.scenery
                let moving = model.movingIndex
                // Placed cars need the world's road grid to drive on —
                // recomputed here because the decor holder rebuilds
                // independently of the world holder.
                var autoStreets = Set<SIMD2<Int32>>()
                if let themeName = model.worldTheme, !model.worldEmpty {
                    let theme = ArenaEnvironment.theme(named: themeName, for: nil)
                    if theme.cityBlocks {
                        autoStreets = ArenaEnvironment.autoStreetCells(
                            around: FootprintRect(
                                minX: rects.map(\.minX).min() ?? -1,
                                minZ: rects.map(\.minZ).min() ?? -1,
                                maxX: rects.map(\.maxX).max() ?? 1,
                                maxZ: rects.map(\.maxZ).max() ?? 1),
                            clearance: theme.clearance)
                    }
                }
                let streets = autoStreets
                Task { @MainActor in
                    let spawned = await SceneryPlacer.spawn(
                        items, tappable: true, highlight: moving,
                        autoStreets: streets)
                    guard decor.name == "building-\(decorKey)" else { return }
                    decor.children.removeAll()
                    decor.addChild(spawned)
                    decor.name = decorKey
                }
            }

            let dressed = model.terrainDressed
            let courseID = model.worldTheme == nil && !dressed ? nil : model.blueprint.trackId
            let resolvedTheme = ArenaEnvironment.theme(named: model.worldTheme, for: courseID).name
            let sculpt = (dressed || !model.worldEmpty)
                && WorldRelief.applies(to: layout, theme: resolvedTheme, dressed: dressed)
            let openings = TunnelPlan.openings(in: layout)
            let mounds = TunnelPlan.moundFootprints(in: layout)
            let shapeKey = geometryKey + (sculpt ? "-\(model.scenery.hashValue)" : "")
            let worldKey = "world-\(dressed)-\(shapeKey)\(courseID?.uuidString ?? "")-\(model.worldTheme ?? "auto")\(model.worldEmpty ? "-empty" : "")"
            if let world = root.children.first(where: {
                    $0.name.hasPrefix("world-") || $0.name.hasPrefix("building-world-") }),
               world.name != worldKey, world.name != "building-\(worldKey)" {
                world.name = "building-\(worldKey)"
                // Road edits are immediate. Do not display or collide with
                // the previous layout's terrain while its replacement is
                // awaiting construction (including coalesced edits).
                world.findEntity(named: "terrain")?.isEnabled = false
                world.findEntity(named: "terrain-collision-floor")?.isEnabled = false
                let footprint = FootprintRect(
                    minX: rects.map(\.minX).min() ?? -1,
                    minZ: rects.map(\.minZ).min() ?? -1,
                    maxX: rects.map(\.maxX).max() ?? 1,
                    maxZ: rects.map(\.maxZ).max() ?? 1)
                let theme = model.worldTheme
                let empty = model.worldEmpty
                let items = model.scenery
                Task { @MainActor in
                    // Coalesce paint-independent terrain changes while the player
                    // places pieces rapidly; the road itself updates immediately.
                    if sculpt { try? await Task.sleep(for: .milliseconds(110)) }
                    guard world.name == "building-\(worldKey)" else { return }
                    let relief = sculpt ? WorldRelief(theme: resolvedTheme, bounds: footprint,
                                                       layout: layout, props: items, dressed: dressed) : nil
                    let env = await ArenaEnvironment.make(
                        for: courseID, theme: theme, empty: empty,
                        tunnels: mounds, openings: openings, relief: relief, presentation: .building,
                        layout: layout, around: theme == nil && !dressed && openings.isEmpty && mounds.isEmpty ? nil : footprint)
                    guard world.name == "building-\(worldKey)" else { return }
                    // A fast terrain bake can otherwise overtake the road
                    // spawn and intersect the *previous* underground track.
                    // Paint-only respawns keep this same geometry marker.
                    for _ in 0..<500 {
                        guard world.name == "building-\(worldKey)" else { return }
                        let trackHolder = root.children.first {
                            $0.name.hasPrefix("track-") || $0.name.hasPrefix("building-track-")
                        }
                        if let oldTrack = trackHolder?.children.first {
                            if oldTrack.name == compatibleTrackName { break }
                        } else if trackHolder?.name.hasPrefix("building-track-") != true {
                            break
                        }
                        try? await Task.sleep(for: .milliseconds(20))
                    }
                    guard world.name == "building-\(worldKey)" else { return }
                    if let trackHolder = root.children.first(where: {
                        $0.name.hasPrefix("track-") || $0.name.hasPrefix("building-track-")
                    }), let actualRoad = trackHolder.children.first,
                       actualRoad.name != compatibleTrackName {
                        // Fail closed rather than flash incompatible dirt.
                        // A later model update retries the pair.
                        world.name = "world-awaiting-track"
                        return
                    }
                    world.children.removeAll()
                    // The whole starter can arrive in one frame. Its terrain
                    // doesn't exist during the initial update below.
                    Self.setCutaway(on: env, digging: model.isDigging)
                    world.addChild(env)
                    world.name = worldKey
                }
            }
            // Digging? See through the dirt: force the terrain to the
            // faded opacity while the track has underground pieces, so
            // the kid never has to fight the ground while building.
            // (No cars here — GroundFadeSystem's own trigger never fires.)
            if let world = root.children.first(where: { $0.name.hasPrefix("world-") }) {
                Self.setCutaway(on: world, digging: model.isDigging)
            }

            let (target, offset) = Self.cameraPose(
                layout: layout, azimuth: remote?.azimuth ?? azimuth,
                elevation: remote?.elevation ?? elevation,
                zoom: remote?.zoom ?? zoom, pan: remote?.pan ?? pan,
                aspect: Float(size.width / max(size.height, 1)), reserved: coveredBottom(size))
            if model.inspectPort, let i = model.styleIndex, layout.pieces.indices.contains(i) {
                let piece = layout.pieces[i]
                let port = piece.entryPosition
                let eye = port + rotated([0.77, 0.64, -0.46], by:piece.entryYaw)
                camera.look(at: port, from: eye, relativeTo: nil)
            } else {
                camera.look(at: target, from: target + offset, relativeTo: nil)
            }
        }
    }
}

#Preview {
    TrackBuilder3DView(model: TrackBuilderModel())
}
