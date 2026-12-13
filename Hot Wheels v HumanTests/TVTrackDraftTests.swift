#if os(tvOS)
import Foundation
import SwiftData
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct TVTrackDraftTests {
    @Test func autoDecorationIsOneActionAmongRoadAndManualPlacements() {
        let model = TrackBuilderModel()
        var draft = TVTrackDraft()
        model.load(preset: .demo)
        draft.begin(model)
        let original = model.blueprint
        let count = draft.autoDecorate(model)
        #expect(count > 0)
        #expect(draft.autoDecorate(model) == 0)
        #expect(draft.lastIsBatch(model))
        let dressed = model.blueprint
        model.placingModel = "street-straight"
        draft.placeDecoration(model, at: [2, 4])
        model.placingModel = nil
        #expect(!draft.lastIsBatch(model))
        #expect(draft.undoAddition(model) == true)
        #expect(model.blueprint == dressed)
        #expect(draft.undoAddition(model) == true)
        #expect(model.blueprint == original)
        #expect(draft.undoAddition(model) == false)
        #expect(draft.autoDecorate(model) == count)
        draft.undoBatch(model)
        #expect(model.blueprint == original)
        #expect(draft.undoAddition(model) == false)
    }

    @Test func fullSceneryBoxCanStillSculptAndUndoTerrainOnBack() {
        let model = TrackBuilderModel()
        var preset = TrackBlueprint.demo
        preset.worldTheme = "candy"
        preset.scenery = Array(repeating: .init(model: "food-cake", x: -10, z: -10, yaw: 0),
                               count: RaceTuning.maxSceneryItems)
        model.load(preset: preset)
        var draft = TVTrackDraft()
        draft.begin(model)
        #expect(draft.autoDecorate(model) == 0)
        #expect(model.terrainDressed && draft.lastIsBatch(model))
        #expect(draft.undoAddition(model) == true)
        #expect(model.blueprint == preset)
    }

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
        draft.forgetDeletedTrack(id, in: model)
        #expect(!draft.isSaved(model, name: "First"))
        #expect(draft.save(model, named: "New", into: context, appModel: app) == true)
        #expect(model.blueprint.trackId != id)
        #expect(try context.fetchCount(FetchDescriptor<TrackBlueprintRecord>()) == 1)
    }

    @Test func onlyPlayableSavesBecomeRaceDayPicksAndNamesAreStable() throws {
        let db = try ModelContainer(for: TrackBlueprintRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = db.mainContext, app = AppModel()
        let owner = KidProfile(id: UUID(), name: "A", colorHex: "#123456")
        app.selectedProfile = owner
        defer { TrackEditorSelection.clear(profile: owner.id) }
        let editor = TrackBuilderModel()
        var draft = TVTrackDraft()
        draft.begin(editor)
        for _ in 0..<11 { draft.append(.straight, to: editor) }
        editor.selectWorld("winter")
        draft.append(.finishGate, to: editor)
        let race = editor.blueprint
        #expect(draft.save(editor, named: " ", into: context, appModel: app, forPreview: true) == true)
        #expect(draft.savedName == "Winter Dash")
        #expect(race == editor.blueprint && race == app.selectedBlueprint)
        #expect(draft.save(editor, named: draft.savedName, into: context, appModel: app, forPreview: true) == true)
        #expect(try context.fetchCount(FetchDescriptor<TrackBlueprintRecord>()) == 1)
        #expect(draft.undoAddition(editor) == true)
        #expect(editor.types.count == 12 && !editor.isRaceable)
        let partial = editor.blueprint
        #expect(draft.clear(editor, named: draft.savedName, into: context, appModel: app) == true)
        #expect(editor.types == [.startGate] && editor.blueprint.trackId != race.trackId)
        #expect(app.selectedBlueprint == race)
        #expect(TrackEditorSelection.recentIDs(profile: owner.id) == [race.trackId])
        let library = try ModelContext(db).fetch(FetchDescriptor<TrackBlueprintRecord>())
        #expect(library.count == 2)
        #expect(library.compactMap(\.blueprint) == [race])
        let unfinished = try #require(library.first { $0.id != race.trackId }?.editableTrack)
        #expect(unfinished.segments == partial.segments && unfinished.worldTheme == "winter")
        editor.load(preset: unfinished)
        draft.begin(editor, name: "Winter Dash", source: unfinished)
        draft.append(.curve90R, to: editor)
        draft.append(.finishGate, to: editor)
        #expect(draft.save(editor, named: "  Ice bend  ", into: context, appModel: app) == true)
        #expect(draft.savedName == "Ice bend")
        #expect(TrackEditorSelection.recentIDs(profile: owner.id) == [unfinished.trackId, race.trackId])
        #expect(try context.fetchCount(FetchDescriptor<TrackBlueprintRecord>()) == 2)
        let next = try TrackEditorLibrary.title(for: race, requested: "", excluding: nil, in: context)
        #expect(next == "Winter Dash 2")
    }

    @Test func recoveryThresholdAndStaleSaveNeverEraseTheCanvas() throws {
        let db = try ModelContainer(for: TrackBlueprintRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = db.mainContext, app = AppModel()
        let model = TrackBuilderModel()
        var draft = TVTrackDraft()
        draft.begin(model)
        for _ in 0..<10 { draft.append(.straight, to: model) }
        #expect(model.types.count == 11)
        #expect(draft.clear(model, named: "", into: context, appModel: app) == true)
        #expect(try context.fetchCount(FetchDescriptor<TrackBlueprintRecord>()) == 0)
        for _ in 0..<10 { draft.append(.straight, to: model) }
        draft.append(.finishGate, to: model)
        let ready = model.blueprint
        #expect(draft.clear(model, named: "The dash", into: context, appModel: app) == true)
        let stored = try #require(context.fetch(FetchDescriptor<TrackBlueprintRecord>()).first)
        #expect(stored.blueprint == ready)
        #expect(model.types.count == 1 && model.blueprint.trackId != stored.id)
        model.load(preset: ready)
        draft.begin(model, name: stored.name, source: ready)
        stored.name = "Another session"
        try context.save()
        model.toggleGhost(at: 1)
        let changed = model.blueprint
        #expect(draft.clear(model, named: "The dash", into: context, appModel: app) == false)
        #expect(model.blueprint == changed)
        #expect(stored.blueprint == ready && stored.name == "Another session")
    }
}
#endif
