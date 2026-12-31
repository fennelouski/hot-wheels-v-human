//
//  CarFactory.swift
//  Hot Wheels v Human
//
//  CarDesign → physical car entity. Box collision (cheaper + more stable
//  than mesh), physics material from tires, panel materials driven by
//  the original Kenney palette swatches.
//

import CoreGraphics
import Foundation
import RealityKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Identity + race state carried by every car entity.
struct CarComponent: Component {
    let playerID: UUID
    let design: CarDesign
    var livesLeft: Int
    /// 0…`RaceTuning.boostMaxCharge`; 1 = full power, above 1 = longer burn.
    var boostMeter: Float = 0
    /// Is the boost currently burning? (Started by `RaceSession.requestBoost`,
    /// run down by `DriveSystem.stepBoost`.)
    var boosting: Bool = false
    /// Starting charge caps the whole burn. Heartbeats only extend the hold.
    var boostPower: Float = 1
    /// How long the current burn has run — drives the thrust ramp.
    var boostSeconds: Float = 0
    /// Counts down from `RaceTuning.boostHoldGrace` on every boost packet;
    /// hits zero shortly after the kid lifts their finger.
    var boostHoldGrace: Float = 0
    /// Cruise-speed multiplier. 1 for every human car; the AI's is rewritten
    /// each tick by the rubber band (`AIBoostPolicy.pace`) so the race stays
    /// close and the kid wins his share of them.
    var paceScale: Float = 1
    var stuckSeconds: Float = 0
    /// Anchor for no-net-progress stuck detection (RaceTuning.stuckRadius).
    var stuckAnchor: SIMD3<Float>? = nil
    var flippedSeconds: Float = 0
    var finished: Bool = false
    /// DriveSystem applies no forces while this counts down. The first
    /// frame after GO stalls for seconds in the Simulator (physics world
    /// build + shader warmup) and RealityKit integrates forces over that
    /// whole spiked dt — 16 N × 2 s ≈ a 20 m/s catapult off the start line
    /// (sim drills traced it). Sitting out a few frames burns the spike.
    var warmupFrames: Int = 3
    /// Seconds spent beyond `RaceTuning.offSplineCutoff`. Tells a jump
    /// (brief) apart from a fling (sustained) — the track only reels a car
    /// back once this passes `RaceTuning.laneRecoveryGrace`. (Chaos mode only.)
    var offLaneSeconds: Float = 0
    /// Wheel-bottom-to-origin height (plus the bed's own offset from the
    /// lane line), set by CarFactory from the visual bounds — the rail
    /// follower floats the car this far above the lane along the track's up
    /// vector, so the tyres sit ON the drawn surface.
    var rideHeight: Float = 0
}

struct JumpZone: Sendable, Equatable {
    var launch: ClosedRange<Int>
    var landBy: Int
}

/// Which lane spline the car follows and how far along it is.
struct LaneFollowComponent: Component {
    var waypoints: [SIMD3<Float>]
    var nextIndex: Int = 0
    var lapsDone: Int = 0
    /// Waypoint index ranges covering loop pieces — the loop motor
    /// (RaceTuning.loopCarrySpeed) engages inside these.
    var loopRanges: [ClosedRange<Int>] = []
    /// Unit "left" vector per waypoint (LaneSplines.laterals) — with the
    /// tangent this frames the track so loops roll the car correctly.
    var laterals: [SIMD3<Float>] = []
    /// Portal jumps (LaneSplines.teleports): segment [i, i+1] is crossed
    /// instantly — into one ring, out of the other.
    var teleports: Set<Int> = []
    /// Jump pieces: boost through the first half of `launch`, throw harder
    /// off the lip, and touch down no later than waypoint `landBy` (the end
    /// of the next piece if it can host a landing, else the lip's own piece).
    var jumps: [JumpZone] = []
    /// `landBy` of the jump this flight left from; nil for ordinary air.
    var jumpLandBy: Int? = nil
    /// One-shot speed kicks, m/s, paid on entering the keyed waypoint —
    /// downhill tiles (RaceTuning.downhillKick), each a bit less than the last.
    var speedKicks: [Int: Float] = [:]

