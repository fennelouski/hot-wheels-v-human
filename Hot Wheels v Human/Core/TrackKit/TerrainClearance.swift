import Foundation
import simd

/// The exact station geometry used by RoadSkin, shared with the terrain carver.
/// No separate approximate centerline for visual road clearance.
nonisolated enum RoadMouldFrames {
    typealias Frame = WideLoop.Frame
    static func stations(for def: TrackPieceDefinition) -> [Frame]? {
        if let path = WideLoop.stations(for: def.modelName) { return path }
        switch def.shape {
        case .line(let length, _):
            return [Frame(.zero, [0,0,1], [0,1,0]), Frame([0,0,length], [0,0,1], [0,1,0])]
        case .arc(let radius, let left):
            let sign: Float = left ? 1 : -1
            return (0...32).map { i in
                let a = Float(i) * .pi / 64
                return Frame([sign * radius * (1-cos(a)),0,radius * sin(a)],
                             [sign * sin(a),0,cos(a)], [0,1,0])
            }
        case .crest(let length, let height):
            return (0...32).map { i in
                let t = Float(i)/32, a = 2 * Float.pi * t
                let slope = height * Float.pi / length * sin(a)
                return Frame([0,height * 0.5 * (1-cos(a)),length * t], [0,slope,1], [0,1,-slope])
            }
        default: return nil // archived imported single-file loop
        }
    }

    /// The TRS composition of TrackSpawner's model and RoadRenderer's
    /// offset-cancelling holder, including imported pitch and scale.
    static func worldPoint(_ local: SIMD3<Float>, piece: PlacedPiece) -> SIMD3<Float> {
        let d = piece.definition
        let inModel = rotated(local - d.modelOffset, by: -d.modelYaw)
        let pitch = simd_quatf(angle: d.modelPitch, axis: [1,0,0])
        return piece.modelPosition + rotated(pitch.act(inModel * d.modelScale), by: piece.modelYaw)
    }
}

