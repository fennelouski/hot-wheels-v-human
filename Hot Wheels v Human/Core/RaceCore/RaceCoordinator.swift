//
//  RaceCoordinator.swift
//  Hot Wheels v Human
//
//  Host-side brain (TV, or the host half of Solo Arena's loopback pair).
//  Collects players/designs/track drafts over the transport, interleaves
//  the drafts into a race series, runs RaceSession, broadcasts snapshots
//  @10 Hz, validates boosts server-side.
//
//  State flow (PRD §6.1): lobby → collectingDesigns → buildingTrack →
//  countdown → racing → results (RaceSession owns the last three).
//

import Foundation
import Observation
import RealityKit

@MainActor
@Observable
final class RaceCoordinator {

    let session = RaceSession()
    private(set) var players: [PlayerInfo] = []
    private(set) var transportState: TransportState = .idle
    private(set) var lastRejection: String?
    /// Players currently holding their Reaction Cam button (ArenaView PiPs).
    private(set) var reactionCamsOn: Set<UUID> = []
    /// Ride in the driver's seat instead of the chase camera (ArenaView).
    /// Lives here so the same toggle works on the TV and in Solo Arena.
    #if os(tvOS)
    // The TV starts with a course overview. An old iPad-style driver
    // preference must not silently switch it to the cockpit at launch.
    var driverView = GamePreferences.shared.bool("tv.race.driverView", fallback: false) {
        didSet { GamePreferences.shared.set(driverView, for: "tv.race.driverView") }
    }
    #else
    var driverView = GamePreferences.shared.bool("race.driverView", fallback: true) {
        didSet { GamePreferences.shared.set(driverView, for: "race.driverView") }
    }
    #endif
    /// Which track pieces are drawn (ArenaView's three-way switch). Ghosts
    /// hidden by default — a ghost piece you can see isn't a ghost.
    var trackVisibility: TrackVisibility = TrackVisibility(rawValue: GamePreferences.shared.string("race.trackVisibility") ?? "") ?? .hideGhosts {
        didSet {
            session.applyTrackVisibility(trackVisibility)
            GamePreferences.shared.set(trackVisibility.rawValue, for: "race.trackVisibility")
        }
    }
    /// Which preset the cockpit radio is tuned to. Defaults to the chiptune
    /// station, which IS the old race track — so a kid who never touches the
    /// radio hears exactly what they heard before.
    var radioStation: RadioStation = RadioStation(rawValue: GamePreferences.shared.string("race.radioStation") ?? "") ?? .chiptune {
        didSet { GamePreferences.shared.set(radioStation.rawValue, for: "race.radioStation") }
    }
    /// Radio power. Off means off — no race music either, which is the point
    /// of a switch a kid can reach.
    var radioOn = GamePreferences.shared.bool("race.radioOn", fallback: true) {
        didSet { GamePreferences.shared.set(radioOn, for: "race.radioOn") }
    }
    /// Dash volume knob, 0…1. Mirrored into `SoundBank.musicLevel` by the
    /// dashboard; kept here so it survives a rematch like the station does.
    var musicLevel: Double = min(max(GamePreferences.shared.double("race.musicLevel", fallback: 1), 0), 1) {
        didSet { GamePreferences.shared.set(musicLevel, for: "race.musicLevel") }
    }

    private(set) var sharePayload: RaceSharePayload?
    /// A share sheet can disappear the presenting arena on mobile.
    /// Keep its completed session alive until the result panel is dismissed.
    var isPresentingResultShare = false
    let frameCapture = ArenaFrameCapture()
    private(set) var shareError: String?
    private(set) var shareCapturePending = false
    private var captureNonce = UUID()
    var needsNearbyShareHost: Bool { transport is LoopbackTransport }

