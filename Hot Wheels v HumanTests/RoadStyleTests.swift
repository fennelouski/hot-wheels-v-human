import Foundation
import RealityKit
import SwiftData
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct RoadStyleTests {
    let blue = RoadStyle(road: .ocean, guardrail: .lemon, support: .cherry, lines: .edges, decal: .arrows)
    let accent = RoadStyle(road: .chalk, guardrail: .ink, lines: .twin, decal: .bolt)

    @Test func paintIsReversibleAndIndependentOfDriving() throws {
        let stock = TrackBlueprint.skyweaver.blueprint
        let model = TrackBuilderModel()
        model.load(preset:stock)
        #expect(model.layout.pieces.allSatisfy { $0.style == RoadStyle() })
        let path = model.layout.lanes.center
        model.paintPiece(10,accent)
        model.paintPiece(0,blue)
        let before = model.blueprint
        model.paintTrack(blue)
        #expect(model.blueprint.segments.allSatisfy { $0.roadOverride == nil })
        #expect(model.layout.pieces.allSatisfy { $0.style == blue })
        model.undoPaint()
        #expect(model.blueprint == before)
        model.paintTrack(blue)
        model.paintPiece(10,accent)
        let data = try JSONEncoder().encode(model.blueprint)
        let saved = try JSONDecoder().decode(TrackBlueprint.self, from:data)
        let reopened = TrackBuilderModel()
        reopened.load(preset:saved)
        #expect(reopened.blueprint == model.blueprint)
        #expect(reopened.layout.lanes.center == path)
        #expect(reopened.layout.pieces[10].style == accent)
        #expect(reopened.layout.pieces[11].style == blue)
        #expect(reopened.isRaceable)
        reopened.paintPiece(10,nil)
        #expect(reopened.pieceStyle(10) == blue)
        reopened.paintPiece(52,accent)
        reopened.removeLast()
        reopened.append(.finishGate)
        reopened.undoPaint()
        #expect(!reopened.isPainted(52))
        #expect(TrackBlueprint.skyweaver.blueprint == stock)
        reopened.load(preset:stock)
        #expect(!reopened.canUndoPaint)
        #expect(reopened.blueprint == stock)
        let old = try JSONEncoder().encode(stock)
        let json = String(decoding:old,as:UTF8.self)
        #expect(!json.contains("roadOverride") && !json.contains("roadStyle"))
        #expect(try JSONDecoder().decode(TrackBlueprint.self,from:old) == stock)
    }

    @Test func savingAPaintedCopyDoesNotMutateTheOriginal() throws {
        let container = try ModelContainer(for: TrackBlueprintRecord.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly:true))
        let workshop = TrackBuilderModel()
        let app = AppModel()
        workshop.load(preset:TrackBlueprint.skyweaver.blueprint)
        workshop.paintTrack(blue)
        workshop.paintPiece(10,accent)
        #expect(workshop.save(named:"Mixed",into:container.mainContext,appModel:app))
        let mixed = workshop.blueprint
        #expect(app.selectedBlueprint == mixed)
        workshop.paintTrack(accent)
        #expect(workshop.save(named:"Solid",into:container.mainContext,appModel:app))
        let records = try ModelContext(container).fetch(FetchDescriptor<TrackBlueprintRecord>())
        #expect(records.count == 2)
        #expect(records.first { $0.name == "Mixed" }?.blueprint == mixed)
        #expect(records.first { $0.name == "Solid" }?.blueprint == workshop.blueprint)
        #expect(workshop.blueprint.trackId != mixed.trackId)
        workshop.load(preset:mixed)
        #expect(workshop.pieceStyle(10) == accent)
        #expect(workshop.pieceStyle(9) == blue)
    }

    @Test func physicalMouldAndPrintedLayersMeetAtEverySkyweaverJoint() async throws {
        var bp = TrackBlueprint.skyweaver.blueprint
        bp.roadStyle = blue
        let layout = TrackLayoutSolver.solve(bp)
        let root = try await TrackSpawner.spawn(layout:layout)
        typealias Seam = (position: SIMD3<Float>, normal: SIMD3<Float>, u: Float)
        var previous: [Seam] = []
        var checked = 0
        for piece in layout.pieces {
            let type = piece.definition.type
            let part = try #require(root.findEntity(named:"piece-\(piece.index)-\(type.rawValue)"))
            let holder = try #require(part.findEntity(named:"mould"))
            for layer in ["road","guard","lines.edges","decal.arrows"] {
                let print = try #require(holder.findEntity(named:layer))
                #expect(print.components[ModelComponent.self] != nil)
                #expect(print.components[CollisionComponent.self] == nil)
            }
            let skin = try #require(RoadSkin(piece.definition))
            var start: [Seam] = [], end: [Seam] = []
            for strip in [skin.profile(guardrail:false),skin.profile(guardrail:true),
                          skin.lines(.edges),skin.lines(.center),skin.lines(.twin)] {
                let rowCount = skin.stations.count * 2
                func sample(_ i:Int) -> Seam {
                    let p = holder.convert(position:strip.xyz[i],to:root)
                    let n = holder.convert(direction:strip.normals[i],to:root)
                    return (p,n,strip.tex[i].x)
                }
                for i in stride(from:0,to:strip.xyz.count,by:rowCount) {
                    start += [sample(i),sample(i+1)]
                    end += [sample(i+rowCount-2),sample(i+rowCount-1)]
                }
            }
            for decal in [RoadStyle.Decal.arrows,.checks,.bolt] {
                let strip = skin.decal(decal)
                #expect(!strip.xyz.isEmpty)
                #expect(strip.xyz.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
                #expect(strip.tex.allSatisfy { $0.y > 0 && $0.y < skin.length })
            }
            if piece.index > 0 && type != .portalOut {
                #expect(start.count == previous.count)
                let gaps = zip(previous,start).map { simd_distance($0.position,$1.position) }
                let normals = zip(previous,start).map { simd_distance($0.normal,$1.normal) }
                #expect((gaps.max() ?? 1) < 0.00002,"\(type) piece \(piece.index)")
                #expect((normals.max() ?? 1) < 0.00002,"\(type) piece \(piece.index)")
                #expect(start.map(\.u) == previous.map(\.u))
                checked += 1
            }
            previous = end
        }
        #expect(checked == 51)
        #expect(Set(layout.pieces.map(\.definition.type)) == Set(PieceType.allCases))
    }
}
