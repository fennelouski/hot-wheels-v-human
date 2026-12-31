//
// Finish-line presentation. Nothing here changes a car's parked physics
// root, race result, controller state, or model customization.
//
// A seeded choreography moves the actual authored wheel/trim meshes out of
// the chassis and rolls them to rest. The meshes keep their scene hierarchy
// for the visionOS miniature renderer, but their car-space poses become
// independent of the chassis at release. Reset therefore removes everything.
//

import Foundation
import RealityKit
import simd
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// A separate seeded draw: rematches vary, while a recorded race seed and
/// racer ID replay the same choreography without consuming the driving RNG.
nonisolated struct FinishShowPlan: Equatable, Sendable {
    enum Style: Int, CaseIterable, Sendable {
        case looseAxle, suspensionClunk, crookedCoast
    }

    struct Part: Equatable, Sendable {
        let index: Int
        let release: Float
        let duration: Float
        let travel: Float
        let arc: Float
        let turns: Float
        let forward: Float
        let fallbackSide: Float
    }

    let winner: Bool
    let style: Style
    let delay: Float
    let duration: Float
    let parts: [Part]
    let lean: Float
    let wheelie: Float
    let side: Float

    static func make(seed: UInt64, playerID: UUID, winner: Bool, partCount: Int) -> Self {
        // UUID bytes, not Swift's process-randomized Hashable.
        var mixed = seed ^ 0x46494E4953485348
        withUnsafeBytes(of: playerID.uuid) { bytes in
            for byte in bytes {
                mixed = (mixed ^ UInt64(byte)) &* 0x100000001B3
            }
        }
        var rng = FinishRandom(state: mixed)
        let styles = Style.allCases
        let style = styles[Int(rng.next() % UInt64(styles.count))]
        let side: Float = rng.next().isMultiple(of: 2) ? 1 : -1
        let delay = winner ? rng.value(0.46...0.64) : rng.value(0.92...1.32)
        var indices = Array(0..<max(0, partCount))
        if indices.count > 1 {
            for i in (1..<indices.count).reversed() {
                indices.swapAt(i, Int(rng.next() % UInt64(i + 1)))
            }
        }
        let lean = rng.value(0.23...0.36)
        let wheelie = rng.value(0.39...0.55)
        guard !winner else {
            return .init(winner: true, style: style, delay: delay, duration: 1.80,
                         parts: [], lean: lean, wheelie: wheelie, side: side)
        }
        // Two separate real pieces when the model has them. The gap and
        // order are independent of the old player-ID-only failure style.
        let first: Float = switch style {
        case .looseAxle: 0.38
        case .suspensionClunk: 0.58
        case .crookedCoast: 0.24
        }
        var parts: [Part] = []
        var release = first + rng.value(0...0.12)
        for index in indices.prefix(2) {
            parts.append(.init(index: index, release: release,
                duration: rng.value(0.88...1.18), travel: rng.value(0.85...1.35),
                arc: rng.value(0.22...0.46), turns: rng.value(0.65...1.35),
                forward: rng.value(-0.43...0.43),
                fallbackSide: rng.next().isMultiple(of: 2) ? 1 : -1))
            release += rng.value(0.27...0.48)
        }
        let duration = max(2.70, (parts.last.map { $0.release + $0.duration } ?? 1.2) + 0.65)
        return .init(winner: false, style: style, delay: delay, duration: duration,
                     parts: parts, lean: lean, wheelie: wheelie, side: side)
    }

    static func ease(_ x: Float) -> Float {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Nose-up angle around +X (the cars face +Z, so negative lifts the nose).
    /// A rev compresses the suspension, then the rear-contact wheelie lifts,
    /// pauses, lands softly and returns exactly to the original pose.
    func winnerPitch(at time: Float) -> Float {
        if time < 0.22 { return 0.045 * sin(.pi * min(max(time / 0.22, 0), 1)) }
        if time < 0.63 { return -wheelie * Self.ease((time - 0.22) / 0.41) }
        if time < 0.90 { return -wheelie + 0.03 * Self.ease((time - 0.63) / 0.27) }
        if time < 1.28 { return (-wheelie + 0.03) * (1 - Self.ease((time - 0.90) / 0.38)) }
        if time < 1.56 { return 0.043 * sin(.pi * (time - 1.28) / 0.28) }
        return 0
    }

    func headlightsAt(_ time: Float) -> Bool {
        // Two restrained flashes, not a rapid strobe. Reduced Motion also
        // suppresses the entire show.
        winner && ((0.48..<0.68).contains(time) || (0.94..<1.14).contains(time))
    }

    /// A detached part follows a smooth ballistic arc then a smaller bounce.
    /// Horizontal motion loses energy and stops; it can never teleport from
    /// start to finish or sink below its final contact height.
    static func flight(at elapsed: Float, part: Part, from start: SIMD3<Float>,
                       ground: Float, width: Float, radius: Float,
                       deck: ClosedRange<Float>? = nil) -> (center: SIMD3<Float>, spin: Float) {
        let t = min(max(elapsed / part.duration, 0), 1)
        let travel = min(max(width, 0.04), 0.15) * part.travel
        let side = abs(start.x) > 0.004 ? (start.x > 0 ? Float(1) : -1) : part.fallbackSide
        let drift = 1 - (1 - t) * (1 - t)
        var center = start + SIMD3<Float>(side * travel * drift, 0, part.forward * travel * drift)
        let restY = ground + radius
        if t < 0.65 {
            let u = t / 0.65
            center.y = start.y + (restY - start.y) * u + 4 * u * (1 - u) * travel * part.arc
        } else {
            let u = (t - 0.65) / 0.35
            center.y = restY + sin(.pi * u) * travel * part.arc * 0.21
        }
        center.y = max(center.y, min(start.y, restY))
        // A wheel that clears a platform edge cannot settle in midair.
        // Solve when its lateral flight crosses the actual finish deck edge,
        // then keep falling under gravity even after outward travel stops.
        if let deck {
            let edge = side > 0 ? deck.upperBound : deck.lowerBound
            let fraction = max(0, (edge - start.x) * side / travel)
            if fraction < 1 {
                let exit = 1 - sqrt(1 - fraction)
                let airborne = max(elapsed - exit * part.duration, 0)
                center.y -= min(1.5, 4.9 * airborne * airborne)
            }
        }
        let spin = part.turns * 2 * .pi * drift * (side > 0 ? 1 : -1)
        return (center, spin)
    }

    private struct FinishRandom: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var x = state
            x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
            x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
            return x ^ (x >> 31)
        }
        mutating func value(_ range: ClosedRange<Float>) -> Float {
            let fraction = Float(next() >> 40) / Float(1 << 24)
            return range.lowerBound + (range.upperBound - range.lowerBound) * fraction
        }
    }
}