    func captureResult(using capture: ArenaFrameCapture) {
        guard !shareCapturePending, let result = session.completedResult else { return }
        captureNonce = UUID()
        let nonce = captureNonce
        shareCapturePending = true
        shareError = nil
        capture.request { [weak self] data in
            guard let self else { return }
            Task { @MainActor in
                guard self.captureNonce == nonce,
                      self.session.completedResult?.id == result.id else { return }
                self.shareCapturePending = false
                guard let data else { self.shareError = "The finish image wasn't ready. Try again."; return }
                let payload = RaceSharePayload(result: result, arenaImage: data)
                guard payload.isValid else { self.shareError = "The finish image couldn't be saved. Try again."; return }
                self.sharePayload = payload
                self.transport.send(.raceShare(payload), reliably: true)
            }
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard let self, captureNonce == nonce, sharePayload?.result.id != result.id else { return }
            capture.cancel()
            shareCapturePending = false
            shareError = "The finish image wasn't ready. Try again."
        }
    }

    func clearShare() {
        frameCapture.cancel()
        captureNonce = UUID()
        shareCapturePending = false
        sharePayload = nil
        shareError = nil
    }

    private let transport: any GameTransport
    private let localCouchConfig: MatchConfig?
    private var nearby: MultipeerTransport? { transport as? MultipeerTransport }
    var nearbyCode: String? { nearby?.code }
    var nearbyRoomName: String? { nearby?.roomName }

    /// Only the arena selects the canonical course and clocks the finish.
    /// Controllers never reconstruct an edited course from a preset UUID.
    private func publishGrid(starting: TrackBlueprint? = nil, result: RaceShareResult? = nil) {
        guard let nearby else { return }
        var grid = nearby.grid
        if starting != nil {
            grid.round = UUID()
            grid.result = nil
        } else if !raceRunning {
            grid.round = nil
            grid.result = nil
        }
        if let result { grid.result = result }
        if let track = starting ?? (!raceRunning ? nextBlueprint() : nil) {
            let name = track == .demo ? "Practice loop" : TrackBlueprint.starters.first { $0.blueprint.trackId == track.trackId }?.name ?? "Custom track"
            grid.track = RaceGrid.Course(track, name: name)
        } else if !raceRunning { grid.track = nil }
        grid.seats = players.map { player in
            RaceGrid.Seat(id: player.id, name: design(for: player.id)?.name ?? player.name,
                          ready: isReady(player.id), connected: nearby.online.contains(player.id))
        }
        grid.problem = lastRejection
        nearby.publish(grid)
    }

    private var designs: [(owner: UUID?, design: CarDesign)] = []
    private var readiness: [UUID: Bool] = [:]
    /// Every valid track pick received, tagged with who ranked it where.
    private var trackPicks: [(owner: UUID?, rank: Int, blueprint: TrackBlueprint)] = []
    /// The drafted series (built at first race start) and how far we are in it.
    private var playlist: [TrackBlueprint] = []
    private var raceIndex = 0
    private var config = MatchConfig(mode: .onePlayer)
    private var arenaRoot: Entity?
    private var raceRunning = false
    private var isStarted = false
    private var lifecycleID = UUID()
    private var eventTask: Task<Void, Never>?
    private var buildTask: Task<Void, Never>?
    private var snapshotTask: Task<Void, Never>?
    /// Lobby attract parade: cycles real starter tracks through the arena so
    /// the TV has something to watch before any iPad joins. Torn down the
    /// instant a real race starts. `lobbyTrackID`/`lobbyFootprint` drive the
    /// ArenaView's sky theme and idle-camera framing for the current track.
    private var showcaseTask: Task<Void, Never>?
    private var showcaseTrack: Entity?
    private(set) var lobbyTrackID: UUID?
    private(set) var lobbyFootprint: FootprintRect?

    init(transport: any GameTransport, localCouchConfig: MatchConfig? = nil) {
        self.transport = transport
        self.localCouchConfig = transport is LoopbackTransport && localCouchConfig?.mode == .twoPlayer
            ? localCouchConfig : nil
        SoundBank.shared.musicLevel = Float(musicLevel)
        session.onEvent = { [weak self] event in
            self?.transport.send(.raceEvent(event), reliably: true)
        }
    }

    /// ArenaView hands over the RealityKit root once the scene exists.
    func attach(root: Entity) {
        arenaRoot = root
        startRaceIfReady()
        startShowcase()   // no-ops if the race already started
    }

