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
    func connect(_ players: [DashboardModel], pads: [GCExtendedGamepad]? = nil) {
        self.players = players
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
        }
    }

    func command(_ source: TVBoostState.Source, seat: Int, pressed: Bool = true) {
        guard players.indices.contains(seat) else { return }
        let player = players[seat]
        let armed = player.canBoost
        guard let start = boost.change(source, seat: seat, pressed: pressed, armed: armed) else { return }
        if start { player.beginBoost() } else { player.endBoost() }
    }

    func release(_ seat: Int) {
        if let source = boost.seats[seat] { command(source, seat: seat, pressed: false) }
    }

    private func detach(_ pad: GCExtendedGamepad, from seat: Int) {
        pad.rightTrigger.pressedChangedHandler = nil
        command(.trigger, seat: seat, pressed: false)
        pads[seat] = nil
    }

    func disconnect() {
        for (seat, pad) in pads { detach(pad, from: seat) }
        for seat in players.indices { release(seat) }
        players = []
    }
}

// The panel supplies its own shared focus ring. tvOS's plain button style
// would instead scale and bleach the first readout over the second.
private struct SharedBoostKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.75 : 1)
    }
}

private struct SharedBoostStatus: ViewModifier {
    let seat: Int
    let meter: Float
    let input: TVRaceInput
    let dashboard: DashboardModel

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(input.boost.seats[seat] == nil
                ? "Player \(seat + 1) boost" : "Player \(seat + 1) stop boost")
            .accessibilityValue("\(BoostButtonView.percent(meter)) percent")
            .accessibilityHint(seat == 0 ? "Press Select to toggle." : "Press Play Pause to toggle.")
            .onChange(of: dashboard.canBoost) { _, ready in
                if !ready { input.release(seat) }
            }
            .onDisappear { input.release(seat) }
    }
}

struct TVLocalArena: View {
    let rig: SoloRig
    @Environment(\.scenePhase) private var scenePhase
    @State private var input = TVRaceInput()
    @FocusState private var focus: Control?

    private enum Control: Hashable { case boost, rematch }
    private var sharedRemote: Bool { rig.dashboards.count == 2 }
    private let seatHeight: CGFloat = 88
    private let seatSpacing: CGFloat = 12
    private var phase: RacePhase { rig.coordinator.session.phase }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ArenaView(coordinator: rig.coordinator)
                .disabled(phase == .results)
            if phase == .results {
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
                .padding(24)
            } else if sharedRemote {
                sharedBoost
            } else if let car = rig.dashboards.first?.myCar {
                boostButton(0, meter: car.boostMeter)
                    .padding(10)
                    .background(.black.opacity(0.70), in: RoundedRectangle(cornerRadius: 28))
                    .foregroundStyle(.white)
                    .focusSection()
                    .padding(24)
            }
        }
        .onPlayPauseCommand {
            if phase == .racing { input.command(.remote, seat: sharedRemote ? 1 : 0) }
        }
        .modifier(TVRaceBack(coordinator: rig.coordinator))
        .onChange(of: phase) { _, phase in
            if phase != .racing {
                for seat in rig.dashboards.indices { input.release(seat) }
            }
            if phase == .results { focus = .rematch }
            if phase == .countdown { focus = .boost }
        }
        .onChange(of: rig.dashboards.first?.myCar != nil) { _, present in
            if present && phase != .results { focus = .boost }
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in input.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in input.refresh() }
        .onChange(of: scenePhase) { _, next in
            if next == .active { connect() } else { input.disconnect() }
        }
        .onAppear { if scenePhase == .active { connect() } }
        .onDisappear { input.disconnect() }
    }

    private func connect() {
        input.connect(rig.dashboards)
    }

    // There is intentionally only one focus stop for the remote. Select is
    // always player one's button here, never a global interception of another
    // control. Play/Pause goes straight to player two regardless of focus.
    private var sharedBoost: some View {
        VStack(spacing: seatSpacing) {
            if let car = rig.dashboards[0].myCar {
                Button { input.command(.remote, seat: 0) } label: {
                    seatReadout(0, meter: car.boostMeter)
                        // The whole visible shared controller is one native focus
                        // target. Its lower half lines up with Dashboard/Radio.
                        .padding(.bottom, rig.dashboards[1].myCar == nil ? 0 : seatHeight + seatSpacing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SharedBoostKeyStyle())
                .focused($focus, equals: .boost)
                .accessibilityIdentifier("race-boost")
                .modifier(seatStatus(0, meter: car.boostMeter))
            }
        }
        .overlay(alignment: .bottom) {
            if let car = rig.dashboards[1].myCar {
                seatReadout(1, meter: car.boostMeter)
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("race-boost-2")
                    .accessibilityAction { input.command(.remote, seat: 1) }
                    .modifier(seatStatus(1, meter: car.boostMeter))
            }
        }
        .padding(12)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 28))
        .overlay {
            if focus == .boost {
                RoundedRectangle(cornerRadius: 28).strokeBorder(.white, lineWidth: 4)
            }
        }
        .focusSection()
        .padding(24)
    }

    private func seatStatus(_ seat: Int, meter: Float) -> some ViewModifier {
        SharedBoostStatus(seat: seat, meter: meter, input: input, dashboard: rig.dashboards[seat])
    }

    private func seatReadout(_ seat: Int, meter: Float) -> some View {
        let firing = input.boost.seats[seat] != nil
        return HStack(spacing: 14) {
            TVRacerBadge(seat: seat)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Image(systemName: seat == 0 ? "circle.inset.filled" : "playpause.fill")
                    Text(seat == 0 ? "Center" : "Play/Pause")
                    if input.pads[seat] != nil { Text("· RT") }
                }
                .font(.system(size: 21, weight: .bold, design: .rounded))
                HStack(spacing: 8) {
                    Image(systemName: firing ? "flame.fill" : "bolt.fill")
                    Text(firing ? "Stop" : meter > 0 ? "Boost" : "Charging")
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    Text("\(BoostButtonView.percent(meter))%").monospacedDigit()
                }
                .font(.system(size: 23, weight: .black, design: .rounded))
            }
        }
        .lineLimit(1)
        .frame(width: 300, height: seatHeight)
        .padding(.horizontal, 14)
        .foregroundStyle(firing ? Color.black : .white)
        .background(firing ? (seat == 0 ? Color.yellow : .cyan) : .white.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 16))
    }

    private func boostButton(_ seat: Int, meter: Float) -> some View {
        let firing = input.boost.seats[seat] != nil
        let percentage = BoostButtonView.percent(meter)
        let pad = input.pads[seat] != nil
        return Button {
            input.command(.remote, seat: seat)
        } label: {
            VStack(spacing: 5) {
                HStack(spacing: 10) {
                    Image(systemName: firing ? "flame.fill" : "bolt.fill")
                    Text(firing ? "Stop boost" : meter > 0 ? "Boost!" : "Charging")
                    Spacer(minLength: 4)
                    Text("\(percentage)%").monospacedDigit()
                }
                .font(.system(size: 24, weight: .black, design: .rounded))
                HStack(spacing: 8) {
                    Image(systemName: "playpause.fill")
                    Text(pad ? "or hold RT" : "Boost")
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
        .focused($focus, equals: .boost)
        .onChange(of: meter) { _, meter in
            if meter <= 0 { input.release(seat) }
        }
        .onDisappear { input.release(seat) }
    }
}
#endif
