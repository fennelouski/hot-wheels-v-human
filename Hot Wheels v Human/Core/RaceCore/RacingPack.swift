import Foundation
import simd

/// Distances along the *route*, not XZ or distance from the start. The other
/// deck of a flyover is never traffic, and portals cost zero road metres.
nonisolated struct RacingRoad: Sendable {
    let stations: [Float]
    let singleFile: [ClosedRange<Float>]
    let noChange: [ClosedRange<Float>]
    let finish: Float

    init(layout: TrackLayout) {
        let lanes = layout.lanes
        var marks: [Float] = [0]
        for i in lanes.center.indices.dropFirst() {
            let length = lanes.teleports.contains(i - 1) ? 0 : simd_distance(lanes.center[i-1], lanes.center[i])
            marks.append(marks[i-1] + length)
        }
        stations = marks
        let end = marks.last ?? 0
        finish = layout.pieces.last?.definition.type == .finishGate ? end - RaceTuning.finishRunout : end
        var narrow: [ClosedRange<Float>] = []
        var protected: [ClosedRange<Float>] = []
        let starts = lanes.pieceStartIndices
        for (i, tile) in layout.pieces.enumerated() {
            let start = marks[max(0, starts[i]-1)]
            let stop = i + 1 < starts.count ? marks[starts[i+1]-1] : end
            let type = tile.definition.type
            if tile.definition.laneHalfWidth == 0 {
                narrow.append(start...stop)
                protected.append((start - RaceTuning.mergeRun)...(stop + RaceTuning.mergeRun))
            } else if type.isLoop || type == .rampJump || type == .bump || type == .portalIn || type == .portalOut {
                protected.append(start...stop)
            }
        }
        singleFile = narrow
        noChange = protected
    }

    /// The old narrow loops have only one slot. Reserve it *before*
    /// converging, then taper from the two wide lines to that slot.
    func width(at distance: Float) -> Float {
        var width: Float = 1
        for interval in singleFile {
            let run = min(RaceTuning.mergeRun, max(0.01, interval.lowerBound - RaceTuning.gridFront))
            let x = max(interval.lowerBound - distance, distance - interval.upperBound, 0)
            let t = min(1, x / run)
            width = min(width, t*t*(3 - 2*t))
        }
        return width
    }

    func mergeLimit(from distance: Float, behind leader: Float) -> Float? {
        for interval in singleFile {
            let gate = max(RaceTuning.gridFront, interval.lowerBound - RaceTuning.mergeRun)
            if distance <= interval.upperBound + RaceTuning.mergeRun, leader >= gate {
                return max(gate, leader - RaceTuning.noseGap)
            }
        }
        return nil
    }
}

/// Times use the same clamped delta that moved the car. A late render,
/// controller reconnect or event drain must not add a frame to a result.
nonisolated struct TimingBeams: Sendable {
    private(set) var clock: TimeInterval = 0
    private(set) var start: TimeInterval?
    private(set) var finish: TimeInterval?
    var elapsed: TimeInterval? { start.map { (finish ?? clock) - $0 } }

    // Measure on the integrator, not from the HUD, which can skip samples.
    // Sectors cover equal distances on the shared route, excluding staging,
    // portal gaps and the runout. Only a crossed beam completes a sector.
    private(set) var peakSpeed: Float = 0
    private(set) var bestThird: RaceThird?
    private(set) var thirdsCompleted = 0
    private var previousSplit: TimeInterval?

    mutating func advance(from a: Float, to b: Float, dt: Float, end: Float,
                          speed: Float? = nil) {
        guard finish == nil, dt.isFinite, dt > 0, a.isFinite, b.isFinite,
              end.isFinite, end > RaceTuning.startBeam else { return }
        func crossing(_ distance: Float) -> Double {
            clock + Double(dt) * Double(max(0, min(1, (distance-a)/(b-a))))
        }
        if b > a, start == nil, b >= RaceTuning.startBeam {
            start = crossing(RaceTuning.startBeam)
            previousSplit = a <= RaceTuning.startBeam ? start : nil
        }
        if b > a, start != nil, a < end {
            if let speed, speed.isFinite { peakSpeed = max(peakSpeed, speed) }
            // Even the shortest legal track can cross multiple beams per step.
            while thirdsCompleted < 3 {
                let number = thirdsCompleted + 1
                let mark = number == 3 ? end
                    : RaceTuning.startBeam + (end - RaceTuning.startBeam) * Float(number) / 3
                guard b >= mark else { break }
                let time = crossing(mark)
                if a <= mark, let last = previousSplit {
                    let duration = time - last
                    if duration > 0, duration < (bestThird?.seconds ?? .infinity) {
                        bestThird = RaceThird(number: number, seconds: duration)
                    }
                }
                previousSplit = a <= mark ? time : nil
                thirdsCompleted = number
                if number == 3 { finish = time }
            }
        }
        clock += Double(dt)
    }
}

