//
//  ArenaLobbyView.swift
//  Hot Wheels v Human
//
//  TV entry point: advertises `hwvh-race` on appear, shows connected
//  players, hands off to ArenaView once the race starts. The iPad is
//  still the primary controller (READY lives there), but the lobby also
//  has a focusable START RACE button for a couch short an iPad
//  (Home README).
//

import SwiftUI

struct ArenaLobbyView: View {
    @HWReduceMotion private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var coordinator = RaceCoordinator(transport: MultipeerTransport())

    private var allReady: Bool {
        !coordinator.players.isEmpty
            && coordinator.players.allSatisfy { coordinator.isReady($0.id) }
    }

    private var canStart: Bool {
        !coordinator.players.isEmpty && coordinator.players.allSatisfy {
            coordinator.design(for: $0.id) != nil && coordinator.pickCount($0.id) > 0
        }
    }

    /// Feeds LobbyBackground: warms and quickens as connected racers join
    /// and ready up, so the room visibly "fills up" on the TV itself.
    private var lobbyEnergy: Double {
        guard !coordinator.players.isEmpty else {
            return coordinator.transportState == .searching ? 0.12 : 0
        }
        let readyCount = coordinator.players.filter { coordinator.isReady($0.id) }.count
        let joinFraction = Double(coordinator.players.count) / Double(RaceCoordinator.maxPlayers)
        let readyFraction = Double(readyCount) / Double(coordinator.players.count)
        return 0.15 + 0.35 * joinFraction + 0.5 * readyFraction
    }

