//
//  RootView.swift
//  Hot Wheels v Human
//
//  Both platforms open their workshop after the profile picker. The TV
//  also hosts iPad races through Race with iPad. Development launch
//  arguments can jump straight to a particular workshop or demo race.
//

import SwiftUI
import RealityKit

struct RootView: View {
    @Environment(AppModel.self) private var appModel

    @Environment(\.horizontalSizeClass) private var widthClass

    /// Dev deep links: `simctl launch <app> --solo-arena | --customizer`.
    private let launchIntoArena = ProcessInfo.processInfo.arguments.contains("--solo-arena")
    private let launchIntoCustomizer = ProcessInfo.processInfo.arguments.contains("--customizer")
    private let launchIntoCharacterEditor = ProcessInfo.processInfo.arguments.contains("--character-editor")
    /// Dev arg: the wardrobe bench — every hat/glasses style at fixed
    /// profiles, so dress-up geometry can be screenshotted repeatably (the
    /// character editor randomises its driver every launch).
    private let launchIntoWardrobe = ProcessInfo.processInfo.arguments.contains("--wardrobe")
    /// Dev arg: the reaction-cam bench — every ReactionState at once. A race
    /// can't show them all (rail-mode races finish with 0 crashes, so the
    /// crash clip never plays), and the PiP is where "the driver isn't the
    /// driver" bugs hide.
    private let launchIntoReactionCam = ProcessInfo.processInfo.arguments.contains("--reaction-cam")
    /// Dev arg: the PiP tuner — a live reaction cam with a slider per
    /// cockpit number, for dialling the driver's framing in by eye.
    private let launchIntoPiPTuner = ProcessInfo.processInfo.arguments.contains("--pip-tuner")
    /// Dev arg: the physics A/B bench (PRD §2.1 "Test Mode") — two builds run
    /// side by side, no lives, no boosts. It's how physics FEEL is tuned, and
    /// it was never a kid feature: the pickers are hard-wired to
    /// `CarDesign.demoPair`, not to saved cars, and its "Glued to the Track"
    /// toggle writes `RaceTuning.railPinned` — a global that outlives the
    /// screen and would change the physics of every later race in the session.
    /// Behind a launch arg, that global can no longer be flipped by a player.
    private let launchIntoTestMode = ProcessInfo.processInfo.arguments.contains("--test-mode")
    private let launchIntoBuilder = ProcessInfo.processInfo.arguments.contains("--trackbuilder")
    private let launchIntoGarage = ProcessInfo.processInfo.arguments.contains("--garage")
    /// P7 memory drill: max-size random track, crash-prone demo pair.
    private let launchIntoStress = ProcessInfo.processInfo.arguments.contains("--stress-track")
    /// Dev arg: straight into a 1P race vs the medium robot (AI test loop).
    private let launchIntoRobotRace = ProcessInfo.processInfo.arguments.contains("--robot-race")
    /// Dev arg: Loopy Louie (opens hillUp + bump + hillDown) — hill-seam check.
    private let launchIntoHillTrack = ProcessInfo.processInfo.arguments.contains("--hill-track")
    /// Dev arg mirroring the home-screen Quick Play button.
    private let launchIntoQuickPlay = ProcessInfo.processInfo.arguments.contains("--quick-play")
    /// Dev arg: `--preset-track <n>` races the demo pair on starter track n
    /// (0-based) — lets CLI drills hit any of the 7 launch tracks directly.
    private let launchIntoPresetTrack: Int? = {
        let args = ProcessInfo.processInfo.arguments
        guard let flag = args.firstIndex(of: "--preset-track"),
              args.indices.contains(flag + 1), let n = Int(args[flag + 1])
        else { return nil }
        return min(max(n, 0), TrackBlueprint.presets.count - 1)
    }()
    /// Dev arg: straight to the Race-on-TV setup screen (track draft UI).
    private let launchIntoRaceOnTV = ProcessInfo.processInfo.arguments.contains("--race-on-tv")
    /// Dev arg: `--car <n>` narrows `--solo-arena` to demoPair[n] alone —
    /// single-car tuning drills without start-line traffic.
    private let soloCarIndex: Int? = {
        let args = ProcessInfo.processInfo.arguments
        guard let flag = args.firstIndex(of: "--car"),
              args.indices.contains(flag + 1), let n = Int(args[flag + 1])
        else { return nil }
        return min(max(n, 0), CarDesign.demoPair.count - 1)
    }()
    /// Dev arg: `--tires standard|slick|grippy` overrides every drill car's
    /// tires — isolates tire physics from chassis geometry in CLI drills.
    private let tireOverride: TireType? = {
        let args = ProcessInfo.processInfo.arguments
        guard let flag = args.firstIndex(of: "--tires"),
              args.indices.contains(flag + 1) else { return nil }
        switch args[flag + 1] {
        case "slick": return .slickRacing
        case "grippy": return .grippyOffroad
        case "standard": return .standard
        default: return nil
        }
    }()

