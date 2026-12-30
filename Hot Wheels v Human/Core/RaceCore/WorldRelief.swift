import CoreGraphics
import Foundation
import RealityKit
import simd

/// A continuous, sculpted play mat. Geometry and paint use metres in the same
/// world frame; a forked save or a repaint never rolls new scenery.
nonisolated struct WorldRelief: Sendable {
    private typealias Point = SIMD2<Float>
    private struct Landform {
        var center: Point
        var radii: Point
        var rise: Float
        var phase: Float
    }

    private struct Palette {
        let base, slope, cap, shore, shallows, deep: Int
        init(_ b: Int, _ s: Int, _ c: Int, _ beach: Int, _ edge: Int, _ water: Int) {
            (base, slope, cap, shore, shallows, deep) = (b, s, c, beach, edge, water)
        }
    }

    private var palette: Palette {
        switch theme {
        case "candy" where dressed, "snacks" where dressed: .init(0x87BC9D, 0xAED49D, 0xD5DD9B, 0xFFE2AF, 0x64DBD4, 0x4076A3)
        case "city" where dressed, "town" where dressed, "speedway" where dressed, "construction" where dressed:
            .init(0x6D895F, 0x9BA779, 0xB6BF83, 0xDECCA0, 0x6DC0C3, 0x327990)
        case "sunset" where dressed: .init(0xAD754F, 0xD69D64, 0xF5C779, 0xFFDB93, 0x6DAFB9, 0x3F749A)
        case "spooky" where dressed: .init(0x424E50, 0x677B62, 0x769371, 0xB8B69B, 0x76B6B5, 0x395E76)
        case "winter": .init(0x8DAFCD, 0xACCDE5, 0xD2E2E8, 0xDBEAF1, 0x6DC5D9, 0x4489C1)
        case "pirate": .init(0xD9A954, 0xF4CC75, 0xAED16C, 0xFFE8AD, 0x51D5C8, 0x167FAD)
        case "camp": .init(0x397C60, 0x549855, 0x8ABB69, 0xD8BF77, 0x65CABB, 0x287F9F)
        case "canyon": .init(0x903C2F, 0xCA5E36, 0xEB9451, 0xF4BD66, 0x48B6B0, 0x206D89)
        default:
            dressed ? .init(0x538B66, 0x79AA69, 0xB2C57B, 0xE4CA88, 0x67BEBF, 0x287FA4)
                : .init(0x903C2F, 0xCA5E36, 0xEB9451, 0xF4BD66, 0x48B6B0, 0x206D89)
        }
    }

    let dressed: Bool
    private let theme: String
    private let bounds: FootprintRect
    private let center, half: Point
    private let route: LaneSplines
    let clearance: TerrainClearance
    private let beds: [FootprintRect]
    private let props: [SceneryItem]
    private let ridges: [Landform]
    private let origin, extent: Point
    private var terraces: Bool { theme == "canyon" }
    private var lagoon: Bool { theme == "pirate" }

    static func applies(to layout: TrackLayout, theme: String?, dressed: Bool = false) -> Bool {
        if dressed, theme != "space" { return !layout.pieces.isEmpty }
        return layout.trackFinish == WorldCourses.finish
            && ["space", "winter", "pirate", "camp", "canyon"].contains(theme ?? "")
    }

    init?(theme: String, bounds: FootprintRect, layout: TrackLayout,
          props: [SceneryItem], dressed: Bool = false) {
        guard Self.applies(to: layout, theme: theme, dressed: dressed) else { return nil }
        self.theme = theme
        self.dressed = dressed && theme != "space"
        self.bounds = bounds
        self.props = props
        route = layout.lanes
        clearance = TerrainClearance(layout: layout)
        beds = layout.pieces.map(\.worldFootprint)
        let mid = Point(bounds.minX + bounds.maxX, bounds.minZ + bounds.maxZ) / 2
        let h = simd_max(Point(bounds.maxX - bounds.minX, bounds.maxZ - bounds.minZ) / 2, Point(repeating: 1.5))
        center = mid
        half = h
        origin = mid - h - 9
        extent = h * 2 + 18

        // Unequal shoulders: big headlands beyond the far bends, two low
        // cutaways on the camera side, and a knoll in the negative space.
        func ridge(_ x: Float, _ z: Float, _ rx: Float, _ rz: Float, _ y: Float, _ phase: Float) -> Landform {
            Landform(center: mid + [x, z], radii: [rx, rz], rise: y, phase: phase)
        }
        ridges = [
            ridge(-h.x - 1.3, h.y + 0.3, 3.8, 2.6, 1.65, 1.5),
            ridge(-h.x - 0.15, h.y + 2, 2.8, 2.7, 2.25, 3.1),
            ridge(0.95, h.y + 1.55, 2.6, 2.2, 1.12, 2.4),
            ridge(h.x + 1.85, h.y - 0.5, 3.1, 3.6, 1.4, 4.2),
            ridge(-h.x - 1.3, -0.45, 2.8, 2.6, 0.84, 1.1),
            ridge(-h.x + 1.3, -h.y - 0.75, 2.5, 1.9, 0.38, 1.6),
            ridge(h.x - 0.1, -h.y - 1.6, 3.0, 2.1, 0.36, 3.8),
            ridge(0.15, -0.12, h.x * 0.66, h.y * 0.72, 0.4, 1.9),
        ]
    }

    // A river runs through the infield. A ship or canoe is the anchor of
    // the channel rather than a decoration stranded beside a random stream.
    private var channel: Point {
        if dressed {
            // Reserve the longer open shoreline and leave the manufactured
            // route intact. This also works for tracks that extend off-centre.
            let east = 45 - bounds.maxX, west = bounds.minX + 45
            let x = east >= west ? bounds.maxX + 2.5 : bounds.minX - 2.5
            return Point(simd_clamp(x, -41, 41), center.y)
        }
        if let item = props.first(where: { $0.model.hasPrefix("pirate-ship") || $0.model == "camp-canoe" }) {
            return Point(item.x, item.z)
        }
        // Mesa Plunge runs high over the creek west of the approach.
        if terraces { return center + Point(-half.x * 0.53, 0.5) }
        return center + Point(half.x * 0.31, 0)
    }

    private func riverX(_ z: Float, _ anchor: Point) -> Float {
        let u = z - anchor.y
        return anchor.x + sin(u * 0.83) * 0.84 + u * (theme == "winter" ? -0.34 : 0.26)
    }

    private var lake: Landform {
        let z = simd_clamp(center.y + half.y * 0.34, -40, 40)
        let anchor = channel
        let x = simd_clamp(riverX(z, anchor) + (anchor.x >= center.x ? 0.85 : -0.85), -41, 41)
        return Landform(center: [x, z],
                        radii: [min(3.2, max(1.55, half.x * 0.31)),
                                min(4.6, max(2.1, half.y * 0.34))],
                        rise: 0, phase: 0.8)
    }

    private func naturalDepth(_ p: Point, anchor: Point, basin: Landform) -> Float {
        let cross = abs(p.x - riverX(p.y, anchor))
        let bend = simd_length((p - basin.center) / basin.radii)
        let valley = 0.28 * (1 - simd_smoothstep(0.65, 3.1, cross))
        let riverbed = 0.21 * (1 - simd_smoothstep(0.24, 0.69, cross))
        let lakebed = 0.62 * (1 - simd_smoothstep(0.65, 1.10, bend))
        return max(valley + riverbed, lakebed)
    }

    private static func contour(_ theta: Float, _ phase: Float) -> Float {
        1 + 0.08 * sin(theta * 3 + phase) + 0.06 * cos(theta * 5 - phase)
    }

    /// The scatter ring lies outside the play area. Use exactly the same
    /// shore contour as the artwork so galleons stay off dry ground and
    /// palms don't take root in open water. Skip the surf band.
    func allowsProp(_ name: String, at x: Float, _ z: Float) -> Bool {
        let p = Point(x, z)
        if lagoon {
            let coastal: Float =
                ridges.dropLast().map { hill in
                    let delta = (p - hill.center) / hill.radii
                    return simd_length(delta) / Self.contour(atan2(delta.y, delta.x), hill.phase)
                }.min() ?? 2
            if name.hasPrefix("pirate-ship") {
                return coastal > 1.25 && simd_length((p - center) / half) > 1.36
            }
            return coastal < 0.86 && abs(x - riverX(z, channel)) > 1.25
        }
        if theme == "camp" || terraces {
            return abs(x - riverX(z, channel)) > 0.78
        }
        return true
    }

    struct Surface: Sendable {
        var points: [SIMD3<Float>] = []
        var uv: [SIMD2<Float>] = []
        var triangles: [UInt32] = []
        var ink: CGImage?
        var gridWidth = 0
        // Base capped grid remains the exact floor interpolation. Roof
        // faces are separately indexed; never passed to wreck collision.
        var roofTriangleStart: Int? = nil

        mutating func addRoof(_ roof: TerrainClearance.Roof) {
            guard !roof.triangles.isEmpty else { return }
            let start=UInt32(points.count)
            roofTriangleStart=triangles.count
            points += roof.points
            uv += roof.uv
            triangles += roof.triangles.map { $0+start }
        }

        /// Match the diagonal of the render mesh under each ambient prop.
        func height(_ x: Float, _ z: Float) -> Float {
            let n = gridWidth
            guard n >= 2 else { return 0 }
            // Non-uniform axes are sorted. Find the same left cell as the
            // original linear walk, efficiently for terrain-clearance QA
            // and repeated sampling of dense world relief.
            func cell(_ value: Float, _ coordinate: (Int) -> Float) -> Int {
                var low = 1, high = n - 1
                while low < high {
                    let mid = (low + high) / 2
                    if coordinate(mid) < value { low = mid + 1 } else { high = mid }
                }
                return min(n - 2, max(0, low - 1))
            }
            let i = cell(x) { points[$0].x }
            let j = cell(z) { points[$0 * n].z }
            let a = points[j * n + i]
            let b = points[j * n + i + 1]
            let c = points[(j + 1) * n + i]
            let d = points[(j + 1) * n + i + 1]
            let u = simd_clamp((x - a.x) / (b.x - a.x), 0, 1)
            let v = simd_clamp((z - a.z) / (c.z - a.z), 0, 1)
            if u + v < 1 { return a.y + (b.y - a.y) * u + (c.y - a.y) * v }
            return d.y + (c.y - d.y) * (1 - u) + (b.y - d.y) * (1 - v)
        }
    }

    /// Dense close to the course, sparse outside. One mesh, one material,
    /// no additional collision shapes or per-frame animation systems.
    func bake(flat: FootprintRect, mounds: [ArenaEnvironment.TunnelMound],
              openings: [FootprintRect] = [], presentation: GroundPresentation = .playing) -> Surface {
        let n = 164
        let guardSteps = 15
        let limit = ArenaEnvironment.groundSize / 2
        let xs = TerrainClearance.axisSamples(low: bounds.minX-6, high: bounds.maxX+6,
                                            limit: limit, segments: n, guardSteps: guardSteps)
        let zs = TerrainClearance.axisSamples(low: bounds.minZ-6, high: bounds.maxZ+6,
                                            limit: limit, segments: n, guardSteps: guardSteps)
        let ceilings = clearance.ceilings(xs: xs, zs: zs)
        let step = Point(xs[guardSteps + 1] - xs[guardSteps], zs[guardSteps + 1] - zs[guardSteps])
        var field = Surface(gridWidth: n + 1)
        let count = (n + 1) * (n + 1)
        var mask = [Float](repeating: 1, count: count)
        var rawHeights = [Float]()
        rawHeights.reserveCapacity(count)
        // Stamp only the relevant grid cells. Flatten an extra cell around
        // every port so a sloping triangle can't intrude between samples.
        func protect(_ rect: FootprintRect, pad: Float) {
            let dx = step.x + pad
            let dz = step.y + pad
            let cols = xs.indices.filter { xs[$0] >= rect.minX - dx - 0.67 && xs[$0] <= rect.maxX + dx + 0.67 }
            for j in zs.indices {
                let z = max(0, max(rect.minZ - zs[j], zs[j] - rect.maxZ) - dz)
                if z >= 0.67 { continue }
                for i in cols {
                    let x = max(0, max(rect.minX - xs[i], xs[i] - rect.maxX) - dx)
                    let id = j * (n + 1) + i
                    mask[id] = min(mask[id], simd_smoothstep(0, 0.67, sqrt(x * x + z * z)))
                }
            }
        }
        for bed in beds { protect(bed, pad: 0.14) }
        for opening in openings { protect(opening, pad: 0.40) }
        for p in props {
            let pad: Float = dressed ? min(1.8, p.visualScale * 0.52) : 0.62
            protect(FootprintRect(minX: p.x, minZ: p.z, maxX: p.x, maxZ: p.z), pad: pad)
            if dressed, p.x.isFinite, p.z.isFinite {
                // The outer grid cells are bigger than the close-up cells.
                // Keep every vertex that interpolates this prop's contact
                // point level, instead of assuming a uniform grid step.
                let col = max(1, xs.firstIndex { $0 >= p.x } ?? n)
                let row = max(1, zs.firstIndex { $0 >= p.z } ?? n)
                for j in (row - 1)...row {
                    for i in (col - 1)...col { mask[j * (n + 1) + i] = 0 }
                }
            }
        }
        let stepped = terraces
        let island = lagoon
        let channelOrigin = channel
        let basin = lake
        let profile: Float =
            switch theme {
            case "canyon", "winter": 1.15
            case "pirate": 0.47
            case "camp": 0.82
            default: 0.68
            }
        let trainRadius = half + 5.2
        // At sea the horizon is level. Keep tunnel cover, but do not
        // bend the open ocean up the old mountain rim.
        let yBase = island ? FootprintRect(minX: -limit, minZ: -limit, maxX: limit, maxZ: limit) : flat
        field.points.reserveCapacity(count)
        field.uv.reserveCapacity(count)
        field.triangles.reserveCapacity(n * n * 6)
        for (j, z) in zs.enumerated() {
            let waterX = riverX(z, channelOrigin)
            for (i, x) in xs.enumerated() {
                let p = Point(x, z)
                let id = j * (n + 1) + i
                var y = ArenaEnvironment.terrainHeight(x: x, z: z, flat: yBase, mounds: mounds)
                if dressed, mask[id] < 1 {
                    // Level the actual terrain beneath oversized props, even
                    // just beyond the usual flat rectangle. Keep tunnel roof
                    // height independent of the decorative relief.
                    let ground = ArenaEnvironment.terrainHeight(x: x, z: z, flat: yBase)
                    y -= ground * (1 - mask[id])
                }
                let q = simd_abs(p - center) - half
                let gap = max(q.x, q.y)
                if gap < 6 && mask[id] > 0 {
                    var rise: Float = 0
                    for hill in ridges {
                        let d = (p - hill.center) / hill.radii
                        if simd_length_squared(d) > 1.34 { continue }
                        let f = simd_length(d) / Self.contour(atan2(d.y, d.x), hill.phase)
                        var h = 1 - simd_smoothstep(0.05, 1, f)
                        if stepped {
                            h = [Float(0.94), 0.71, 0.49, 0.27].reduce(0) {
                                $0 + 0.25 * (1 - simd_smoothstep($1 - 0.08, $1, f))
                            }
                        }
                        rise = max(rise, h * hill.rise)
                    }
                    let bed = simd_smoothstep(island ? 0.7 : 0.28, island ? 1.35 : 0.88, abs(x - waterX))
                    let rail =
                        theme == "winter"
                        ? simd_smoothstep(0.07, 0.16, abs(simd_length((p - center) / trainRadius) - 1)) : 1
                    let blend = mask[id] * (1 - simd_smoothstep(4.5, 6, gap))
                    y += rise * profile * (dressed ? 1.2 : 1) * bed * rail * blend
                    if dressed { y -= naturalDepth(p, anchor: channelOrigin, basin: basin) * blend }
                }
                // The old mask only softened newly added ridges; base terrain
                // and tunnel hills still crossed buried/banked road floors.
                // Clamp after EVERY contribution, using actual cell corners.
                rawHeights.append(y)
                y = min(y, ceilings[id] - ArenaEnvironment.terrainWorldOffset)
                field.points.append([x, y, z])
                let v = simd_clamp((p - origin) / extent, Point(repeating: 0.001), Point(repeating: 0.999))
                field.uv.append(v)
                if i < n && j < n {
                    let a = UInt32(id)
                    let b = a + 1
                    let c = a + UInt32(n + 1)
                    let d = c + 1
                    field.triangles += [a, c, b, b, c, d]
                }
            }
        }
        TunnelPlan.carve(openings, positions: &field.points, uvs: &field.uv, indices: &field.triangles)
        field.addRoof(clearance.tunnelRoof(xs: xs, zs: zs, raw: rawHeights,
            floor: field.points, uv: field.uv, openings: openings,
            offset: ArenaEnvironment.terrainWorldOffset))
        field.ink = paint(presentation: presentation)
        return field
    }

    /// Paint in world coordinates. Distances and the shoreline don't change
    /// with editor zoom, viewport size, local road paint or texture tiling.
    private func paint(presentation: GroundPresentation) -> CGImage? {
        let side = 1536
        guard
            let ctx = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        ctx.scaleBy(x: CGFloat(side) / CGFloat(extent.x), y: CGFloat(side) / CGFloat(extent.y))
        ctx.translateBy(x: -CGFloat(origin.x), y: -CGFloat(origin.y))
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        let ink = palette
        func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
            CGColor(
                red: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
        }
        func dot(_ p: Point) -> CGPoint { CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)) }
        func stroke(_ path: CGPath, _ width: Float, _ hex: Int, _ alpha: CGFloat = 1) {
            ctx.addPath(path)
            ctx.setStrokeColor(color(hex, alpha))
            ctx.setLineWidth(CGFloat(width))
            ctx.strokePath()
        }
        func contour(_ hill: Landform, _ size: Float) -> CGPath {
            let path = CGMutablePath()
            for j in 0..<76 {
                let angle = Float(j) * 2 * Float.pi / 76
                let reach = hill.radii * (size * Self.contour(angle, hill.phase))
                let location = dot(hill.center + reach * Point(cos(angle), sin(angle)))
                if j == 0 { path.move(to: location) } else { path.addLine(to: location) }
            }
            path.closeSubpath()
            return path
        }
        func fill(_ path: CGPath, _ hex: Int, _ alpha: CGFloat = 1) {
            ctx.addPath(path)
            ctx.setFillColor(color(hex, alpha))
            ctx.fillPath()
        }
        let isle = lagoon
        let frame = CGRect(
            x: CGFloat(origin.x), y: CGFloat(origin.y), width: CGFloat(extent.x), height: CGFloat(extent.y))
        ctx.setFillColor(color(isle ? ink.deep : ink.base))
        ctx.fill(frame)
        if isle {
            let cay = Landform(center: center, radii: half * 0.94, rise: 0, phase: 1.2)
            for (size, shade): (Float, Int) in [
                (1.23, ink.shallows), (1.12, 0x8DE3D1), (1.06, 0xF7F4D0), (1, ink.shore), (0.9, ink.slope),
                (0.66, ink.cap),
            ] {
                fill(contour(cay, size), shade)
            }
        }
        let stepped = terraces
        for (i, hill) in ridges.enumerated() {
            if isle && i == 7 { continue }
            let rim = contour(hill, 1)
            if isle {
                stroke(rim, 0.82, ink.shallows, 0.79)
                stroke(rim, 0.29, 0xA0E6DC)
                stroke(rim, 0.08, 0xFFFFEA)
            }
            fill(rim, isle ? ink.shore : ink.slope)
            if stepped {
                for (f, shade): (Float, Int) in [
                    (0.92, ink.base), (0.86, ink.slope), (0.69, ink.base), (0.61, ink.cap), (0.48, ink.slope),
                    (0.38, ink.cap), (0.25, ink.shore),
                ] {
                    fill(contour(hill, f), shade, 0.84)
                }
            } else {
                fill(contour(hill, 0.76), isle ? ink.slope : ink.cap, 0.73)
                fill(contour(hill, 0.49), ink.cap)
                stroke(contour(hill, 0.50), 0.034, 0xFFFFFF, 0.32)
                if theme == "winter" { fill(contour(hill, 0.34), 0xFFFFFF) }
            }
        }

        let stream = CGMutablePath()
        let anchor = channel
        for j in 0...180 {
            let z = origin.y + Float(j) * extent.y / 180
            let p = dot([riverX(z, anchor), z])
            if j == 0 { stream.move(to: p) } else { stream.addLine(to: p) }
        }
        if dressed {
            let basin = lake
            fill(contour(basin, 1.13), ink.shore)
            fill(contour(basin, 1.04), ink.shallows)
            fill(contour(basin, 0.87), ink.deep)
            stroke(contour(basin, 0.99), 0.045, 0xE7FFFF, 0.55)
            stroke(stream, 4.6, ink.slope, 0.30)
        }
        let width: Float = isle ? 1.75 : (theme == "winter" ? 1.23 : 0.83)
        stroke(stream, width + 0.65, ink.shore)
        stroke(stream, width + 0.35, 0xFFFADC, 0.70)
        stroke(stream, width + 0.26, ink.shallows)
        stroke(stream, width, ink.deep)
        ctx.setLineDash(phase: 0, lengths: [0.47, 0.15, 0.12, 0.58])
        stroke(stream, width + 0.1, ink.shallows, 0.37)
        ctx.setLineDash(phase: 0, lengths: [])

        // Reproducible surface details: ripple pairs, glints, chips of rock,
        // or meadow tufts. Not extra scene nodes.
        let basin = lake
        var seed: UInt32 = 31337
        func random() -> Float {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Float(seed >> 8) / Float(1 << 24)
        }
        for _ in 0..<1020 {
            let p = origin + extent * Point(random(), random())
            let length: Float = 0.05 + random() * 0.17
            let path = CGMutablePath()
            path.move(to: dot(p))
            let inLake = dressed && simd_length((p - basin.center) / basin.radii) < 0.91
            if isle || inLake || abs(p.x - riverX(p.y, anchor)) < 0.41 || stepped || theme == "winter" {
                path.addLine(to: dot(p + [length, 0]))
                if length > 0.16 {
                    path.move(to: dot(p + [0.1, 0.066]))
                    path.addLine(to: dot(p + [0.18, 0.066]))
                }
                stroke(path, 0.027, 0xFFFFFF, 0.47)
            } else {
                path.addLine(to: dot(p + [length * 0.34, length * 0.41]))
                path.addLine(to: dot(p + [length * 0.73, 0]))
                stroke(path, 0.026, ink.shore, 0.48)
            }
        }
        presentation.overlay(on: ctx, bounds: frame)
        // Beyond this close-up rectangle the UVs clamp to its outside
        // texels. Fade to a single colour so highlights and riverbanks
        // don't drag in vertical streaks all the way to the horizon.
        let shade = isle ? ink.deep : ink.base
        if let ramp = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [color(shade), color(shade, 0)] as CFArray,
                                  locations: [0, 1]) {
            for (a,b): (Point,Point) in [
                (origin, origin + [1.9,0]), (origin, origin + [0,1.9]),
                (origin + extent, origin + extent - [1.9,0]),
                (origin + extent, origin + extent - [0,1.9])
            ] {
                ctx.drawLinearGradient(ramp, start: dot(a), end: dot(b), options: [])
            }
        }
        let routePath = CGMutablePath()
        let skips = route.teleports
        for (i, v) in route.center.enumerated() {
            if i == 0 || skips.contains(i - 1) {
                routePath.move(to: dot([v.x, v.z]))
            } else {
                routePath.addLine(to: dot([v.x, v.z]))
            }
        }
        if isle {
            stroke(routePath, 1.72, ink.shallows, 0.65)
            stroke(routePath, 1.31, 0xE6F9E5, 0.9)
            stroke(routePath, 1.2, ink.shore)
            stroke(routePath, 0.94, ink.slope)
        } else {
            stroke(routePath, 0.99, ink.base, 0.37)
            stroke(routePath, 0.83, ink.slope, 0.65)
        }
        for p in props {
            let q = Point(p.x, p.z)
            if isle && !p.model.contains("ship") {
                let atoll = contour(Landform(center: q, radii: [0.65, 0.59], rise: 0, phase: p.x), 1)
                stroke(atoll, 0.14, ink.shore)
                fill(atoll, ink.slope)
            }
            ctx.setFillColor(color(0x2D3140, 0.16))
            ctx.fillEllipse(in: CGRect(x: CGFloat(p.x) - 0.22, y: CGFloat(p.z) - 0.14, width: 0.47, height: 0.33))
        }
        for (width, opacity): (Float, CGFloat) in [(0.68, 0.09), (0.55, 0.11), (0.48, 0.18)] {
            stroke(routePath, width, 0x25213C, opacity)
        }
        return ctx.makeImage()
    }

    @MainActor
    static func model(_ field: Surface) async throws -> ModelEntity {
        var desc = MeshDescriptor(name: "carved terrain")
        desc.positions = .init(field.points)
        desc.textureCoordinates = .init(field.uv)
        desc.primitives = .triangles(field.triangles)
        let mesh = try MeshResource.generate(from: [desc])
        var material = PhysicallyBasedMaterial()
        material.roughness = 1.0
        if let image = field.ink {
            material.baseColor = .init(
                texture: .init(try await TextureResource(image: image, options: .init(semantic: .color))))
        }
        return ModelEntity(mesh: mesh, materials: [material])
    }
}