@MainActor
enum BreakdownShow {
    private static let lightsName = "finish-show-headlights"

    /// Install small decorative bumper lenses on closed-cab models, where
    /// headlights make sense. They start disabled and are present before
    /// visionOS makes its visual clone. No lights or lighting are added to
    /// the race simulation itself.
    static func installHeadlights(on car: ModelEntity, visual: Entity, design: CarDesign) {
        guard RaceTuning.closedCabModels.contains(design.modelName)
                || design.modelName == "vehicle-suv",
              let body = PaintShell.bodyEntity(of: visual) else { return }
        let bounds = body.visualBounds(relativeTo: car)
        guard bounds.extents.x > 0.015, bounds.extents.y > 0.015 else { return }
        let lenses = Entity()
        lenses.name = lightsName
        let radius = min(max(bounds.extents.x * 0.065, 0.002), 0.009)
        let material = UnlitMaterial(color: .init(red: 1, green: 0.94, blue: 0.72, alpha: 1))
        for side: Float in [-1, 1] {
            let lens = ModelEntity(mesh: .generateSphere(radius: radius), materials: [material])
            lens.position = [bounds.center.x + side * bounds.extents.x * 0.27,
                             bounds.min.y + bounds.extents.y * 0.44,
                             bounds.max.z + radius * 0.10]
            lens.scale = [1.25, 0.75, 0.34]
            lenses.addChild(lens)
        }
        lenses.isEnabled = false
        car.addChild(lenses)
    }

    /// Actual wheel/trim meshes only; do not break apart the driver, the
    /// paint shell, glazing, or a collision root.
    static func detachableParts(in visual: Entity) -> [Entity] {
        visual.descendantsAndSelf().filter {
            let name = $0.name.lowercased()
            return $0.components.has(ModelComponent.self) &&
                ["wheel", "bumper", "spoiler", "fender", "door", "axle"].contains(where: name.hasPrefix)
        }.sorted { $0.name < $1.name }
    }