    /// Cycle real starter tracks through the arena while we wait in the lobby.
    /// No-ops if a race is running or the parade is already going.
    private func startShowcase() {
        guard isStarted, showcaseTask == nil, !raceRunning, let root = arenaRoot else { return }
        let blueprints = TrackBlueprint.presets.map(\.blueprint)
        guard !blueprints.isEmpty else { return }
        showcaseTask = Task { @MainActor [weak self] in
            var i = 0
            while !Task.isCancelled {
                let bp = blueprints[i % blueprints.count]
                i += 1
                let layout = TrackLayoutSolver.solve(bp)
                guard let track = try? await TrackSpawner.spawn(layout: layout) else {
                    try? await Task.sleep(for: .seconds(Double(RaceTuning.lobbyTrackDwell)))
                    continue
                }
                guard let self, !Task.isCancelled else { track.removeFromParent(); return }
                self.showcaseTrack?.removeFromParent()
                self.showcaseTrack = track
                let rects = layout.pieces.map(\.worldFootprint)
                self.lobbyFootprint = FootprintRect(
                    minX: rects.map(\.minX).min() ?? -3, minZ: rects.map(\.minZ).min() ?? -3,
                    maxX: rects.map(\.maxX).max() ?? 3, maxZ: rects.map(\.maxZ).max() ?? 3)
                self.lobbyTrackID = bp.trackId   // set last: drives the sky-theme swap
                root.addChild(track)
                try? await Task.sleep(for: .seconds(Double(RaceTuning.lobbyTrackDwell)))
            }
        }
    }

    private func stopShowcase() {
        showcaseTask?.cancel()
        showcaseTask = nil
        showcaseTrack?.removeFromParent()
        showcaseTrack = nil
        lobbyTrackID = nil
        lobbyFootprint = nil
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        let lifecycleID = self.lifecycleID
        transport.start(role: .host)
        startShowcase()
        eventTask = Task { [weak self] in
            guard let events = self?.transport.events else { return }
            for await event in events {
                guard !Task.isCancelled, let self,
                      self.isStarted, self.lifecycleID == lifecycleID else { return }
                self.handle(event)
            }
        }
    }

    func stop() {
        isPresentingResultShare = false
        isStarted = false
        lifecycleID = UUID()
        eventTask?.cancel()
        buildTask?.cancel()
        snapshotTask?.cancel()
        eventTask = nil
        buildTask = nil
        snapshotTask = nil
        session.stop()
        clearShare()
        arenaRoot = nil
        raceRunning = false
        players.removeAll()
        designs.removeAll()
        readiness.removeAll()
        trackPicks.removeAll()
        playlist.removeAll()
        raceIndex = 0
        reactionCamsOn.removeAll()
        lastRejection = nil
        stopShowcase()
        transport.stop()
        transportState = .idle
    }

    private func handle(_ event: TransportEvent) {
        switch event {
        case .stateChanged(let state):
            transportState = state
        case .peerConnected, .peerDropped:
            publishGrid()
        case .playerDisconnected(let id):
            reactionCamsOn.remove(id)
            readiness[id] = false
            if !raceRunning {
                players.removeAll { $0.id == id }
                designs.removeAll { $0.owner == id }
                trackPicks.removeAll { $0.owner == id }
                readiness[id] = nil
                playlist.removeAll()
            }
            publishGrid()
        case .message(let message):
            handle(message)
        }
    }

    nonisolated static let maxPlayers = 4

