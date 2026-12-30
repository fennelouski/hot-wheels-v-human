import Foundation
import RealityKit
import Testing
import simd
@testable import Hot_Wheels_v_Human

struct TerrainClearanceTests {
    private func solved(_ types: [PieceType], portal: SIMD2<Float>? = nil) -> TrackLayout {
        TrackLayoutSolver.solve(TrackBlueprint(trackId: UUID(), lanes: 2,
            segments: types.enumerated().map { i, t in
                SegmentSpec(index: i, type: t, portalX: t == .portalOut ? portal?.x : nil,
                            portalZ: t == .portalOut ? portal?.y : nil)
            }))
    }

    /// Independent interpolation over the *actual* emitted terrain triangles,
    /// not just terrain sample vertices. Probe corners, edge midpoints and
    /// triangle interiors of the original shared mould at both terrain LODs.
    private func intersects(_ field: WorldRelief.Surface, offset: Float,
                            layout: TrackLayout) -> Bool {
        let n=field.gridWidth
        guard n>=2 else { return true }
        let lo=field.points[0], hi=field.points[n*n-1]
        for p in layout.pieces {
            guard let frames=RoadMouldFrames.stations(for:p.definition) else { continue }
            let vertices=WideLoop.sweep(frames).map { RoadMouldFrames.worldPoint($0,piece:p) }
            for i in stride(from:0,to:vertices.count,by:3) {
                let a=vertices[i], b=vertices[i+1], c=vertices[i+2]
                for q in [a,b,c,(a+b)/2,(b+c)/2,(c+a)/2,(a+b+c)/3] {
                    guard q.x>=lo.x,q.x<=hi.x,q.z>=lo.z,q.z<=hi.z else { continue }
                    if field.height(q.x,q.z)+offset > q.y-RaceTuning.terrainRoadClearance+0.001 {
                        return true
                    }
                }
            }
        }
        return false
    }

    /// All corners of any terrain cell touched by a protected span must
    /// obey the conservative bound. This proves interior/edge behavior
    /// independent of the sampling above and covers the legacy fallback.
    private func violatesCellBound(_ field: WorldRelief.Surface, offset: Float,
                                  layout: TrackLayout) -> Bool {
        let n=field.gridWidth
        let xs=field.points.prefix(n).map(\.x)
        let zs=(0..<n).map { field.points[$0*n].z }
        let plan=TerrainClearance(layout:layout)
        let caps=plan.ceilings(xs:xs,zs:zs)
        return zip(field.points,caps).contains { point, limit in point.y+offset > limit+0.001 }
    }

    @Test func everyWorldTourRoadAndWreckFloorStayClear() {
        for (name,track) in WorldCourses.starters {
            let layout=TrackLayoutSolver.solve(track)
            let plan=TerrainClearance(layout:layout)
            let rects=layout.pieces.map(\.worldFootprint)
            let bounds=FootprintRect(minX:rects.map(\.minX).min()!,minZ:rects.map(\.minZ).min()!,
                                     maxX:rects.map(\.maxX).max()!,maxZ:rects.map(\.maxZ).max()!)
            let flat=FootprintRect(minX:bounds.minX-6,minZ:bounds.minZ-6,maxX:bounds.maxX+6,maxZ:bounds.maxZ+6)
            let mounds=TunnelPlan.moundFootprints(in:layout).map { r in
                ArenaEnvironment.TunnelMound(center:[(r.minX+r.maxX)/2,(r.minZ+r.maxZ)/2],
                                             radius:max(r.maxX-r.minX,r.maxZ-r.minZ)/2+0.8)
            }
            let openings=TunnelPlan.openings(in:layout)
            let field=ArenaEnvironment.terrainSurface(flat:flat,mounds:mounds,clearance:plan,collisionOnly:false,openings:openings)
            #expect(!intersects(field,offset:ArenaEnvironment.terrainWorldOffset,layout:layout),"\(name): regular ground")
            #expect(!violatesCellBound(field,offset:ArenaEnvironment.terrainWorldOffset,layout:layout))
            #expect(!roofViolatesSweptAir(field,plan:plan))
            let wreck=ArenaEnvironment.terrainSurface(flat:flat,mounds:[],clearance:plan,collisionOnly:true)
            #expect(!intersects(wreck,offset:0,layout:layout),"\(name): collision ground")
            #expect(!violatesCellBound(wreck,offset:0,layout:layout))
            #expect(wreck.roofTriangleStart == nil)
            if let relief=WorldRelief(theme:track.worldTheme ?? "",bounds:bounds,layout:layout,props:track.scenery ?? []) {
                let sculpt=relief.bake(flat:flat,mounds:mounds,openings:openings)
                #expect(!intersects(sculpt,offset:ArenaEnvironment.terrainWorldOffset,layout:layout),"\(name): sculpted ground")
                #expect(!violatesCellBound(sculpt,offset:ArenaEnvironment.terrainWorldOffset,layout:layout))
                #expect(!roofViolatesSweptAir(sculpt,plan:plan))
            }
        }
    }

