import simd

/// Cosmetic bridgework in solved metres. Every accepted pier runs all the way
/// to the play mat. A crossing is a keep-out volume, never a place to plant.
nonisolated struct TrackPiers {
    typealias V = SIMD3<Float>
    static let ground: Float = -0.04
    static let margin: Float = 0.025

    struct Box {
        let owner: Int
        var low: V
        var high: V

        init(_ owner: Int, _ points: [V]) {
            self.owner = owner
            low = points[0]
            high = points[0]
            for p in points.dropFirst() {
                low = simd_min(low, p)
                high = simd_max(high, p)
            }
        }

        func overlaps(_ rhs: Box, margin: Float) -> Bool {
            let delta = simd_min(high, rhs.high) - simd_max(low, rhs.low)
            return min(delta.x, delta.y, delta.z) >= -margin
        }

        var cells: [SIMD2<Int>] {
            let d = TrackPiers.margin
            var result = [SIMD2<Int>]()
            for x in Int(floor(low.x-d))...Int(floor(high.x+d)) {
                for z in Int(floor(low.z-d))...Int(floor(high.z+d)) {
                    result.append([x,z])
                }
            }
            return result
        }
    }

    struct Pier {
        let part: Midway.Part
        let contact: [V]
        let bounds: Box
    }
    private(set) var legs: [Int: [Pier]] = [:]
    private(set) var trusses: Set<Int> = []

    /// Hash into metre tiles once rather than rescanning up to 2,048 track
    /// pieces for every placement attempt. Include all roads, even ghosts.
    private struct Clearance {
        var bins: [SIMD2<Int>: [Box]] = [:]
        mutating func add(_ box: Box) {
            for key in box.cells { bins[key, default: []].append(box) }
        }
        func clear(_ box: Box, margin: Float = TrackPiers.margin) -> Bool {
            for key in box.cells {
                if bins[key]?.contains(where: { $0.owner != box.owner && box.overlaps($0, margin: margin) }) == true {
                    return false
                }
            }
            return true
        }
    }

    init(_ pieces: [PlacedPiece], dressed: Bool = false) {
        guard pieces.contains(where: { max($0.entryLevel, $0.entryLevel + $0.definition.elevationDelta) > 0 }) else { return }
        var grid = Clearance()
        for p in pieces {
            let start = p.entryPosition
            func world(_ v: V) -> V { start + rotated(v, by: p.entryYaw) }
            guard let skin = RoadSkin(p.definition) else {
                // Archived narrow corkscrew has no swept contact face. Protect
                // the entire imported ring, not its short logical footprint.
                grid.add(Box(p.index, [start - V(0.65,0.1,0.65), start + V(0.65,1.1,0.65)]))
                continue
            }
            // An envelope per span, not per tile. Project the full channel
            // and its headroom along the local UP, including inverted loops.
            var last: [V]?
            for f in skin.stations {
                let corners = [SIMD2<Float>(-0.2,-0.01), [0.2,-0.01], [-0.2,0.25], [0.2,0.25]]
                    .map { world(f.point($0)) }
                if let last { grid.add(Box(p.index, last + corners)) }
                last = corners
            }
            if p.definition.overlayModelName != nil {
                let center = p.overlayPosition
                grid.add(Box(p.index, [center - V(0.46,0,0.46), center + V(0.46,0.75,0.46)]))
            }
        }
        for p in pieces where max(p.entryLevel, p.entryLevel + p.definition.elevationDelta) > 0 {
            guard let skin = RoadSkin(p.definition) else { continue }
            if dressed, p.definition.type == .straight, p.entryLevel >= 3 {
                // The ornamental bridge skirt hangs lower than the road.
                let ends = [V(-0.2,-0.263,0), V(0.2,-0.01,0.8)]
                let skirt = Box(p.index, ends.map { p.entryPosition + rotated($0, by:p.entryYaw) })
                // Permit touching the next span at a connector. Rounding
                // noise at large world-space coordinates is not intrusion.
                if grid.clear(skirt, margin: -0.00005) { trusses.insert(p.index) }
            }

            // Prefer the middle. For a centered crossing, straddle both
            // shoulders. A loop rests on its two flat adapters, never on
            // its overhead ring. No safe spot? Span it on adjacent piers.
            let spans = skin.stations.count - 1
            func offer(_ span: Int, _ t: Float) -> Bool {
                guard let pier = Self.fit(p, skin.stations[span], skin.stations[span+1], t: t),
                      grid.clear(pier.bounds) else { return false }
                legs[p.index, default: []].append(pier)
                grid.add(pier.bounds)
                return true
            }
            if WideLoop.isWide(p.definition.modelName) {
                let adapters = [WideLoop.steps/2, WideLoop.steps*3/4, WideLoop.steps/4]
                for i in adapters { if offer(i, 0.5) { break } }
                for i in adapters { if offer(spans-1-i, 0.5) { break } }
            } else if spans == 1 {
                if !offer(0, 0.5) {
                    _ = offer(0, 0.125)
                    _ = offer(0, 0.875)
                }
            } else {
                for i in [spans/2, spans*3/4, spans/4, spans-2, 1] {
                    if offer(i, 0.5) { break }
                }
            }
        }
    }

    /// Sample a small patch INSIDE one real underside span. Its two
    /// triangles are planar on straights, hills, arches and banked flats.
    /// Reject an inverted or twisting span instead of bridging its crease.
    static func fit(_ p: PlacedPiece, _ a: WideLoop.Frame, _ b: WideLoop.Frame, t: Float) -> Pier? {
        let width: Float = 0.134
        guard min(a.up.y, b.up.y) > 0.80 else { return nil }
        let length = simd_distance(a.center,b.center)
        guard length > 0.001 else { return nil }
        let step = min(0.43, 0.045/length)
        guard t >= step, t <= 1-step else { return nil }
        func contact(_ x: Float, _ t: Float) -> V {
            let uv = SIMD2<Float>(x, WideLoop.section[0].y)
            let local = a.point(uv) * (1-t) + b.point(uv) * t
            return p.entryPosition + rotated(local, by:p.entryYaw)
        }
        let top = [contact(-width,t-step), contact(width,t-step),
                   contact(width,t+step), contact(-width,t+step)]
        let normal = simd_normalize(simd_cross(top[3]-top[0],top[1]-top[0]))
        guard normal.y > 0.8, abs(simd_dot(top[2]-top[0], normal)) < 0.000002 else { return nil }
        let center = (top[0] + top[1] + top[2] + top[3]) / 4
        let pivot = V(center.x, ground, center.z)
        let low = top.map(\.y).min()! - ground
        guard low > 0.116 else { return nil }
        let cross = simd_normalize((top[1]-top[0]) * V(1,0,1))
        let along = V(-cross.z, 0, cross.x)
        func band(_ y: Float, _ x: Float, _ z: Float) -> [V] {
            let c = V(0,y,0), u = x * cross, v = z * along
            return [c-u-v, c+u-v, c+u+v, c-u+v]
        }
        // One continuous tapered mould per pier. Open at the saddle: the
        // road's own underside is the lid, so no coplanar fighting faces.
        var part = Midway.Part()
        part.pivot = pivot
        var ring = band(0, 0.095, 0.058)
        var bounds = Box(p.index, top + ring.map { $0 + pivot })
        part.quad(ring[0],ring[1],ring[2],ring[3],.ink)
        func loft(_ next: [V], _ paint: Midway.Paint) {
            for i in 0..<4 {
                bounds.low = simd_min(bounds.low, next[i] + pivot)
                bounds.high = simd_max(bounds.high, next[i] + pivot)
                let j = (i+1)%4
                part.quad(ring[i],next[i],next[j],ring[j],paint)
            }
            ring = next
        }
        let flare = min(0.128, low * 0.34)
        loft(band(0.030, 0.095, 0.058), .ink)
        loft(band(0.046, 0.070, 0.047), .turquoise)
        loft(band(0.056, 0.068, 0.045), .honey)
        loft(band(low-flare, 0.045, 0.035), .ink)
        loft(band(low-0.030, 0.115, 0.043), .turquoise)
        loft(top.map { $0 - pivot }, .ink)
        return Pier(part:part,contact:top,bounds:bounds)
    }
}
