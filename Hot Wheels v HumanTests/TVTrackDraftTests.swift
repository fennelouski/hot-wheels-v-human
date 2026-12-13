#if os(tvOS)
import Foundation
import SwiftData
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct TVTrackDraftTests {
    @Test func backUndoesInterleavedPlacementsNotOtherEdits() {
        let model = TrackBuilderModel()
        var draft = TVTrackDraft()
        draft.begin(model)
        draft.append(.straight, to: model)
        model.placingModel = "street-straight"
        draft.placeDecoration(model, at: [2, 4])
        model.placingModel = nil
        model.placingGhost = true
        draft.append(.portalIn, to: model)
        model.cancelPortalPlacement()
        model.paintPiece(1, RoadStyle(road: .mint))
        model.selectWorld("town")
        #expect(draft.undoAddition(model) == true)
        #expect(model.types == [.startGate, .straight])
        #expect(model.scenery.count == 1 && model.portalExits.isEmpty && model.ghostIndices.isEmpty)
        #expect(draft.undoAddition(model) == true)
        #expect(model.scenery.isEmpty && model.pieceStyle(1).road == .mint)
        #expect(model.worldTheme == "town")
        #expect(draft.undoAddition(model) == true)
        #expect(draft.undoAddition(model) == false)
        #expect(model.types == [.startGate])
        #expect(draft.hasChanges(model, name: ""))
    }

    @Test func manualUndoAndFailedPlacementDoNotLeavePhantomBackSteps() {
        let model = TrackBuilderModel()
        var draft = TVTrackDraft()
        model.load(preset: .demo)
        draft.begin(model)
        draft.append(.straight, to: model) // blocked by existing finish
        #expect(draft.undoAddition(model) == false)
        draft.removeRoad(model)
        draft.append(.straight, to: model)
        model.placingModel = "street-straight"
        draft.placeDecoration(model, at: [2, 4])
        draft.placeDecoration(model, at: [4, 4])
        draft.removeDecoration(model, index: 0)
        draft.removeRoad(model)
        #expect(draft.undoAddition(model) == true)
        #expect(model.scenery.isEmpty)
        #expect(draft.undoAddition(model) == false)
        #expect(model.types == TrackBlueprint.demo.segments.dropLast().map(\.type))
    }

    @Test func saveForksOnceThenUpdatesByIdentityEvenWhenNamesCollide() throws {
        let db = try ModelContainer(for: TrackBlueprintRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = db.mainContext, app = AppModel()
        let factory = TrackBlueprint.skyweaver.blueprint
        let model = TrackBuilderModel()
        var draft = TVTrackDraft()
        for _ in 0..<2 {
            model.load(preset: factory)
            draft.begin(model, name: "Race")
            #expect(draft.save(model, named: "Race", into: context, appModel: app) == true)
            #expect(model.blueprint.trackId != factory.trackId)
        }
        let id = model.blueprint.trackId
        model.paintPiece(1, RoadStyle(road: .mint))
        #expect(draft.save(model, named: "Race", into: context, appModel: app) == true)
        #expect(model.blueprint.trackId == id)
        let records = try context.fetch(FetchDescriptor<TrackBlueprintRecord>())
        #expect(records.count == 2)
        let old = try #require(records.first { $0.id != id }?.blueprint)
        let mine = try #require(records.first { $0.id == id }?.blueprint)
        #expect(old.segments == factory.segments)
        #expect(mine == app.selectedBlueprint && mine == model.blueprint)
        model.load(preset: mine)
        draft.begin(model, name: "Race", source: mine)
        model.toggleWorldEmpty()
        #expect(draft.save(model, named: "Renamed", into: context, appModel: app) == true)
        let saved = try ModelContext(db).fetch(FetchDescriptor<TrackBlueprintRecord>())
        #expect(saved.count == 2)
        #expect(saved.first { $0.id == id && $0.name == "Renamed" }?.blueprint == model.blueprint)
        #expect(saved.first { $0.id != id }?.blueprint == old)
        #expect(TrackBlueprint.skyweaver.blueprint == factory)
    }

    @Test func staleOrDeletedRecordDoesNotClobberAnotherSave() throws {
        let db = try ModelContainer(for: TrackBlueprintRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = db.mainContext, app = AppModel()
        let model = TrackBuilderModel()
        var draft = TVTrackDraft()
        model.load(preset: .demo)
        draft.begin(model)
        #expect(draft.save(model, named: "First", into: context, appModel: app) == true)
        let record = try #require(context.fetch(FetchDescriptor<TrackBlueprintRecord>()).first)
        let id = record.id
        record.name = "Another edit"
        try context.save()
        #expect(draft.save(model, named: "First", into: context, appModel: app) == false)
        #expect(record.name == "Another edit")
        context.delete(record)
        try context.save()
        draft.forgetDeletedTrack(id)
        #expect(!draft.isSaved(model, name: "First"))
        #expect(draft.save(model, named: "New", into: context, appModel: app) == true)
        #expect(model.blueprint.trackId != id)
        #expect(try context.fetchCount(FetchDescriptor<TrackBlueprintRecord>()) == 1)
    }
}
#endif
