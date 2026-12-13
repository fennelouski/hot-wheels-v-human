import Foundation
import Network
import Observation

/// Nearby uses a separate TLS connection per player. The public service
/// advertises only while an arena (or Share panel) is on screen.
@Observable @MainActor final class MultipeerTransport: GameTransport {
    struct Room: Identifiable, Equatable {
        let id: String
        let endpoint: NWEndpoint
        var name: String { "Track " + id.suffix(4) }
    }

    var hasLocalDriver: Bool { localID != nil }
    private(set) var rooms: [Room] = []
    private(set) var roomID = "Grid2-" + UUID().uuidString
    var roomName: String { "Track " + roomID.suffix(4) }
    private(set) var code = String(Int.random(in: 100000...999999))
    private(set) var problem: String?
    private(set) var state: TransportState = .idle
    private(set) var grid = RaceGrid()
    private(set) var connecting = false
    let playerID = UUID()
    let events: AsyncStream<TransportEvent>
    private let continuation: AsyncStream<TransportEvent>.Continuation
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var wires: [UUID: RaceWire] = [:]
    @ObservationIgnored private var admissions = RaceAdmissions()
    @ObservationIgnored private var latest: RaceSnapshot?
    @ObservationIgnored private var role: TransportRole = .player
    @ObservationIgnored private var selection: Room?
    @ObservationIgnored private var secret = UUID()
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private var accepted = false
    @ObservationIgnored private var advertised = false
    @ObservationIgnored private var admissionsTimeout: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var localPad: LoopbackTransport?
    @ObservationIgnored private var localTask: Task<Void, Never>?
    @ObservationIgnored private var localID: UUID?
    @ObservationIgnored private var submitted: [UUID: Set<Int>] = [:]
    @ObservationIgnored private var locked = false
    @ObservationIgnored private var loopbackOnly = false
    var online: Set<UUID> { admissions.connected.union([localID].compactMap { $0 }) }

    init() {
        (events, continuation) = AsyncStream.makeStream()
    }

    /// A phone or tablet host drives its own seat through the very same
    /// dashboard. It never connects to itself over Wi-Fi.
    func makeHostPad() -> DashboardModel {
        let (local, pad) = LoopbackTransport.pair()
        let driver = DashboardModel(transport: pad, playerName: "Host")
        localID = driver.player.id
        localPad = local
        local.start(role: .host)
        localTask = Task { [weak self] in
            for await event in local.events {
                guard let self, !Task.isCancelled else { return }
                if case .message(let message) = event {
                    self.receiveInput(message, from: driver.player.id)
                }
            }
        }
        return driver
    }

    func start(role: TransportRole) {
        guard state == .idle else { return }
        self.role = role
        setState(.searching)
        guard !HWTestSession.isActive || loopbackOnly else { return }
        if role == .host { advertise() }
        else if !loopbackOnly { browse() }
    }

    private func advertise() {
        do {
            let parameters = RaceWire.parameters(code: code, room: roomID)
            if loopbackOnly { parameters.requiredInterfaceType = .loopback }
            let server = try NWListener(using: parameters)
            listener = server
            if !loopbackOnly { server.service = .init(name: roomID, type: RaceWire.service) }
            server.newConnectionHandler = { [weak self, weak server] connection in
                DispatchQueue.main.async {
                    guard let self, let server, self.listener === server, self.wires.count < 8 else {
                        connection.cancel(); return
                    }
                    self.attach(connection)
                }
            }
            server.stateUpdateHandler = { [weak self, weak server] state in
                DispatchQueue.main.async {
                    guard let self, let server, self.listener === server else { return }
                    switch state {
                    case .ready: self.advertised = true; self.problem = nil; if self.state == .dropped { self.setState(.searching) }
                    case .waiting, .failed: self.problem = Self.networkHelp; self.setState(.dropped)
                    default: break
                    }
                }
            }
            server.start(queue: .main)
        } catch { problem = Self.networkHelp; setState(.dropped) }
    }

    private static let networkHelp = "Allow Local Network in Settings and connect to the same Wi-Fi. Reopen Race Nearby to retry."

