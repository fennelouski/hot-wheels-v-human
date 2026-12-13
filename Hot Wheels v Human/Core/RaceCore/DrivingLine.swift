import Foundation
import simd

/// A deterministic sample in each segment of a rail. Distance is local to
/// the physical piece, never a fraction of the whole race or a frame timer.
/// Portal gaps have no segment: both mouths get independent, flat-ended lines.
nonisolated struct DrivingLine: Sendable {
    struct Span: Sendable {
        let piece: Int
        let type: PieceType
        let start, length, total: Float
        let strength: Float
        func progress(_ fraction: Float) -> Float { (start + length * fraction) / total }
    }

    struct Cut: Equatable, Sendable {
        let amplitude: Float
        let apex: Float

        /// Two quintics meet at the apex with zero first AND second
        /// derivative. Value, slope and curvature also vanish at both ports.
        func sample(at t: Float) -> (offset: Float, steering: Float) {
            guard t > 0 && t < 1 else { return (0,0) }
            let left = t <= apex
            let duration = left ? apex : 1 - apex
            let x = (left ? t : 1 - t) / duration
            let y = x * x * x * (10 - 15 * x + 6 * x * x)
            let slope = 30 * x * x * (1 - x) * (1 - x) / duration
            return (amplitude * y, (left ? 1 : -1) * amplitude * slope)
        }
    }

    let spans: [Span?]
    let seed: UInt64
    private(set) var activePiece = -1
    private(set) var entrySpeed: Float = 0
    private(set) var choice = Cut(amplitude: 0, apex: 0.5)
    private var pickup: Float = 0
    private var waitingForLanding = false

    /// The production truck measures 12.5 cm across. On a two-lane mould,
    /// give each car a 7.8 cm line, then budget steering and slip together
    /// inside its own half. Keep legacy single-file tapers exactly as built.
    static func grid(_ layout: TrackLayout, left: Bool) -> [SIMD3<Float>] {
        let lane = left ? layout.lanes.left : layout.lanes.right
        guard !layout.pieces.contains(where: { $0.definition.laneHalfWidth == 0 }) else { return lane }
        return zip(layout.lanes.center, layout.lanes.laterals).map {
            $0 + $1 * (left ? RaceTuning.sideLine : -RaceTuning.sideLine)
        }
    }

    init(layout: TrackLayout, lane: [SIMD3<Float>], seed: UInt64, centered: Bool = false) {
        self.seed = seed
        var table = [Span?](repeating: nil, count: lane.count)
        let starts = layout.lanes.pieceStartIndices
        for (i, tile) in layout.pieces.enumerated() {
            let first = max(1, starts[i] + (layout.lanes.teleports.contains(starts[i]-1) ? 1 : 0))
            let end = i+1 < starts.count ? starts[i+1] : lane.count
            guard first < end else { continue }
            let distances = (first..<end).map { simd_distance(lane[$0-1], lane[$0]) }
            let total = distances.reduce(0, +)
            guard total > 0.001 else { continue }
            let legacy = !centered && (first-1..<end).contains {
                simd_distance(layout.lanes.center[$0], lane[$0]) < 0.049
            }
            let type = tile.definition.type
            var station: Float = 0
            for (offset, length) in distances.enumerated() {
                table[first+offset] = Span(piece: i, type: type, start: station,
                                           length: length, total: total, strength: legacy ? 0 : 1)
                station += length
            }
        }
        spans = table
    }

    // Counter-based SplitMix64: replaying a piece never depends on how many
    // frames, cars, or skipped portal stations preceded it.
    static func select(_ span: Span, speed: Float, seed: UInt64, lap: Int) -> Cut {
        var roll = seed &+ (UInt64(span.piece+1) &* 0x9E3779B97F4A7C15)
            &+ (UInt64(lap) &* 0xD1B54A32D192ED03)
        roll = (roll ^ (roll >> 30)) &* 0xBF58476D1CE4E5B9
        roll = (roll ^ (roll >> 27)) &* 0x94D049BB133111EB
        roll ^= roll >> 31
        // A slow car can cut early and deep; a boosted car is only
        // eligible for the shallower, later lines. At any pace the bias
        // can be beaten, so identical entries don't all look scripted.
        let slow = speed < 1.35, fast = speed >= 2.25
        let apex: Float = slow ? 0.38 : (fast ? 0.60 : 0.5)
        let bias: Float
        switch span.type {
        case .curve90L, .loopLeft: bias = 1
        case .curve90R, .curveLarge, .loop: bias = -1
        default: bias = 1
        }
        let inside = roll % 100 < (slow ? 76 : (fast ? 28 : 57))
        let depth: Float = slow ? 0.013 : (fast ? 0.008 : 0.011)
        let variation: Float = (roll & 256) == 0 ? 1 : 0.72
        let shift: Float = (roll & 512) == 0 ? 0.045 : -0.045
        return Cut(amplitude: (inside ? bias : -bias) * depth * variation * span.strength,
                   apex: apex + shift)
    }

    mutating func enter(index: Int, speed: Float, lap: Int, airborne: Bool) {
        guard spans.indices.contains(index), let span = spans[index], activePiece != span.piece else { return }
        activePiece = span.piece
        entrySpeed = speed
        choice = Self.select(span, speed: speed, seed: seed, lap: lap)
        waitingForLanding = airborne
        pickup = 0
    }

    /// Returns metres of displacement and d(displacement)/d(distance).
    /// Finish intentional launch lines before the lip and wait for tyre
    /// contact on the next tile. For a small unscripted hop on a convex
    /// hill keep tracing the existing rail under it, never snap to center.
    mutating func sample(index: Int, fraction: Float, airborne: Bool) -> (offset: Float, steering: Float) {
        guard spans.indices.contains(index), let span = spans[index],
              span.piece == activePiece else { return (0,0) }
        let t = span.progress(fraction)
        if airborne && waitingForLanding { return (0,0) }
        if waitingForLanding { pickup = t; waitingForLanding = false }
        let limit: Float = span.type == .rampJump || span.type == .bump ? 0.22 : 1
        let window = limit - pickup
        let run = window * span.total
        guard run > 0.10 else { return (0,0) }
        let output = choice.sample(at: (t - pickup) / window)
        let scale = min(1, run / 0.64)
        return (output.offset * scale, output.steering * scale / run)
    }
}
