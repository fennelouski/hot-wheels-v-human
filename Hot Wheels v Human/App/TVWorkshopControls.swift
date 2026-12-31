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

        // Describe the actual destination, not just the category. Static
        // LocalizedStringKey literals follow the app's SwiftUI localization path.
        var subtitle: LocalizedStringKey {
            switch self {
            case .quickPlay: "Jump straight into a race"
            case .raceDay: "Choose car, track and rivals"
            case .car: "Design and paint your car"
            case .track: "Make a course to race on"
            case .robot: "Take on computer drivers"
            case .garage: "Find and edit saved cars"
            case .twoPlayer: "Take turns building two cars"
            case .racers: "Create or choose a driver"
            case .iPad: "Join from an iPhone or iPad"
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
                let inset: CGFloat = 18
                let gap: CGFloat = 15
                let headerHeight = min(74, geometry.size.height * 0.10)
                let footerHeight: CGFloat = 32
                let contentHeight = max(430, geometry.size.height - headerHeight - footerHeight
                                         - gap * 4 - 12)
                let featureHeight = contentHeight * 0.54
                let compactHeight = (contentHeight - featureHeight) / 2
                let contentWidth = geometry.size.width - inset * 2
                let featureWidth = (contentWidth - gap) * 0.48
                let createWidth = contentWidth - gap - featureWidth
                let createHeight = (featureHeight - gap) / 2
                let compactWidth = (contentWidth - gap * 2) / 3
                VStack(alignment: .leading, spacing: gap) {
                    header.frame(height: headerHeight)
                    // Three high-frequency actions own the upper half. The
                    // large race hero leads into the two workshop entrances;
                    // alternatives stay visible in clearly aligned compact rows.
                    HStack(spacing: gap) {
                        tileCard(.quickPlay, width: featureWidth, height: featureHeight, treatment: .hero)
                        VStack(spacing: gap) {
                            tileCard(.car, width: createWidth, height: createHeight, treatment: .create)
                            tileCard(.track, width: createWidth, height: createHeight, treatment: .create)
                        }
                    }
                    HStack(spacing: gap) {
                        tileCard(.raceDay, width: compactWidth, height: compactHeight, treatment: .compact)
                        tileCard(.iPad, width: compactWidth, height: compactHeight, treatment: .compact)
                        tileCard(.robot, width: compactWidth, height: compactHeight, treatment: .compact)
                    }
                    HStack(spacing: gap) {
                        tileCard(.twoPlayer, width: compactWidth, height: compactHeight, treatment: .compact)
                        tileCard(.garage, width: compactWidth, height: compactHeight, treatment: .compact)
                        tileCard(.racers, width: compactWidth, height: compactHeight, treatment: .compact)
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "appletvremote.gen4.fill").foregroundStyle(Self.mint)
                        Text(hint).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer()
                    }
                    .font(.system(size: 22, weight: .medium, design: .rounded))
                    .foregroundStyle(Self.muted)
                    .frame(height: footerHeight, alignment: .leading)
                    .accessibilityIdentifier("tv-home-hint")
                }
                .padding(.horizontal, inset).padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background { TVLandingBackdrop().ignoresSafeArea() }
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
                    .font(.system(size: 46, weight: .black, design: .rounded))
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
                    .frame(maxWidth: 280, minHeight: 60)
            }
            .buttonStyle(HomeActionStyle(accent: Self.mint))
            .accessibilityIdentifier("tv-switch-profile")
        }
        .focusSection()
    }

    private enum CardTreatment {
        case hero, create, compact
    }

    private func tileCard(_ tile: Tile, width: CGFloat, height: CGFloat, treatment: CardTreatment) -> some View {
        let accent: Color = switch tile {
        case .quickPlay, .raceDay, .iPad, .robot: Self.mint
        case .car, .track, .twoPlayer: Self.amber
        case .garage, .racers: Self.blue
        }
        let surface: Color = switch tile {
        case .car, .track, .twoPlayer: Color(hex: "#302619")
        case .garage, .racers: Color(hex: "#192A40")
        default: Color(hex: "#122F2C")
        }
        let heroBar = min(100, height * 0.27)
        // Horizontal feature and utility cards keep the wide source art visible
        // instead of squeezing a cinematic image into a narrow portrait crop.
        let artWidth = treatment == .create ? min(width * 0.55, height * 2.25)
                                         : min(width * 0.49, height * 2.1)
        return NavigationLink { destination(tile) } label: {
            Group {
                if treatment == .hero {
                    VStack(spacing: 0) {
                        preview(tile)
                            .frame(width: width, height: height - heroBar)
                        HStack(spacing: 18) {
                            Image(systemName: tile.symbol)
                                .font(.system(size: 29, weight: .heavy))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(LocalizedStringKey(tile.title))
                                    .font(.system(size: 40, weight: .black, design: .rounded))
                                Text(tile.subtitle)
                                    .font(.system(size: 24, weight: .medium, design: .rounded))
                                    .foregroundStyle(Color(hex: "#164D45"))
                            }
                            Spacer(minLength: 5)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 23, weight: .bold))
                        }
                        .lineLimit(1).minimumScaleFactor(0.68)
                        .foregroundStyle(Color(hex: "#092221"))
                        .padding(.horizontal, 24)
                        .frame(width: width, height: heroBar)
                        .background(Self.mint)
                    }
                } else {
                    HStack(spacing: 0) {
                        preview(tile).frame(width: artWidth, height: height)
                        HStack(spacing: treatment == .create ? 16 : 9) {
                            VStack(alignment: .leading, spacing: treatment == .create ? 9 : 6) {
                                Image(systemName: tile.symbol)
                                    .font(.system(size: treatment == .create ? 30 : 23, weight: .semibold))
                                    .foregroundStyle(accent)
                                Text(LocalizedStringKey(tile.title))
                                    .font(.system(size: treatment == .create ? 34 : 27,
                                                  weight: .heavy, design: .rounded))
                                    .lineLimit(2).minimumScaleFactor(0.72)
                                    .multilineTextAlignment(.leading)
                                Text(tile.subtitle)
                                    .font(.system(size: treatment == .create ? 24 : 21,
                                                  weight: .medium, design: .rounded))
                                    .foregroundStyle(Self.muted)
                                    .lineLimit(2).minimumScaleFactor(0.8)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right")
                                .font(.system(size: treatment == .create ? 21 : 16, weight: .semibold))
                                .foregroundStyle(accent)
                        }
                        .padding(.horizontal, treatment == .create ? 24 : 13)
                        .frame(width: width - artWidth, height: height)
                        .foregroundStyle(Self.white)
                        .background(surface)
                    }
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(HomeActionStyle(accent: accent, radius: 16))
        .focused($focus, equals: tile)
        .accessibilityLabel(Text(LocalizedStringKey(tile.title)))
        .accessibilityHint(Text(tile.subtitle))
        .accessibilityIdentifier("tv-home-\(tile.rawValue)")
    }

    private func preview(_ tile: Tile) -> some View {
        TVCardPreview(key: tile.rawValue,
                      stagger: Double(Tile.allCases.firstIndex(of: tile) ?? 0) * 0.72)
            .clipped()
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
                        shape.strokeBorder(focused ? .white : .white.opacity(0.10),
                                           lineWidth: focused ? 5 : 1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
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
/// Three original native renders per action. Each card chooses its initial
/// shot independently, then crossfades on its own staggered clock. Stable
/// geometry and accessibility identity mean artwork never steals remote focus.
struct TVCardPreview: View {
    let key: String
    let stagger: Double
    @HWReduceMotion private var reduceMotion
    @State private var shot = Int.random(in: 0..<3)

    private var background: Color {
        switch key {
        case "car", "track", "twoPlayer": Color(hex: "#382016")
        case "garage", "racers": Color(hex: "#152644")
        default: Color(hex: "#0C2D33")
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                background
                ForEach(0..<3, id: \.self) { index in
                    bundleImage("tv-preview-\(key)-\(index)")
                        .resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .opacity(shot == index ? 1 : 0)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task(id: reduceMotion) {
            guard !reduceMotion else { return }
            do {
                try await Task.sleep(for: .seconds(3.5 + stagger))
                while !Task.isCancelled {
                    withAnimation(.easeInOut(duration: 0.65)) { shot = (shot + 1) % 3 }
                    try await Task.sleep(for: .seconds(9 + stagger * 0.5))
                }
            } catch { /* Navigation or reduced motion cancels the preview. */ }
        }
    }
}

struct TVLandingBackdrop: View {
    var body: some View {
        ZStack {
            Color(hex: "#081014")
            RadialGradient(colors: [Color(hex: "#183A3B"), .clear],
                           center: .topLeading, startRadius: 30, endRadius: 1100)
        }
        .accessibilityHidden(true)
    }
}
#endif