    private func browse() {
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        let finder = NWBrowser(for: .bonjour(type: RaceWire.service, domain: nil), using: parameters)
        browser = finder
        finder.stateUpdateHandler = { [weak self, weak finder] state in
            DispatchQueue.main.async {
                guard let self, let finder, self.browser === finder else { return }
                switch state {
                case .failed, .waiting: self.problem = Self.networkHelp
                case .ready: self.problem = nil
                default: break
                }
            }
        }
        finder.browseResultsChangedHandler = { [weak self, weak finder] results, _ in
            DispatchQueue.main.async {
                guard let self, let finder, self.browser === finder else { return }
                var choices: [String: Room] = [:]
                for result in results {
                    guard case .service(let id, _, _, _) = result.endpoint,
                          id.hasPrefix("Grid2-"), UUID(uuidString: String(id.dropFirst(6))) != nil else { continue }
                    choices[id] = Room(id: id, endpoint: result.endpoint)
                }
                self.rooms = choices.values.sorted { $0.name < $1.name }
            }
        }
        finder.start(queue: .main)
    }

    func join(_ room: Room, code: String) {
        guard role == .player, !connecting, wires.isEmpty,
              rooms.contains(room) || loopbackOnly, code.utf8.count == 6,
              code.utf8.allSatisfy({ (48...57).contains($0) }) else { return }
        self.code = code
        selection = room
        attempts = 0
        problem = nil
        connect()
    }

    private func connect() {
        guard let selection, wires.isEmpty, state != .idle else { return }
        connecting = true
        let parameters = RaceWire.parameters(code: code, room: selection.id)
        let endpoint = rooms.first(where: { $0.id == selection.id })?.endpoint ?? selection.endpoint
        attach(NWConnection(to: endpoint, using: parameters))
    }

    private func attach(_ connection: NWConnection) {
        let wire = RaceWire(connection)
        let key = wire.id
        wires[key] = wire
        admissionsTimeout[key] = Task { [weak wire] in
            do { try await Task.sleep(for: .seconds(9)) } catch { return }
            wire?.close()
        }
        wire.start(ready: { [weak self] in
            guard let self, self.role == .player, let selection = self.selection else { return }
            self.write(.join(RaceTicket(room: selection.id, player: self.playerID, secret: self.secret)), to: key)
        }, packet: { [weak self] bytes in
            self?.receive(bytes, from: key)
        }, closed: { [weak self] in self?.lost(key) })
    }

