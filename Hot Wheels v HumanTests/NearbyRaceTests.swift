import Foundation
import Testing
@testable import Hot_Wheels_v_Human

@MainActor struct NearbyRaceTests {
    @Test func roomVersionCapacityAndReconnectKeys() {
        var seats = RaceAdmissions()
        let first = UUID(), second = UUID()
        let a = RaceTicket(room: "A", player: UUID(), secret: UUID())
        let b = RaceTicket(room: "A", player: UUID(), secret: UUID())
        var old = b
        old.version = 1
        #expect(seats.join(old, on: first, room: "A", capacity: 1, locked: false) != nil)
        #expect(seats.join(a, on: first, room: "B", capacity: 1, locked: false) != nil)
        #expect(seats.join(a, on: first, room: "A", capacity: 1, locked: false) == nil)
        #expect(seats.join(b, on: second, room: "A", capacity: 1, locked: false) != nil)
        #expect(seats.drop(first, locked: true) == a.player)
        let spoof = RaceTicket(room: "A", player: a.player, secret: UUID())
        #expect(seats.join(spoof, on: second, room: "A", capacity: 1, locked: true) != nil)
        #expect(seats.join(b, on: second, room: "A", capacity: 4, locked: true) != nil)
        #expect(seats.join(a, on: second, room: "A", capacity: 1, locked: true) == nil)
    }

    @Test func identityCoversEditsNotJustTheTrackUUID() {
        var edited = TrackBlueprint.demo
        edited.segments[1].isGhost = true
        let a = RaceGrid.Course(.demo, name: "Demo")
        let b = RaceGrid.Course(edited, name: "Demo")
        #expect(a?.id == b?.id)
        #expect(a?.signature != b?.signature)
        #expect(a == RaceGrid.Course(.demo, name: "Demo"))
    }