    var body: some View {
        if launchIntoQuickPlay {
            QuickPlayView()
        } else if launchIntoRobotRace {
            SoloArenaView(designs: [CarDesign.demoPair[0]],
                          config: MatchConfig(mode: .onePlayer, aiDifficulty: .medium))
        } else if launchIntoStress {
            SoloArenaView(designs: CarDesign.demoPair,
                          blueprint: RandomTrackGenerator.generate(pieceCount: 75))
        } else if launchIntoHillTrack {
            SoloArenaView(designs: CarDesign.demoPair,
                          blueprint: TrackBlueprint.presets[2].blueprint)
        } else if let n = launchIntoPresetTrack {
            SoloArenaView(designs: CarDesign.demoPair,
                          blueprint: TrackBlueprint.presets[n].blueprint)
        } else if launchIntoArena {
            let picked = soloCarIndex.map { [CarDesign.demoPair[$0]] } ?? CarDesign.demoPair
            SoloArenaView(designs: picked.map { design in
                var d = design
                if let tireOverride { d.tires = tireOverride }
                return d
            })
        } else if launchIntoCustomizer {
            CustomizerView()
        } else if launchIntoCharacterEditor {
            NavigationStack { CharacterEditorView() }
        } else if launchIntoWardrobe {
            WardrobePreviewGrid()
        } else if launchIntoReactionCam {
            ReactionBenchGrid()
        } else if launchIntoPiPTuner {
            #if os(iOS)
            PiPTunerView()
            #endif
        } else if launchIntoTestMode {
            TestModeView()
        } else if launchIntoBuilder {
            TrackBuilderView()
        } else if launchIntoGarage {
            NavigationStack { GarageView() }
        } else if launchIntoRaceOnTV {
            NavigationStack { RaceOnTVView(showSetup: true) }
        } else if appModel.selectedProfile == nil {
            // "Who's playing?" gate — one tap, then home. Dev deep links
            // above skip it on purpose.
            ProfilePickerView()
        } else {
            #if os(tvOS)
            TVWorkshopHome()
            #else
            homeScreen
            #endif
        }
    }

    private var homeScreen: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text(widthClass == .compact ? "Workshop" : "iPad Workshop")
                        .font(.system(size: widthClass == .compact ? 36 : 54, weight: .heavy, design: .rounded))
                    ViewThatFits(in: .horizontal) {
                        HStack { quickLink; nearbyLink }
                        VStack { nearbyLink; quickLink }
                    }
                    homeBoard
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
            }
            .background(Color(red: 0.09, green: 0.10, blue: 0.16))
            .foregroundStyle(.white)
            .onAppear { SoundBank.shared.playMusic("workshop_ambience") }
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { profileChip }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { GameSettingsView() } label: { Label("Settings", systemImage: "slider.horizontal.3") }
                        .accessibilityIdentifier("home-settings")
                }
            }
            #endif
        }
    }

    /// Tap to go back to "Who's playing?" — switching kids mid-session.
    /// The profile colour alone read as decoration, not a way out, so the
    /// circle carries a back caret and the whole chip sits in a capsule —
    /// the same back affordance RaceOnTVView uses.
    private var profileChip: some View {
        let colorHex = appModel.selectedProfile?.colorHex ?? "#FFD500"
        return Button {
            appModel.selectedProfile = nil
            appModel.selectedDriver = nil
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(Color(hex: colorHex))
                    .frame(width: 34, height: 34)
                    .overlay {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 19, weight: .black))
                            // The profile swatches run all the way from near
                            // black to near white, so the caret's ink has to
                            // follow the circle it sits on.
                            .foregroundStyle(DriverPalette.needsLightInk(on: colorHex)
                                             ? .white : .black)
                    }
                Text(appModel.selectedProfile?.name ?? "")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
            }
            .padding(.horizontal, 14)
            .frame(height: 60)
            .background(.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private var quickLink: some View {
        NavigationLink { QuickPlayView() } label: {
            Label("QUICK PLAY!", systemImage: "play.fill")
                .font(.system(.title, design: .rounded, weight: .black))
                .frame(minWidth: 258, maxWidth: 292, minHeight: 72)
        }
        .buttonStyle(.borderedProminent).tint(.yellow).foregroundStyle(.black)
    }

    private var nearbyLink: some View {
        NavigationLink { RaceOnTVView() } label: {
            Label("Race Nearby", systemImage: "flag.2.crossed.fill")
                .font(.system(.title, design: .rounded, weight: .black))
                .frame(minWidth: 258, maxWidth: 292, minHeight: 72)
        }
        .buttonStyle(.borderedProminent).tint(.indigo)
        .accessibilityIdentifier("home-nearby")
    }

    /// Two screens deliberately have no tile, both reachable by launch arg:
    /// the PiP tuner (`--pip-tuner`, framing is settled) and the physics A/B
    /// bench (`--test-mode`). The bench went behind a flag because "Test My
    /// Cars" couldn't test your cars — its pickers are hard-wired to
    /// `CarDesign.demoPair` — and its rails toggle wrote a session-wide
    /// physics global that no other screen mentions.
    private enum HomeTile: CaseIterable {
        case buildCar, buildTrack, raceRobot
        case garage, twoPlayer, myRacers

        var title: String {
            switch self {
            case .buildCar: "Build a Car"
            case .buildTrack: "Build a Track"
            case .raceRobot: "Race a Robot"
            case .garage: "Garage"
            case .twoPlayer: "2-Player Build"
            case .myRacers: "My Racers"
            }
        }

        /// What the tile shows above its label. Kids who can't read yet pick
        /// buttons by picture, and in a game about toys the picture should be
        /// the toy — so most tiles carry a render of the actual model
        /// (`tools/render_tile_art.py`). Two can't: no pack ships a
        /// television, and Kenney's pit garage has "TANKCO." branding baked
        /// into its texture, which is fine trackside and wrong on a kid's home
        /// screen. Those two keep a symbol rather than borrow a wrong toy.
        enum Art {
            case toy(String)        // loose PNG in Resources/Thumbs
            case symbol(String)     // SF Symbol
        }

        var art: Art {
            switch self {
            case .buildCar: .toy("tile-build-car")
            case .buildTrack: .toy("tile-build-track")
            case .raceRobot: .toy("tile-race-robot")
            case .garage: .symbol("door.garage.closed")
            case .twoPlayer: .toy("tile-two-player")
            case .myRacers: .toy("tile-my-racers")
            }
        }
    }

    private var homeBoard: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280, maximum: 320), spacing: 20)], spacing: 16) {
            ForEach(HomeTile.allCases, id: \.self) { tile in homeLink(tile) }
        }
        .frame(maxWidth: 660)
    }

    @ViewBuilder
    private func destination(for tile: HomeTile) -> some View {
        switch tile {
        case .buildCar: CustomizerView()
        case .buildTrack: TrackBuilderView()
        case .raceRobot: RobotRacePickerView()
        case .garage: GarageView()
        case .twoPlayer: CustomizerSplitView()
        case .myRacers: CharacterSelectView()
        }
    }

    /// A picture card: the toy on top, the name under it. Sized 320 × 140 so
    /// two columns still come to the 660 pt of QUICK PLAY above, and three
    /// rows still clear an 11-inch iPad in landscape.
    private func homeLink(_ tile: HomeTile) -> some View {
        NavigationLink {
            destination(for: tile)
        } label: {
            VStack(spacing: 6) {
                Group {
                    switch tile.art {
                    case .toy(let name):
                        // Rendered 2:1 and fitted, so it fills the strip
                        // without the card having to crop it.
                        bundleImage(name).resizable().scaledToFit()
                    case .symbol(let name):
                        Image(systemName: name)
                            .font(.system(size: 64, weight: .semibold))
                    }
                }
                .frame(height: 84)
                Text(tile.title)
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
            }
            .frame(maxWidth: .infinity, minHeight: 126)
        }
        .buttonStyle(.bordered)
        .tint(.yellow)
    }
}

