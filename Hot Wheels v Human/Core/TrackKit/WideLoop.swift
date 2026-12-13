import Foundation
import simd

/// A full-width mould including both fan-out adapters. Visual mesh, rails,
/// collision and QA all consume these same frames in the connector's axes.
nonisolated enum WideLoop {
    typealias V = SIMD3<Float>
    static let model = "track-wide-loop"
    static let radius: Float = 0.54
    static let run: Float = 1.6
    static let shift: Float = -0.2
    static let flare: Float = 0.19
    static let steps = 12
    static let arcSteps = 64

    /// Exact cross-section of track-wide-straight.usdz at a regular seam,
    /// after the kit's 0.2 conversion and bed lift. Outward, then upward.
    static let section: [SIMD2<Float>] = [
        [-0.2,-0.01], [0.2,-0.01], [0.2,0.05], [0.18,0.05],
        [0.18,0.01], [-0.18,0.01], [-0.18,0.05], [-0.2,0.05]
    ]

    struct Frame {
        let center, forward, left, up: V
        init(_ p: V, _ tangent: V, _ normal: V) {
            center = p
            forward = simd_normalize(tangent)
            left = simd_normalize(simd_cross(normal, forward))
            up = simd_cross(forward, left)
        }
        func point(_ uv: SIMD2<Float>) -> V { center + left * uv.x + up * uv.y }
    }

    static let frames: [Frame] = {
        var result: [Frame] = []
        func smooth(_ t: Float) -> Float { t * t * (3 - 2 * t) }
        func slope(_ t: Float) -> Float { 6 * t * (1 - t) }
        let lead = run / 2
        func adapter(from x: Float, at z: Float) {
            for i in 0...steps {
                let t = Float(i) / Float(steps)
                let p = V(x + flare * smooth(t), 0, z + lead * t)
                result.append(Frame(p, [flare * slope(t), 0, lead], [0,1,0]))
            }
        }
        adapter(from: 0, at: 0)
        for k in 1..<arcSteps {
            let t = Float(k) / Float(arcSteps)
            let a = 2 * Float.pi * t
            // Keep the lower quadrants parallel. Travel sideways over the
            // crown only, with zero lateral velocity at both shoulders.
            let u = min(1, max(0, (t - 0.25) * 2))
            let delta = shift - 2 * flare
            let x = flare + delta * smooth(u)
            let p = V(x, radius * (1 - cos(a)), lead + radius * sin(a))
            let dx = delta * slope(u) / (.pi * radius)
            result.append(Frame(p, [dx, sin(a), cos(a)], [0,cos(a),-sin(a)]))
        }
        adapter(from: shift - flare, at: lead)
        return result
    }()

    /// Consecutive sections share vertices exactly. Leave both ends open:
    /// they mate with a flush connector, not a duplicate overlapping plate.
    static let triangles: [V] = {
        var vertices: [V] = []
        for (a,b) in zip(frames, frames.dropFirst()) {
            for i in section.indices {
                let j = (i + 1) % section.count
                let p = a.point(section[i]), q = a.point(section[j])
                let r = b.point(section[j]), s = b.point(section[i])
                vertices += [p,q,r, p,r,s]
            }
        }
        return vertices
    }()
}