    // Rail-mode state (RaceTuning.railPinned) — ignored by chaos physics.
    /// Progress within the current segment [waypoint nextIndex−1, nextIndex], 0…1.
    var fraction: Float = 0
    /// Scalar along-track speed, m/s. THE authoritative speed in rail mode.
    var speed: Float = 0
    /// World-space y of the ground contact point; tracks the bed while
    /// grounded, integrates gravity while airborne.
    var height: Float = 0
    var verticalVelocity: Float = 0
    var airborne: Bool = false
    /// Smoothed lateral drift offset, metres (− = sliding right).
    var drift: Float = 0
    var line: DrivingLine?
    var traffic: RacingLineState?
}

@MainActor
enum CarFactory {

    /// DriveSystem and the sitting driver use +Z as forward. Only the toy
    /// kit has its nose on −Z after USDZ conversion. Turn that clone once,
    /// wheels and paint together, never the physics root or cached asset.
    static func makeVisual(design: CarDesign, assets: AssetStore) async throws -> Entity {
        let visual = try await assets.entity(named: design.modelName)
        if CarPanels(name: design.modelName).toy {
            visual.orientation = simd_quatf(ix: 0, iy: 1, iz: 0, r: 0) * visual.orientation
        }
        await applyCustomization(to: visual, design: design)
        return visual
    }

    static func makeCar(design: CarDesign, playerID: UUID, lane: [SIMD3<Float>],
                        lives: Int, loopRanges: [ClosedRange<Int>] = [],
                        laterals: [SIMD3<Float>] = [],
                        teleports: Set<Int> = [],
                        jumps: [JumpZone] = [],
                        speedKicks: [Int: Float] = [:],
                        line: DrivingLine? = nil,
                        assets: AssetStore? = nil) async throws -> ModelEntity {
        let assets = assets ?? AssetStore.shared
        CarComponent.registerComponent()
        LaneFollowComponent.registerComponent()

        let visual = try await makeVisual(design: design, assets: assets)

        let car = ModelEntity()
        car.name = "car-\(design.name)"
        car.addChild(visual)

        // Center the visual on the physics origin; box from visual bounds ×0.9.
        let bounds = visual.visualBounds(relativeTo: car)
        visual.position -= bounds.center
        var size = bounds.extents * 0.8   // slim box: rail clearance > fidelity
        // Low-profile box: cars only touch the track with their underside,
        // and full visual height jams the monster truck against the loop
        // mouth (stopped dead at the same spot every sim drill). Half
        // height, bottom kept in place so ride height is unchanged.
        size.y = bounds.extents.y * 0.4
        let shape = ShapeResource.generateBox(size: size)
            .offsetBy(translation: [0, -bounds.extents.y * (0.8 - 0.4) / 2, 0])
        car.collision = CollisionComponent(shapes: [shape])
        // Rail mode: kinematic — DriveSystem places the car on the spline
        // directly, so the solver can never fling it; the body still shoves
        // debris around. Chaos mode: the original force-driven dynamic body.
        car.physicsBody = PhysicsBodyComponent(
            massProperties: .init(shape: shape, mass: design.chassis.mass),
            material: .generate(staticFriction: design.tires.staticFriction,
                                dynamicFriction: design.tires.dynamicFriction,
                                restitution: design.tires.restitution),
            mode: RaceTuning.railPinned ? .kinematic : .dynamic)

        if !RaceTuning.railPinned {
            // Velocity-integrated motion is chaos-mode only: on a kinematic
            // body PhysicsMotionComponent would fight the direct placement.
            car.components.set(PhysicsMotionComponent())
        }
        car.components.set(CarComponent(playerID: playerID, design: design, livesLeft: lives,
                                        rideHeight: rideHeight(visualHeight: bounds.extents.y)))
        car.components.set(LaneFollowComponent(waypoints: lane, loopRanges: loopRanges,
                                               laterals: laterals,
                                               teleports: teleports, jumps: jumps,
                                               speedKicks: speedKicks, line: line))

        // The little human, in the roster's DRIVE pose — hands out on the
        // wheel. The old standing rig had to be sunk hip-deep with its legs
        // hidden inside the chassis to read as seated; a real sitting pose
        // retires that trick. Closed-cab cars seat nobody: sunk hip-deep,
        // the driver pokes out through the roof.
        let profile = design.driver ?? DriverProfile.presets[0]
        if !RaceTuning.closedCabModels.contains(design.modelName),
           let driver = try? await assets.entity(named: profile.modelName(pose: .drive)) {
            await DriverPainter.apply(profile, to: driver)
            let carHeight = bounds.extents.y
            let scale = carHeight * RaceTuning.driverHeightRatio / RaceTuning.driverSourceHeight
            driver.scale = SIMD3(repeating: scale) * (profile.bodyType ?? .man).scale
            driver.position = [0, carHeight * (0.5 - RaceTuning.driverSinkRatio), 0]
            car.addChild(driver)
        }
        BreakdownShow.installHeadlights(on: car, visual: visual, design: design)
        return car
    }