    private func handle(_ message: GameMessage) {
        switch message {
        case .hello(let player, let version):
            guard version == gameProtocolVersion else { return }
            if let sharePayload { transport.send(.raceShare(sharePayload), reliably: true) }
            guard !players.contains(where: { $0.id == player.id }),
                  !AIRoster.playerIDs.contains(player.id) else { break }
            if raceRunning {
                lastRejection = "Race in progress — hop in the next one!"
            } else if players.count >= Self.maxPlayers {
                lastRejection = "Four racers max — grab the next race!"
            } else {
                players.append(player)
            }
        case .carDesign(let design, let ownerID):
            guard !raceRunning else { break }
            if let ownerID {
                guard players.contains(where: { $0.id == ownerID }) else { break }
                // The same saved car may be selected by several people.
                designs.removeAll { $0.owner == ownerID }
            } else if designs.contains(where: { $0.owner == nil && $0.design.id == design.id }) {
                break
            }
            designs.append((owner: ownerID, design: design))
            startRaceIfReady()
        case .trackBlueprint(let bp, let rank, let ownerID):
            let result = BlueprintValidator.validate(bp)
            guard result.isValid else {
                let reason = result.reasons.joined(separator: " ")
                lastRejection = reason
                transport.send(.raceEvent(.blueprintRejected(reason: reason)), reliably: true)
                break
            }
            if let ownerID {
                guard players.contains(where: { $0.id == ownerID }) else { break }
                // Ranked draft pick. Replacing by slot and by track keeps a
                // reconnect resubmit (same list, same owner) idempotent.
                trackPicks.removeAll {
                    $0.owner == ownerID
                        && ($0.rank == rank || $0.blueprint.trackId == bp.trackId)
                }
                trackPicks.append((owner: ownerID, rank: rank ?? 0, blueprint: bp))
            } else {
                // Old peers send one unowned track: solo keeps
                // last-track-wins (rebuild → resubmit), two old iPads keep
                // first-valid-wins so the captain's track sticks.
                guard players.count <= 1 || trackPicks.allSatisfy({ $0.owner != nil })
                else { break }
                trackPicks.removeAll { $0.owner == nil }
                trackPicks.append((owner: nil, rank: rank ?? 0, blueprint: bp))
            }
            startRaceIfReady()
        case .matchConfig(let cfg):
            if players.count <= 1 { config = cfg }   // captain's config; 2P is host-derived
        case .readyState(let playerID, let ready):
            guard players.contains(where: { $0.id == playerID }) else { break }
            readiness[playerID] = ready
            rematchIfReady()
            startRaceIfReady()
        case .boost(let playerID, _):
            // No dedupe: boost packets are a hold heartbeat now, and
            // requestBoost is idempotent — every repeat is meant to land.
            session.requestBoost(playerID: playerID)
        case .reactionCam(let playerID, let on):
            if on { reactionCamsOn.insert(playerID) } else { reactionCamsOn.remove(playerID) }
        case .trackVisibility(let mode):
            // The host owns it; the next snapshot tells every controller.
            trackVisibility = mode
        case .requestRaceShare:
            if let sharePayload { transport.send(.raceShare(sharePayload), reliably: true) }
            else { captureResult(using: frameCapture) }
        case .raceEvent, .raceSnapshot, .raceShare:
            break   // host-authored, never inbound
        }
        switch message {
        case .hello, .carDesign, .trackBlueprint, .readyState: publishGrid()
        default: break
        }
    }

    /// Is this player readied up? (TV lobby checkmarks.)
    func isReady(_ playerID: UUID) -> Bool { readiness[playerID] == true }

    /// TV-side override: mark every connected player ready and try to
    /// start, for a couch that's one iPad short of everyone tapping READY
    /// (or just doesn't want to wait). startRaceIfReady() still no-ops
    /// quietly if a player hasn't submitted a car/track yet, same as the
    /// normal per-player ready flow.
    func hostStartRace() {
        for player in players { readiness[player.id] = true }
        startRaceIfReady()
    }

    func hostRematch() {
        guard session.phase == .results else { return }
        for player in players { readiness[player.id] = true }
        rematchIfReady()
        startRaceIfReady()
    }

    /// The track racing next (draft gating tests, TV lobby).
    var lobbyBlueprintID: UUID? { nextBlueprint()?.trackId }

    /// 1-based position in the series, for "Race 2 of 5" labels.
    var raceNumber: Int { playlist.isEmpty ? 1 : raceIndex % playlist.count + 1 }
    var raceCount: Int { max(playlist.count, 1) }