    private func lost(_ key: UUID) {
        admissionsTimeout.removeValue(forKey: key)?.cancel()
        guard wires.removeValue(forKey: key) != nil else { return }
        if role == .host {
            guard let player = admissions.drop(key, locked: locked) else { return }
            submitted[player] = nil
            continuation.yield(.playerDisconnected(player))
            continuation.yield(.peerDropped(peerName: "Racer"))
            if admissions.connected.isEmpty { setState(.searching) }
        } else {
            connecting = false
            setState(.dropped)
            guard selection != nil else { return }
            if accepted && attempts < 5 {
                attempts += 1
                connecting = true
                problem = "Reconnecting to \(selection?.name ?? "the race")…"
                retry = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    self?.connect()
                }
            } else {
                problem = accepted ? "Connection lost. Rejoin this room to resume." : "Check the code and your Wi-Fi, then try again."
                accepted = false
            }
        }
    }

    private func receive(_ data: Data, from key: UUID) {
        guard let wire = wires[key] else { return }
        guard data.count <= (role == .host ? 1_200_000 : RaceWire.maxFrame),
              let packet = try? JSONDecoder().decode(RacePacket.self, from: data) else { wire.close(); return }
        if role == .host {
            if case .join(let ticket) = packet, admissions.tickets[key] == nil {
                let capacity = RaceCoordinator.maxPlayers - (localID == nil ? 0 : 1)
                guard ticket.player != localID, !AIRoster.playerIDs.contains(ticket.player) else { wire.close(); return }
                if let reason = admissions.join(ticket, on: key, room: roomID, capacity: capacity, locked: locked) {
                    write(.declined(reason), to: key)
                    return
                }
                admissionsTimeout.removeValue(forKey: key)?.cancel()
                setState(.connected)
                write(.admitted(grid), to: key)
                if let latest { write(.game(grid.round, .raceSnapshot(latest)), to: key) }
                continuation.yield(.peerConnected(peerName: "Racer"))
            } else if case .game(let round, let message) = packet, round == grid.round,
                      let ticket = admissions.tickets[key] {
                receiveInput(message, from: ticket.player)
            }
        } else {
            switch packet {
            case .admitted(let grid) where state != .connected:
                admissionsTimeout.removeValue(forKey: key)?.cancel()
                self.grid = grid
                connecting = false
                problem = nil
                accepted = true
                attempts = 0
                setState(.connected)
            case .declined(let reason):
                problem = String(reason.prefix(120))
                selection = nil
                accepted = false
                wire.close()
            case .grid(let grid) where state == .connected:
                self.grid = grid
            case .game(let round, let message) where state == .connected && round == grid.round:
                switch message {
                case .raceShare(let payload) where payload.isValid:
                    continuation.yield(.message(message))
                case .raceEvent: continuation.yield(.message(message))
                case .raceSnapshot(let snapshot) where snapshot.cars.count <= 4 &&
                    snapshot.cars.allSatisfy({ abs($0.speed) < 10_000 && abs($0.boostMeter) <= 10 }):
                    continuation.yield(.message(message))
                default: break
                }
            default: break
            }
        }
    }

    private func receiveInput(_ message: GameMessage, from player: UUID) {
        guard !grid.shareOnly else { return }
        guard let input = RaceAdmissions.input(message, player: player, racing: locked) else { return }
        // One submission per slot per connection, not an unbounded stream
        // of expensive geometry to validate while a race is running.
        switch input {
        case .readyState where locked && grid.result == nil: return
        case .trackBlueprint(_, let rank, _):
            guard submitted[player, default: []].insert(rank ?? 0).inserted else { return }
        case .carDesign:
            guard submitted[player, default: []].insert(-1).inserted else { return }
        case .hello:
            guard submitted[player, default: []].insert(-2).inserted else { return }
        default: break
        }
        continuation.yield(.message(input))
    }

    private func write(_ packet: RacePacket, to key: UUID? = nil, transient: Bool = false) {
        guard let bytes = try? JSONEncoder().encode(packet) else { return }
        if let key { wires[key]?.write(bytes, transient: transient); return }
        for id in Array(wires.keys) where role == .player || admissions.tickets[id] != nil {
            wires[id]?.write(bytes, transient: transient)
        }
    }

    func send(_ message: GameMessage, reliably: Bool) {
        if role == .host {
            if case .raceSnapshot(let snapshot) = message { latest = snapshot }
            localPad?.send(message, reliably: reliably)
        } else if state != .connected { return }
        write(.game(grid.round, message), transient: !reliably)
    }

    func publish(_ newGrid: RaceGrid) {
        guard newGrid != grid else { return }
        if newGrid.round != grid.round { latest = nil }
        locked = newGrid.round != nil
        grid = newGrid
        write(.grid(grid))
    }

    func stop() {
        listener?.cancel()
        listener = nil
        browser?.cancel()
        browser = nil
        selection = nil
        retry?.cancel()
        localTask?.cancel()
        localPad?.stop()
        localPad = nil
        localID = nil
        for task in admissionsTimeout.values { task.cancel() }
        admissionsTimeout.removeAll()
        let old = Array(wires.values)
        wires.removeAll()
        for wire in old { wire.close() }
        admissions = RaceAdmissions()
        submitted.removeAll()
        grid = RaceGrid()
        latest = nil
        accepted = false
        locked = false
        connecting = false
        rooms = []
        problem = nil
        setState(.idle)
    }

    private func setState(_ new: TransportState) {
        guard state != new else { return }
        state = new
        continuation.yield(.stateChanged(new))
    }

    #if DEBUG
    /// Real TCP + TLS, bound only to loopback; never advertises during QA.
    func useLoopbackForTesting() { loopbackOnly = true }
    var testRoom: Room? {
        guard loopbackOnly, let port = listener?.port, advertised else { return nil }
        return Room(id: roomID, endpoint: .hostPort(host: "127.0.0.1", port: port))
    }
    func interruptForTesting() { if loopbackOnly { wires.values.first?.close() } }
    #endif
}
