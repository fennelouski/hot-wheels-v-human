#if os(tvOS)
import SwiftUI
import GameController
import Combine

/// A single authority for both button toggles and momentary trigger holds.
/// A stale release from a disconnected controller must not stop a new hold.
struct TVBoostState {
    enum Source: Equatable { case remote, trigger }
    private(set) var seats: [Int: Source] = [:]

    @discardableResult
    mutating func change(_ source: Source, seat: Int, pressed: Bool, armed: Bool) -> Bool? {
        let current = seats[seat]
        if !pressed {
            guard current == source else { return nil }
            seats[seat] = nil
            return false
        }
        if source == .remote, current != nil {
            seats[seat] = nil
            return false
        }
        guard current == nil, armed else { return nil }
        seats[seat] = source
        return true
    }
}

/// Leave directional navigation, Select and Back to tvOS. Bind only controls
/// not used by the focus engine, and only for the lifetime of this local race.
@MainActor @Observable
final class TVRaceInput {
    private(set) var boost = TVBoostState()
    private(set) var pads: [Int: GCExtendedGamepad] = [:]
    @ObservationIgnored private var players: [DashboardModel] = []
    @ObservationIgnored private var camera: (() -> Void)?

    func connect(_ players: [DashboardModel], pads: [GCExtendedGamepad]? = nil,
                 camera: @escaping () -> Void) {
        self.players = players
        self.camera = camera
        refresh(pads)
    }

    func refresh(_ devices: [GCExtendedGamepad]? = nil) {
        let attached = devices ?? GCController.controllers().compactMap(\.extendedGamepad)
        // Preserve all surviving seat assignments when a pad is unplugged.
        for (seat, pad) in pads where !attached.contains(where: { $0 === pad }) {
            detach(pad, from: seat)
        }
        for pad in attached where !pads.values.contains(where: { $0 === pad }) {
            guard let seat = players.indices.first(where: { pads[$0] == nil }) else { break }
            pads[seat] = pad
            pad.rightTrigger.pressedChangedHandler = { [weak self, weak pad] _, _, held in
                Task { @MainActor in
                    guard let self, let pad, self.pads[seat] === pad else { return }
                    self.command(.trigger, seat: seat, pressed: held)
                }
            }
            pad.leftShoulder.pressedChangedHandler = { [weak self, weak pad] _, _, held in
                guard held else { return }
                Task { @MainActor in
                    guard let self, let pad, self.pads[seat] === pad,
                          self.players[seat].phase == .racing else { return }
                    self.camera?()
                }
            }
        }
    }

    func command(_ source: TVBoostState.Source, seat: Int, pressed: Bool = true) {
        guard players.indices.contains(seat) else { return }
        let player = players[seat]
        let armed = player.phase == .racing && (player.myCar?.boostMeter ?? 0) >= 1
        guard let start = boost.change(source, seat: seat, pressed: pressed, armed: armed) else { return }
        if start { player.beginBoost() } else { player.endBoost() }
    }

    func release(_ seat: Int) {
        if let source = boost.seats[seat] { command(source, seat: seat, pressed: false) }
    }

    private func detach(_ pad: GCExtendedGamepad, from seat: Int) {
        pad.rightTrigger.pressedChangedHandler = nil
        pad.leftShoulder.pressedChangedHandler = nil
        command(.trigger, seat: seat, pressed: false)
        pads[seat] = nil
    }

    func disconnect() {
        for (seat, pad) in pads { detach(pad, from: seat) }
        for seat in players.indices { release(seat) }
        players = []
        camera = nil
    }
}

struct TVLocalArena: View {
    let rig: SoloRig
    @Environment(\.scenePhase) private var scenePhase
    @HWReduceMotion private var reduceMotion
    @State private var input = TVRaceInput()
    @FocusState private var focus: Control?
    @State private var lastSeat = 0