    /// How far above a lane waypoint a car's origin belongs, so its WHEELS
    /// rest on the drawn bed. The visual is centred on the origin (above),
    /// so its lowest point — the tyres — is half its height down; the bed
    /// itself sits `bedSurfaceHeight` over the lane line.
    ///
    /// This used to be 0.4 × height measured against the raw lane: the
    /// COLLISION box's bottom, which is deliberately slim and stops well
    /// short of the tyres. Every car therefore rode 0.1 × its height + 13 mm
    /// low — wheels buried on the flat, and poking clean through the ring on
    /// the loop, where "under the bed" points at the camera.
    nonisolated static func rideHeight(visualHeight: Float) -> Float {
        visualHeight * 0.5 + RaceTuning.bedSurfaceHeight
    }

    /// One path for both the editor and the race. Keep glass, rubber, lights,
    /// character meshes and trim out of the body paint texture entirely.
    static func applyCustomization(to visual: Entity, design: CarDesign) async {
        let panels = CarPanels(name: design.modelName)
        let body = PaintShell.bodyEntity(of: visual)
        let pieces = visual.descendantsAndSelf()
        let wheels = pieces.filter { $0.name.hasPrefix("wheel") && $0.components.has(ModelComponent.self) }
        for part in pieces {
            PaintShell.prepare(part, panels: panels, isBody: part === body, wheels: wheels)
        }
        guard let layout = body?.components[PanelLayout.self] else { return }
        let projection = layout.projection
        let placements = design.stickers?.map(layout.guide.placed)
        let generation = PaintGeneration()
        visual.components.set(generation)
        let base = design.paintColor(for: CarPaintSlot.body)
        let sparkle = design.paint.finish == .sparkle ? await PaintShell.sparkleNormalTexture() : nil

        func enamel(_ surface: CarPanels.Surface) async -> PhysicallyBasedMaterial {
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(tint: platformColor(hex: base))
            applyFinish(design.paint.finish, to: &material)
            guard surface != .paint else { return material }
            if let sparkle { material.normal = .init(texture: .init(sparkle)) }
            let deck = surface == .deck
            if let image = OverlayComposer.render(
                livery: design.livery, stickers: deck ? nil : placements,
                drawing: deck ? nil : design.drawingPNG,
                bodyAspect: deck ? projection.deckAspect : projection.aspect,
                baseHex: base, reverseSymbols: surface == .reverseSide,
                size: deck ? 512 : 768),
               let texture = try? await TextureResource(image: image, options: .init(semantic: .color)) {
                material.baseColor = .init(texture: .init(texture))
            }
            return material
        }

        let paint = await enamel(.paint)
        let side = await enamel(.side)
        guard visual.components[PaintGeneration.self]?.id == generation.id else { return }
        let reverse = (design.stickers ?? []).isEmpty ? side : await enamel(.reverseSide)
        let deck = await enamel(.deck)
        // Never install a late render over a more recent sticker drag or undo.
        guard visual.components[PaintGeneration.self]?.id == generation.id else { return }

        var rim = PhysicallyBasedMaterial()
        rim.baseColor = .init(tint: platformColor(hex: design.paintColor(for: CarPaintSlot.wheels)))
        applyFinish(design.wheelFinish ?? .matte, to: &rim)

        var glass = PhysicallyBasedMaterial()
        // The toy cabins are hollow. Smoked, polished opaque panes keep the
        // underside of the roof and the empty chassis from showing through.
        let transmission = (design.windowTint ?? .medium).transmission
        glass.baseColor = .init(tint: platformColor(hex: design.paintColor(for: CarPaintSlot.windows),
                                                   brightness: transmission))
        glass.metallic = 0.16
        glass.roughness = 0.08
        glass.clearcoat = 1.0
        glass.clearcoatRoughness = 0.06
        for piece in pieces {
            guard let layout = piece.components[PanelLayout.self],
                  var model = piece.components[ModelComponent.self] else { continue }
            for (index, surface) in layout.surfaces.enumerated() {
                switch surface {
                case .original: continue
                case .rim: model.materials[index] = rim
                case .paint: model.materials[index] = paint
                case .side: model.materials[index] = side
                case .reverseSide: model.materials[index] = reverse
                case .deck: model.materials[index] = deck
                case .glass: model.materials[index] = glass
                }
            }
            piece.components.set(model)
        }
    }

