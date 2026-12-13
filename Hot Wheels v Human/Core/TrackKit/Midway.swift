// A snap-together toy fair. Geometry is platform-independent so the palette
// renderer and the race use the exact same shapes, pivots and paint.
import Foundation
import simd

nonisolated enum Midway: String, CaseIterable {
    case wheel = "midway-ferris-wheel"
    case carousel = "midway-carousel"
    case tower = "midway-drop-tower"
    case balloon = "midway-balloon"
    case gate = "midway-star-gate"
    case tickets = "midway-ticket-booth"
    case treats = "midway-ice-cream"
    case lamps = "midway-lanterns"
    case fence = "midway-railing"
    case deck = "midway-boardwalk"
    case pennants = "midway-pennants"
    case topiary = "midway-topiary"

    enum Finish: String {
        case carnival, lagoon, twilight
        var next: Finish {
            switch self {
            case .carnival: .lagoon
            case .lagoon: .twilight
            case .twilight: .carnival
            }
        }
        func rgb(_ tint: Paint) -> Int {
            // Keep structure, glass and lights stable. The three accent inks
            // and striped panels move together rather than tinting everything.
            switch (self, tint) {
            case (.lagoon, .coral): 0x0B86E8
            case (.lagoon, .turquoise): 0x66D661
            case (.lagoon, .honey): 0x7BF5EA
            case (.lagoon, .pink): 0xFFCC40
            case (.twilight, .coral): 0x8E44EF
            case (.twilight, .turquoise): 0xFF5290
            case (.twilight, .honey): 0x78CDFF
            case (.twilight, .pink): 0xEBA5FF
            default: tint.rgb
            }
        }
    }

    var title: String {
        rawValue.dropFirst("midway-".count).replacingOccurrences(of: "-", with: " ").capitalized
    }

    // Deck and rail are half-street modules. Landmarks line up with both
    // the street and the footpath grid, without an unpredictable quarter-turn.
    var grid: Float {
        switch self {
        case .wheel, .carousel, .tower, .tickets, .treats: 0.7
        default: 0.35
        }
    }

    enum Paint: Int, CaseIterable {
        case ink, turquoise, coral, honey, shell, glass, pink, lamp
        var rgb: Int {
            switch self {
            case .ink: 0x163554
            case .turquoise: 0x04BEB1
            case .coral: 0xF6404C
            case .honey: 0xFFA81F
            case .shell: 0xFFF1CD
            case .glass: 0x316496
            case .pink: 0xFF87AE
            case .lamp: 0xFFF394
            }
        }
    }

    typealias V = SIMD3<Float>
    struct Face {
        let a, b, c: V
        let color: Paint
    }

    /// One part = one rigid batch, not a separate entity per spindle or light.
    struct Part {
        var pivot = V.zero
        var spin: Float = 0
        var axis = V(0, 1, 0)
        var lift: Float = 0
        var rate: Float = 0
        var faces: [Face] = []
        var children: [Part] = []

        mutating func tri(_ a: V, _ b: V, _ c: V, _ paint: Paint) {
            faces.append(Face(a: a, b: b, c: c, color: paint))
        }
        mutating func quad(_ a: V, _ b: V, _ c: V, _ d: V, _ paint: Paint) {
            tri(a, b, c, paint)
            tri(a, c, d, paint)
        }

        mutating func box(_ center: V, _ size: V, _ paint: Paint) {
            let h = size * 0.5
            let axes: [V] = [[h.x, 0, 0], [0, h.y, 0], [0, 0, h.z]]
            for i in 0..<3 {
                let u = axes[(i + 1) % 3], v = axes[(i + 2) % 3]
                let p = center + axes[i], q = center - axes[i]
                quad(p-u-v, p+u-v, p+u+v, p-u+v, paint)
                quad(q-u-v, q-u+v, q+u+v, q+u-v, paint)
            }
        }

        /// Shaft, tapered cap or striped canopy, along any axis.
        mutating func rod(_ a: V, _ b: V, _ radius: Float, _ paint: Paint,
                          tip: Float? = nil, sides: Int = 8, stripe: Paint? = nil) {
            let w = simd_normalize(b - a)
            let guide = abs(w.y) > 0.9 ? V(0, 0, 1) : V(0, 1, 0)
            let u = simd_normalize(simd_cross(w, guide)), v = simd_cross(w, u)
            let r = tip ?? radius
            var last = u
            for i in 1...sides {
                let angle = Float(i) * 2 * .pi / Float(sides)
                let next = u * cos(angle) + v * sin(angle)
                let tint = i.isMultiple(of: 2) ? (stripe ?? paint) : paint
                quad(a + last * radius, a + next * radius, b + next * r, b + last * r, tint)
                tri(a, a + next * radius, a + last * radius, paint)
                tri(b, b + last * r, b + next * r, paint)
                last = next
            }
        }

        mutating func disc(_ y: Float, _ height: Float, _ radius: Float, _ paint: Paint,
                           tip: Float? = nil, stripe: Paint? = nil) {
            rod([0,y,0], [0,y+height,0], radius, paint, tip: tip, sides: 16, stripe: stripe)
        }

        mutating func star(_ center: V, _ radius: Float) {
            func point(_ i: Int) -> V {
                let angle = .pi * Float(i) / 5
                return center + V(sin(angle), cos(angle), 0) * (i.isMultiple(of: 2) ? radius : radius * 0.48)
            }
            for i in 0..<10 {
                let a = point(i), b = point(i + 1)
                tri(center + V(0,0,0.016), b, a, i.isMultiple(of: 2) ? .lamp : .honey)
                tri(center - V(0,0,0.016), a, b, i.isMultiple(of: 2) ? .honey : .lamp)
            }
        }
    }

    var geometry: Part {
        var base = Part()
        let sea: [Paint] = [.coral, .turquoise, .honey, .pink]
        switch self {
        case .wheel:
            base.box([0,0.026,0], [0.66,0.052,0.35], .ink)
            base.box([0,0.061,0], [0.62,0.018,0.32], .turquoise)
            for z: Float in [-0.15,0.15] {
                for x: Float in [-0.26,0.26] {
                    base.rod([x,0.07,z], [0,0.71,z], 0.026, .coral)
                    base.rod([x,0.07,z], [x,0.12,z], 0.046, .honey)
                }
                base.star([0,0.71,z * 1.45], 0.106)
            }
            base.rod([0,0.71,-0.20], [0,0.71,0.20], 0.068, .ink)
            let speed: Float = 0.34
            var rotor = Part(pivot: [0,0.71,0], spin: speed, axis: [0,0,1])
            for i in 0..<8 {
                let a = Float(i) * .pi / 4
                let p = V(cos(a), sin(a), 0) * 0.46
                let q = V(cos(a + .pi/4), sin(a + .pi/4), 0) * 0.46
                rotor.rod(.zero, p, 0.014, .shell, sides: 6)
                rotor.rod(p, q, 0.021, .turquoise, sides: 6)
                // Equal, opposite local rotation keeps every cabin level.
                var cab = Part(pivot: p, spin: -speed, axis: [0,0,1])
                cab.box([0,-0.066,0], [0.133,0.080,0.11], .glass)
                cab.box([0,-0.116,0], [0.161,0.053,0.14], sea[i % 4])
                cab.disc(-0.036, 0.036, 0.105, sea[i % 4], tip: 0.064)
                cab.disc(-0.044, 0.009, 0.106, .shell)
                rotor.children.append(cab)
            }
            base.children.append(rotor)
        case .carousel:
            base.disc(0, 0.05, 0.34, .ink)
            base.disc(0.05, 0.018, 0.34, .honey)
            var ride = Part(spin: 0.68)
            ride.disc(0.068, 0.035, 0.32, .turquoise)
            ride.disc(0.103, 0.32, 0.066, .coral, stripe: .shell)
            for i in 0..<6 {
                let a = Float(i) * .pi / 3
                let p = V(cos(a),0,sin(a)) * 0.227
                ride.rod(p + V(0,0.103,0), p + V(0,0.43,0), 0.011, .honey)
                ride.rod(p + V(0,0.145,0), p + V(0,0.216,0), 0.045, sea[i % 4], tip: 0.076)
                ride.rod(p + V(0,0.216,0), p + V(0,0.23,0), 0.078, .shell)
            }
            ride.disc(0.413, 0.044, 0.345, .turquoise, stripe: .honey)
            ride.disc(0.457, 0.15, 0.345, .coral, tip: 0.035, stripe: .shell)
            ride.disc(0.607, 0.047, 0.036, .honey, tip: 0.01)
            base.children.append(ride)
        case .tower:
            base.disc(0, 0.052, 0.23, .ink)
            base.disc(0.052, 0.025, 0.21, .honey)
            base.box([0,0.59,0], [0.11,1.05,0.11], .turquoise)
            for i in 1...10 {
                base.box([0,Float(i)*0.098,0], [0.118,0.024,0.118], .shell)
            }
            base.disc(1.07, 0.076, 0.145, .coral, tip: 0.10)
            base.star([0,1.213,0], 0.105)
            var pod = Part(pivot: [0,0.55,0], lift: 0.36, rate: 1.35)
            pod.disc(-0.057, 0.072, 0.173, .coral, stripe: .honey)
            pod.disc(0.015, 0.065, 0.145, .glass, stripe: .ink)
            pod.disc(0.080, 0.014, 0.166, .shell)
            base.children.append(pod)
        case .balloon:
            var balloon = Part(pivot: [0,0.69,0], spin: 0.14, lift: 0.07, rate: 0.74)
            balloon.disc(0, 0.09, 0.063, .honey, tip: 0.082)
            balloon.disc(0.09, 0.012, 0.085, .ink)
            for x: Float in [-0.054,0.054] {
                for z: Float in [-0.054,0.054] {
                    balloon.rod([x,0.10,z], [x,0.23,z], 0.006, .ink, sides: 5)
                }
            }
            balloon.disc(0.22, 0.20, 0.088, .coral, tip: 0.242, stripe: .shell)
            balloon.disc(0.42, 0.13, 0.242, .turquoise, tip: 0.257, stripe: .honey)
            balloon.disc(0.55, 0.10, 0.257, .coral, tip: 0.216, stripe: .shell)
            balloon.disc(0.65, 0.11, 0.216, .coral, tip: 0.084, stripe: .shell)
            balloon.disc(0.76, 0.014, 0.084, .ink)
            base.children.append(balloon)
        case .gate:
            for x: Float in [-0.29,0.29] {
                base.box([x,0.27,0], [0.065,0.54,0.08], .turquoise)
                base.box([x,0.047,0], [0.1,0.094,0.115], .ink)
                base.rod([x,0.52,0], [x,0.625,0], 0.045, .honey, tip: 0.012)
            }
            base.box([0,0.485,0], [0.67,0.093,0.097], .coral)
            for i in -3...3 where i != 0 {
                let x = Float(i) * 0.084
                base.rod([x,0.485,-0.054], [x,0.485,0.054], 0.021, .lamp)
            }
            base.disc(0.422, 0.011, 0.041, .ink)
            for z: Float in [-0.061,0.061] { base.star([0,0.528,z], 0.116) }
        case .tickets, .treats:
            let main: Paint = self == .tickets ? .coral : .turquoise
            base.box([0,0.022,0], [0.43,0.044,0.35], .ink)
            base.box([0,0.12,0], [0.4,0.16,0.32], main)
            base.box([0,0.25,0], [0.35,0.14,0.26], .glass)
            for z: Float in [-0.14,0.14] {
                base.box([0,0.195,z], [0.44,0.024,0.14], .honey)
                for x: Float in [-0.186,0,0.186] {
                    base.box([x,0.255,z], [0.025,0.13,0.03], .shell)
                }
            }
            for i in -3...3 {
                base.box([Float(i)*0.073,0.346,0], [0.073,0.065,0.44], i.isMultiple(of: 2) ? .shell : main)
            }
            base.box([0,0.391,0], [0.52,0.026,0.45], .ink)
            if self == .tickets {
                base.box([0,0.475,0], [0.25,0.15,0.054], .honey)
                for z: Float in [-0.034,0.034] { base.star([0,0.48,z], 0.068) }
            } else {
                base.disc(0.404, 0.138, 0.033, .honey, tip: 0.093)
                base.disc(0.542, 0.046, 0.099, .pink, tip: 0.088)
                base.disc(0.588, 0.045, 0.088, .pink, tip: 0.037)
                base.disc(0.633, 0.016, 0.035, .coral, tip: 0.017)
            }
        case .lamps:
            base.disc(0, 0.068, 0.055, .ink, tip: 0.039)
            base.disc(0.068, 0.34, 0.017, .turquoise)
            base.box([0,0.395,0], [0.245,0.025,0.032], .ink)
            for x: Float in [-0.105,0.105] {
                base.rod([x,0.30,0], [x,0.375,0], 0.034, .lamp, tip: 0.046)
                base.rod([x,0.375,0], [x,0.399,0], 0.054, .coral, tip: 0.024)
            }
        case .fence:
            for x: Float in [-0.15,0.15] {
                base.box([x,0.092,0], [0.044,0.184,0.045], .ink)
                base.rod([x,0.184,0], [x,0.21,0], 0.032, .honey, tip: 0.014)
            }
            for y: Float in [0.057,0.14] {
                base.box([0,y,0], [0.35,0.028,0.021], .turquoise)
            }
        case .pennants:
            for x: Float in [-0.325,0.325] {
                base.rod([x,0,0], [x,0.44,0], 0.017, .ink)
                base.rod([x,0,0], [x,0.04,0], 0.043, .turquoise)
                base.rod([x,0.44,0], [x,0.476,0], 0.026, .honey, tip: 0.009)
            }
            func point(_ i: Int) -> V {
                let x = Float(i) * 0.108
                return [x, 0.37 + 0.63 * x * x, 0]
            }
            for i in -3..<3 {
                let p = point(i), q = point(i+1)
                base.rod(p, q, 0.006, .shell, sides: 5)
                let tip = (p+q) / 2 - V(0,0.124,0)
                base.tri(p, tip, q, sea[(i + 3) % sea.count])
                base.tri(q, tip, p, sea[(i + 3) % sea.count])
            }
        case .topiary:
            base.disc(0, 0.104, 0.086, .coral, tip: 0.128)
            base.disc(0.104, 0.023, 0.135, .shell)
            base.disc(0.127, 0.16, 0.022, .ink)
            base.disc(0.26, 0.074, 0.084, .turquoise, tip: 0.16)
            base.disc(0.334, 0.103, 0.16, .turquoise, tip: 0.151)
            base.disc(0.437, 0.095, 0.151, .turquoise, tip: 0.056)
            for i in 0..<5 {
                let a = Float(i) * (2 * .pi / 5)
                let p = V(cos(a), 0, sin(a)) * 0.15
                let y: Float = i.isMultiple(of: 2) ? 0.391 : 0.34
                base.rod(p + V(0,y,0), p + V(0,y+0.031,0), 0.021, .honey, tip: 0.014)
            }
        case .deck:
            base.box([0,0.004,0], [0.35,0.008,0.35], .ink)
            for i in -2...2 {
                base.box([0,0.011,Float(i)*0.07], [0.348,0.006,0.066], i.isMultiple(of: 2) ? .shell : .honey)
            }
        }
        return base
    }
}
