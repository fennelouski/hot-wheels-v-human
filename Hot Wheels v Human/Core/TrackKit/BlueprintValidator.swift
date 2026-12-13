//
//  BlueprintValidator.swift
//  Hot Wheels v Human
//
//  Rules a track must pass before it gets built. Reasons are kid-readable —
//  the TrackBuilder UI (Phase 5) makes invalid moves impossible, so these
//  mostly guard the wire (PRD §6.5 blueprintRejected).
//

import Foundation
import simd

nonisolated struct ValidationResult: Equatable, Sendable {
    var isValid: Bool { reasons.isEmpty }
    var reasons: [String]
}

// Pure value-in/value-out, and RandomTrackGenerator is `nonisolated` — without
// this it inherits MainActor from SWIFT_DEFAULT_ACTOR_ISOLATION and the
// generator can't call it. Same reason RaceTuning is nonisolated.
nonisolated enum BlueprintValidator {

    /// `requireEnding: false` = mid-build structural check (TrackBuilder):
    /// everything except "has a finish or closes the circuit".
    static func validate(_ blueprint: TrackBlueprint, requireEnding: Bool = true) -> ValidationResult {
        var reasons: [String] = []

        guard !blueprint.segments.isEmpty else {
            return ValidationResult(reasons: ["The track is empty — add some pieces!"])
        }
        if blueprint.segments.count > RaceTuning.maxTrackPieces {
            reasons.append("Whoa, that's too many pieces! The max is \(RaceTuning.maxTrackPieces).")
        }
        if blueprint.segments.enumerated().contains(where: { $0.offset != $0.element.index }) {
            reasons.append("The track pieces are out of order.")
        }

        let starts = blueprint.segments.filter { $0.type == .startGate }
        if starts.count != 1 {
            reasons.append(starts.isEmpty ? "Every track needs a start gate."
                                          : "Only one start gate allowed.")
        } else if blueprint.segments.first?.type != .startGate {
            reasons.append("The start gate has to be the first piece.")
        }

        let finishes = blueprint.segments.filter { $0.type == .finishGate }
        if finishes.count > 1 {
            reasons.append("Only one finish gate allowed.")
        }

        // Portals travel in pairs, IN then OUT, back to back — the gap
        // between them IS the teleport, so nothing may sit inside it.
        for (i, segment) in blueprint.segments.enumerated() {
            if segment.type == .portalIn,
               i + 1 >= blueprint.segments.count
                   || blueprint.segments[i + 1].type != .portalOut {
                reasons.append("A portal needs its exit ring right after it.")
                break
            }
            if segment.type == .portalOut,
               i == 0 || blueprint.segments[i - 1].type != .portalIn {
                reasons.append("A portal exit needs its entry ring right before it.")
                break
            }
        }

        let layout = TrackLayoutSolver.solve(blueprint)

        // A race ends at a finish gate (sprint) or back at the start (circuit).
        let endsAtFinish = blueprint.segments.last?.type == .finishGate
        if finishes.count == 1 && !endsAtFinish {
            reasons.append("The finish gate has to be the last piece.")
        }
        if requireEnding && finishes.isEmpty && !layout.isClosedCircuit {
            reasons.append("The track needs a finish gate, or to loop back to the start.")
        }

        // No "can't go underground" rule: digging is a FEATURE. A hillDown
        // from ground level goes underground, the terrain mounds a hill
        // over the buried run, and the ground fades when it hides a car
        // (ArenaEnvironment.GroundFadeSystem). Negative levels are just
        // levels.

        // Footprint overlap at the same elevation level. Rects are shrunk a
        // hair so touching edges (which is the whole point) don't count.
        //
        // The full-width loop owns its complete swept footprint. Only
        // historic zero-run rings were designed to overlap their neighbours.
        let rects = layout.pieces
            .filter { $0.definition.modelName != PieceCatalog.legacyRing.modelName }
            .map { piece in
                let entry = piece.entryLevel
                let exit = entry + piece.definition.elevationDelta
                let wide = piece.definition.modelName == WideLoop.model
                // Include the crown and the next partially occupied level.
                // Otherwise an upper crossing can cut through the ring.
                let rise = wide ? Int(ceil(2 * WideLoop.radius / RaceTuning.elevationLevelHeight)) : 0
                return (level: entry, rect: piece.worldFootprint, number: piece.index + 1,
                        wide: wide, levels: min(entry,exit)...max(exit,entry + rise))
            }
        let epsilon: Float = 0.02
        outer: for i in 0..<rects.count {
            for j in (i + 1)..<rects.count {
                let checkVolume = rects[i].wide || rects[j].wide
                guard checkVolume ? rects[i].levels.overlaps(rects[j].levels)
                                  : rects[i].level == rects[j].level else { continue }
                let a = rects[i].rect, b = rects[j].rect
                if a.minX + epsilon < b.maxX && b.minX + epsilon < a.maxX
                    && a.minZ + epsilon < b.maxZ && b.minZ + epsilon < a.maxZ {
                    reasons.append("Pieces \(rects[i].number) and \(rects[j].number) are on top of each other.")
                    break outer
                }
            }
        }

        return ValidationResult(reasons: reasons)
    }
}
