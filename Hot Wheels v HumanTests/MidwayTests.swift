import Foundation
import RealityKit
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct MidwayTests {
    @Test func everyPieceHasGeometryThumbnailAndSeparateRaceAndEditorEntities() async throws {
        let shelf = try #require(DecorPaletteView.groups.first { $0.0 == "Midway" })
        #expect(shelf.2 == Midway.allCases.map(\.rawValue))
        for item in Midway.allCases {
            #expect(Bundle.main.url(forResource: "thumb-" + item.rawValue, withExtension: "png") != nil)
            let record = SceneryItem(model: item.rawValue, x: 0, z: 0, yaw: 0)
            let builder = await SceneryPlacer.spawn([record], tappable: true, highlight: 0)
            let race = await SceneryPlacer.spawn([record])
            let held = try #require(builder.children.first)
            let placed = try #require(race.children.first)
            #expect(held !== placed)
            #expect(SceneryPlacer.itemIndex(of: held) == 0)
            #expect(held.components[InputTargetComponent.self] != nil)
            #expect(placed.components[CollisionComponent.self] == nil)
            #expect(placed.components[InputTargetComponent.self] == nil)
            #expect(placed.position == .zero)
            #expect(placed.scale == SIMD3<Float>(repeating: 1))
            let bounds = placed.visualBounds(relativeTo: placed)
            #expect(bounds.extents.min() > 0)
            #expect(bounds.min.y >= -0.0001)
            #expect(bounds.max.y < 1.6)
        }
    }

    @Test func wheelCabinsStayLevelAndOtherRidesHaveIndependentPivots() throws {
        let wheel = try MidwayFactory.make(.wheel)
        let rim = try #require(wheel.children.first)
        let spin = try #require(rim.components[AmbientMotionComponent.self])
        #expect(spin.spinAxis == SIMD3<Float>(0,0,1))
        #expect(spin.spin != 0)
        #expect(rim.children.count == 8)
        for cabin in rim.children {
            let level = try #require(cabin.components[AmbientMotionComponent.self])
            #expect(level.spin == -spin.spin)
            #expect(level.spinAxis == spin.spinAxis)
        }
        for item in [Midway.carousel, .tower, .balloon] {
            let root = try MidwayFactory.make(item)
            let moving = try #require(root.children.first)
            let motion = try #require(moving.components[AmbientMotionComponent.self])
            #expect(motion.spin != 0 || motion.bobAmplitude > 0)
        }
    }

    @Test func editSnapRotateAndReloadDoNotChangeTheTrackOrOtherItems() throws {
        let start = TrackBlueprint.midwayDash.blueprint
        let model = TrackBuilderModel()
        model.load(preset: start)
        #expect(model.isRaceable)
        #expect(model.scenery.count <= RaceTuning.maxSceneryItems)
        #expect(Set(model.scenery.map(\.model)).isSuperset(of: Midway.allCases.map(\.rawValue)))
        let otherItems = model.scenery
        model.placingModel = Midway.carousel.rawValue
        model.placeScenery(atX: 0.81, z: -0.91)
        #expect(model.scenery.last?.x == 0.7)
        #expect(model.scenery.last?.z == -0.7)
        model.movingIndex = otherItems.count
        model.rotatePickedScenery()
        model.repaintPickedScenery()
        #expect(model.pickedFinish == .lagoon)
        model.moveScenery(atX: -1.52, z: 0.12)
        let last = try #require(model.scenery.last)
        #expect(last.finish == "lagoon")
        #expect(last.x == -1.4 && last.z == 0)
        #expect(abs(last.yaw - .pi / 2) < 0.001)
        let data = try JSONEncoder().encode(model.blueprint)
        let restored = TrackBuilderModel()
        restored.load(preset: try JSONDecoder().decode(TrackBlueprint.self, from: data))
        #expect(restored.blueprint == model.blueprint)
        #expect(restored.blueprint.segments == start.segments)
        restored.removeLastScenery()
        #expect(restored.scenery == otherItems)
        #expect(TrackBlueprint.starters.dropFirst(2).prefix(TrackBlueprint.presets.count).map(\.blueprint) == TrackBlueprint.presets.map(\.blueprint))
    }

    @Test func oldSavesDefaultToCarnivalAndRepaintingIsLocalAndReversible() throws {
        let old = Data(#"{"model":"midway-carousel","x":0,"z":0,"yaw":0}"#.utf8)
        let item = try JSONDecoder().decode(SceneryItem.self, from: old)
        var track = TrackBlueprint.demo
        let model = TrackBuilderModel()
        track.scenery = [item, item, SceneryItem(model: "taxi", x: 1, z: 0, yaw: 0)]
        model.load(preset: track)
        model.movingIndex = 0
        for finish in [Midway.Finish.lagoon, .twilight, .carnival] {
            model.repaintPickedScenery()
            #expect(model.pickedFinish == finish)
            #expect(model.scenery[1] == item)
        }
        #expect(model.scenery[0] == item)
        model.movingIndex = 2
        model.repaintPickedScenery()
        #expect(model.pickedFinish == nil)
        #expect(model.scenery == track.scenery)
    }

    @Test func pavementLinksToTheTownAndKiosksAreDestinations() async throws {
        let model = TrackBuilderModel()
        model.placingModel = "city-path-short"
        model.placeScenery(atX: 0, z: 0)
        model.placingModel = Midway.deck.rawValue
        model.placeScenery(atX: 0.33, z: 0.02)
        model.placeScenery(atX: 0.69, z: 0.04)
        model.placingModel = Midway.tickets.rawValue
        model.placeScenery(atX: 0.71, z: 0.68)
        model.placingModel = "person-b"
        model.placeScenery(atX: 0.33, z: 0.05)
        let cells = SceneryPlacer.pavementCells(in: model.scenery)
        #expect(cells == Set([SIMD2<Int32>(0,0), SIMD2(1,0), SIMD2(2,0)]))
        #expect(SceneryPlacer.handBuildingCells(in: model.scenery) == [SIMD2<Int32>(1,1)])
        #expect(SceneryPlacer.handStreetCells(in: model.scenery).isEmpty)
        let root = await SceneryPlacer.spawn(model.scenery)
        let visitor = try #require(root.findEntity(named: "decor-item-4"))
        #expect(visitor.components[PedestrianComponent.self] != nil)
    }
}
