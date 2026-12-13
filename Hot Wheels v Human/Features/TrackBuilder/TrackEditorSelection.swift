import Foundation

/// Only the ordering lives outside SwiftData. The library remains the source of
/// truth for geometry, names, and whether a track still exists and is playable.
@MainActor
enum TrackEditorSelection {
    private static func key(_ profile: UUID?) -> String {
        "trackEditor.recent.\(profile?.uuidString ?? "guest")"
    }

    static func recentIDs(profile: UUID?) -> [UUID] {
        (HWTestSession.defaults.stringArray(forKey: key(profile)) ?? []).compactMap(UUID.init)
    }

    /// Call only after a successful editor save, never while browsing or racing.
    static func didSave(_ blueprint: TrackBlueprint, profile: UUID?) {
        guard BlueprintValidator.validate(blueprint).isValid else { return }
        var ids = recentIDs(profile: profile)
        guard ids.first != blueprint.trackId else { return }
        ids.removeAll { $0 == blueprint.trackId }
        ids.insert(blueprint.trackId, at: 0)
        HWTestSession.defaults.set(ids.map(\.uuidString), forKey: key(profile))
    }

    static func clear(profile: UUID?) {
        HWTestSession.defaults.removeObject(forKey: key(profile))
    }
}