    /// Keep enough diffuse response for printed art under the dark workshop lighting.
    private static func applyFinish(_ finish: PaintFinish,
                                    to m: inout PhysicallyBasedMaterial) {
        switch finish {
        case .metallic:
            m.metallic = 0.62
            m.roughness = 0.3
        case .glossy:
            m.metallic = 0.1
            m.roughness = 0.15
        case .matte:
            m.metallic = 0.0
            m.roughness = 0.9
        case .sparkle:
            m.metallic = 0.34
            m.roughness = 0.3
        }
    }

    private static func platformColor(hex: String, brightness: CGFloat = 1) -> PlatformColor {
        var value: UInt64 = 0
        Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&value)
        return PlatformColor(red: CGFloat((value >> 16) & 0xFF) * brightness / 255,
                             green: CGFloat((value >> 8) & 0xFF) * brightness / 255,
                             blue: CGFloat(value & 0xFF) * brightness / 255, alpha: 1)
    }
}

private struct PaintGeneration: Component { let id = UUID() }

extension Entity {
    func descendantsAndSelf() -> [Entity] {
        children.flatMap { $0.descendantsAndSelf() } + [self]
    }
}

extension ModelEntity {
    /// Height to add above a lane waypoint when placing a car so its
    /// collision box bottom (at −0.4 × visual height, see makeCar) clears
    /// the bed. A fixed +0.05 put the tall monster truck's box 1 cm INSIDE
    /// the bed mesh and the depenetration impulse catapulted it off the
    /// start line at ~25 m/s (sim drills, collision-event trace).
    var spawnLift: Float {
        // Small drop clearance: spawning intersecting ANY collision gets
        // the car depenetration-catapulted, so cars always land from
        // above. 2 cm is plenty now that beds are clean slabs — a 10 cm
        // drop tipped the top-heavy monster truck onto its side.
        visualBounds(relativeTo: self).extents.y * 0.4 + 0.02
    }
}