    private enum Control: Hashable { case boost(Int), camera(Int), rematch }
    private var phase: RacePhase { rig.coordinator.session.phase }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ArenaView(coordinator: rig.coordinator)
                .disabled(phase == .results)
            if phase == .results {
                HStack(spacing: 24) {
                    Button {
                        for model in rig.dashboards { model.requestRematch() }
                    } label: {
                        Label("Rematch", systemImage: "arrow.clockwise")
                            .font(.system(size: 28, weight: .black, design: .rounded))
                            .frame(minWidth: 230, minHeight: 78)
                    }
                    .buttonStyle(TVWorkshopButtonStyle(selected: true))
                    .accessibilityIdentifier("race-rematch")
                    .focused($focus, equals: .rematch)
                    RaceResultShareButton(coordinator: rig.coordinator)
                }
                .padding(24)
            } else {
                VStack(alignment: .trailing, spacing: 14) {
                    ForEach(rig.dashboards.indices, id: \.self) { seat in
                        let model = rig.dashboards[seat]
                        if let car = model.myCar {
                            VStack(spacing: 10) {
                                if rig.dashboards.count > 1 {
                                    Text(model.player.name)
                                        .font(.system(size: 23, weight: .heavy, design: .rounded))
                                }
                                if !reduceMotion {
                                    ReactionCamButton { model.setReactionCam(on: $0) }
                                        .focused($focus, equals: .camera(seat))
                                }
                                boostButton(seat, meter: car.boostMeter)
                            }
                            .padding(10)
                            .background(.black.opacity(0.70), in: RoundedRectangle(cornerRadius: 28))
                            .foregroundStyle(.white)
                            .focusSection()
                        }
                    }
                }
                .padding(24)
            }
        }
        .onPlayPauseCommand {
            if phase == .racing { input.command(.remote, seat: lastSeat) }
        }
        .onChange(of: focus) { _, value in
            switch value {
            case let .camera(seat), let .boost(seat): lastSeat = seat
            default: break
            }
        }
        .onChange(of: phase) { _, phase in
            if phase != .racing {
                for seat in rig.dashboards.indices { input.release(seat) }
            }
            if phase == .results { focus = .rematch }
        }
        .onChange(of: rig.dashboards.first?.myCar != nil) { _, present in
            if present && phase != .results { focus = .boost(lastSeat) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in input.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in input.refresh() }
        .onChange(of: reduceMotion) { _, _ in
            if scenePhase == .active { connect() }
        }
        .onChange(of: scenePhase) { _, next in
            if next == .active { connect() } else { input.disconnect() }
        }
        .onAppear { if scenePhase == .active { connect() } }
        .onDisappear { input.disconnect() }
    }

    private func connect() {
        input.connect(rig.dashboards) { [coordinator = rig.coordinator, reduceMotion] in
            if !reduceMotion { coordinator.driverView.toggle() }
        }
    }

    private func boostButton(_ seat: Int, meter: Float) -> some View {
        let firing = input.boost.seats[seat] != nil
        let percentage = Int(min(max(meter, 0), 2) * 100)
        let pad = input.pads[seat] != nil
        return Button {
            input.command(.remote, seat: seat)
        } label: {
            VStack(spacing: 5) {
                HStack(spacing: 10) {
                    Image(systemName: firing ? "flame.fill" : "bolt.fill")
                    Text(firing ? "Stop boost" : meter >= 1 ? "Boost!" : "Charging")
                    Spacer(minLength: 4)
                    Text("\(percentage)%").monospacedDigit()
                }
                .font(.system(size: 24, weight: .black, design: .rounded))
                HStack(spacing: 8) {
                    Image(systemName: "playpause.fill")
                    Text(pad ? "or hold RT" : "Boost")
                    if pad && !reduceMotion {
                        Divider().frame(height: 20)
                        Label("LB", systemImage: "video.fill")
                    }
                }
                .font(.system(size: 20, weight: .bold, design: .rounded))
            }
            .frame(width: 280, height: 88)
        }
        .buttonStyle(TVWorkshopButtonStyle(selected: firing))
        .accessibilityLabel(firing ? "Stop boost" : "Boost")
        .accessibilityValue("\(percentage) percent")
        .accessibilityHint(pad ? "Press Play Pause or hold the right trigger to boost." : "Press Select or Play Pause to toggle boost.")
        .accessibilityIdentifier("race-boost")
        .focused($focus, equals: .boost(seat))
        .onChange(of: meter) { _, meter in
            if meter <= 0 { input.release(seat) }
        }
        .onDisappear { input.release(seat) }
    }
}
#endif
