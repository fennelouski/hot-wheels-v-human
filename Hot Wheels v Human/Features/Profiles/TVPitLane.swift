#if os(tvOS)
import SwiftUI

/// The local gate is also a launch pad. Play and Race Day are guest routes;
/// picking a driver still opens their own workshop, not a temporary guest race.
struct TVPitLane: View {
    let records: [KidProfileRecord]
    let lastProfileID: UUID?
    let driver: (KidProfileRecord) -> DriverProfile?
    let choose: (KidProfileRecord) -> Void
    let add: () -> Void
    let remove: (KidProfileRecord) -> Void

    private enum Target: Hashable { case play, raceDay, settings, manage, racer(UUID), add }
    @FocusState private var focus: Target?
    @State private var managing = false
    @State private var pending: UUID?

    private var racers: [KidProfileRecord] {
        // Keep the recent racer visible even in a large family. Preserve the
        // query's alphabetical order for everyone else.
        guard let recent = records.first(where: { $0.id == lastProfileID }) else { return records }
        return [recent] + records.filter { $0.id != recent.id }
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    VStack(alignment: .leading, spacing: 44) {
                        title
                        raceButtons
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    settings
                }
                .disabled(managing)
                .opacity(managing ? 0.55 : 1)
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .frame(height: size.height * 0.64)

                VStack(alignment: .leading, spacing: 16) {
                    rosterHeading
                    roster(width: size.width, height: max(180, size.height * 0.36 - 112))
                }
                .padding(.top, 10)
            }
            .foregroundStyle(.white)
            .lineLimit(1)
        }
        .background { TVSpeedwayPoster().ignoresSafeArea() }
        .onExitCommand(perform: managing ? { managing = false; focus = .manage } : nil)
        .defaultFocus($focus, .play)
        .onAppear { focus = .play }
        .alert("Remove racer?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: records.first(where: { $0.id == pending })) { racer in
            Button("Cancel", role: .cancel) { pending = nil }
            Button("Remove", role: .destructive) {
                // The alert is the only removal route. Never move focus from
                // a deleted card to another destructive target.
                pending = nil
                managing = false
                focus = .play
                remove(racer)
            }
            .accessibilityIdentifier("tv-profile-confirm-remove")
        } message: { racer in
            Text("This removes \(racer.name) and their saved drivers from this Apple TV.")
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: -19) {
            let brand = AppBranding.name
            if let versus = brand.range(of: " vs ") {
                Text(verbatim: String(brand[..<versus.lowerBound]))
                    .font(.system(size: 110, weight: .black, design: .rounded))
                    .tracking(-4).italic()
                    .padding(.leading, 12)
                HStack(spacing: 22) {
                    Text("vs").italic()
                        .font(.system(size: 61, weight: .black, design: .rounded))
                        .foregroundStyle(PitColors.ink)
                        .padding(.horizontal, 26).padding(.bottom, 6)
                        .background(PitColors.yellow, in: PitSlash())
                        .padding(.top, 10)
                    Text(verbatim: String(brand[versus.upperBound...])).italic()
                        .font(.system(size: 116, weight: .black, design: .rounded))
                        .tracking(-4)
                }
            } else {
                Text(verbatim: brand)
                    .font(.system(size: 154, weight: .black, design: .rounded))
                    .tracking(-4).italic()
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 2, y: 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppBranding.name)
    }

    private var raceButtons: some View {
        HStack(spacing: 32) {
            NavigationLink { QuickPlayView() } label: {
                launchChoice("Play", detail: "Quick race", symbol: "play.fill", width: 306)
            }
            .buttonStyle(PitButtonStyle(primary: true))
            .focused($focus, equals: .play)
            .accessibilityIdentifier("launch-play")

            NavigationLink { TVRaceDayView() } label: {
                launchChoice("Race Day", detail: "1 or 2 players", symbol: "flag.checkered.2.crossed", width: 372)
            }
            .buttonStyle(PitButtonStyle())
            .focused($focus, equals: .raceDay)
            .accessibilityIdentifier("launch-race-day")
        }
        .focusSection()
    }

    private func launchChoice(_ title: LocalizedStringKey, detail: LocalizedStringKey,
                              symbol: String, width: CGFloat) -> some View {
        HStack(spacing: 22) {
            Image(systemName: symbol)
                .font(.system(size: 42, weight: .bold))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 40, weight: .black, design: .rounded))
                Text(detail).font(.system(size: 24, weight: .semibold, design: .rounded))
            }
        }
        .minimumScaleFactor(0.75)
        .padding(.horizontal, 18)
        .frame(width: width, height: 124)
        .contentShape(Rectangle())
    }

    private var settings: some View {
        NavigationLink { GameSettingsView() } label: {
            Label("Settings", systemImage: "gearshape.fill")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .padding(.horizontal, 24).frame(height: 72)
        }
        .buttonStyle(PitButtonStyle())
        .focused($focus, equals: .settings)
        .accessibilityIdentifier("launch-settings")
        .frame(maxWidth: .infinity, alignment: .trailing)
        .focusSection()
    }

    private var rosterHeading: some View {
        HStack(spacing: 24) {
            Text(managing ? "Choose a racer to remove" : "Who's playing?")
                .font(.system(size: 46, weight: .heavy, design: .rounded))
            Spacer()
            if !records.isEmpty {
                Button {
                    managing.toggle()
                    focus = .manage
                } label: {
                    Label(managing ? "Done" : "Manage Racers",
                          systemImage: managing ? "checkmark" : "person.2")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .padding(.horizontal, 24).frame(height: 68)
                }
                .buttonStyle(PitButtonStyle())
                .focused($focus, equals: .manage)
                .accessibilityIdentifier("tv-profile-manage")
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 72)
    }

    @ViewBuilder
    private func roster(width: CGFloat, height: CGFloat) -> some View {
        // Three broad passes for small families, four plus a visible peek for
        // longer lists. A single row never scrolls Play or Race Day offscreen.
        let count = records.count + 1
        let slots = count > 4 ? 4.25 : CGFloat(max(3, count))
        // A navigation transition can propose zero on its first layout pass.
        let tileWidth = max(320, (width - 36 + 28) / slots - 28)
        let tileHeight = height - 28
        ScrollView(.horizontal) {
            HStack(spacing: 28) {
                ForEach(racers) { racer in
                    let recent = racer.id == lastProfileID
                    Button {
                        if managing { pending = racer.id } else { choose(racer) }
                    } label: {
                        racerPass(racer, recent: recent, badge: min(tileWidth * 0.34, tileHeight - 20))
                            .frame(width: tileWidth, height: tileHeight)
                    }
                    .buttonStyle(PitButtonStyle())
                    .focused($focus, equals: .racer(racer.id))
                    .accessibilityLabel(managing ? "Remove \(racer.name)" : "Open \(racer.name)’s workshop")
                    .accessibilityValue(recent ? "Last played" : "")
                    .accessibilityIdentifier("tv-profile-pick-\(racer.id.uuidString)")
                }
                if !managing {
                    Button(action: add) {
                        Label("New Racer", systemImage: "plus.circle.fill")
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                            .frame(width: tileWidth, height: tileHeight)
                    }
                    .buttonStyle(PitButtonStyle())
                    .focused($focus, equals: .add)
                    .accessibilityIdentifier("tv-new-profile")
                    if records.isEmpty {
                        Text("Create a racer to build cars and tracks.")
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .foregroundStyle(PitColors.secondary)
                            .padding(.leading, 16)
                    }
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .frame(height: height)
        .focusSection()
    }

    private func racerPass(_ racer: KidProfileRecord, recent: Bool, badge: CGFloat) -> some View {
        let accent = Color(hex: racer.profile?.colorHex ?? "#2BE2E3")
        return HStack(spacing: 15) {
            PitHelmet(driver: driver(racer), accent: accent)
                .frame(width: badge, height: badge)
            VStack(alignment: .leading, spacing: 6) {
                Text(racer.name)
                    .font(.system(size: 39, weight: .black, design: .rounded))
                    .minimumScaleFactor(0.57)
                if managing {
                    Label("Remove", systemImage: "trash.fill")
                        .foregroundStyle(Color(hex: "#FFB1A6"))
                } else if recent {
                    Label("Last played", systemImage: "clock.fill").foregroundStyle(PitColors.yellow)
                } else {
                    Text("Workshop").foregroundStyle(PitColors.secondary)
                }
            }
            .font(.system(size: 23, weight: .bold, design: .rounded))
            .minimumScaleFactor(0.78)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.system(size: 24, weight: .black))
        }
        .padding(.horizontal, 22)
        .frame(maxHeight: .infinity)
        .background(alignment: .leading) {
            PitSlash().fill(accent.opacity(0.26))
                .frame(width: badge * 1.58).offset(x: -badge * 0.34)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }
}

private enum PitColors {
    static let ink = Color(hex: "#0C152C")
    static let yellow = Color(hex: "#FFD64B")
    static let secondary = Color(hex: "#C6D5ED")
}

private struct PitSlash: Shape {
    func path(in rect: CGRect) -> Path {
        let cut = rect.width * 0.15
        var path = Path()
        path.addLines([CGPoint(x: cut, y: 0), CGPoint(x: rect.width, y: 0),
                       CGPoint(x: rect.width - cut, y: rect.height), CGPoint(x: 0, y: rect.height)])
        path.closeSubpath()
        return path
    }
}

/// Keep the controls fixed at 10-foot scale. The white ring is focus, not
/// selection; the last-played marker persists without copying the ring.
private struct PitButtonStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration, primary: primary)
    }

    private struct Surface: View {
        let configuration: ButtonStyleConfiguration
        let primary: Bool
        @Environment(\.isFocused) private var focused
        @HWReduceMotion private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            configuration.label
                .foregroundStyle(primary ? PitColors.ink : .white)
                .background(primary ? PitColors.yellow : Color(hex: focused ? "#304C7A" : "#1B2D4F"))
                .clipShape(shape)
                .overlay(shape.strokeBorder(.white.opacity(primary ? 0 : 0.16), lineWidth: 2))
                .overlay(shape.inset(by: -7).stroke(.white.opacity(focused ? 1 : 0), lineWidth: 5))
                .brightness(configuration.isPressed ? -0.14 : 0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: focused)
        }
    }
}

private struct TVSpeedwayPoster: View {
    @HWReduceMotion private var reduceMotion
    @State private var float = false

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .topLeading) {
                PitColors.ink
                Image(decorative: "TVPitSpeedway")
                    .resizable().frame(width: width, height: width * 0.375)
                Image(decorative: "TVPitComet")
                    .resizable().scaledToFit()
                    .frame(width: width * 0.519)
                    .offset(x: width * 0.45, y: width * 0.085 + (float ? -6 : 0))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: reduceMotion, initial: true) { _, reduced in
            if reduced { float = false }
            else {
                withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                    float = true
                }
            }
        }
    }
}
#endif