/// Quick Play: zero decisions — random starter car, random starter track,
/// medium robot, straight into Solo Arena. `--quick-play` launches here.
struct QuickPlayView: View {
    @Environment(AppModel.self) private var appModel
    // @State so the dice roll once per visit, not on every body re-eval.
    @State private var car = HWTestSession.isActive ? CarDesign.presets[0] : CarDesign.presets.randomElement()!
    @State private var track = HWTestSession.isActive ? TrackBlueprint.presets[0].blueprint : TrackBlueprint.presets.randomElement()!.blueprint

    var body: some View {
        #if os(tvOS)
        // The workshop button names its car and racer. A guest still gets
        // instant play, and an unfinished saved track can't strand the race.
        let ride = appModel.selectedDesign ?? (appModel.selectedProfile == nil ? car : CarDesign.presets[0])
        let course = appModel.selectedBlueprint.flatMap { BlueprintValidator.validate($0).isValid ? $0 : nil } ?? track
        #else
        let ride = car
        let course = track
        #endif
        SoloArenaView(designs: [appModel.stampedRaceDesign(car: ride)], blueprint: course,
                      config: MatchConfig(mode: .onePlayer, aiDifficulty: .medium))
            .onAppear { SoundBank.shared.play("grid_rev_anticipation") }
    }
}

/// Pick how clever the Hot Wheels robot is, then race it (1P mode, PRD §6.4).
struct RobotRacePickerView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        VStack(spacing: 24) {
            Text("Pick your rival!")
                .font(.system(size: 44, weight: .heavy, design: .rounded))
            ForEach([(AIDifficulty.easy, "Easy", "tortoise.fill"),
                     (.medium, "Medium", "hare.fill"),
                     (.hard, "Hard", "bolt.fill")], id: \.0) { difficulty, name, symbol in
                NavigationLink {
                    SoloArenaView(designs: [appModel.stampedRaceDesign()],
                                  config: MatchConfig(mode: .onePlayer,
                                                      aiDifficulty: difficulty))
                } label: {
                    Label(name, systemImage: symbol)
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .frame(width: 320, height: 80)
                }
                .buttonStyle(.bordered)
                .tint(.yellow)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.09, green: 0.10, blue: 0.16))
        .foregroundStyle(.white)
    }
}

#Preview {
    RootView()
        .environment(AppModel())
}
