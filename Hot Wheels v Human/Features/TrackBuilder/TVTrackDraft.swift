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

    mutating func forgetDeletedTrack(_ id: UUID) {
        if savedSource?.trackId == id { savedSource = nil }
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

    /// New builds and presets fork once. Only a loaded or explicitly saved
    /// record is writable; matching a title alone never establishes ownership.
    mutating func save(_ model: TrackBuilderModel, named name: String, into context: ModelContext,
                       appModel: AppModel) -> Bool {
        guard model.isRaceable, model.placingPortalIndex == nil else { return false }
        if let source = savedSource {
            let id = source.trackId
            let query = FetchDescriptor<TrackBlueprintRecord>(predicate: #Predicate { $0.id == id })
            let blueprint = model.blueprint
            guard blueprint.trackId == id,
                  let record = try? context.fetch(query).first,
                  record.name == originalName, record.blueprint == source,
                  let data = try? JSONEncoder().encode(blueprint) else { return false }
            let previous = record.blueprintData
            record.name = name
            record.blueprintData = data
            do { try context.save() }
            catch {
                record.name = originalName
                record.blueprintData = previous
                return false
            }
            appModel.selectedBlueprint = blueprint
            SoundBank.shared.play("track_save_stamp")
        } else {
            guard model.save(named: name, into: context, appModel: appModel) else { return false }
        }
        begin(model, name: name, source: model.blueprint)
        return true
    }
}
#endif
