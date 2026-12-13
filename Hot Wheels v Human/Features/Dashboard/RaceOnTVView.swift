import SwiftUI
import SwiftData

#if os(tvOS)
struct RaceOnTVView: View {
    var showSetup = false
    var body: some View { ArenaLobbyView() }
}
#else
/// Always reachable, even before another device starts its room. Opening the
/// workshop does not start discovery or trigger a privacy prompt.
struct RaceOnTVView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var size
    @Query(sort: \CarDesignRecord.name) private var cars: [CarDesignRecord]
    @Query(sort: \DriverProfileRecord.name) private var drivers: [DriverProfileRecord]
    @Query(sort: \TrackBlueprintRecord.name) private var tracks: [TrackBlueprintRecord]
    @State var showSetup = false
    @State private var active: NearbyRig?

    var body: some View {
        ZStack {
            if let active {
                NearbyRaceScreen(rig: active)
            } else if showSetup {
                RaceSetupView { showSetup = false }
            } else {
                LobbyBackground(energy: 0.25).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 20) {
                        Label("Race Nearby", systemImage: "flag.2.crossed.fill")
                            .font(.system(.largeTitle, design: .rounded, weight: .black))
                        CarTurntableView(design: app.raceDesign)
                            .frame(height: size == .compact ? 155 : 225)
                        choices
                        HStack(spacing: 12) {
                            start("Host", icon: "wifi", host: true)
                            start("Join", icon: "person.2.fill", host: false)
                        }
                        Text("Host here or join a nearby iPhone, iPad or Apple TV on the same Wi-Fi.")
                            .font(.callout).multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.8))
                        if size != .compact {
                            Button("Draft a series") { showSetup = true }
                                .buttonStyle(.bordered).tint(.white)
                        }
                    }.frame(maxWidth: 540).padding(20)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .foregroundStyle(.white)
        .background(Color(red: 0.07, green: 0.08, blue: 0.13).ignoresSafeArea())
        .font(.system(.headline, design: .rounded, weight: .bold))
    }

    @ViewBuilder private var choices: some View {
        VStack(spacing: 0) {
            Menu {
                ForEach(cars.compactMap(\.design) + CarDesign.presets) { car in
                    Button(car.name) { app.selectedDesign = car }
                }
            } label: { choice("car.fill", app.raceDesign.name) }
            Divider().overlay(.white.opacity(0.2))
            Menu {
                ForEach(drivers.filter { app.selectedProfile != nil && $0.ownerProfileID == app.selectedProfile?.id }.compactMap(\.profile) + DriverProfile.presets) { driver in
                    Button(driver.name) { app.selectedDriver = driver }
                }
            } label: { choice("person.fill", app.raceDriver.name) }
            Divider().overlay(.white.opacity(0.2))
            Menu {
                ForEach(tracks, id: \.persistentModelID) { entry in
                    if let course = entry.blueprint {
                        Button(entry.name) { select(course) }
                    }
                }
                ForEach(TrackBlueprint.starters, id: \.blueprint.trackId) { item in
                    Button(item.name) { select(item.blueprint) }
                }
            } label: { choice("road.lanes", courseName) }
        }
        .padding(.horizontal, 18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .environment(\.colorScheme, .dark)
    }

    private var courseName: String {
        if app.rankedTrackPicks.count > 1 { return "\(app.rankedTrackPicks.count) tracks" }
        let track = app.raceTrackList[0]
        if track == .demo { return "Practice loop" }
        return tracks.first { $0.blueprint?.trackId == track.trackId }?.name ??
            TrackBlueprint.starters.first { $0.blueprint.trackId == track.trackId }?.name ?? "Custom track"
    }

    private func select(_ course: TrackBlueprint) {
        app.selectedBlueprint = course
        app.rankedTrackPicks = [course]
    }

    private func choice(_ icon: String, _ name: String) -> some View {
        HStack {
            Image(systemName: icon).foregroundStyle(.yellow).frame(width: 28)
            Text(name).multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.up.chevron.down").foregroundStyle(.secondary)
        }.frame(minHeight: 58).contentShape(Rectangle())
    }

    private func start(_ title: String, icon: String, host: Bool) -> some View {
        Button { active = NearbyRig(host: host, app: app) } label: {
            Label(title, systemImage: icon)
                .font(.system(.title3, design: .rounded, weight: .black))
                .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent)
        .tint(host ? .yellow : .indigo)
        .foregroundStyle(host ? .black : .white)
        .accessibilityIdentifier(host ? "nearby-host" : "nearby-join")
    }
}

