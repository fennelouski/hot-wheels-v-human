import Foundation
import ImageIO

/// One completed third of the beam-to-beam course, numbered from one.
nonisolated struct RaceThird: Codable, Equatable, Sendable {
    let number: Int
    let seconds: TimeInterval

    var isValid: Bool { (1...3).contains(number) && seconds.isFinite && seconds > 0 }
    var label: String {
        guard isValid else { return "—" }
        return String(format: "%d/3 · %.3f s", number, seconds)
    }
}

/// Same units, precision and missing values in the arena, on controllers
/// and in exports. A parked car's last speed is not its peak.
nonisolated enum RaceReadout {
    static func elapsed(_ value: TimeInterval?) -> String {
        guard let value = RaceShareResult.validTime(value) else { return "Out" }
        return String(format: "%.3f s", value)
    }

    static func peak(_ value: Float?) -> String {
        guard let value, value.isFinite, value > 0 else { return "—" }
        return String(format: "%.2f m/s", value)
    }

    static func speed(current: Float, peak top: Float?, ended: Bool) -> String {
        if ended { return "Peak " + peak(top) }
        guard current.isFinite, current >= 0 else { return "—" }
        return String(format: "%.2f m/s now", current)
    }
}

/// Values frozen by the normal finish path. No Entity references or live state
/// survive into an exported result, so a rematch cannot rewrite the old race.
nonisolated struct RaceShareResult: Codable, Equatable, Sendable, Identifiable {
    struct Entry: Codable, Equatable, Sendable, Identifiable {
        let id: UUID
        let carName: String
        let finishTime: TimeInterval?
        let topSpeed: Float
        let crashes: Int
        var bestThird: RaceThird? // absent on earlier hosts and in free physics
    }
    let id: UUID
    let trackID: UUID
    let trackName: String
    let raceClock: TimeInterval
    let entries: [Entry]
    static let appURL = URL(string: "https://apps.apple.com/app/id6818777508")!

    static func validTime(_ time: TimeInterval?) -> TimeInterval? {
        guard let time, time.isFinite, time > 0 else { return nil }
        return time
    }

    var rankedEntries: [Entry] {
        entries.enumerated().sorted {
            let a = Self.validTime($0.element.finishTime) ?? .infinity
            let b = Self.validTime($1.element.finishTime) ?? .infinity
            return a == b ? $0.offset < $1.offset : a < b
        }.map(\.element)
    }
    var winner: Entry? { rankedEntries.first { Self.validTime($0.finishTime) != nil } }
}

/// An actual arena frame, carried once on the reliable local channel. This is
/// deliberately separate from the tiny ten-Hz race snapshot packets.
nonisolated struct RaceSharePayload: Codable, Equatable, Sendable {
    static let maximumImageBytes = 2_000_000
    let result: RaceShareResult
    let arenaImage: Data

    var isValid: Bool {
        guard !arenaImage.isEmpty, arenaImage.count <= Self.maximumImageBytes,
              !result.entries.isEmpty, result.entries.count <= 8,
              result.raceClock.isFinite, result.raceClock >= 0,
              result.trackName.count <= 512 else { return false }
        let jpeg = arenaImage.starts(with: [0xff, 0xd8, 0xff])
        let png = arenaImage.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
        guard jpeg || png,
              let source = CGImageSourceCreateWithData(arenaImage as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 4096, height <= 4096,
              width * height <= 4_000_000 else { return false }
        return result.entries.allSatisfy {
            $0.carName.count <= 512 && $0.topSpeed.isFinite && $0.topSpeed >= 0
                && $0.crashes >= 0 && ($0.finishTime.map { $0.isFinite && $0 > 0 } ?? true)
                && ($0.bestThird?.isValid ?? true)
        }
    }
}