    @discardableResult
    static func play(on car: ModelEntity, seed: UInt64, playerID: UUID,
                     winner: Bool) -> Task<Void, Never>? {
        guard GameEffectsPolicy.shared.motionEnabled, let animation = Animation(
            car: car, seed: seed, playerID: playerID, winner: winner) else { return nil }
        return Task { @MainActor in
            var completed = false
            defer { if !completed { animation.restore() } }
            do {
                try await Task.sleep(for: .seconds(Double(animation.plan.delay)))
                let frames = Int(ceil(animation.plan.duration * 60))
                for frame in 0...frames {
                    guard !Task.isCancelled, GameEffectsPolicy.shared.motionEnabled,
                          animation.isAttached else { return }
                    // Fixed, bounded steps: a slow scene frame cannot skip to
                    // the final fallen-over pose in one discontinuity.
                    let time = min(Float(frame) / 60, animation.plan.duration)
                    for cue in animation.advance(to: time) { SoundBank.shared.play(cue) }
                    if frame < frames { try await Task.sleep(for: .milliseconds(16)) }
                }
                completed = true
            } catch {
                // Reset/rematch/exit cancels this task and restores only its
                // old visual entities, never the new race.
            }
        }
    }

    /// Expose the same deterministic evaluator to native tests; its clock is
    /// the sole dependency the real scene supplies. The physics car never
    /// moves: its existing visual children take the pivoted pose instead.
    final class Animation {
        private struct Original {
            let entity: Entity
            let transform: Transform
        }
        private struct Flying {
            let part: Entity
            let start: SIMD3<Float>
            let localCenter: SIMD3<Float>
            let orientation: simd_quatf
            let scale: SIMD3<Float>
            let radius: Float
        }

        let plan: FinishShowPlan
        private let car: ModelEntity
        private let stage: Entity
        private let visual: Entity
        private let presentation: [Original]
        private let parts: [Original]
        private let bounds: BoundingBox
        private let bodyBounds: BoundingBox
        private let wheelBounds: [BoundingBox]
        private let lights: Entity?
        private var flying: [Int: Flying] = [:]
        private var revPlayed = false
        private var clunkPlayed = false
        private var finalePlayed = false

        init?(car: ModelEntity, seed: UInt64, playerID: UUID, winner: Bool) {
            guard let stage = car.parent, let visual = car.children.first else { return nil }
            self.car = car
            self.stage = stage
            self.visual = visual
            let lights = car.children.first { $0.name == BreakdownShow.lightsName }
            self.lights = lights
            // The cockpit camera may briefly still be under the car when
            // results fire. It has no mesh and must not ride the celebration.
            presentation = car.children.filter { child in
                child === visual || child === lights ||
                    child.descendantsAndSelf().contains { $0.components.has(ModelComponent.self) }
            }.map { Original(entity: $0, transform: $0.transform) }
            let detachable = BreakdownShow.detachableParts(in: visual)
            parts = detachable.map { Original(entity: $0, transform: $0.transform) }
            bounds = visual.visualBounds(relativeTo: car)
            bodyBounds = PaintShell.bodyEntity(of: visual)?.visualBounds(relativeTo: car) ?? bounds
            wheelBounds = detachable.map { $0.visualBounds(relativeTo: car) }
            plan = .make(seed: seed, playerID: playerID, winner: winner, partCount: detachable.count)
        }

        var isAttached: Bool { car.parent === stage }

        func restore() {
            for original in presentation { original.entity.transform = original.transform }
            for original in parts { original.entity.transform = original.transform }
            lights?.isEnabled = false
        }