    /// How many tracks this player has drafted (TV lobby card).
    func pickCount(_ playerID: UUID) -> Int {
        trackPicks.count { $0.owner == playerID }
    }

    /// This player's submitted car, for the TV lobby's swatch (nil until
    /// their `.carDesign` arrives — briefly, right after they join).
    func design(for playerID: UUID) -> CarDesign? {
        designs.first { $0.owner == playerID }?.design
    }

    /// The playlist freezes at first race start; until then picks are
    /// still arriving, so peek at a fresh draft without caching it.
    private func nextBlueprint() -> TrackBlueprint? {
        let series = playlist.isEmpty
            ? Self.trackPlaylist(players: players, picks: trackPicks) : playlist
        return series.isEmpty ? nil : series[raceIndex % series.count]
    }

    /// Draft order, pure and unit-tested: players alternate turns in
    /// arrival order (captain first), each contributing their next-ranked
    /// pick; unowned picks (old peers) draft as one extra shared player;
    /// a track already in the series is skipped; capped at `length`.
    nonisolated static func trackPlaylist(
        players: [PlayerInfo],
        picks: [(owner: UUID?, rank: Int, blueprint: TrackBlueprint)],
        length: Int = RaceTuning.raceSeriesLength
    ) -> [TrackBlueprint] {
        let owners: [UUID?] = players.map { $0.id } + [nil]
        var buckets: [[TrackBlueprint]] = owners.map { owner in
            picks.filter { $0.owner == owner }.sorted { $0.rank < $1.rank }
                .map(\.blueprint)
        }
        var series: [TrackBlueprint] = []
        while series.count < length, buckets.contains(where: { !$0.isEmpty }) {
            for i in buckets.indices where series.count < length {
                while let pick = buckets[i].first {
                    buckets[i].removeFirst()
                    if !series.contains(where: { $0.trackId == pick.trackId }) {
                        series.append(pick)
                        break
                    }
                }
            }
        }
        return series
    }

    /// Pure pairing rules, unit-tested in TwoPlayerCoordinationTests:
    /// owned designs go to their player (two-iPad 2P), unowned fill in by
    /// arrival order (solo/1P/Test Mode), leftovers race controller-less,
    /// and bots only join solo challenge or an explicitly configured local duo.
    /// Nearby multi-human races never take bot settings from controller messages.
    nonisolated static func raceEntries(
        players: [PlayerInfo], designs: [(owner: UUID?, design: CarDesign)],
        config: MatchConfig, allowCouchBots: Bool = false
    ) -> (entries: [(UUID, CarDesign)], config: MatchConfig) {
        var unowned = designs.filter { $0.owner == nil }.map(\.design)
        var entries: [(UUID, CarDesign)] = players.prefix(maxPlayers).compactMap { player in
            if let owned = designs.first(where: { $0.owner == player.id }) {
                return (player.id, owned.design)
            }
            return unowned.isEmpty ? nil : (player.id, unowned.removeFirst())
        }
        for car in unowned where entries.count < maxPlayers {
            guard !players.contains(where: { $0.id == car.id }),
                  !AIRoster.playerIDs.contains(car.id),
                  !entries.contains(where: { $0.0 == car.id }) else { continue }
            entries.append((car.id, car))
        }

        var config = config
        let botLimit: Int
        if players.count >= 2 {
            let isCouchDuo = allowCouchBots && players.count == 2 && config.mode == .twoPlayer
            config.mode = .twoPlayer
            botLimit = isCouchDuo ? min(2, max(0, config.opponentCount ?? 0)) : 0
            config.opponentCount = botLimit
            if botLimit == 0 { config.aiDifficulty = nil }
        } else {
            botLimit = config.mode == .onePlayer ? max(0, config.opponentCount ?? 1) : 0
        }
        if botLimit > 0, let difficulty = config.aiDifficulty {
            let count = min(maxPlayers - entries.count, botLimit)
            let bots = AIRoster.lineup(for: difficulty, count: count, avoiding: entries.map(\.1))
            for (slot, bot) in bots.enumerated() {
                entries.append((AIRoster.playerIDs[slot], bot))
            }
        }
        return (entries, config)
    }

