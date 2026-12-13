#if os(tvOS)
import Foundation
import SwiftData

/// Stable references only. A repainted car or rebuilt course must come from
/// the garage at the next login, never from a second copy of the design.
enum TVRaceSelection {
    private static func key(_ profile: UUID) -> String {
        "tv.lastRace.\(profile.uuidString)"
    }

    static func clear(profile: UUID) {
        HWTestSession.defaults.removeObject(forKey: key(profile))
        TrackEditorSelection.clear(profile: profile)
    }

    static func restore(profile: UUID, in context: ModelContext, app: AppModel) {
        let picks = HWTestSession.defaults.dictionary(forKey: key(profile)) as? [String: String]
        app.selectedDesign = picks?["car"].flatMap(UUID.init).flatMap { id in
            context.carRecord(id)?.design ?? CarDesign.presets.first { $0.id == id }
        }
        app.selectedBlueprint = picks?["track"].flatMap(UUID.init).flatMap { id in
            let query = FetchDescriptor<TrackBlueprintRecord>(predicate: #Predicate { $0.id == id })
            return (try? context.fetch(query).first?.blueprint)
                ?? TrackBlueprint.starters.first { $0.blueprint.trackId == id }?.blueprint
        }
        app.playerTwoDesign = nil
    }

    static func driver(for owner: KidProfileRecord, in context: ModelContext) -> DriverProfile? {
        guard let id = owner.lastUsedDriverID else { return nil }
        let profile = owner.id
        let query = FetchDescriptor<DriverProfileRecord>(
            predicate: #Predicate { $0.id == id && $0.ownerProfileID == profile })
        return (try? context.fetch(query).first?.profile) ?? DriverProfile.presets.first { $0.id == id }
    }

    /// Only Start Race commits the draft. A guest can play without writing
    /// to someone else's profile. Never persist the stamped car over its paint.
    static func remember(car: CarDesign, driver: DriverProfile, track: TrackBlueprint,
                         in context: ModelContext, app: AppModel) throws {
        guard let profile = app.selectedProfile?.id else { return }
        let query = FetchDescriptor<KidProfileRecord>(predicate: #Predicate { $0.id == profile })
        guard let owner = try context.fetch(query).first else { throw SelectionError.profileMissing }
        let previous = owner.lastUsedDriverID
        owner.lastUsedDriverID = driver.id
        do { try context.save() }
        catch {
            owner.lastUsedDriverID = previous
            throw error
        }
        HWTestSession.defaults.set(["car": car.id.uuidString, "track": track.trackId.uuidString],
                                   forKey: key(profile))
        app.selectedDesign = car
        app.selectedDriver = driver
        app.selectedBlueprint = track
    }

    private enum SelectionError: Error { case profileMissing }
}
#endif
