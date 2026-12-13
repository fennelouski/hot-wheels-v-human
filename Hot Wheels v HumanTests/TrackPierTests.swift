import Foundation
import RealityKit
import Testing
import simd
@testable import Hot_Wheels_v_Human

struct TrackPierTests {
    typealias V = SIMD3<Float>
    private func piece(_ index: Int, _ type: PieceType, _ level: Int, _ x: Float = 0,
                       _ z: Float = 0, _ yaw: Float = 0) -> PlacedPiece {
        PlacedPiece(index: index, definition: PieceCatalog.definition(for: type),
                    entryPosition: [x, Float(level) * RaceTuning.elevationLevelHeight, z],
                    entryYaw: yaw, entryLevel: level)
    }

    @Test func aBlockedFootprintIsNotALanding() throws {
        // A pier's centre can miss the road even though its foot does not.
        let low = piece(0, .straight, 0, 0, -0.4)
        let center = piece(1, .straight, 4, -0.4, 0, .pi/2)
        let pair = try #require(TrackPiers([center, low]).legs[1])
        #expect(pair.count == 2)
        let left = try #require(pair.first)
        let right = try #require(pair.last)
        #expect(left.bounds.high.x <= -0.225 && right.bounds.low.x >= 0.225)
        let graze = piece(2, .straight, 4, -0.18, 0, .pi/2)
        let shifted = try #require(TrackPiers([low, graze]).legs[2])
        #expect(shifted.count == 1 && shifted[0].bounds.low.x > 0.225)

        // Three vertically stacked lanes. The lowest is a ghost but is
        // always drivable. There is no clear landing, in either input order.
        var floor = low
        floor.isGhost = true
        let mid = piece(1, .straight, 3, 0, -0.4)
        let high = piece(2, .straight, 5, 0, -0.4)
        for stack in [[floor, mid, high], [high, mid, floor]] {
            let plan = TrackPiers(stack, dressed: true)
            #expect(plan.legs.isEmpty)
            #expect(!plan.trusses.contains(high.index))
        }
        let crossing = TrackPiers([center,low], dressed: true)
        #expect(crossing.trusses.contains(center.index))
        #expect(TrackPiers([low,piece(1,.straight,4,0.5,-0.4)]).legs[1]?.count == 1)
    }

    @Test func bankedFeetStayLevelAndInvertedSectionsAreNeverSeats() throws {
        let start = WideLoop.Frame(.zero, [0,0,1], [0.28,1,0])
        let end = WideLoop.Frame([0,0,0.8], [0,0,1], [0.28,1,0])
        let span = piece(1, .straight, 3)
        let leg = try #require(TrackPiers.fit(span, start, end, t: 0.5))
        for q in leg.contact {
            #expect(abs(simd_dot(q - span.entryPosition, start.up) + 0.01) < 0.000001)
        }
        #expect(leg.bounds.low.y == TrackPiers.ground)
        let apex = WideLoop.frames.count/2
        #expect(TrackPiers.fit(span, WideLoop.frames[apex], WideLoop.frames[apex+1], t: 0.5) == nil)
        for type: PieceType in [.hillUp, .hillDown, .rampJump, .bump, .loopLeft, .loop, .curve90R, .curve90L] {
            let p = piece(7, type, 3, -1, 2, -.pi/2)
            let legs = try #require(TrackPiers([p]).legs[p.index])
            #expect(legs.count == (type == .loopLeft || type == .loop ? 2 : 1))
            for leg in legs {
                #expect(try seatError(leg, over:p) < 0.00001)
            }
        }
    }

    /// Independent check against the actual rendered triangle buffer.
    /// Reject points outside either constituent triangle, even on its plane.
    private func seatError(_ pier: TrackPiers.Pier, over owner: PlacedPiece) throws -> Float {
        let skin = try #require(RoadSkin(owner.definition))
        let mesh = skin.profile(guardrail: false)
        let world = mesh.xyz.prefix(skin.stations.count * 2).map {
            owner.entryPosition + rotated($0, by: owner.entryYaw)
        }
        var maxError: Float = 0
        for corner in pier.contact {
            var best = Float.infinity
            for i in stride(from: 0, to: (skin.stations.count-1)*6, by: 3) {
                let a = world[Int(mesh.triangles[i])]
                let b = world[Int(mesh.triangles[i+1])]
                let c = world[Int(mesh.triangles[i+2])]
                let n = simd_normalize(simd_cross(b-a,c-a))
                guard simd_dot(simd_cross(b-a,corner-a), n) > -0.000001,
                      simd_dot(simd_cross(c-b,corner-b), n) > -0.000001,
                      simd_dot(simd_cross(a-c,corner-c), n) > -0.000001 else { continue }
                best = min(best,abs(simd_dot(corner-a,n)))
            }
            maxError = max(maxError,best)
        }
        return maxError
    }

    @Test func allStartersClearEveryForeignRoadAndGuard() throws {
        var seats = 0, faces = 0, spans = 0, trusses = 0, old = 0
        var worst: Float = 0, clearance = Float.infinity
        var planning = Duration.zero
        let courses = WorldCourses.starters + [TrackBlueprint.skyweaver]
        for (name, track) in courses {
            let pieces = TrackLayoutSolver.solve(track).pieces
            let time = ContinuousClock.now
            let plan = TrackPiers(pieces, dressed: true)
            planning += time.duration(to:.now)
            trusses += plan.trusses.count
            old += pieces.filter { $0.definition.elevationDelta == 0 }.reduce(0) { $0 + max(0,$1.entryLevel) }
            // Deliberately don't query the production spatial index. Check the
            // full support, including feet, against each actual frame span.
            var corridors: [(Int,V,V)] = []
            for p in pieces {
                let skin = try #require(RoadSkin(p.definition))
                let stations = skin.stations.map { f in
                    (WideLoop.section + [[-0.2,0.25],[0.2,0.25]]).map {
                        p.entryPosition + rotated(f.point($0),by:p.entryYaw)
                    }
                }
                for (a,b) in zip(stations,stations.dropFirst()) {
                    let points = a + b
                    corridors.append((p.index,points.reduce(a[0],simd_min),points.reduce(a[0],simd_max)))
                }
            }
            for p in pieces {
                for leg in plan.legs[p.index] ?? [] {
                    seats += 1
                    worst = max(worst,try seatError(leg,over:p))
                    faces += leg.part.faces.count
                    let vertices = leg.part.faces.flatMap { [$0.a,$0.b,$0.c] }.map { leg.part.pivot + $0 }
                    let low = vertices.reduce(vertices[0],simd_min)
                    let high = vertices.reduce(vertices[0],simd_max)
                    #expect(abs(low.y + 0.04) < 0.000001)
                    for (owner, a, b) in corridors where owner != p.index {
                        spans += 1
                        let gap = simd_max(a-high,low-b)
                        clearance = min(clearance,max(gap.x,gap.y,gap.z))
                    }
                }
            }
            #expect(worst < 0.00001, "\(name): max gap \(worst)")
            #expect(clearance >= 0.02499, "\(name): clearance \(clearance)")
        }
        print("PIER AUDIT \(courses.count) tracks, \(seats) piers vs \(old) old level units, \(trusses) trusses, \(faces) triangles, \(spans) checks; max contact error \(worst)m, min clearance \(clearance)m; plan \(planning)")
        #expect(seats > 30 && spans > 1_000 && trusses >= 6)
        #expect(faces <= 50 * seats)
    }
}
