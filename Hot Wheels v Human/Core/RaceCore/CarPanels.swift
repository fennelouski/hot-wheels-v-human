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
        var point = stamp(at: sticker.uv) * xy
        for wheel in wheels {
            let center = wheel.center * xy
            let clearance = wheel.radius + radius + 0.02
            let delta = point - center
            guard simd_length_squared(delta) < clearance * clearance else { continue }
            // Try the nearest part of the arch, then sweep toward the door
            // when the hood is too low for the mark.
            let inward: Float = wheel.center.x < 0.5 ? 1 : -1
            let angle = min(.pi / 2, max(0, atan2(max(0, delta.y), delta.x * inward)))
            for step in 0...6 {
                let a = angle * (1 - Float(step) / 6)
                let direction = SIMD2<Float>(inward * cos(a), sin(a))
                let candidate = center + direction * clearance
                let onPanel = stamp(at: candidate / xy) * xy
                point = onPanel
                if simd_distance(onPanel, center) >= clearance - 0.005 { break }
            }
        }
        result.uv = point / xy
        return result
    }

    /// A tap on a wheel well, windshield or above the silhouette resolves to
    /// nearby sheet metal. Use triangle edges instead of an arbitrary height cap.
    func stamp(at requested: SIMD2<Float>) -> SIMD2<Float> {
        let point = ShellGeometry.clampStickerUV(requested)
        guard !triangles.isEmpty else { return point }
        let scale = SIMD2<Float>(Float(aspect), 1)
        let target = point * scale
        var best = target
        var shortest = Float.greatestFiniteMagnitude
        for i in stride(from: 0, to: triangles.count - 2, by: 3) {
            let a = triangles[i] * scale, b = triangles[i + 1] * scale, c = triangles[i + 2] * scale
            let ab = b - a, ac = c - a, delta = target - a
            let area = ab.x * ac.y - ab.y * ac.x
            guard abs(area) > 1e-7 else { continue }
            let s = (delta.x * ac.y - delta.y * ac.x) / area
            let t = (ab.x * delta.y - ab.y * delta.x) / area
            if s >= 0, t >= 0, s + t <= 1 { return point }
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