    @MainActor @Test func clearanceTransformMatchesSpawnedRoadHierarchy() async throws {
        let layout=solved([.startGate,.hillDown,.hillDown,.straight,.curve90L,
                           .loop,.hillUp,.hillUp,.finishGate])
        let track=try await TrackSpawner.spawn(layout:layout)
        for p in layout.pieces {
            guard let stations=RoadMouldFrames.stations(for:p.definition) else { continue }
            let model=try #require(track.findEntity(named:"piece-\(p.index)-\(p.definition.type.rawValue)"))
            let mould=try #require(model.findEntity(named:"mould"))
            for f in stations {
                for edge in WideLoop.section {
                    let actual=mould.convert(position:f.point(edge),to:track)
                    let expected=RoadMouldFrames.worldPoint(f.point(edge),piece:p)
                    #expect(simd_distance(actual,expected)<0.0001)
                }
            }
        }
        let rects=layout.pieces.map(\.worldFootprint)
        let bounds=FootprintRect(minX:rects.map(\.minX).min()!,minZ:rects.map(\.minZ).min()!,
                                 maxX:rects.map(\.maxX).max()!,maxZ:rects.map(\.maxZ).max()!)
        let environment=await ArenaEnvironment.make(for:nil, theme:"day",openings:TunnelPlan.openings(in:layout),layout:layout,around:bounds)
        #expect(environment.findEntity(named:"terrain") != nil)
        let floor=try #require(environment.findEntity(named:"terrain-collision-floor"))
        #expect(floor.components[CollisionComponent.self] != nil)
    }

