import Foundation
import SwiftData

/// Keep unfinished builds in the same library without presenting them to a
/// race picker. Old releases decode only ordinary TrackBlueprint payloads,
/// so an unfinished build is safely skipped until its first playable save.
private nonisolated struct WorkInProgress: Codable {
    let unfinishedTrack: TrackBlueprint
}

extension TrackBlueprintRecord {
    var editableTrack: TrackBlueprint? {
        if let blueprint { return blueprint }
        return try? JSONDecoder().decode(WorkInProgress.self, from: blueprintData).unfinishedTrack
    }
}

@MainActor
enum TrackEditorLibrary {
    static let minimumRecoveryPieces = 12

    static func title(for track: TrackBlueprint, requested: String, excluding id: UUID?,
                      in context: ModelContext) throws -> String {
        let given = requested.trimmingCharacters(in: .whitespacesAndNewlines)
        if !given.isEmpty { return given }
        let world = ArenaEnvironment.theme(named: track.worldTheme, for: track.trackId).displayName
        let parts = track.segments.map(\.type)
        let feature: String
        if parts.contains(.portalIn) { feature = "Warp" }
        else if parts.contains(where: \.isLoop) { feature = "Loop" }
        else if parts.contains(.rampJump) { feature = "Flight" }
        else if parts.contains(.hillUp) || parts.contains(.hillDown) { feature = "Heights" }
        else if parts.contains(.curve90L) || parts.contains(.curve90R) || parts.contains(.curveLarge) {
            feature = "Bends"
        } else { feature = "Dash" }
        let base = "\(world) \(feature)"
        var used = Set(TrackBlueprint.starters.map { $0.name.lowercased() })
        for row in try context.fetch(FetchDescriptor<TrackBlueprintRecord>()) where row.id != id {
            used.insert(row.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
        var candidate = base
        var suffix = 2
        while used.contains(candidate.lowercased()) {
            candidate = "\(base) \(suffix)"
            suffix += 1
        }
        return candidate
    }

    enum Failure: Error { case stale, invalid }

    /// A title isn't identity. A stale/deleted destination must not be
    /// silently recreated, and an unfinished save must not replace a race.
    static func store(_ track: TrackBlueprint, requested: String, replacing source: TrackBlueprint?,
                      originalName: String, in context: ModelContext) throws -> (name: String, track: TrackBlueprint) {
        guard BlueprintValidator.validate(track, requireEnding: false).isValid else { throw Failure.invalid }
        let playable = BlueprintValidator.validate(track).isValid
        let keepFinished = !playable && source.map { BlueprintValidator.validate($0).isValid } == true
        var result = track
        let destination: TrackBlueprintRecord?
        if let source, !keepFinished {
            let id = source.trackId
            let query = FetchDescriptor<TrackBlueprintRecord>(predicate: #Predicate { $0.id == id })
            guard id == track.trackId, let row = try context.fetch(query).first,
                  row.name == originalName, row.editableTrack == source else { throw Failure.stale }
            destination = row
        } else {
            destination = nil
            // A scratch build owns a fresh UUID already. Preserve it so that
            // the surprise world, seeded by that ID, stays exactly the same.
            let id = track.trackId
            let query = FetchDescriptor<TrackBlueprintRecord>(predicate: #Predicate { $0.id == id })
            if keepFinished || id == TrackBlueprint.demo.trackId ||
                TrackBlueprint.starters.contains(where: { $0.blueprint.trackId == id }) {
                result.trackId = UUID()
                result.worldTheme = RaceTuning.resolvedThemeName(track.worldTheme, for: id)
            } else if try context.fetchCount(query) != 0 {
                throw Failure.stale
            }
        }
        let name = try title(for: result, requested: requested, excluding: destination?.id, in: context)
        let data = try playable ? JSONEncoder().encode(result)
                                : JSONEncoder().encode(WorkInProgress(unfinishedTrack: result))
        if let destination {
            if destination.name == name, destination.editableTrack == result { return (name, result) }
            let previous = destination.blueprintData
            destination.name = name
            destination.blueprintData = data
            do { try context.save() }
            catch {
                destination.name = originalName
                destination.blueprintData = previous
                throw error
            }
        } else {
            let row = try TrackBlueprintRecord(name: name, blueprint: result)
            if !playable { row.blueprintData = data }
            context.insert(row)
            do { try context.save() }
            catch {
                context.delete(row)
                throw error
            }
        }
        return (name, result)
    }
}
