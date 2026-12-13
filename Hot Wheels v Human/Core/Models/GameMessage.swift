//
//  GameMessage.swift
//  Hot Wheels v Human
//
//  The one Codable envelope on the wire (PRD §4). Every case round-trips
//  in ModelTests — the JSON shape is the protocol, keep it stable.
//

import Foundation

/// Bump when a wire-breaking change ships. `hello` carries it for forward compat.
nonisolated let gameProtocolVersion = 1

nonisolated enum GameMessage: Codable, Equatable, Sendable {
    // reliable
    case hello(PlayerInfo, protocolVersion: Int)
    /// `rank` = position in the sender's track draft (0 = favorite),
    /// `ownerID` = who picked it. Both optional and absent from old peers'
    /// JSON → single unranked track, first-valid-wins as before.
    case trackBlueprint(TrackBlueprint, rank: Int?, ownerID: UUID?)
    /// `ownerID` = the player this design belongs to (two-iPad 2P pairing).
    /// Optional and absent from old peers' JSON → arrival-order fallback.
    case carDesign(CarDesign, ownerID: UUID?)
    case matchConfig(MatchConfig)
    case readyState(playerID: UUID, ready: Bool)
    case raceEvent(RaceEvent)
    /// Additive: old peers drop these unknown messages; both apps must be
    /// updated to exchange the finished image. Never sent unreliably.
    case requestRaceShare
    case raceShare(RaceSharePayload)
    // unreliable, high-frequency
    case boost(playerID: UUID, token: UUID)
    case reactionCam(playerID: UUID, on: Bool)
    /// A controller asking the host to show/hide track. The host owns the
    /// state and reports it back in every snapshot, so both ends agree.
    /// Old peers can't decode this case — transports drop what they can't
    /// read, so an old TV just keeps whatever it was showing.
    case trackVisibility(TrackVisibility)
    case raceSnapshot(RaceSnapshot)
}

extension GameMessage {
    /// Encoded form for the transport. JSON: small payloads, debuggable in logs.
    func encoded() throws -> Data { try JSONEncoder().encode(self) }
    static func decoded(from data: Data) throws -> GameMessage {
        try JSONDecoder().decode(GameMessage.self, from: data)
    }
}