@MainActor final class NearbyRig {
    let network: MultipeerTransport
    let host: RaceCoordinator?
    let model: DashboardModel
    let design: CarDesign
    let tracks: [TrackBlueprint]

    init(host: Bool, app: AppModel) {
        let network = MultipeerTransport()
        self.network = network
        self.host = host ? RaceCoordinator(transport: network) : nil
        model = host ? network.makeHostPad() : DashboardModel(transport: network, playerName: "Guest")
        var car = app.stampedRaceDesign()
        car.drawingStrokes = nil
        design = car
        tracks = app.raceTrackList
    }

    #if DEBUG
    private var testGuest: DashboardModel?
    private var testJoin: Task<Void, Never>?

    /// Private UI sessions can drive a second dashboard through real loopback
    /// TLS. Exercise the normal start/finish path without advertising to a LAN.
    private func prepareTestDriver() {
        guard host != nil, HWTestSession.isActive,
              ProcessInfo.processInfo.arguments.contains("-HWNearbyPeer") else { return }
        network.useLoopbackForTesting()
        let peer = MultipeerTransport()
        peer.useLoopbackForTesting()
        let guest = DashboardModel(transport: peer, playerName: "Guest")
        testGuest = guest
        guest.start()
        testJoin = Task { [weak self] in
            for _ in 0..<300 {
                guard let self, !Task.isCancelled else { return }
                if let room = self.network.testRoom {
                    if guest.transportState == .connected {
                        guest.submitAndReady(designs: [CarDesign.presets[1]], tracks: [.demo],
                                             config: MatchConfig(mode: .onePlayer))
                        return
                    }
                    if !peer.connecting { peer.join(room, code: self.network.code) }
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }
    #endif

    func start() {
        #if DEBUG
        prepareTestDriver()
        #endif
        host?.start()
        model.start()
        if host != nil { submit() }
    }

    func submit() {
        model.submit(designs: [design], tracks: tracks, config: MatchConfig(mode: .onePlayer))
    }

    func stop() {
        #if DEBUG
        testJoin?.cancel()
        testGuest?.stop()
        #endif
        model.stop()
        host?.stop()
    }
}

private struct NearbyRaceScreen: View {
    let rig: NearbyRig
    @State private var room: MultipeerTransport.Room?
    @State private var pin = ""
    @State private var share: RaceSharePresentation?
    private var network: MultipeerTransport { rig.network }
    private var grid: RaceGrid { network.grid }
    private var pad: DashboardModel { rig.model }
    private var isHost: Bool { rig.host != nil }

    var body: some View {
        ZStack {
            if let host = rig.host { ArenaView(coordinator: host, mobileHost: true) }
            if !isHost && network.state != .connected {
                panel { pairing }
            } else if let result = grid.result {
                panel { results(result) }
            } else if grid.shareOnly {
                panel {
                    if pad.sharedRace != nil { shareButton }
                    else { ProgressView("Receiving the finish photo…") }
                }
            } else if grid.round == nil {
                panel { lobby }
            } else if let car = pad.myCar, pad.phase != .results {
                if let host = rig.host {
                    hostControls(car, host: host)
                } else { instruments(car) }
            } else if !isHost {
                ProgressView("On the starting grid…").tint(.yellow)
            }
        }
        .onAppear { rig.start() }
        .onDisappear { rig.stop() }
        .onChange(of: pad.transportState) { _, state in
            if !isHost, state == .connected, !grid.shareOnly, grid.round == nil { rig.submit() }
        }
        .sheet(item: $share) { RaceShareSheet(payload: $0.payload) }
    }

    @HWReduceMotion private var reduceMotion
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.verticalSizeClass) private var heightClass

    /// Keep the track visible. The regular arena radio was designed for a wide
    /// screen and its row of six presets is wider than a phone in portrait.
    private func hostControls(_ car: CarSnapshot, host: RaceCoordinator) -> some View {
        let compact = widthClass == .compact || heightClass == .compact
        let side: CGFloat = compact ? 116 : 176
        return VStack {
            Spacer()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: "%.2f s", car.finishTime ?? car.elapsedTime ?? 0))
                        .accessibilityIdentifier("nearby-clock")
                        .font(.system(.title3, design: .monospaced, weight: .bold))
                    Text(car.speedLabel).font(.subheadline.monospacedDigit())
                }
                .padding(12).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 16))
                Spacer()
                BoostButtonView(meter: car.boostMeter, begin: pad.beginBoost, end: pad.endBoost)
                    .scaleEffect(side / 190).frame(width: side, height: side)
            }
        }
        .padding(12)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    ForEach(TrackVisibility.allCases, id: \.self) { mode in
                        Button { host.trackVisibility = mode } label: {
                            Label(mode.title, systemImage: mode == host.trackVisibility ? "checkmark" : mode.symbolName)
                        }
                    }
                } label: { Label("Track", systemImage: host.trackVisibility.symbolName) }
                Menu {
                    Button(host.radioOn ? "Radio off" : "Radio on") {
                        host.radioOn.toggle()
                        if host.radioOn { SoundBank.shared.playMusic(host.radioStation.track) }
                        else { SoundBank.shared.stopMusic() }
                    }
                    ForEach(RadioStation.allCases, id: \.self) { preset in
                        Button {
                            host.radioStation = preset
                            host.radioOn = true
                            SoundBank.shared.playMusic(preset.track)
                        } label: {
                            Label(preset.label, systemImage: host.radioOn && preset == host.radioStation ? "checkmark" : preset.symbol)
                        }
                    }
                } label: { Label("Radio", systemImage: host.radioOn ? "radio.fill" : "speaker.slash.fill") }
                Button { host.driverView.toggle() } label: {
                    Label(host.driverView ? "Chase camera" : "Driver camera",
                          systemImage: host.driverView ? "video.fill" : "steeringwheel")
                }
                .disabled(reduceMotion)
                .accessibilityIdentifier("race-camera")
            }
        }
    }

    private func panel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                content()
                if let problem = network.problem ?? grid.problem {
                    Text(problem).foregroundStyle(.orange)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 510).padding(24)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 26))
            .padding(16).frame(maxWidth: .infinity)
        }
        .background(Color(red: 0.06, green: 0.08, blue: 0.15).ignoresSafeArea())
    }

    @ViewBuilder private var pairing: some View {
        Label("Join a race", systemImage: "wifi")
            .font(.system(.title, design: .rounded, weight: .black))
            .accessibilityIdentifier("nearby-browser")
        if network.connecting {
            ProgressView().tint(.yellow)
            Text("Connecting…")
        } else if network.rooms.isEmpty {
            ProgressView().tint(.yellow)
            Text("Looking for a host…")
            Text("Open Race Nearby on your host and allow Local Network on both devices.")
                .font(.body)
        } else {
            ForEach(network.rooms) { option in
                Button {
                    room = option
                    pin = ""
                } label: {
                    Label(option.name, systemImage: room == option ? "checkmark.circle.fill" : "flag.checkered")
                        .frame(maxWidth: .infinity, minHeight: 50)
                }.buttonStyle(.bordered).tint(.yellow)
            }
            if let room, network.rooms.contains(room) {
                SecureField("6-digit code", text: $pin)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .textFieldStyle(.roundedBorder)
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("nearby-pin")
                    .onChange(of: pin) { _, new in pin = String(new.filter(\.isNumber).prefix(6)) }
                Button("Join \(room.name)") { network.join(room, code: pin) }
                    .buttonStyle(.borderedProminent).tint(.indigo)
                    .disabled(pin.count != 6)
            }
        }
    }

    @ViewBuilder private var lobby: some View {
        if isHost {
            Label(network.roomName, systemImage: "wifi")
                .accessibilityIdentifier("nearby-room")
            Text(verbatim: network.code)
                .font(.system(size: 52, weight: .black, design: .rounded)).monospacedDigit()
                .foregroundStyle(.yellow).accessibilityIdentifier("nearby-code")
            Text("Choose this room on each device and enter the code.").font(.body)
        }
        if let course = grid.track {
            Label(course.name, systemImage: "flag.checkered")
                .font(.system(.title2, design: .rounded, weight: .heavy))
        }
        ForEach(grid.seats) { seat in
            HStack {
                Image(systemName: seat.ready ? "checkmark.circle.fill" : "car.fill")
                    .foregroundStyle(seat.ready ? .green : .yellow)
                Text(seat.name)
                Spacer()
                if seat.id == pad.player.id { Text("You").foregroundStyle(.yellow) }
            }
        }
        if isHost && grid.seats.count < 2 { Text("Waiting for a racer…") }
        else { readyButton }
    }

    private var readyButton: some View {
        let ready = grid.seats.first { $0.id == pad.player.id }?.ready == true
        return Button {
            if grid.result != nil { pad.requestRematch() } else { pad.sendReady() }
        } label: {
            Label(ready ? "Waiting for racers…" : grid.result == nil ? "Ready" : "Race again",
                  systemImage: ready ? "checkmark.circle" : "flag.checkered")
                .frame(maxWidth: .infinity, minHeight: 55)
        }.buttonStyle(.borderedProminent).tint(.yellow).foregroundStyle(.black)
            .disabled(ready || grid.track == nil || grid.seats.isEmpty)
            .accessibilityIdentifier("nearby-ready")
    }

    private func instruments(_ car: CarSnapshot) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                Label(grid.track?.name ?? "Racing", systemImage: "flag.checkered")
                    .font(.system(.title2, design: .rounded, weight: .black))
                if case .countdownTick(let tick) = pad.lastEvent, pad.phase == .countdown {
                    Text(tick == 0 ? "GO!" : "\(tick)").font(.largeTitle).foregroundStyle(.yellow)
                } else {
                    Text(String(format: "%.2f s  ·  ", car.finishTime ?? car.elapsedTime ?? 0) + car.speedLabel)
                        .monospacedDigit()
                }
                ForEach(grid.seats) { seat in
                    let mine = seat.id == pad.player.id
                    let progress = pad.snapshot?.cars.first { $0.playerID == seat.id }?.progress ?? 0
                    VStack(alignment: .leading, spacing: 4) {
                        Text((mine ? "You · " : "") + seat.name + (seat.connected ? "" : " · offline"))
                        ProgressView(value: min(max(progress, 0), 1)).tint(mine ? .yellow : .cyan)
                    }
                }
                BoostButtonView(meter: car.boostMeter, begin: pad.beginBoost, end: pad.endBoost)
                ReactionCamButton { pad.setReactionCam(on: $0) }
                TrackVisibilityPicker(selection: pad.trackVisibility, size: 54) { pad.setTrackVisibility($0) }
            }.frame(maxWidth: 520).padding(20).frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func results(_ result: RaceShareResult) -> some View {
        Label("Finish times", systemImage: "flag.checkered")
            .font(.system(.title, design: .rounded, weight: .black))
        ForEach(result.rankedEntries) { entry in
            HStack {
                if result.winner?.id == entry.id { Image(systemName: "trophy.fill").foregroundStyle(.yellow) }
                Text((entry.id == pad.player.id ? "You · " : "") + entry.carName)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(RaceReadout.elapsed(entry.finishTime))
                    Text("Peak " + RaceReadout.peak(entry.topSpeed)).font(.caption)
                    if let third = entry.bestThird, third.isValid {
                        Text("Best third " + third.label).font(.caption)
                    }
                }.monospacedDigit()
            }
        }
        if grid.seats.contains(where: { !$0.connected }) { Text("Waiting for a racer to reconnect…") }
        else { readyButton }
        if let host = rig.host { RaceResultShareButton(coordinator: host) }
        else { shareButton }
    }

    private var shareButton: some View {
        Button {
            if let payload = pad.sharedRace { share = RaceSharePresentation(payload: payload) }
            else { pad.requestRaceShare() }
        } label: {
            Label(pad.sharedRace == nil ? "Get Race Image" : "Share Race", systemImage: "square.and.arrow.up")
                .frame(minHeight: 52)
        }.buttonStyle(.bordered).tint(.yellow)
    }
}

#endif

struct HomeButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button {
            SoundBank.shared.play("ui_back")
            dismiss()
        } label: {
            Label("Home", systemImage: "chevron.left")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .padding(.horizontal, 18)
                .frame(height: 60)   // ≥ 60 pt tap target (CLAUDE.md)
                .background(.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}