        func advance(to time: Float) -> [String] {
            var cues: [String] = []
            if plan.winner {
                let rearZ = wheelBounds.map(\.center.z).min() ?? bounds.min.z
                let pivot = SIMD3<Float>(0, bounds.min.y, rearZ)
                let pitch = plan.winnerPitch(at: time)
                let rotation = simd_quatf(angle: pitch, axis: [1, 0, 0])
                // Keep the rear axle contact, and correct the tiny landing
                // dip if the bumper would otherwise go through the deck.
                pose(rotation, pivot: pivot, drop: 0, attached: Array(parts.indices))
                lights?.isEnabled = plan.headlightsAt(time)
                if !revPlayed { revPlayed = true; cues.append("car_select_vroom") }
                if time >= 1.28 && !clunkPlayed { clunkPlayed = true; cues.append("tire_bounce") }
                if time >= plan.duration { restore() }
                return cues
            }

            let first = plan.parts.first?.release ?? 0.42
            let last = plan.parts.last?.release ?? 0.78
            let settle = FinishShowPlan.ease((time - first) / max(last - first + 0.72, 0.6))
            let chosen = plan.parts.map { wheelBounds[$0.index].center }
            let mean = chosen.reduce(.zero, +) / Float(max(chosen.count, 1))
            let span = max(bounds.extents, SIMD3<Float>(repeating: 0.02))
            var pitch = min(max(mean.z / (span.z * 0.37), -1), 1) * plan.lean * 0.72
            var roll = -min(max(mean.x / (span.x * 0.37), -1), 1) * plan.lean
            // Diagonal losses are still lopsided, but stay on the wheels
            // rather than the old one-frame 72-degree side flop.
            if abs(roll) + abs(pitch) < 0.08 { roll = plan.side * plan.lean * 0.40 }
            let cueAmount: Float = plan.style == .suspensionClunk ? 0.045 : 0.027
            let wobble = time < first ? sin(.pi * time / max(first, 0.01) * 2) *
                cueAmount * sin(.pi * time / max(first, 0.01)) : 0
            pitch = pitch * settle + wobble
            roll = roll * settle
            let rotation = simd_quatf(angle: roll, axis: [0, 0, 1]) *
                simd_quatf(angle: pitch, axis: [1, 0, 0])
            let attached = parts.indices.filter { index in
                !plan.parts.contains { $0.index == index && $0.release <= time }
            }
            pose(rotation, pivot: [0, bounds.min.y, 0],
                 drop: span.y * 0.20 * settle, attached: attached)

            for part in plan.parts where time >= part.release {
                let entity = parts[part.index].entity
                if flying[part.index] == nil {
                    let local = entity.visualBounds(relativeTo: entity).center
                    let partBounds = entity.visualBounds(relativeTo: car)
                    flying[part.index] = Flying(part: entity,
                        start: entity.convert(position: local, to: car), localCenter: local,
                        orientation: entity.orientation(relativeTo: car), scale: entity.scale(relativeTo: car),
                        radius: max(partBounds.extents.y, partBounds.extents.z) * 0.5)
                    cues.append(entity.name.hasPrefix("wheel") ? "tire_bounce" : "car_crash_metal")
                }
                guard let released = flying[part.index] else { continue }
                let flight = FinishShowPlan.flight(at: time - part.release, part: part,
                    from: released.start, ground: bounds.min.y, width: span.x,
                    radius: released.radius, deck: finishDeck())
                let orientation = simd_quatf(angle: flight.spin, axis: [1, 0, 0]) * released.orientation
                // Work from the mesh's actual center rather than its author
                // pivot; even an off-center wheel rolls around its own hub.
                let origin = flight.center - orientation.act(released.localCenter * released.scale)
                entity.setTransformMatrix(Transform(scale: released.scale, rotation: orientation,
                    translation: origin).matrix, relativeTo: car)
            }
            if time >= last + 0.72 && !clunkPlayed { clunkPlayed = true; cues.append("car_crash_metal") }
            if time >= plan.duration && !finalePlayed { finalePlayed = true; cues.append("nice_try_kazoo") }
            return cues
        }

        private func finishDeck() -> ClosedRange<Float>? {
            // Rail races follow the shared centre lane. The finish gate is
            // the authored wide straight; map its real edges to this car's
            // local X after it has completed its parking move. Chaos/free
            // physics retains the local contact plane rather than guessing.
            guard let lane = car.components[LaneFollowComponent.self], lane.traffic != nil,
                  let end = lane.waypoints.last, let left = lane.laterals.last else { return nil }
            let footprint = PieceCatalog.definition(for: .finishGate).footprint
            let a = car.convert(position: end + left * footprint.minX, from: stage).x
            let b = car.convert(position: end + left * footprint.maxX, from: stage).x
            return min(a,b)...max(a,b)
        }

        private func pose(_ rotation: simd_quatf, pivot: SIMD3<Float>, drop: Float, attached: [Int]) {
            // The remaining tires and underbody are the only contact points.
            // Rotate about the road, then bound the chassis's gentle sag so
            // neither the real body nor still-attached tires tunnel below it.
            var floor = lowestY(bodyBounds, rotation: rotation, pivot: pivot)
            for index in attached {
                floor = min(floor, lowestY(wheelBounds[index], rotation: rotation, pivot: pivot))
            }
            let offset = SIMD3<Float>(0, max(-drop, bounds.min.y - floor), 0)
            for original in presentation {
                var next = original.transform
                next.translation = pivot + rotation.act(next.translation - pivot) + offset
                next.rotation = rotation * next.rotation
                original.entity.transform = next
            }
        }

        private func lowestY(_ bounds: BoundingBox, rotation: simd_quatf, pivot: SIMD3<Float>) -> Float {
            var result = Float.greatestFiniteMagnitude
            for x in [bounds.min.x, bounds.max.x] {
                for y in [bounds.min.y, bounds.max.y] {
                    for z in [bounds.min.z, bounds.max.z] {
                        result = min(result, (pivot + rotation.act([x, y, z] - pivot)).y)
                    }
                }
            }
            return result
        }
    }
}
