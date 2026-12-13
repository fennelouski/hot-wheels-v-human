#if os(tvOS)
import Foundation
import SwiftData

/// TV-only edit history. Back removes things placed in this draft, never a
/// camera move, paint change, or part that was already in a loaded course.
@MainActor
struct TVTrackDraft {
    private enum Addition: Equatable {
        case road(endingAtCount: Int)
        case decoration(UUID)
        case generated(batchID: UUID)
    }

    private var additions: [Addition] = []
    private var baseline: TrackBlueprint?
    private var savedSource: TrackBlueprint?
    private var originalName = ""

    mutating func beginIfNeeded(_ model: TrackBuilderModel) {
        if baseline == nil { begin(model) }
    }

    mutating func begin(_ model: TrackBuilderModel, name: String = "", source: TrackBlueprint? = nil) {
        additions.removeAll()
        baseline = model.blueprint
        savedSource = source
        originalName = name
    }

    func hasChanges(_ model: TrackBuilderModel, name: String) -> Bool {
        baseline != model.blueprint || originalName != name
    }

    func isSaved(_ model: TrackBuilderModel, name: String) -> Bool {
        savedSource != nil && !hasChanges(model, name: name)
    }

    mutating func forgetDeletedTrack(_ id: UUID, in model: TrackBuilderModel) {
        guard savedSource?.trackId == id else { return }
        savedSource = nil
        var detached = model.blueprint
        detached.trackId = UUID()
        detached.worldTheme = RaceTuning.resolvedThemeName(detached.worldTheme, for: id)
        model.adoptSavedIdentity(detached)
    }

    mutating func append(_ type: PieceType, to model: TrackBuilderModel) {
        let before = model.types.count
        if type == .portalIn { model.appendPortal() } else { model.append(type) }
        if model.types.count > before {
            additions.append(.road(endingAtCount: model.types.count))
        }
    }

    mutating func placeDecoration(_ model: TrackBuilderModel, at point: SIMD2<Float>) {
        let count = model.scenery.count
        model.placeScenery(atX: point.x, z: point.y)
        if model.scenery.count > count, let choice = model.decorationChoices.last {
            additions.append(.decoration(choice.id))
        }
    }

    mutating func autoDecorate(_ model: TrackBuilderModel) -> Int {
        let prior = model.lastAutoDecorationID
        let count = model.autoDecorate()
        if let batch = model.lastAutoDecorationID, batch != prior {
            additions.append(.generated(batchID: batch))
        }
        return count
    }

    func lastIsBatch(_ model: TrackBuilderModel) -> Bool {
        guard case .generated(let lastID) = additions.last,
              model.lastAutoDecorationID == lastID else { return false }
        return model.canUndoAutoDecoration
    }

    mutating func undoBatch(_ model: TrackBuilderModel) {
        guard let id = model.lastAutoDecorationID, model.undoAutoDecoration() else { return }
        additions.removeAll { $0 == .generated(batchID: id) }
    }

    // Manual removals remain available for editing an existing track. Retire
    // their history entries even when roads and decorations are interleaved.
    mutating func removeRoad(_ model: TrackBuilderModel) {
        let last = Addition.road(endingAtCount: model.types.count)
        additions.removeAll { $0 == last }
        model.removeLast()
    }

    mutating func removeDecoration(_ model: TrackBuilderModel, index: Int) {
        guard model.scenery.indices.contains(index) else { return }
        let item = Addition.decoration(model.decorationChoices[index].id)
        additions.removeAll { $0 == item }
        model.movingIndex = index
        model.removePickedScenery()
    }

    mutating func undoAddition(_ model: TrackBuilderModel) -> Bool {
        guard let last = additions.popLast() else { return false }
        switch last {
        case .generated(let lastID):
            // Never undo across a subsequent hand edit to a generated item.
            // Retire the stale action instead of silently deleting another.
            if model.lastAutoDecorationID == lastID { model.undoAutoDecoration() }
        case .road(let count):
            guard model.types.count == count else { return false }
            model.removeLast() // A portal pair is a single edit.
        case .decoration(let id):
            guard let item = model.decorationChoices.first(where: { $0.id == id }) else { return false }
            model.movingIndex = item.index
            model.removePickedScenery()
        }
        return true
    }

    var savedName: String { originalName }

    mutating func save(_ model: TrackBuilderModel, named name: String, into context: ModelContext,
                       appModel: AppModel, forPreview: Bool = false) -> Bool {
        guard model.isRaceable, model.placingPortalIndex == nil,
              let saved = try? TrackEditorLibrary.store(model.blueprint, requested: name,
                replacing: savedSource, originalName: originalName, in: context) else { return false }
        model.adoptSavedIdentity(saved.track)
        appModel.selectedBlueprint = saved.track
        TrackEditorSelection.didSave(saved.track, profile: appModel.selectedProfile?.id)

        // Racing is a checkpoint, not the end of an editing session. Back
        // after returning to the editor can still undo the last placement.
        if !forPreview {
            additions.removeAll()
            SoundBank.shared.play("track_save_stamp")
        }
        baseline = saved.track
        originalName = saved.name
        savedSource = saved.track
        return true
    }

    /// Called only by the destructive confirmation. Never drop the current
    /// build when its recovery save fails. A draft cannot become the active race.
    mutating func clear(_ model: TrackBuilderModel, named name: String,
                        into context: ModelContext, appModel: AppModel) -> Bool {
        if model.types.count >= TrackEditorLibrary.minimumRecoveryPieces {
            if model.isRaceable {
                guard save(model, named: name, into: context, appModel: appModel) else { return false }
            } else {
                do {
                    _ = try TrackEditorLibrary.store(model.blueprint, requested: name,
                        replacing: savedSource, originalName: originalName, in: context)
                } catch { return false }
            }
        }
        model.clear()
        begin(model)
        return true
    }
}
#endif
