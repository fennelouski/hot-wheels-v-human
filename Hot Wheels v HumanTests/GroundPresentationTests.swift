import CoreGraphics
import Foundation
import RealityKit
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct GroundPresentationTests {
    @Test func playingIsDefaultAndOnlyEditorGetsGrid() async throws {
        for theme in ArenaEnvironment.themes {
            let game = await ArenaEnvironment.make(for: nil, theme: theme.name, empty: true, around: nil)
            let editor = await ArenaEnvironment.make(for: nil, theme: theme.name, empty: true,
                                                       presentation: .building, around: nil)
            if theme.name == "space" {
                #expect(game.findEntity(named: "terrain") == nil)
                #expect(editor.findEntity(named: "terrain") == nil)
                continue
            }
            func texture(_ root: Entity) throws -> TextureResource {
                let ground = try #require(root.findEntity(named: "terrain") as? ModelEntity)
                let mat = try #require(ground.model?.materials.first as? PhysicallyBasedMaterial)
                return try #require(mat.baseColor.texture?.resource)
            }
            let grid = try texture(editor), natural = try texture(game)
            #expect(grid.width == 64 && natural.width == 512, "Wrong texture in \(theme.name)")
        }
    }

    @Test func artworkIsStableVariedAndContinuousAcrossTileEdges() throws {
        for theme in ArenaEnvironment.themes where theme.name != "space" {
            let paint = GroundPaint(theme: theme.name, light: theme.groundLight, dark: theme.groundDark)
            let image = try #require(paint.image())
            let bytes = try #require(image.dataProvider?.data) as Data
            let again = try #require(paint.image()?.dataProvider?.data) as Data
            #expect(bytes == again)
            let n = image.width
            func red(_ x: Int, _ z: Int) -> Int { Int(bytes[z * image.bytesPerRow + 4 * x]) }
            var border = 0, colours = Set<Int>()
            for i in 0..<n {
                border += abs(red(i, 0) - red(i, n - 1)) + abs(red(0, i) - red(n - 1, i))
                for x in stride(from: 0, to: n, by: 11) { colours.insert(red(x, i)) }
            }
            #expect(colours.count > 12, "Flat or two-tone texture in \(theme.name)")
            #expect(border < 2 * n * 4, "Tile seam in \(theme.name)")
        }
    }

    @Test func sculptedWorldChangesPaintNotGeometryOrTunnelCuts() throws {
        let pieces: [PieceType] = [.startGate, .straight, .hillDown, .straight, .hillUp, .straight, .finishGate]
        let bp = TrackBlueprint(trackId: UUID(), lanes: 2, segments: pieces.enumerated().map {
            SegmentSpec(index: $0.offset, type: $0.element)
        })
        let layout = TrackLayoutSolver.solve(bp)
        let slots = TunnelPlan.openings(in: layout)
        #expect(slots.count == 2)
        let bounds = FootprintRect(minX: -1, minZ: 0, maxX: 1, maxZ: 6)
        let flat = FootprintRect(minX: -7, minZ: -6, maxX: 7, maxZ: 12)
        for theme in ["day", "winter", "pirate", "camp", "canyon"] {
            let sculpt = try #require(WorldRelief(theme: theme, bounds: bounds, layout: layout, props: [], dressed: true))
            let game = sculpt.bake(flat: flat, mounds: [], openings: slots)
            let edit = sculpt.bake(flat: flat, mounds: [], openings: slots, presentation: .building)
            #expect(game.points == edit.points)
            #expect(game.triangles == edit.triangles)
            #expect(game.uv == edit.uv)
            let natural = try #require(game.ink?.dataProvider?.data) as Data
            let grid = try #require(edit.ink?.dataProvider?.data) as Data
            #expect(natural != grid)
        }
    }
}
