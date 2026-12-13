import Foundation
import CryptoKit
import ImageIO

/// Protocol version, room identity and player resume secret are checked before
/// a guest can affect the lobby. Only the player and host know the secret.
nonisolated struct RaceTicket: Codable, Equatable, Sendable {
    var version = 2
    let room: String
    let player: UUID
    let secret: UUID
}

nonisolated struct RaceGrid: Codable, Equatable, Sendable {
    struct Seat: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let name: String
        let ready: Bool
        let connected: Bool
    }
    struct Course: Codable, Equatable, Sendable {
        let id: UUID
        let name: String
        let signature: Data
        init?(_ track: TrackBlueprint, name: String) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            guard let data = try? encoder.encode(track) else { return nil }
            id = track.trackId
            signature = Data(SHA256.hash(data: data))
            self.name = name
        }
    }
    var shareOnly = false
    var round: UUID?
    var track: Course?
    var seats = [Seat]()
    var result: RaceShareResult?
    var problem: String?
}

/// A new UUID for every heat (including a rematch on the same track).
/// Ordered TLS streams provide ordering; the round protects the *opposite*
/// direction against a queued control still in flight during a transition.
nonisolated enum RacePacket: Codable, Sendable {
    case join(RaceTicket)
    case admitted(RaceGrid)
    case declined(String)
    case grid(RaceGrid)
    case game(UUID?, GameMessage)
}

nonisolated struct RaceAdmissions {
    private(set) var tickets: [UUID: RaceTicket] = [:] // by live connection
    private var owners: [UUID: UUID] = [:] // player → private reconnect key
    var connected: Set<UUID> { Set(tickets.values.map(\.player)) }

    mutating func join(_ ticket: RaceTicket, on connection: UUID, room: String,
                       capacity: Int, locked: Bool) -> String? {
        guard ticket.version == 2, ticket.room == room else { return "Update both apps, then join the same room." }
        guard tickets[connection] == nil, !connected.contains(ticket.player) else { return "Already connected." }
        if let key = owners[ticket.player] {
            guard key == ticket.secret else { return "That car is taken." }
        } else {
            guard !locked else { return "Race in progress. Join the next room." }
            guard owners.count < capacity else { return "This race is full." }
            owners[ticket.player] = ticket.secret
        }
        tickets[connection] = ticket
        return nil
    }

    mutating func drop(_ connection: UUID, locked: Bool) -> UUID? {
        guard let seat = tickets.removeValue(forKey: connection) else { return nil }
        if !locked { owners[seat.player] = nil }
        return seat.player
    }

    /// A guest can supply only its own car, draft and inputs. No peer may
    /// supply physics settings, a winner, another player's boost or a snapshot.
    static func input(_ message: GameMessage, player: UUID, racing: Bool) -> GameMessage? {
        switch message {
        case .hello(let info, let version) where !racing && info.id == player && version == gameProtocolVersion:
            return .hello(PlayerInfo(id: player, name: "Racer " + String(player.uuidString.prefix(3)), deviceRole: .iPad),
                          protocolVersion: version)
        case .carDesign(var design, let owner) where !racing && owner == player:
            guard design.name.utf8.count <= 256, (design.stickers?.count ?? 0) <= 256,
                  design.stickers?.allSatisfy({ abs($0.uv.x) <= 4 && abs($0.uv.y) <= 4 &&
                      abs($0.scale) <= 16 && $0.symbol.utf8.count <= 100 }) ?? true,
                  abs(design.livery?.scale ?? 1) <= 16,
                  design.modelOverride.map(assetName) ?? true else { return nil }
            if let png = design.drawingPNG {
                guard png.count <= 256_000, let source = CGImageSourceCreateWithData(png as CFData, nil),
                      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      let w = props[kCGImagePropertyPixelWidth] as? Int,
                      let h = props[kCGImagePropertyPixelHeight] as? Int,
                      (1...2048).contains(w), (1...2048).contains(h) else { return nil }
            }
            design.drawingStrokes = nil
            design.id = player // two kids may choose the identical preset
            return .carDesign(design, ownerID: player)
        case .trackBlueprint(let track, let rank, let owner) where !racing && owner == player:
            guard (0..<RaceTuning.raceSeriesLength).contains(rank ?? -1),
                  (1...4).contains(track.lanes), track.segments.count <= RaceTuning.maxTrackPieces,
                  track.segments.allSatisfy({ abs($0.portalX ?? 0) <= 4096 && abs($0.portalZ ?? 0) <= 4096 }),
                  (track.scenery?.count ?? 0) <= 1024,
                  track.scenery?.allSatisfy({ assetName($0.model) && abs($0.x) <= 4096 && abs($0.z) <= 4096 }) ?? true
            else { return nil }
            return message
        case .readyState(let id, _) where id == player: return message
        case .boost(let id, _) where racing && id == player: return message
        case .reactionCam(let id, _) where racing && id == player: return message
        case .requestRaceShare where racing: return message
        case .trackVisibility where racing: return message
        default: return nil
        }
    }

    static func assetName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 100 && !name.contains("..") && !name.contains("/") && !name.contains("\\")
    }
}
