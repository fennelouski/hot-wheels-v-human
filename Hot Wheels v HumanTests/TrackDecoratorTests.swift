import Foundation
import RealityKit
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct TrackDecoratorTests {
    @Test func routeAndHandmadeScenerySurviveEveryWorld() throws {
        for (name, starter) in TrackBlueprint.starters {
            let model = TrackBuilderModel()
            model.load(preset: starter)
            let old = model.blueprint
            let ids = model.decorationChoices.map(\.id)
            let count = model.autoDecorate()
            #expect(count > 0 && count <= RaceTuning.maxSceneryItems, "\(name): \(count)")
            #expect(model.scenery.count <= RaceTuning.maxSceneryItems)
            #expect(model.scenery.starts(with: old.scenery ?? []))
            #expect(model.decorationChoices.map(\.id).starts(with: ids))
            #expect(model.blueprint.segments == old.segments)
            let decorated = model.blueprint
            #expect(model.autoDecorate() == 0)
            #expect(model.blueprint == decorated)
            let decoded = try JSONDecoder().decode(TrackBlueprint.self, from: JSONEncoder().encode(decorated))
            #expect(TrackDecorator.additions(for: decoded).isEmpty)
            let spans = model.layout.pieces.map(\.worldFootprint)
            for (i, item) in model.scenery.enumerated().suffix(count) {
                let r = TrackDecorator.radius(item.model)
                #expect(abs(item.x) + r < 45 && abs(item.z) + r < 45)
                let clear = spans.allSatisfy { rect in
                    let x = min(max(rect.minX, item.x), rect.maxX)
                    let z = min(max(rect.minZ, item.z), rect.maxZ)
                    return hypot(item.x - x, item.z - z) > r + 0.23
                }
                #expect(clear, "\(name) / \(item.model) touches the track")
                let spaced = model.scenery.prefix(i).allSatisfy { other in
                    hypot(item.x - other.x, item.z - other.z) > r + TrackDecorator.radius(other.model)
                }
                #expect(spaced)
            }
            #expect(model.undoAutoDecoration())
            #expect(!model.undoAutoDecoration())
            #expect(model.blueprint == old)
            #expect(model.decorationChoices.map(\.id) == ids)
            #expect(model.autoDecorate() == count)
            #expect(model.blueprint == decorated)
        }
    }

    @Test func givesLongCoursesDistinctSightsFromStartToFinish() throws {
        for name in ["candy", "city", "winter", "canyon", "camp", "space"] {
            let track = try #require(TrackBlueprint.starters.first { $0.1.worldTheme == name }?.1)
            var bare = track
            bare.scenery = []
            let additions = TrackDecorator.additions(for: bare)
            #expect(additions.count >= 42, "\(name) should read as a full world: \(additions.count)")
            #expect(Set(additions.map(\.model)).count >= 6, "\(name) lacks depth or variety")
            let pieces = TrackLayoutSolver.solve(bare).pieces
            let band = max(1, pieces.count / 4)
            for start in stride(from: 0, to: band * 4, by: band) {
                let zone = pieces[start..<(start + band)].map(\.worldFootprint)
                #expect(additions.contains { item in
                    zone.contains { rect in
                        let dx = max(0, rect.minX - item.x, item.x - rect.maxX)
                        let dz = max(0, rect.minZ - item.z, item.z - rect.maxZ)
                        return hypot(dx, dz) < 3
                    }
                }, "\(name) has no scenery near course quarter \(start / band + 1)")
            }
        }
    }

    @Test func respectsUserEditsBlankWorldAndCapacity() throws {
        let model = TrackBuilderModel()
        model.startBlankWorld()
        model.selectWorld("camp")
        #expect(model.autoDecorate() > 0)
        #expect(model.worldEmpty)
        #expect(model.scenery.contains { $0.model.hasPrefix("camp-") })
        model.placingModel = "city-tree-small"
        model.placeScenery(atX: -8, z: -3)
        #expect(!model.undoAutoDecoration())
        model.removeLastScenery()
        #expect(model.canUndoAutoDecoration)
        model.movingIndex = 0
        model.moveScenery(atX: 6, z: 3)
        #expect(!model.undoAutoDecoration())
        #expect(model.scenery.first?.x == 6)
        model.clear()
        #expect(!model.undoAutoDecoration())
        var copy = TrackBlueprint.demo
        let first = try #require(TrackDecorator.additions(for: copy).first)
        copy.scenery = Array(repeating: first, count: RaceTuning.maxSceneryItems - 1)
        model.load(preset: copy)
        #expect(model.autoDecorate() == 1)
        #expect(model.scenery.last != first)
        #expect(model.autoDecorate() == 0)
        #expect(model.undoAutoDecoration())
        #expect(model.scenery == copy.scenery)
        model.load(preset: copy)
        #expect(!model.canUndoAutoDecoration)
    }

    @Test func everyChosenModelLoadsAndFitsItsClearance() async throws {
        for model in TrackDecorator.models.sorted() {
            let generated = await SceneryPlacer.entity(for: model)
            let prop = try #require(generated, "Could not load \(model)")
            let holder = Entity()
            holder.addChild(prop)
            let bounds = prop.visualBounds(relativeTo: holder)
            let radius = hypot(max(abs(bounds.min.x), abs(bounds.max.x)), max(abs(bounds.min.z), abs(bounds.max.z)))
            #expect(radius > 0 && radius <= TrackDecorator.radius(model), "\(model): radius \(radius)")
        }
    }
}
