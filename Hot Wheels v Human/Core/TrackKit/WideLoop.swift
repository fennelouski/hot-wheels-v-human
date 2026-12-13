import Foundation
import simd

/// A full-width mould including both fan-out adapters. Visual mesh, rails,
/// collision and QA all consume these same frames in the connector's axes.
nonisolated enum WideLoop {
    typealias V = SIMD3<Float>
    static let model = "track-wide-loop"
    static let leftModel = "track-wide-loop-left"
    static func isWide(_ name: String) -> Bool { name == model || name == leftModel }

    static func stations(for name: String) -> [Frame]? {
        switch name {
        case model: frames
        case leftModel: mirrored
        default: HillMould.stations[name]
        }
    }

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

    // Reconstruct the frame after reflecting to keep handedness and winding.
    static let mirrored: [Frame] = frames.map {
        let mirror = V(-1,1,1)
        return Frame($0.center * mirror, $0.forward * mirror, $0.up * mirror)
    }

    /// Consecutive sections share vertices exactly. Leave both ends open:
    /// they mate with a flush connector, not a duplicate overlapping plate.
    static let triangles = sweep(frames)
    static func sweep(_ frames: [Frame]) -> [V] {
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
    }
}

/// Same section as the flat and both loops. Every connector owns its complete
/// frame, not just a height. Even the first/last triangle strip leaves on the
/// exact port tangent; the tyre path and collision consume the same stations.
nonisolated enum HillMould {
    typealias Frame = WideLoop.Frame
    static func key(_ up: Bool, _ role: HillRole) -> String {
        "sweep-\(up ? "rise" : "fall")-\(role.rawValue)"
    }
    static let stations: [String: [Frame]] = {
        var result: [String: [Frame]] = [:]
        for up in [true, false] {
            for role in HillRole.allCases { result[key(up, role)] = build(up, role) }
        }
        return result
    }()

    private static func build(_ up: Bool, _ role: HillRole) -> [Frame] {
        let level = RaceTuning.elevationLevelHeight
        let pitch = RaceTuning.hillRunSlope
        let sign: Float = up ? 1 : -1
        let length: Float = role == .middle ? 0.8 * cos(pitch) : 0.8
        let rise = role == .middle ? 2 * level : level
        let d0: Float = role == .middle || role == .exit ? tan(pitch) * length : 0
        let d1: Float = role == .middle || role == .entry ? tan(pitch) * length : 0
        let a = d0 + d1 - 2 * rise, b = 3 * rise - 2 * d0 - d1
        let n = role == .middle ? 8 : 20
        return (0...n).map { i in
            let t = Float(i) / Float(n)
            var y: Float, dy: Float
            if i <= 1 {
                y = t * d0; dy = d0
            } else if i >= n - 1 {
                y = rise - (1 - t) * d1; dy = d1
            } else if role == .solo {
                y = rise * t * t * t * (t * (t * 6 - 15) + 10)
                dy = rise * 30 * t * t * (1 - t) * (1 - t)
            } else {
                y = t * ((a * t + b) * t + d0)
                dy = (3 * a * t + 2 * b) * t + d0
            }
            return Frame([0, sign * y, length * t], [0, sign * dy, length], [0,1,0])
        }
    }
}