    private func startRaceIfReady() {
        if let nearby {
            // Don't let the host depart before a joining driver's car arrives.
            guard (!nearby.hasLocalDriver || players.count > 1),
                  nearby.online == Set(players.map(\.id)),
                  players.allSatisfy({ design(for: $0.id) != nil }) else { return }
        }
        guard isStarted, !raceRunning,
              let root = arenaRoot,
              !players.isEmpty,
              players.allSatisfy({ readiness[$0.id] == true }),
              !designs.isEmpty else { return }
        let (entries, effectiveConfig) = Self.raceEntries(
            players: players, designs: designs, config: localCouchConfig ?? config,
            allowCouchBots: localCouchConfig != nil)
        guard players.allSatisfy({ player in entries.contains { $0.0 == player.id } }) else { return }
        if playlist.isEmpty {
            playlist = Self.trackPlaylist(players: players, picks: trackPicks)
        }
        guard let blueprint = nextBlueprint() else { return }
        raceRunning = true
        lastRejection = nil
        publishGrid(starting: blueprint)
        stopShowcase()   // clear the attract track before the real one spawns

        config = effectiveConfig
        let lifecycleID = self.lifecycleID
        buildTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await session.start(blueprint: blueprint, entries: entries,
                                        config: config, root: root)
                try Task.checkCancellation()
                guard isStarted, self.lifecycleID == lifecycleID else { return }
                // Fresh track each race — re-apply whatever the switch is on.
                session.applyTrackVisibility(trackVisibility)
                broadcastSnapshots()
            } catch is CancellationError {
                // Leaving the arena is ordinary navigation, not a build failure.
            } catch {
                guard isStarted, self.lifecycleID == lifecycleID else { return }
                lastRejection = "Arena build failed: \(error)"
                raceRunning = false
                readiness.removeAll()
                publishGrid()
            }
            if self.lifecycleID == lifecycleID { buildTask = nil }
        }
    }

    private func broadcastSnapshots() {
        snapshotTask?.cancel()
        let lifecycleID = self.lifecycleID
        snapshotTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.isStarted,
                      self.lifecycleID == lifecycleID else { return }
                if self.session.phase == .results {
                    // Final results are reliable; fresh READYs are required.
                    self.transport.send(.raceSnapshot(self.currentSnapshot()), reliably: true)
                    self.readiness = self.readiness.mapValues { _ in false }
                    self.publishGrid(result: self.session.completedResult)
                    self.snapshotTask = nil
                    return
                }
                self.transport.send(.raceSnapshot(self.currentSnapshot()), reliably: false)
                do {
                    try await Task.sleep(for: .seconds(Double(1 / RaceTuning.snapshotRate)))
                } catch { return }
            }
        }
    }

    /// On the results screen, everyone pressing READY again = next race:
    /// tear down and let startRaceIfReady rebuild with the next track in
    /// the drafted series (same designs; wraps to track 1 after the last).
    private func rematchIfReady() {
        guard raceRunning, session.phase == .results,
              !players.isEmpty,
              players.allSatisfy({ readiness[$0.id] == true }) else { return }
        if let nearby, nearby.online != Set(players.map(\.id)) { return }
        raceIndex += 1
        clearShare()
        session.reset()
        raceRunning = false
    }

    func currentSnapshot() -> RaceSnapshot {
        RaceSnapshot(
            raceClock: session.raceClock,
            phase: session.phase,
            cars: session.racers.enumerated().map { i, racer in
                CarSnapshot(playerID: racer.id, progress: racer.progress,
                            speed: racer.speed, boostMeter: racer.boostMeter,
                            livesLeft: racer.livesLeft, lane: racer.lateralOffset.map { $0 > 0 ? 1 : 0 } ?? i % 2,
                            elapsedTime: racer.elapsedTime, finishTime: racer.finishTime,
                            lateralOffset: racer.lateralOffset, topSpeed: racer.topSpeed)
            },
            trackVisibility: trackVisibility)
    }
}
