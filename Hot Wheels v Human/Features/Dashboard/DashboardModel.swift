//
//  DashboardModel.swift
//  Hot Wheels v Human
//
//  Player-side transport client: sends hello/design/blueprint/ready/boost,
//  renders everything from RaceSnapshots. Never simulates.
//

import Foundation
import Observation

@MainActor
@Observable
final class DashboardModel {

    let player: PlayerInfo
    private(set) var snapshot: RaceSnapshot?
    private(set) var transportState: TransportState = .idle
    private(set) var rejectionReason: String?
    private(set) var lastEvent: RaceEvent?
    private(set) var sharedRace: RaceSharePayload?

    private let transport: any GameTransport
    private var eventTask: Task<Void, Never>?
    private var started = false
    private var lifecycleID = UUID()

    init(transport: any GameTransport, playerName: String) {
        self.transport = transport
        self.player = PlayerInfo(id: (transport as? MultipeerTransport)?.playerID ?? UUID(), name: playerName, deviceRole: .iPad)
    }

    var myCar: CarSnapshot? {
        snapshot?.cars.first { $0.playerID == player.id }
    }
    var phase: RacePhase { snapshot?.phase ?? .lobby }

    var canBoost: Bool {
        guard started, phase == .racing, let car = myCar else { return false }
        return car.livesLeft > 0 && car.finishTime == nil && car.boostMeter.isFinite && car.boostMeter > 0
    }

    func start() {
        guard !started else { return }
        started = true
        let lifecycleID = self.lifecycleID
        transport.start(role: .player)
        eventTask = Task { [weak self] in
            guard let events = self?.transport.events else { return }
            for await event in events {
                guard !Task.isCancelled, let self, self.started, self.lifecycleID == lifecycleID else { return }
                self.handle(event)
            }
        }
    }

    func stop() {
        started = false
        lifecycleID = UUID()
        eventTask?.cancel()
        eventTask = nil
        endBoost()
        setReactionCam(on: false)
        transport.stop()
        sharedRace = nil
    }

    /// Whether this dashboard has readied up for the pending race.
    private(set) var readySent = false

    /// Our own car, for the pre-race lobby's swatch (the first of
    /// `submit`'s designs — see its doc for why that one's ours).
    private(set) var myDesign: CarDesign?

    /// Announce + submit the design(s) and ranked track picks, without
    /// readying up (Race-on-TV flow: READY is the kid's tap). The first
    /// design is ours (ownerID); extras belong to no controller (Test
    /// Mode's B car, demo opponents). Track order = the kid's ranking;
    /// the host drafts the race series from everyone's picks.
    func submit(designs: [CarDesign], tracks: [TrackBlueprint], config: MatchConfig) {
        myDesign = designs.first
        transport.send(.hello(player, protocolVersion: gameProtocolVersion), reliably: true)
        for (i, design) in designs.enumerated() {
            transport.send(.carDesign(design, ownerID: i == 0 ? player.id : nil), reliably: true)
        }
        transport.send(.matchConfig(config), reliably: true)
        for (i, track) in tracks.enumerated() {
            transport.send(.trackBlueprint(track, rank: i, ownerID: player.id), reliably: true)
        }
    }

    /// The whole pre-race handshake for solo/1P: submit, then auto-ready.
    func submitAndReady(designs: [CarDesign], tracks: [TrackBlueprint], config: MatchConfig) {
        submit(designs: designs, tracks: tracks, config: config)
        sendReady()
    }

    func sendReady() {
        readySent = true
        transport.send(.readyState(playerID: player.id, ready: true), reliably: true)
        SoundBank.shared.play("ready_bell")
    }

    /// REMATCH = ready up again from the results screen; the host tears
    /// down and reruns the same race once everyone re-readies.
    func requestRematch() {
        sharedRace = nil
        transport.send(.readyState(playerID: player.id, ready: true), reliably: true)
        SoundBank.shared.play("rematch_ding")
    }

    func requestRaceShare() { transport.send(.requestRaceShare, reliably: true) }

    /// The host's track switch, mirrored. Set locally the instant the kid
    /// taps so the button answers without a round trip, then re-synced by
    /// every snapshot — which is also how a flip made on the TV shows up
    /// here. Snapshots only flow while a race is on, hence the local set.
    private(set) var trackVisibility: TrackVisibility = .hideGhosts

    func setTrackVisibility(_ mode: TrackVisibility) {
        trackVisibility = mode
        transport.send(.trackVisibility(mode), reliably: true)
    }

    /// Toggle the driver PiP on the TV (Phase 6). Reliable — a lost
    /// "off" would strand the PiP on screen.
    func setReactionCam(on: Bool) {
        transport.send(.reactionCam(playerID: player.id, on: on), reliably: true)
    }

    private var boostHold: Task<Void, Never>?

    /// Boost is held, not tapped: from touch-down until release we heartbeat
    /// "still holding" over the unreliable channel. The host burns the meter
    /// for `RaceTuning.boostHoldGrace` past the last packet, so drops cost a
    /// few milliseconds of thrust and a lost release can't strand the burn.
    /// The host revalidates charge and owns actual thrust. Send the first
    /// packet synchronously so even a tap shorter than one heartbeat works.
    func beginBoost() {
        guard boostHold == nil, canBoost else { return }
        transport.send(.boost(playerID: player.id, token: UUID()), reliably: false)
        boostHold = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(66)) } catch { return }
                guard let self, canBoost else { return }
                transport.send(.boost(playerID: player.id, token: UUID()), reliably: false)
            }
        }
    }

    func endBoost() {
        boostHold?.cancel()
        boostHold = nil
    }

    private func handle(_ event: TransportEvent) {
        switch event {
        case .stateChanged(let state):
            transportState = state
            if state == .dropped { endBoost(); readySent = false }
        case .message(.raceSnapshot(let snap)):
            if snap.phase != .results { sharedRace = nil }
            snapshot = snap
            if !canBoost { endBoost() }
            if let mode = snap.trackVisibility { trackVisibility = mode }
        case .message(.raceEvent(let raceEvent)):
            lastEvent = raceEvent
            if case .blueprintRejected(let reason) = raceEvent {
                rejectionReason = reason
            }
        case .message(.raceShare(let payload)):
            guard payload.isValid else { return }
            sharedRace = payload
        default:
            break
        }
    }
}
