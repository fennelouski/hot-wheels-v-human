import Foundation
import simd

/// A swatch address, NOT a texture to paint into. The two Kenney atlases are
/// 8 columns × 4 rows, bottom-up in the exported USDZ. Even glass shares the
/// body's material; use the source artist's triangle assignments.
nonisolated struct CarPanels {
    enum Surface: Hashable {
        case original, paint, side, reverseSide, deck, rim, glass
    }

    let name: String
    var toy: Bool { name.hasPrefix("vehicle-") }
    var hasGlass: Bool {
        if name.hasPrefix("kart-") { return false }
        return name != "vehicle-speedster" && name != "vehicle-drag-racer"
    }

    func surface(uv: SIMD2<Float>, part: String, normal: SIMD3<Float>,
                 isBody: Bool) -> Surface {
        let cell = Int(uv.x * 8) + 8 * Int(uv.y * 4)
        if part.hasPrefix("wheel") {
            // Keep the rubber tread black; only hubs and spokes get the finish.
            return cell == (toy ? 2 : 10) ? .original : .rim
        }
        if part == "character" { return .original }
        if hasGlass && cell == (toy ? 14 : 0) { return .glass }

        let enamel: Bool
        if name.hasPrefix("kart-") {
            enamel = cell == 13 || cell >= 4 && cell <= 8
        } else if toy {
            // Big Rig has a white trailer and an orange cab.
            enamel = cell >= 8 || (name == "vehicle-truck" && cell == 4)
        } else {
            // Preserve headlights, taillights, light bars, bumpers and chassis.
            enamel = cell >= 16 || (cell == 14 && ["police", "ambulance", "delivery"].contains(name))
        }
        guard enamel else { return .original }
        guard isBody else { return .paint }
        let n = simd_abs(normal)
        if n.x > n.y && n.x >= n.z {
            return (normal.x < 0) == toy ? .side : .reverseSide
        }
        return normal.z > n.y ? .deck : .paint
    }
}

/// Car meshes arrive with a -90° X rotation on a *parent*. Local Z is up,
/// not along the car. The toy and car kits point in opposite directions.
/// Everything here stays local, independent of the car's orbit / race pose.
nonisolated struct PanelProjection {
    let minPoint: SIMD3<Float>
    let maxPoint: SIMD3<Float>
    let noseAtPositiveY: Bool

    var span: SIMD3<Float> { maxPoint - minPoint }
    var aspect: CGFloat { span.z > 0 ? CGFloat(span.y / span.z) : 1 }
    var deckAspect: CGFloat { span.x > 0 ? CGFloat(span.y / span.x) : 1 }

    func uv(_ point: SIMD3<Float>, deck: Bool = false) -> SIMD2<Float> {
        let f = point - minPoint
        let length = span.y > 0 ? f.y / span.y : 0.5
        let v = deck ? (span.x > 0 ? f.x / span.x : 0.5) : (span.z > 0 ? f.z / span.z : 0.5)
        return [noseAtPositiveY ? 1 - length : length, v]
    }
}

/// The visible-enamel guide on the drawing pad comes from the actual body's
/// side triangles rather than one generic silhouette for every chassis.
nonisolated struct PanelGuide: Sendable {
    struct Wheel: Sendable {
        let center: SIMD2<Float>
        let radius: Float  // expressed in panel heights
    }
    var wheels: [Wheel] = []
    var aspect: CGFloat = 2.4
    var triangles: [SIMD2<Float>] = []
}

extension PanelGuide {
    /// Toy kits often have a solid door *behind* each tire. A sticker can
    /// hit valid enamel yet be half hidden. Resolve against the visible side,
    /// without rewriting the saved coordinates when changing the body.
    func placed(_ sticker: StickerPlacement) -> StickerPlacement {
        var result = sticker
        let xy = SIMD2<Float>(Float(aspect), 1)
        let radius = min(0.18, Float(OverlayComposer.stickerBaseSize) * sticker.scale * 0.5)
        let target = ShellGeometry.clampStickerUV(sticker.uv) * xy
        let point = stamp(at: sticker.uv) * xy
        // Never shift a visible mark simply to center it. If a window,
        // arch or tire cuts into the footprint, find the nearest clear spot
        // in physical units, on either side of the obstruction. A kart has
        // usable bodywork ahead of its front wheel as well as behind it.
        guard !triangles.isEmpty, radius > 0 else {
            result.uv = point / xy
            return result
        }
        var fallback: SIMD2<Float>?
        func fits(_ p: SIMD2<Float>) -> Bool {
            for wheel in wheels {
                let clearance = wheel.radius + radius + 0.02
                if simd_distance_squared(p, wheel.center * xy) < clearance * clearance { return false }
            }
            guard accepts(p / xy) else { return false }
            // An oversized graphic may not fit in full. In that case keep
            // its center on the closest visible metal, not behind a tire.
            if fallback == nil { fallback = p }
            return Self.ring.allSatisfy { accepts((p + $0 * (radius * 0.9)) / xy) }
        }
        if !fits(point) {
            for step in 1...12 {
                let distance = Float(step) * max(radius * 0.5, 0.045)
                for offset in Self.ring {
                    let candidate = target + offset * distance
                    if fits(candidate) {
                        result.uv = candidate / xy
                        return result
                    }
                }
            }
        }
        result.uv = (fallback ?? point) / xy
        return result
    }

    private static let ring: [SIMD2<Float>] = [
        [0, -1], [0, 1], [-1, 0], [1, 0],
        [-0.707, -0.707], [0.707, -0.707], [-0.707, 0.707], [0.707, 0.707]
    ]

    private func accepts(_ p: SIMD2<Float>) -> Bool {
        guard p.x >= 0, p.x <= 1, p.y >= 0, p.y <= 1 else { return false }
        for i in stride(from: 0, to: triangles.count - 2, by: 3) {
            let a = triangles[i], ab = triangles[i + 1] - a, ac = triangles[i + 2] - a
            let delta = p - a
            let det = ab.x * ac.y - ab.y * ac.x
            guard abs(det) > 1e-8 else { continue }
            let s = (delta.x * ac.y - delta.y * ac.x) / det
            let t = (ab.x * delta.y - ab.y * delta.x) / det
            if s >= 0 && t >= 0 && s + t <= 1 { return true }
        }
        return false
    }

    /// A tap on a wheel well, windshield or above the silhouette resolves to
    /// nearby sheet metal. Use triangle edges instead of an arbitrary height cap.
    func stamp(at requested: SIMD2<Float>) -> SIMD2<Float> {
        let point = ShellGeometry.clampStickerUV(requested)
        guard !triangles.isEmpty, !accepts(point) else { return point }
        let scale = SIMD2<Float>(Float(aspect), 1)
        let target = point * scale
        var best = target
        var shortest = Float.greatestFiniteMagnitude
        for i in stride(from: 0, to: triangles.count - 2, by: 3) {
            let a = triangles[i] * scale, b = triangles[i + 1] * scale, c = triangles[i + 2] * scale
            let ab = b - a, ac = c - a
            guard abs(ab.x * ac.y - ab.y * ac.x) > 1e-7 else { continue }
            for (start, end) in [(a,b), (b,c), (c,a)] {
                let edge = end - start
                let amount = max(0, min(1, simd_dot(target - start, edge) / simd_length_squared(edge)))
                let candidate = start + amount * edge
                let distance = simd_distance_squared(candidate, target)
                if distance < shortest { shortest = distance; best = candidate }
            }
        }
        return best / scale
    }
}
