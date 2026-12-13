import Foundation

/// Mechanics derived once per layout, shared by all cars on the grid.
/// The same course also drives deterministic rail tests off-screen.
struct RailCourse {
    let loopRanges: [ClosedRange<Int>]
    let jumps: [JumpZone]
    let speedKicks: [Int: Float]

    init(layout: TrackLayout) {
        // Waypoint ranges covering loop pieces, for the loop motor.
        let starts = layout.lanes.pieceStartIndices
        loopRanges = layout.pieces.enumerated().compactMap { pi, piece in
            guard case .verticalLoop = piece.definition.shape else { return nil }
            let end = pi + 1 < starts.count ? starts[pi + 1] : layout.lanes.center.count - 1
            return starts[pi]...end
        }
        // Jump pieces: boost + big air, landing in the next piece when it's
        // flat-ish (a straight or a hill); otherwise touch down at the seam.
        let pieceEnd = { (pi: Int) in
            pi + 1 < starts.count ? starts[pi + 1] : layout.lanes.center.count - 1
        }
        jumps = layout.pieces.enumerated().compactMap { pi, piece in
            guard piece.definition.type == .rampJump else { return nil }
            var landBy = pieceEnd(pi)
            if pi + 1 < layout.pieces.count {
                switch layout.pieces[pi + 1].definition.shape {
                case .line, .profiled: landBy = pieceEnd(pi + 1)
                default: break
                }
            }
            return JumpZone(launch: starts[pi]...pieceEnd(pi), landBy: landBy)
        }
        // Downhill tiles each kick the speed up on entry, every consecutive
        // one a bit less than the last (geometric — converges, never caps).
        var speedKicks: [Int: Float] = [:]
        var run = 0
        for (pi, piece) in layout.pieces.enumerated() {
            guard piece.definition.type == .hillDown else { run = 0; continue }
            speedKicks[starts[pi]] = RaceTuning.downhillKick * pow(RaceTuning.downhillKickDecay, Float(run))
            run += 1
        }
        self.speedKicks = speedKicks
    }
}