nonisolated struct RacingLineState: Sendable {
    struct Pass: Sendable {
        let start, length: Float
        var end: Float { start + length }
    }
    let road: RacingRoad
    let slot: Int
    let solo: Bool
    var station: Float
    var side: Float
    var offset: Float
    var pass: Pass?
    var canSwitchAfter = RaceTuning.startBeam
    var timing = TimingBeams()

    init(road: RacingRoad, slot: Int, count: Int) {
        self.road = road
        self.slot = slot
        solo = count == 1
        station = slot < 2 ? RaceTuning.gridFront : RaceTuning.gridRear
        side = solo ? 0 : (slot.isMultiple(of: 2) ? 1 : -1)
        offset = side * RaceTuning.sideLine
    }

    mutating func advance(to next: Float, dt: Float, speed: Float, cut: Float, steer: Float) -> Float {
        timing.advance(from: station, to: next, dt: dt, end: road.finish, speed: speed)
        station = next
        // The pass is one continuous quintic in metres. Neither a new
        // piece's seeded cut nor a late frame can restart the manoeuvre.
        var base = side * RaceTuning.sideLine
        var slope: Float = 0
        if let pass {
            let x = min(1, max(0, (next - pass.start) / pass.length))
            slope = -2 * base * 30*x*x*(1-x)*(1-x) / pass.length
            base *= 1 - 2*x*x*x*(10 - 15*x + 6*x*x)
            if x >= 1 {
                side = -side
                canSwitchAfter = pass.end + RaceTuning.passRecovery
                self.pass = nil
            }
        }
        let scale = solo ? RaceTuning.soloLineScale : RaceTuning.packLineScale
        let width = road.width(at: next)
        offset = width * (base + scale * cut)
        return width * (slope + scale * steer)
    }
}

extension DriveSystem {
    struct RailCar {
        var state: CarComponent
        var follow: LaneFollowComponent
        var pose: (position: SIMD3<Float>, orientation: simd_quatf)?
        var line: RacingLineState { follow.traffic! }
        var pace: Float {
            let top = RaceTuning.maxSpeed[state.design.chassis]! * RaceTuning.tireSpeedFactor[state.design.tires]!
            return max(follow.speed, top * RaceTuning.railSpeedScale * state.paceScale)
        }
    }

    /// Plan in a stable order from the same frame. A crossing car owns
    /// both sides until fully clear; no two can swap through each other.
    /// Then advance leaders first so followers never need to reverse.
    static func stepPack(_ cars: inout [RailCar], dt: Float) {
        let order = cars.indices.sorted {
            let a = cars[$0].line, b = cars[$1].line
            return a.station == b.station ? a.slot < b.slot : a.station > b.station
        }
        for i in order where cars.count >= 3 {
            let car = cars[i], line = car.line
            guard line.pass == nil, !car.follow.airborne, line.station >= line.canSwitchAfter else { continue }
            let grip = RaceTuning.tireGripFactor[car.state.design.tires]!
            let length = RaceTuning.passSpan * max(1, car.follow.speed / (2 * grip))
            let end = line.station + length
            guard end + RaceTuning.passRecovery < line.road.finish,
                  !line.road.noChange.contains(where: { $0.overlaps(line.station...end) }) else { continue }
            var closing = false, clear = true
            for j in order where j != i {
                let other = cars[j]
                let gap = other.line.station - line.station
                if other.line.side != line.side || other.line.pass != nil {
                    if gap > -RaceTuning.passRearGap && gap < RaceTuning.passFrontGap { clear = false }
                } else if gap > 0, gap < car.pace * RaceTuning.passLookahead,
                          car.pace > other.follow.speed + RaceTuning.passPaceMargin {
                    closing = true
                }
            }
            if closing && clear {
                cars[i].follow.traffic?.pass = .init(start: line.station, length: length)
            }
        }
        for (rank, i) in order.enumerated() {
            var car = cars[i]
            let line = car.line
            var limit = Float.infinity
            for j in order.prefix(rank) {
                let ahead = cars[j].line
                if ahead.side == line.side || ahead.pass != nil || line.pass != nil {
                    limit = min(limit, ahead.station - RaceTuning.noseGap)
                } else if let merge = line.road.mergeLimit(from: line.station, behind: ahead.station) {
                    limit = min(limit, merge)
                }
            }
            car.pose = railStep(follow: &car.follow, state: &car.state, dt: dt,
                                travelLimit: max(0, limit - line.station))
            cars[i] = car
        }
    }
}