/// A world-space upper bound on the ground, carved from the road's exact
/// swept mould. A heightfield cell is a pair of linearly interpolated
/// triangles: lower all FOUR vertices of every intersected cell to the
/// span's minimum floor height minus clearance. Thus no cell diagonal or
/// edge can poke through between samples, at either terrain resolution.
/// Crossings take the lower deck; portals have no artificial connecting
/// segment. No roadway, physics tuning or camera pose is moved.
nonisolated struct TerrainClearance: Sendable {
    struct Span: Sendable {
        let bounds: FootprintRect
        let ceiling: Float
        let airTop: Float
        let covered: Bool
        /// Keep the roof sidewalls outside the wider lamp/arch envelope.
        var roofBounds: FootprintRect {
            FootprintRect(minX:bounds.minX-0.065,minZ:bounds.minZ-0.065,
                          maxX:bounds.maxX+0.065,maxZ:bounds.maxZ+0.065)
        }
    }
    let spans: [Span]

    init(layout: TrackLayout) {
        var result: [Span] = []
        func protect(_ points: [SIMD3<Float>], margin: Float, verticalMargin: Float, covered: Bool) {
            guard !points.isEmpty, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return }
            let low = points.reduce(points[0], simd_min)
            let high = points.reduce(points[0], simd_max)
            result.append(Span(
                bounds: FootprintRect(minX: low.x-margin, minZ: low.z-margin,
                                      maxX: high.x+margin, maxZ: high.z+margin),
                ceiling: low.y-verticalMargin,
                airTop: high.y + 0.28, covered: covered))
        }
        for piece in layout.pieces {
            if let frames = RoadMouldFrames.stations(for: piece.definition) {
                // Both station sections are the exact vertices that generate
                // the continuous road extrusion. The extremal box contains
                // every triangle in the span, including tilted/loop edges.
                let worldSections = frames.map { f in
                    WideLoop.section.map { RoadMouldFrames.worldPoint(f.point($0), piece: piece) }
                }
                for (a,b) in zip(worldSections, worldSections.dropFirst()) {
                    protect(a+b, margin: RaceTuning.terrainRoadLateralMargin,
                            verticalMargin: RaceTuning.terrainRoadClearance, covered: TunnelPlan.isFullyUnderground(piece))
                }
            } else {
                // The old imported narrow loop lacks the procedural mould.
                // Its measured footprint and entry/exit bed levels give a
                // deliberately conservative floor envelope, not a guessed
                // span/portal between unrelated pieces.
                let f = piece.worldFootprint
                let y = min(piece.entryPosition.y,
                            piece.entryPosition.y + piece.definition.exitOffset.y)
                    - RaceTuning.terrainLegacyUnderhang
                protect([[f.minX,y,f.minZ],[f.maxX,y,f.maxZ]],
                        margin: RaceTuning.terrainRoadLateralMargin,
                        verticalMargin: RaceTuning.terrainRoadClearance, covered: TunnelPlan.isFullyUnderground(piece))
            }
        }
        // Physics uses the solved center/lateral frames even where imported
        // geometry differs. Include the same rail-frame bed width, rounded
        // margins, and never sweep across a teleport. This also protects
        // legacy rails if their nominal footprint excludes the old loop flare.
        let lanes = layout.lanes
        if lanes.center.count == lanes.laterals.count, lanes.center.count > 1 {
            var pieceIndex = 0
            for i in 0..<(lanes.center.count-1) where !lanes.teleports.contains(i) {
                while pieceIndex+1 < lanes.pieceStartIndices.count && lanes.pieceStartIndices[pieceIndex+1] <= i { pieceIndex += 1 }
                let covered = layout.pieces.indices.contains(pieceIndex) && TunnelPlan.isFullyUnderground(layout.pieces[pieceIndex])
                let a=lanes.center[i], b=lanes.center[i+1]
                let delta=b-a
                guard simd_length_squared(delta)>1e-10 else { continue }
                let forward=simd_normalize(delta)
                func bed(_ k: Int) -> [SIMD3<Float>] {
                    let lateral=lanes.laterals[k]
                    let normal=simd_cross(forward,lateral)
                    let up=simd_length_squared(normal)>1e-10 ? simd_normalize(normal) : SIMD3<Float>(0,1,0)
                    return [-1 as Float, 1].map {
                        return (lanes.center[k] + lateral * ($0 * RaceTuning.terrainPhysicsBedHalfWidth)
                            - up * RaceTuning.terrainLegacyUnderhang)
                    }
                }
                protect(bed(i)+bed(i+1), margin: RaceTuning.terrainRoadLateralMargin,
                        verticalMargin: RaceTuning.terrainRoadClearance, covered: covered)
            }
        }
        spans=result
    }

    var lowestCeiling: Float? { spans.map(\.ceiling).min() }

    /// Exact geometry cache key, not randomized Hashable output: a new
    /// slope or a moved portal must never reuse the previous terrain.
    /// Paint and ghost visibility do not change the actual roadway.
    static func layoutKey(_ layout: TrackLayout) -> String {
        layout.pieces.map { p in
            let v = p.entryPosition
            return "\(p.definition.type.rawValue):\(p.definition.modelName):\(v.x.bitPattern):\(v.y.bitPattern):\(v.z.bitPattern):\(p.entryYaw.bitPattern)"
        }.joined(separator: "|")
    }

    /// Concentrate the existing mesh budget around the designed course
    /// instead of cutting a 0.75-metre-wide cell through a 0.4-metre road.
    /// Outer cells retain the original horizon; coordinate-based UVs keep
    /// the material scale stable. Works even if a huge track reaches the rim.
    static func axisSamples(low: Float, high: Float, limit: Float,
                            segments: Int, guardSteps: Int) -> [Float] {
        let interior = Float(segments - 2*guardSteps)
        let a = min(max(-limit+0.5, low), limit-1)
        let b = min(limit-0.5, max(a+0.1, high))
        return (0...segments).map { i in
            if i<guardSteps { return -limit+(a+limit)*Float(i)/Float(guardSteps) }
            if i>segments-guardSteps { return limit-(limit-b)*Float(segments-i)/Float(guardSteps) }
            return a+(b-a)*Float(i-guardSteps)/interior
        }
    }

    /// Each axis is the actual monotonically increasing render mesh sample
    /// coordinates. A cell touching the protected rectangle counts (closed
    /// intervals), covering even a road narrower than one terrain cell.
    func ceilings(xs: [Float], zs: [Float]) -> [Float] {
        let nx=xs.count, nz=zs.count
        var limits=[Float](repeating: .infinity, count: nx*nz)
        guard nx>=2, nz>=2 else { return limits }
        func firstCell(_ arr: [Float], touching low: Float) -> Int {
            var a=0, b=arr.count-1
            while a<b { let mid=(a+b)/2; if arr[mid]<low { a=mid+1 } else { b=mid } }
            return max(0,a-1)
        }
        func lastCell(_ arr: [Float], touching high: Float) -> Int {
            var a=0,b=arr.count
            while a<b { let mid=(a+b)/2; if arr[mid]<=high { a=mid+1 } else { b=mid } }
            return min(arr.count-2,a-1)
        }
        for span in spans {
            let r=span.bounds
            guard r.maxX>=xs[0], r.minX<=xs[nx-1], r.maxZ>=zs[0], r.minZ<=zs[nz-1] else { continue }
            let i0=firstCell(xs,touching:r.minX), i1=lastCell(xs,touching:r.maxX)
            let j0=firstCell(zs,touching:r.minZ), j1=lastCell(zs,touching:r.maxZ)
            guard i0<=i1,j0<=j1 else { continue }
            // Union of all four corners of all overlapping cells.
            for j in j0...(j1+1) {
                for i in i0...(i1+1) {
                    let k=j*nx+i; limits[k]=min(limits[k],span.ceiling)
                }
            }
        }
        return limits
    }

    /// A floor heightfield cannot represent a tunnel. Add a second,
    /// two-sided roof surface only over explicitly buried course cells.
    /// Each cell's ENTIRE roof is above the maximum swept air envelope,
    /// and below every intersecting non-buried deck. Impossible stacked
    /// clearance is left open, never filled through a road. Side skirts
    /// close the hill only at edges outside every protected span.
    func tunnelRoof(xs: [Float], zs: [Float], raw: [Float],
                    floor: [SIMD3<Float>], uv: [SIMD2<Float>],
                    openings: [FootprintRect], offset: Float) -> Roof {
        var result = Roof()
        let nx = xs.count, nz = zs.count
        guard nx > 1, nz > 1, raw.count == nx*nz, spans.contains(where: \.covered) else { return result }
        let w = nx-1, h = nz-1, thickness: Float = 0.035
        struct Band {
            var low: Float = -.infinity
            var high: Float = .infinity
            var covered = false
            var valid: Bool { covered && low <= high }
        }
        var bands = [Band](repeating: Band(), count: w*h)
        func cells(_ axis: [Float], _ lo: Float, _ hi: Float) -> Range<Int> {
            let first = axis.firstIndex(where: { $0 >= lo }) ?? axis.count
            let last = axis.firstIndex(where: { $0 > hi }) ?? axis.count
            return max(0,min(axis.count-1,first-1))..<max(0,min(axis.count-1,last))
        }
        for span in spans {
            let r = span.roofBounds
            guard r.maxX >= xs[0], r.minX <= xs[nx-1], r.maxZ >= zs[0], r.minZ <= zs[nz-1] else { continue }
            for j in cells(zs,r.minZ,r.maxZ) { for i in cells(xs,r.minX,r.maxX) {
                let k = j*w+i
                if span.covered {
                    bands[k].covered = true
                    bands[k].low = max(bands[k].low, span.airTop + thickness - offset)
                } else {
                    bands[k].high = min(bands[k].high, span.ceiling - offset)
                }
            }}
        }
        func corners(_ i: Int, _ j: Int) -> [Int] {
            let a = j*nx+i
            return [a,a+nx,a+nx+1,a+1] // same upward winding as terrain
        }
        // Adjacent cells share identical upper/lower rim vertices. If
        // their bands conflict, reject the incompatible cells rather than
        // introduce a seam through a road or seal an entrance.
        var lower = [Float](repeating: -.infinity,count:nx*nz)
        var upper = [Float](repeating: .infinity,count:nx*nz)
        func vertexBands() {
            lower = .init(repeating: -.infinity,count:nx*nz)
            upper = .init(repeating: .infinity,count:nx*nz)
            for j in 0..<h { for i in 0..<w where bands[j*w+i].valid {
                let b=bands[j*w+i]
                for k in corners(i,j) {
                    lower[k]=max(lower[k],b.low); upper[k]=min(upper[k],b.high)
                }
            }}
        }
        vertexBands()
        for j in 0..<h { for i in 0..<w where bands[j*w+i].valid {
            if corners(i,j).contains(where: { lower[$0] > upper[$0] }) { bands[j*w+i].covered=false }
        }}
        vertexBands()
        func hasRoof(_ i: Int,_ j: Int) -> Bool {
            i>=0 && i<w && j>=0 && j<h && bands[j*w+i].valid
        }
        func add(_ p: SIMD3<Float>,_ t: SIMD2<Float>) -> UInt32 {
            let index=UInt32(result.points.count); result.points.append(p); result.uv.append(t); return index
        }
        func safeSkirt(_ a: SIMD3<Float>,_ b: SIMD3<Float>) -> Bool {
            let lo=simd_min(a,b), hi=simd_max(a,b)
            func touches(_ r: FootprintRect) -> Bool {
                r.minX <= hi.x && lo.x <= r.maxX && r.minZ <= hi.z && lo.z <= r.maxZ
            }
            return !spans.contains(where: { touches($0.roofBounds) }) && !openings.contains(where: touches)
        }
        for j in 0..<h { for i in 0..<w where hasRoof(i,j) {
            let ids=corners(i,j)
            let top=ids.map { k -> SIMD3<Float> in
                var p=floor[k]; p.y=min(max(raw[k],lower[k]),upper[k]); return p
            }
            let bottom=top.map { $0-SIMD3<Float>(0,thickness,0) }
            let t=zip(top,ids).map { add($0.0,uv[$0.1]) }
            let b=zip(bottom,ids).map { add($0.0,uv[$0.1]) }
            result.triangles += [t[0],t[1],t[3],t[3],t[1],t[2],
                                 b[0],b[3],b[1],b[3],b[2],b[1]]
            let neighbors=[(i-1,j),(i,j+1),(i+1,j),(i,j-1)]
            for e in 0..<4 where !hasRoof(neighbors[e].0,neighbors[e].1) {
                let f=(e+1)%4
                // Thin exposed roof fascia is always inside the safe band.
                result.triangles += [t[e],b[e],t[f],t[f],b[e],b[f]]
                if safeSkirt(top[e],top[f]) {
                    let a=add(floor[ids[e]],uv[ids[e]])
                    let c=add(floor[ids[f]],uv[ids[f]])
                    // The surrounding cutaway is visible from both sides.
                    result.triangles += [b[e],a,b[f],b[f],a,c,b[e],b[f],a,b[f],c,a]
                }
            }
        }}
        // Keep distinct locals for Swift's dynamic exclusivity checks:
        // result is also captured by add(_:_:).
        var points=result.points, texcoords=result.uv, indices=result.triangles
        TunnelPlan.carve(openings,positions:&points,uvs:&texcoords,indices:&indices)
        return Roof(points:points,uv:texcoords,triangles:indices)
    }

    struct Roof: Sendable {
        var points: [SIMD3<Float>] = []
        var uv: [SIMD2<Float>] = []
        var triangles: [UInt32] = []
    }

}