    @Test func steepDigLoopsTurnsAndPortalGapNeverReuseGround() {
        let layout=solved([.startGate,.hillDown,.hillDown,.straight,.curve90L,
                           .loop,.hillUp,.hillUp,.portalIn,.portalOut,.straight,.finishGate],
                          portal:[20,-12])
        let plan=TerrainClearance(layout:layout)
        let sparse=[Float(-45),-10,0,1.3,5,11,20,45]
        let caps=plan.ceilings(xs:sparse,zs:sparse)
        // A two-piece dig uses entry/exit profiles, not the middle
        // four-decimetre rise; derive its actual depth from solved rails.
        let lowest = layout.lanes.center.map(\.y).min()!
        #expect(lowest < -0.2)
        #expect(caps.contains { $0.isFinite && $0 <= lowest - RaceTuning.terrainRoadClearance + 0.001 })
        #expect(caps.contains { $0 == .infinity })
        #expect(TerrainClearance.layoutKey(layout) != TerrainClearance.layoutKey(
            solved([.startGate,.hillDown,.hillDown,.straight,.curve90L,
                    .loop,.hillUp,.hillUp,.portalIn,.portalOut,.straight,.finishGate],portal:[21,-12])))
        #expect(TerrainClearance.layoutKey(solved([.startGate,.hillDown,.finishGate])) !=
                TerrainClearance.layoutKey(solved([.startGate,.straight,.finishGate])))
        let portalOnly=solved([.startGate,.portalIn,.portalOut,.finishGate],portal:[20,0])
        let axis=(0...120).map { -45 + Float($0)*0.75 }
        let portalLimits=TerrainClearance(layout:portalOnly).ceilings(xs:axis,zs:axis)
        // The middle of a twenty-metre teleport must retain normal scenery.
        #expect(portalLimits[60*axis.count+73] == .infinity)
    }

    private func roofHeights(at p: SIMD3<Float>, field: WorldRelief.Surface) -> [Float] {
        guard let start=field.roofTriangleStart else { return [] }
        return stride(from:start,to:field.triangles.count,by:3).compactMap { i in
            let a=field.points[Int(field.triangles[i])]
            let b=field.points[Int(field.triangles[i+1])]
            let c=field.points[Int(field.triangles[i+2])]
            let ab=b-a, ac=c-a, ap=p-a
            let d=ab.x*ac.z-ab.z*ac.x
            guard abs(d)>1e-8 else { return nil }
            let u=(ap.x*ac.z-ap.z*ac.x)/d, v=(ab.x*ap.z-ab.z*ap.x)/d
            guard u >= -0.00001, v >= -0.00001, u+v <= 1.00001 else { return nil }
            return a.y+u*ab.y+v*ac.y+ArenaEnvironment.terrainWorldOffset
        }
    }

    private func roofViolatesSweptAir(_ field: WorldRelief.Surface, plan: TerrainClearance) -> Bool {
        guard let start=field.roofTriangleStart else { return false }
        let offset=ArenaEnvironment.terrainWorldOffset
        for i in stride(from:start,to:field.triangles.count,by:3) {
            let a=field.points[Int(field.triangles[i])]
            let b=field.points[Int(field.triangles[i+1])]
            let c=field.points[Int(field.triangles[i+2])]
            let low=simd_min(a,simd_min(b,c)), high=simd_max(a,simd_max(b,c))
            for span in plan.spans where span.roofBounds.minX<=high.x && span.roofBounds.maxX>=low.x
                && span.roofBounds.minZ<=high.z && span.roofBounds.maxZ>=low.z {
                // All triangle points (including edges) are above the
                // buried vehicle envelope OR under a crossing deck.
                let overhead=span.covered && low.y+offset >= span.airTop-0.001
                let below=high.y+offset <= span.ceiling+0.001
                if !overhead && !below { return true }
            }
        }
        return false
    }

    @Test func buriedTrackHasActualRoofAndOpenMouthsAtBothTerrainLODs() throws {
        let runs: [[PieceType]] = [
            [.startGate,.hillDown,.straight,.straight,.straight,.straight,.hillUp,.finishGate],
            [.startGate,.hillDown,.hillDown,.straight,.straight,.curve90L,.straight,.straight,.hillUp,.hillUp,.finishGate]
        ]
        for types in runs {
            let layout=solved(types)
            let plan=TerrainClearance(layout:layout)
            let rects=layout.pieces.map(\.worldFootprint)
            let bounds=FootprintRect(minX:rects.map(\.minX).min()!,minZ:rects.map(\.minZ).min()!,
                                     maxX:rects.map(\.maxX).max()!,maxZ:rects.map(\.maxZ).max()!)
            let flat=FootprintRect(minX:bounds.minX-6,minZ:bounds.minZ-6,maxX:bounds.maxX+6,maxZ:bounds.maxZ+6)
            let openings=TunnelPlan.openings(in:layout)
            let mounds=TunnelPlan.moundFootprints(in:layout).map { r in
                ArenaEnvironment.TunnelMound(center:[(r.minX+r.maxX)/2,(r.minZ+r.maxZ)/2],
                                             radius:max(r.maxX-r.minX,r.maxZ-r.minZ)/2+0.8)
            }
            let regular=ArenaEnvironment.terrainSurface(flat:flat,mounds:mounds,clearance:plan,collisionOnly:false,openings:openings)
            let relief=try #require(WorldRelief(theme:"canyon",bounds:bounds,layout:layout,props:[],dressed:true))
            let sculpted=relief.bake(flat:flat,mounds:mounds,openings:openings)
            let wreck=ArenaEnvironment.terrainSurface(flat:flat,mounds:[],clearance:plan,collisionOnly:true)
            #expect(wreck.roofTriangleStart == nil)
            #expect(!intersects(wreck,offset:0,layout:layout))
            for field in [regular,sculpted] {
                #expect(field.roofTriangleStart != nil)
                #expect(!intersects(field,offset:ArenaEnvironment.terrainWorldOffset,layout:layout))
                #expect(!roofViolatesSweptAir(field,plan:plan))
                let straights=layout.pieces.filter { TunnelPlan.isFullyUnderground($0) && $0.definition.type == .straight }
                let middle=try #require(straights.dropFirst(straights.count/2).first)
                let q=middle.entryPosition + rotated(middle.definition.exitOffset/2,by:middle.entryYaw)
                let heights=roofHeights(at:q,field:field).sorted()
                // An actual two-sided, nonzero-thickness ceiling, not a
                // lowered trench, must exist above the complete roadway.
                #expect(heights.contains { $0>q.y+0.25 })
                if let low=heights.first, let high=heights.last {
                    #expect(high-low>=0.03)
                    // Original mound silhouette remains substantially intact.
                    #expect(high>=ArenaEnvironment.terrainHeight(x:q.x,z:q.z,flat:flat,mounds:mounds)+ArenaEnvironment.terrainWorldOffset-0.12)
                }
                for aperture in openings {
                    let center=SIMD3<Float>((aperture.minX+aperture.maxX)/2,0,(aperture.minZ+aperture.maxZ)/2)
                    #expect(roofHeights(at:center,field:field).isEmpty)
                }
            }
        }
    }

}
