import SwiftUI

#if os(tvOS)
/// Selection stays yellow after focus moves; the contrasting inset ring follows the remote.
struct TVWorkshopButtonStyle: ButtonStyle {
    var selected = false
    var cornerRadius: CGFloat = 16
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        Surface(label: configuration.label, pressed: configuration.isPressed,
                selected: selected, cornerRadius: cornerRadius, compact: compact)
    }

    private struct Surface: View {
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        let selected: Bool
        let cornerRadius: CGFloat
        let compact: Bool
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled
        @HWReduceMotion private var reduceMotion

        var body: some View {
            label
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .frame(minWidth: compact ? 54 : 60, minHeight: compact ? 54 : 60)
                .padding(.horizontal, compact ? 4 : 14)
                .foregroundStyle(selected ? Color.black : .white)
                .background(selected ? Color.yellow : .white.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(focused ? (selected ? Color.black : Color.white) : .clear, lineWidth: 3)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .opacity(enabled ? 1 : 0.4)
                .scaleEffect(reduceMotion ? 1 : pressed ? 0.98 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: focused)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: pressed)
        }
    }
}

struct TVWorkshopHome: View {
    @Environment(AppModel.self) private var appModel
    @FocusState private var focus: Tile?

    private enum Tile: String, CaseIterable, Hashable {
        case quickPlay, raceDay, iPad, robot, twoPlayer, car, track, garage, racers

        var title: String {
            switch self {
            case .quickPlay: "Quick Play"
            case .raceDay: "Race Day"
            case .car: "Build a Car"
            case .track: "Build a Track"
            case .robot: "Race a Robot"
            case .garage: "Garage"
            case .twoPlayer: "2-Player Build"
            case .racers: "My Racers"
            case .iPad: "Race Nearby"
            }
        }

        var symbol: String {
            switch self {
            case .quickPlay: "play.fill"
            case .raceDay: "flag.checkered.2.crossed"
            case .car: "car.side.fill"
            case .track: "point.topleft.down.to.point.bottomright.curvepath"
            case .robot: "hare.fill"
            case .garage: "door.garage.closed"
            case .twoPlayer: "person.2.fill"
            case .racers: "person.crop.square.fill"
            case .iPad: "wifi"
            }
        }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let inset: CGFloat = geometry.size.width < 1400 ? 16 : 32
                ScrollView {
                    VStack(alignment: .leading, spacing: 32) {
                        header
                        HStack(alignment: .top, spacing: 52) {
                            hero
                                .frame(width: max(320, (geometry.size.width - inset * 2 - 52) * 0.43))
                            VStack(alignment: .leading, spacing: 27) {
                                shelf("Race", accent: Self.mint, tiles: [.raceDay, .iPad, .robot])
                                shelf("Build", accent: Self.amber, tiles: [.car, .track, .twoPlayer])
                                shelf("Collection", accent: Self.blue, tiles: [.garage, .racers])
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        HStack(spacing: 14) {
                            Image(systemName: focus == .iPad ? "wifi" : "appletvremote.gen4.fill")
                                .foregroundStyle(Self.mint)
                            Text(hint)
                                .lineLimit(2)
                        }
                        .font(.system(size: 23, weight: .medium, design: .rounded))
                        .foregroundStyle(Self.muted)
                        .frame(minHeight: 46, alignment: .leading)
                        .accessibilityIdentifier("tv-home-hint")
                    }
                    .padding(.horizontal, inset)
                    .padding(.vertical, 20)
                }
                .scrollIndicators(.hidden)
            }
            .background { nightCircuit.ignoresSafeArea() }
            .foregroundStyle(Self.white)
            .defaultFocus($focus, .quickPlay)
            .onAppear { SoundBank.shared.playMusic("workshop_ambience") }
        }
    }

    private static let white = Color(hex: "#EFF8F5")
    private static let muted = Color(hex: "#B5CBC8")
    private static let mint = Color(hex: "#79EAD2")
    private static let amber = Color(hex: "#FFD279")
    private static let blue = Color(hex: "#A8C6FB")