    @Test func guestCannotControlAnotherCarOrPublishAWinner() {
        let owner = UUID()
        let bogus: [GameMessage] = [
            .boost(playerID: UUID(), token: UUID()),
            .readyState(playerID: UUID(), ready: true),
            .reactionCam(playerID: UUID(), on: true),
            .carDesign(CarDesign.presets[0], ownerID: nil),
            .trackBlueprint(.demo, rank: 0, ownerID: UUID()),
            .matchConfig(MatchConfig(mode: .test, laps: 100)),
            .raceEvent(.finished(playerID: owner, time: 1)),
            .raceSnapshot(.init(raceClock: 1, phase: .results, cars: []))
        ]
        for message in bogus {
            #expect(RaceAdmissions.input(message, player: owner, racing: true) == nil)
            #expect(RaceAdmissions.input(message, player: owner, racing: false) == nil)
        }
        var track = TrackBlueprint.demo
        track.segments[1].portalX = .greatestFiniteMagnitude
        #expect(RaceAdmissions.input(.trackBlueprint(track, rank: 0, ownerID: owner),
                                     player: owner, racing: false) == nil)
    }

    #if DEBUG
    private struct Timeout: Error {}
    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw Timeout()
    }

    /// Uses real TLS on an isolated loopback listener; no Bonjour advertisement.
    @Test func encryptedLocalHostWithRemoteDriverAndRejoin() async throws {
        let server = MultipeerTransport(), peer = MultipeerTransport()
        server.useLoopbackForTesting()
        peer.useLoopbackForTesting()
        let home = server.makeHostPad()
        let host = RaceCoordinator(transport: server)
        let guest = DashboardModel(transport: peer, playerName: "Guest")
        host.start()
        home.start()
        guest.start()
        defer { guest.stop(); home.stop(); host.stop() }
        home.submit(designs: [CarDesign.presets[0]], tracks: [.demo], config: MatchConfig(mode: .onePlayer))
        try await until { server.testRoom != nil }
        let room = try #require(server.testRoom)
        peer.join(room, code: server.code)
        try await until { guest.transportState == .connected }
        guest.submitAndReady(designs: [CarDesign.presets[0]], tracks: [.demo], config: MatchConfig(mode: .onePlayer))
        try await until { peer.grid.seats.count == 2 && host.isReady(guest.player.id) }
        #expect(host.design(for: guest.player.id)?.id == guest.player.id)
        #expect(host.design(for: home.player.id)?.id == home.player.id)
        #expect(peer.grid.track?.id == TrackBlueprint.demo.trackId)
        // No RealityKit scene attached: intentionally stay in the lobby here.
        peer.interruptForTesting()
        try await until { host.players.count == 1 }
        #expect(host.pickCount(guest.player.id) == 0)
        try await until { guest.transportState == .connected }
        guest.submit(designs: [CarDesign.presets[0]], tracks: [.demo], config: MatchConfig(mode: .onePlayer))
        try await until { host.players.count == 2 }
        #expect(!host.isReady(guest.player.id))
    }

    @Test func lateReconnectGetsFinalSnapshotAndElapsedWinnerNotFirstArrival() async throws {
        let host = MultipeerTransport(), peer = MultipeerTransport()
        host.useLoopbackForTesting()
        peer.useLoopbackForTesting()
        host.start(role: .host)
        let guest = DashboardModel(transport: peer, playerName: "Guest")
        guest.start()
        defer { guest.stop(); host.stop() }
        try await until { host.testRoom != nil }
        let room = try #require(host.testRoom)
        peer.join(room, code: host.code)
        try await until { guest.transportState == .connected }
        var grid = RaceGrid(round: UUID(), track: .init(.demo, name: "Demo"))
        host.publish(grid)
        let cars = [CarSnapshot(playerID: guest.player.id, progress: 1, speed: 0,
                                boostMeter: 1, livesLeft: 3, lane: 0)]
        host.send(.raceSnapshot(.init(raceClock: 1, phase: .racing, cars: cars)), reliably: false)
        try await until { guest.phase == .racing }
        let first = UUID()
        host.send(.raceEvent(.finished(playerID: first, time: 13)), reliably: true)
        try await until { guest.lastEvent == .finished(playerID: first, time: 13) }
        peer.interruptForTesting()
        try await until { host.online.isEmpty }
        grid.result = RaceShareResult(id: UUID(), trackID: TrackBlueprint.demo.trackId,
                                     trackName: "Demo", raceClock: 15, entries: [
            .init(id: first, carName: "Earlier", finishTime: 13, topSpeed: 2, crashes: 0),
            .init(id: guest.player.id, carName: "Faster", finishTime: 11, topSpeed: 3, crashes: 0)
        ])
        host.publish(grid)
        host.send(.raceSnapshot(.init(raceClock: 15, phase: .results, cars: cars)), reliably: true)
        try await until { guest.phase == .results }
        #expect(peer.grid.result?.winner?.id == guest.player.id)
        #expect(peer.grid == grid)
        #expect(host.online == [guest.player.id])
    }

    @Test func fourSeatsShareTheSameTrackAndOnlyOwnTheirInputs() async throws {
        let server = MultipeerTransport()
        server.useLoopbackForTesting()
        let home = server.makeHostPad()
        let host = RaceCoordinator(transport: server)
        host.start()
        home.start()
        home.submit(designs: [CarDesign.presets[0]], tracks: [.demo], config: MatchConfig(mode: .onePlayer))
        let peers = (0..<3).map { _ in MultipeerTransport() }
        let guests = peers.map { peer in
            peer.useLoopbackForTesting()
            let guest = DashboardModel(transport: peer, playerName: "Guest")
            guest.start()
            return guest
        }
        defer { guests.forEach { $0.stop() }; home.stop(); host.stop() }
        try await until { server.testRoom != nil }
        let room = try #require(server.testRoom)
        for peer in peers { peer.join(room, code: server.code) }
        try await until { guests.allSatisfy { $0.transportState == .connected } }
        for guest in guests {
            guest.submitAndReady(designs: [CarDesign.presets[0]], tracks: [.demo], config: MatchConfig(mode: .onePlayer))
        }
        try await until { peers.allSatisfy { $0.grid.seats.count == 4 && $0.grid.seats.filter(\.ready).count == 3 } }
        #expect(Set(host.players.map(\.id)) == server.online)
        #expect(host.players.allSatisfy { host.design(for: $0.id)?.id == $0.id })
        #expect(peers.allSatisfy { $0.grid.track?.signature == server.grid.track?.signature })
        peers[0].send(.readyState(playerID: home.player.id, ready: true), reliably: true)
        peers[0].send(.readyState(playerID: guests[0].player.id, ready: false), reliably: true)
        try await until { !host.isReady(guests[0].player.id) }
        #expect(!host.isReady(home.player.id))
    }

    @Test func incorrectPINNeverJoins() async throws {
        let host = MultipeerTransport(), peer = MultipeerTransport()
        host.useLoopbackForTesting()
        peer.useLoopbackForTesting()
        host.start(role: .host)
        peer.start(role: .player)
        defer { host.stop(); peer.stop() }
        try await until { host.testRoom != nil }
        peer.join(try #require(host.testRoom), code: "000000")
        try await until { peer.state == .dropped }
        #expect(host.online.isEmpty)
        #expect(peer.grid.seats.isEmpty)
    }
    #endif
}
