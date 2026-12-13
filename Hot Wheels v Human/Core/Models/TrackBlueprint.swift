//
//  TrackBlueprint.swift
//  Hot Wheels v Human
//
//  The wire format for a track: an ordered list of piece types.
//  No rotations, no positions — TrackLayoutSolver derives all of that,
//  so invalid geometry data cannot exist (PRD §4).
//

import Foundation

/// Value semantics make one undo restore the road and every local accent.
/// Missing fields on old tracks keep the kit finish and stock stunt marks.
nonisolated struct RoadStyle: Codable, Hashable, Sendable {
    enum Paint: String, Codable, CaseIterable, Sendable {
        case orange, cherry, lemon, mint, ocean, violet, chalk, ink
        var rgb: UInt32 {
            switch self {
            case .orange: 0xFA5E0B
            case .cherry: 0xDE2346
            case .lemon: 0xFFCE2F
            case .mint: 0x14C6AE
            case .ocean: 0x1953C7
            case .violet: 0x884DD7
            case .chalk: 0xFFF4D8
            case .ink: 0x15213E
            }
        }
        var contrast: Self { switch self {
        case .orange, .lemon, .mint, .chalk: .ink
        default: .chalk
        } }
    }
    enum Lines: String, Codable, CaseIterable, Sendable { case off, center, edges, twin }
    enum Decal: String, Codable, CaseIterable, Sendable { case auto, off, arrows, checks, bolt }
    var road: Paint = .orange
    var guardrail: Paint = .orange
    var support: Paint?
    var lines: Lines = .off
    var decal: Decal = .auto
}

nonisolated struct SegmentSpec: Codable, Equatable, Sendable {
    var index: Int
    var type: PieceType
    /// Where a `portalOut` piece lands (world ground coords) — the one
    /// place a position rides the wire, because a portal exit is the one
    /// piece that DOESN'T attach to the previous piece. Additive optional;
    /// nil on a portalOut means "continue the chain" (plain straight).
    var portalX: Float?
    var portalZ: Float?
    /// Ghost piece: the track is all still there — collision, spline,
    /// checkpoints — but the arena can make the model vanish, so the car
    /// drives on thin air. Additive optional; nil = a normal, solid piece.
    var isGhost: Bool?
    /// Missing on historical zero-run rings. Never silently move a saved
    /// turn, crossing, finish line or portal to accommodate a longer mould.
    var wideLoop: Bool?
    var roadOverride: RoadStyle?

    init(index: Int, type: PieceType, portalX: Float? = nil, portalZ: Float? = nil,
         isGhost: Bool? = nil) {
        self.index = index
        self.type = type
        self.portalX = portalX
        self.portalZ = portalZ
        self.isGhost = isGhost
        self.wideLoop = type.isLoop ? true : nil
    }
}

/// One hand-placed decoration: any prop model from any world, dropped at
/// (x, z) on the ground. Cosmetic only — no collision, no validation.
nonisolated struct SceneryItem: Codable, Equatable, Hashable, Sendable {
    var model: String
    var x: Float
    var z: Float
    var yaw: Float
    /// Nil preserves original artwork and the original save format. Unknown
    /// finishes fall back to the default paint instead of losing a track.
    var finish: String?
    /// World dressing can use larger props for focal landmarks. Unset
    /// keeps handmade props and older saves at their original size.
    var sceneScale: Float? = nil

    var visualScale: Float {
        guard let sceneScale, sceneScale.isFinite else { return 1 }
        return max(0.75, min(2.8, sceneScale))
    }
}

nonisolated struct TrackBlueprint: Codable, Equatable, Sendable {
    var trackId: UUID
    var lanes: Int
    var segments: [SegmentSpec]
    /// Picked world (ArenaEnvironment theme name, e.g. "city"). Additive
    /// optional — old peers decode; nil = auto-pick from trackId hash.
    var worldTheme: String?
    /// Hand-placed decorations. Additive optional, same deal as worldTheme.
    var scenery: [SceneryItem]?
    /// Empty world: keep the theme's sky/ground/terrain, skip all the
    /// auto-placed stuff — the kid designs everything. Additive optional.
    var worldEmpty: Bool?
    /// Explicit terrain dressing is stored separately from theme and scenery.
    var terrainDressed: Bool? = nil
    /// Optional molded parts and printed markings on a starter. This follows
    /// Save a copy independently of its ID; unknown finishes use stock pieces.
    var trackFinish: String?
    var roadStyle: RoadStyle?

    /// Phase 1 hardcoded demo: straight–loop–curve–finish (BUILD-ORDER P1 DoD).
    static let demo = TrackBlueprint(
        trackId: UUID(uuidString: "DE300000-0000-0000-0000-000000000001")!,
        lanes: 2,
        segments: [
            SegmentSpec(index: 0, type: .startGate),
            SegmentSpec(index: 1, type: .straight),
            SegmentSpec(index: 2, type: .loop),
            SegmentSpec(index: 3, type: .curve90R),
            SegmentSpec(index: 4, type: .finishGate),
        ]
    )
}