    private var header: some View {
        HStack(spacing: 16) {
            HStack(spacing: 16) {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.system(size: 37, weight: .heavy))
                    .foregroundStyle(Self.mint)
                    .accessibilityHidden(true)
                Text(verbatim: AppBranding.name)
                    .font(.system(size: 54, weight: .black, design: .rounded))
                    .italic()
                    .tracking(-1.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 24)
            NavigationLink { GameSettingsView() } label: {
                Label("Settings", systemImage: "slider.horizontal.3")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 26, weight: .semibold))
                    .frame(width: 68, height: 66)
            }
            .buttonStyle(HomeActionStyle(accent: Self.mint))
            .accessibilityIdentifier("home-settings")
            Button {
                appModel.selectedProfile = nil
                appModel.selectedDriver = nil
                appModel.selectedDesign = nil
                appModel.selectedBlueprint = nil
                appModel.playerTwoDesign = nil
            } label: {
                Label(appModel.selectedProfile?.name ?? "Switch Player", systemImage: "person.crop.circle")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .lineLimit(1).truncationMode(.tail)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: 280, minHeight: 66)
            }
            .buttonStyle(HomeActionStyle(accent: Self.mint))
            .accessibilityIdentifier("tv-switch-profile")
        }
        .focusSection()
    }

    private var hero: some View {
        let ride = appModel.selectedDesign ?? CarDesign.presets[0]
        return NavigationLink {
            QuickPlayView()
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .bottomLeading) {
                    Ellipse()
                        .fill(Self.mint.opacity(0.12))
                        .frame(width: 460, height: 102)
                        .blur(radius: 28)
                        .frame(maxWidth: .infinity)
                        .offset(y: -36)
                    CarTurntableView(design: ride, ambientSpinRate: 0.22, showroomFraming: true)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    Text("On the grid")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(Self.mint)
                        .padding(.leading, 4)
                        .padding(.bottom, 4)
                }
                .frame(height: 323)
                .clipped()
                HStack(spacing: 15) {
                    Label(ride.name,
                          systemImage: "car.side.fill")
                    Spacer(minLength: 8)
                    Label(appModel.raceDriver.name, systemImage: "person.fill")
                }
                .font(.system(size: 25, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .foregroundStyle(Self.white)
                .padding(.bottom, 4)

                HStack(spacing: 17) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 27, weight: .heavy))
                    Text("Quick Play")
                        .font(.system(size: 40, weight: .black, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 24, weight: .bold))
                }
                .foregroundStyle(Color(hex: "#092221"))
                .padding(.horizontal, 22)
                .frame(height: 76)
                .background(Self.mint, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(26)
            .background {
                LinearGradient(colors: [Color(hex: "#1A3A39"), Color(hex: "#102624")],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                    .clipShape(RoundedRectangle(cornerRadius: 26))
            }
        }
        .buttonStyle(HomeActionStyle(accent: Self.mint, radius: 26))
        .focused($focus, equals: .quickPlay)
        .accessibilityIdentifier("tv-home-quickPlay")
        .focusSection()
    }

    private func shelf(_ title: LocalizedStringKey, accent: Color, tiles: [Tile]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title)
                .font(.system(size: 29, weight: .heavy, design: .rounded))
                .foregroundStyle(accent)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 12) {
                ForEach(tiles, id: \.self) { tile in
                    NavigationLink { destination(tile) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: tile.symbol)
                                .font(.system(size: 29, weight: .semibold))
                                .frame(height: 29)
                                .foregroundStyle(accent)
                            Text(LocalizedStringKey(tile.title))
                                .font(.system(size: 27, weight: .bold, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.71)
                                .foregroundStyle(Self.white)
                        }
                        .padding(.horizontal, 17)
                        .frame(maxWidth: .infinity, minHeight: 114, alignment: .leading)
                    }
                    .buttonStyle(HomeActionStyle(accent: accent))
                    .focused($focus, equals: tile)
                    .accessibilityIdentifier("tv-home-\(tile.rawValue)")
                }
            }
        }
        .focusSection()
    }

    private var nightCircuit: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#081513"), Color(hex: "#07100F"), Color(hex: "#080D13")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { context, size in
                // The linework is a circuit, not a wallpaper grid: tangent
                // straights and parallel lanes reach past the safe area.
                for (distance, opacity) in [(0.0, 0.18), (19.0, 0.12), (38.0, 0.08)] {
                    let delta = CGFloat(distance)
                    var lane = Path()
                    lane.move(to: CGPoint(x: -40, y: size.height * 0.68 + delta))
                    lane.addCurve(to: CGPoint(x: size.width * 0.58, y: size.height * 0.48 + delta),
                                  control1: CGPoint(x: size.width * 0.23, y: size.height * 0.68 + delta),
                                  control2: CGPoint(x: size.width * 0.27, y: size.height * 0.48 + delta))
                    lane.addCurve(to: CGPoint(x: size.width + 50, y: size.height * 0.97 + delta),
                                  control1: CGPoint(x: size.width * 0.87, y: size.height * 0.48 + delta),
                                  control2: CGPoint(x: size.width * 0.86, y: size.height * 0.97 + delta))
                    context.stroke(lane, with: .color(Self.mint.opacity(opacity)), lineWidth: 1.4)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private struct HomeActionStyle: ButtonStyle {
        let accent: Color
        var radius: CGFloat = 15

        func makeBody(configuration: Configuration) -> some View {
            Surface(label: configuration.label, pressed: configuration.isPressed,
                    accent: accent, radius: radius)
        }

        private struct Surface: View {
            let label: ButtonStyleConfiguration.Label
            let pressed: Bool
            let accent: Color
            let radius: CGFloat
            @Environment(\.isFocused) private var focused
            @HWReduceMotion private var reduceMotion
            var body: some View {
                let shape = RoundedRectangle(cornerRadius: radius)
                label
                    .contentShape(shape)
                    .background(focused ? Color(hex: "#203836") : Color(hex: "#122322"), in: shape)
                    .overlay {
                        shape.strokeBorder(focused ? accent : .white.opacity(0.10),
                                           lineWidth: focused ? 2.5 : 1)
                    }
                    .opacity(pressed ? 0.8 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: focused)
            }
        }
    }

    private var hint: String {
        switch focus {
        case .raceDay: "Choose your car, driver, track and rivals."
        case .iPad: "Join from an iPhone or iPad and use it as your dashboard."
        case .car: "Paint a car and try it on the track."
        case .track: "Build from scratch or change a world."
        case .robot: "Pick a robot and build your starting grid."
        case .twoPlayer: "Take turns building, then race side by side."
        case .garage: "Pick a saved car or a new ride."
        case .racers: "Choose who sits behind the wheel."
        default: "Play on this TV with the remote or a game controller."
        }
    }

    @ViewBuilder private func destination(_ tile: Tile) -> some View {
        switch tile {
        case .quickPlay: QuickPlayView()
        case .raceDay: TVRaceDayView()
        case .car: CustomizerView()
        case .track: TrackBuilderView()
        case .robot: TVRaceDayView(initialRobots: 1)
        case .garage: GarageView()
        case .twoPlayer: CustomizerSplitView()
        case .racers: CharacterSelectView()
        case .iPad: ArenaLobbyView()
        }
    }
}
#endif