    var body: some View {
        ZStack {
            // Always mounted, even during .lobby: this is what calls
            // coordinator.attach(root:), and startRaceIfReady() can't
            // leave .lobby without a root already attached. Gating this
            // view behind "phase != .lobby" was a deadlock — the phase
            // could never change because the thing that changes it was
            // waiting on this view to appear first. The lobby overlay
            // below covers the (trackless) scene until the race starts.
            ArenaView(coordinator: coordinator)
                .id(ObjectIdentifier(coordinator))
                .disabled(coordinator.session.phase == .lobby || coordinator.session.phase == .results)
                .accessibilityHidden(coordinator.session.phase == .lobby)
            if coordinator.session.phase == .lobby {
                lobby
            } else if coordinator.session.phase == .results {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        VStack(spacing: 12) {
                            Button { coordinator.hostRematch() } label: {
                                Label(coordinator.raceCount > 1 ? "NEXT RACE!" : "REMATCH!", systemImage: "arrow.clockwise")
                                    .font(.system(size: 30, weight: .black, design: .rounded))
                                    .frame(minWidth: 260, minHeight: 84)
                            }
                            #if os(tvOS)
                            .buttonStyle(TVWorkshopButtonStyle(selected: true))
                            #else
                            .buttonStyle(.borderedProminent).tint(.yellow).foregroundStyle(.black)
                            #endif
                            .accessibilityIdentifier("race-rematch")
                            #if !os(tvOS)
                            RaceResultShareButton(coordinator: coordinator)
                            #endif
                        }
                    }
                }.padding(24)
            }
        }
        .onAppear { coordinator.start() }
        .onDisappear {
            if !coordinator.isPresentingResultShare { coordinator.stop() }
        }
        // Siri Remote play/pause = start now, skipping the READY wait (a racer
        // wandered off, or you just want to watch). No-ops until an iPad has
        // sent a car, so a stray click on an empty lobby does nothing.
        #if os(tvOS)
        .modifier(TVRaceBack(coordinator: coordinator))
        .onPlayPauseCommand {
            if coordinator.session.phase == .lobby && canStart { coordinator.hostStartRace() }
        }
        #endif
        .onChange(of: coordinator.players.count) { old, new in
            if new > old { SoundBank.shared.play("player_join_horn") }
        }
    }

    private var lobby: some View {
        VStack(spacing: 28) {
            VStack(spacing: 6) {
                Label("Race Nearby", systemImage: "wifi")
                    .font(.system(size: 64, weight: .black, design: .rounded))
                    .symbolEffect(.bounce, value: coordinator.players.count)
                if !coordinator.players.isEmpty {
                    Text("\(coordinator.players.count) of \(RaceCoordinator.maxPlayers) racers")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.yellow)
                }
            }
            if let code = coordinator.nearbyCode, coordinator.transportState != .dropped {
                HStack(spacing: 30) {
                    if let room = coordinator.nearbyRoomName {
                        Label(room, systemImage: "tv.fill")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                    }
                    Text(verbatim: code)
                        .font(.system(size: 62, weight: .black, design: .monospaced))
                        .tracking(8)
                        .foregroundStyle(.yellow)
                        .accessibilityLabel("Room code " + code.map(String.init).joined(separator: " "))
                        .accessibilityIdentifier("nearby-room-code")
                }
                .padding(.horizontal, 32).padding(.vertical, 12)
                .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 20))
            }
            if coordinator.players.isEmpty {
                joinGuide
            } else {
                Text(allReady ? "Everybody's ready — let's race!"
                               : "Tap Ready on each device to race.")
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .foregroundStyle(allReady ? .green : .secondary)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: allReady)
            }
            HStack(spacing: 24) {
                ForEach(Array(coordinator.players.enumerated()), id: \.element.id) { index, player in
                    playerCard(player)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.75), value: coordinator.players.count)
            if canStart {
                Button {
                    coordinator.hostStartRace()
                } label: {
                    Label(allReady ? "START RACE!" : "START ANYWAY", systemImage: "flag.checkered")
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                        .frame(width: 380, height: 84)
                }
                .buttonStyle(.borderedProminent)
                .tint(allReady ? .yellow : .white.opacity(0.22))
                .foregroundStyle(allReady ? .black : .white)
                .scaleEffect(allReady ? 1.04 : 1)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: allReady)
            }
            Button { dismiss() } label: {
                Label("Back to workshop", systemImage: "chevron.left")
                    .padding(.horizontal, 18)
                    .frame(minHeight: 66)
            }
            #if os(tvOS)
            .buttonStyle(TVWorkshopButtonStyle())
            #endif
            .accessibilityIdentifier("nearby-host-back")
            if let rejection = coordinator.lastRejection {
                Label(rejection, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(.orange, in: RoundedRectangle(cornerRadius: 16))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: coordinator.lastRejection)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if os(tvOS)
        .background { TVStuntStage(recipe: .nearby).opacity(0.50).ignoresSafeArea() }
        #else
        .background(LobbyBackground(energy: lobbyEnergy).opacity(0.35).ignoresSafeArea())
        #endif
        // Translucent scrim, not an opaque fill: the ArenaView orbiting behind
        // the lobby shows through, while the dark wash keeps the white text
        // readable over a bright themed sky.
        .background(.black.opacity(0.4))
        .foregroundStyle(.white)
    }

    /// One racer's card: their actual car (once its design has synced),
    /// name, track picks, and a big unmistakable ready/not pill — a kid
    /// checking the TV from across the room shouldn't have to squint.
    private func playerCard(_ player: PlayerInfo) -> some View {
        let ready = coordinator.isReady(player.id)
        return VStack(spacing: 10) {
            if let design = coordinator.design(for: player.id) {
                CarSwatchView(design: design, size: 72)
            } else {
                Circle()
                    .fill(.white.opacity(0.1))
                    .overlay {
                        Image(systemName: "car.side.fill")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .frame(width: 72, height: 72)
            }
            Text(player.name)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .lineLimit(1)
            let picks = coordinator.pickCount(player.id)
            if picks > 0 {
                // Everyone drafts tracks; the series alternates picks.
                Label(picks == 1 ? "1 track" : "\(picks) tracks", systemImage: "map.fill")
                    .font(.system(size: 15, weight: .black, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.yellow, in: Capsule())
            }
            Label(ready ? "READY!" : "getting set…",
                  systemImage: ready ? "checkmark.circle.fill" : "ellipsis.circle")
                .font(.system(size: 19, weight: .heavy, design: .rounded))
                .foregroundStyle(ready ? .green : .white.opacity(0.65))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(ready ? Color.green.opacity(0.2) : Color.white.opacity(0.08), in: Capsule())
                .contentTransition(.symbolEffect(.replace))
        }
        .padding(22)
        .frame(width: 270)
        .background(.white.opacity(ready ? 0.14 : 0.08), in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(ready ? Color.green.opacity(0.7) : .white.opacity(0.15),
                        lineWidth: ready ? 3 : 1)
        }
        .shadow(color: ready ? .green.opacity(0.35) : .clear, radius: 16)
        .animation(.easeInOut(duration: 0.3), value: ready)
    }

    private var joinGuide: some View {
        VStack(spacing: 20) {
            Text("Join with iPhone or iPad")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(.yellow)
                .accessibilityIdentifier("nearby-host-guide")
            if coordinator.transportState == .dropped {
                Text("Check Local Network access, then try again.")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Button {
                    coordinator.stop()
                    coordinator = RaceCoordinator(transport: MultipeerTransport())
                    coordinator.start()
                } label: {
                    Label("Try again", systemImage: "arrow.clockwise")
                        .padding(.horizontal, 20).frame(minHeight: 64)
                }
                #if os(tvOS)
                .buttonStyle(TVWorkshopButtonStyle(selected: true))
                #endif
                .accessibilityIdentifier("nearby-host-retry")
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    joinStep(1, "Open \(AppBranding.name) on the same Wi-Fi.", icon: "wifi")
                    joinStep(2, "In Race Nearby, pick a car and track. Tap Join.", icon: "car.side.fill")
                    joinStep(3, "Choose this TV, enter its code and tap Ready.", icon: "flag.checkered")
                }
                Text("Up to \(RaceCoordinator.maxPlayers) racers · Your device controls boost and camera.")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
            }
        }
        .frame(maxWidth: 1010)
        .padding(28)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 24))
    }

    private func joinStep(_ number: Int, _ title: String, icon: String) -> some View {
        HStack(spacing: 16) {
            Text("\(number)")
                .font(.system(size: 26, weight: .black, design: .rounded))
                .foregroundStyle(.black)
                .frame(width: 44, height: 44)
                .background(.yellow, in: Circle())
            Image(systemName: icon)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.yellow)
                .frame(width: 40)
            Text(title)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
            Spacer(minLength: 0)
        }
    }
}
