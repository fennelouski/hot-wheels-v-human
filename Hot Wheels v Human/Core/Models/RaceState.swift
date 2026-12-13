//
//  RaceState.swift
//  Hot Wheels v Human
//
//  What the TV broadcasts (RaceSnapshot @10 Hz) and the discrete
//  things that happen (RaceEvent).
//

import Foundation

nonisolated enum RacePhase: String, Codable, Sendable {
    case lobby
    case collectingDesigns
    case buildingTrack
    case countdown
    case racing
    case paused
    case finished
    case results
}

nonisolated struct CarSnapshot: Codable, Equatable, Sendable {
    var playerID: UUID
    var progress: Float        // 0…1 along the whole race distance
    var speed: Float           // m/s
    var boostMeter: Float      // 0…2 (1 = full power, above = longer burn)
    var livesLeft: Int
    var lane: Int              // 0 = left, 1 = right
    /// Host seconds since crossing the timing beam; nil while staging.
    var elapsedTime: TimeInterval?
    var finishTime: TimeInterval?
    /// Metres right of the centreline, including the current pass.
    var lateralOffset: Float?
    /// Authoritative peak between timing beams; never infer this from 10 Hz snapshots.
    var topSpeed: Float?

    var speedLabel: String {
        RaceReadout.speed(current: speed, peak: topSpeed, ended: finishTime != nil || livesLeft <= 0)
    }
}

nonisolated struct RaceSnapshot: Codable, Equatable, Sendable {
    var raceClock: TimeInterval
    var phase: RacePhase
    var cars: [CarSnapshot]
    /// What the host's track switch is set to, so every controller shows the
    /// same state whoever flipped it. Additive optional; nil from old peers.
    var trackVisibility: TrackVisibility?

    init(raceClock: TimeInterval, phase: RacePhase, cars: [CarSnapshot],
         trackVisibility: TrackVisibility? = nil) {
        self.raceClock = raceClock
        self.phase = phase
        self.cars = cars
        self.trackVisibility = trackVisibility
    }
}

nonisolated enum RaceEvent: Codable, Equatable, Sendable {
    case countdownTick(Int)                              // 3, 2, 1, 0 = GO
    case carDestroyed(playerID: UUID)
    case respawned(playerID: UUID)
    case finished(playerID: UUID, time: TimeInterval)
    case blueprintRejected(reason: String)
}
