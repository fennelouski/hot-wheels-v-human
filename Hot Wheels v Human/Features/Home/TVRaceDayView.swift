#if os(tvOS)
import SwiftUI
import SwiftData

/// A read-only race draft, separate from the builder and its unsaved edits.
/// Resolve saved courses by ID once on entry. Arrows and the browser own the
/// selection thereafter, including when a race returns to this grid.
struct TVRaceDeck {
    var tracks: [WorldCourses.Starter]
    var cars: [CarDesign]
    var drivers: [DriverProfile]
    var secondCarIndex = 0
    var secondDriverIndex = 0

    init(selectedTrack: TrackBlueprint?, selectedCar: CarDesign?,
         savedTracks: [WorldCourses.Starter], savedCars: [CarDesign],
         selectedDriver: DriverProfile? = nil, savedDrivers: [DriverProfile] = [],
         recentTrackIDs: [UUID] = [], secondDesign: CarDesign? = nil) {
        var seen = Set<UUID>()
        var courses = (savedTracks + WorldCourses.starters + TrackBlueprint.starters)
            .filter { seen.insert($0.blueprint.trackId).inserted }
        // Prefer the newest playable edit, then the last race, then the usual
        // library order. Never resurrect an old snapshot after a delete or
        // overwrite, even if AppModel still has a perfectly valid older copy.
        let indices = Dictionary(uniqueKeysWithValues: courses.indices.map { (courses[$0].blueprint.trackId, $0) })
        let preferred = recentTrackIDs + [selectedTrack?.trackId].compactMap { $0 }
        func playable(_ index: Int) -> Bool {
            BlueprintValidator.validate(courses[index].blueprint).isValid
        }
        if let first = preferred.lazy.compactMap({ indices[$0] }).first(where: playable)
            ?? courses.indices.first(where: playable), first != 0 {
            let initial = courses.remove(at: first)
            courses.insert(initial, at: 0)
        }
        tracks = courses
        seen.removeAll()
        cars = ((selectedCar.map { [$0] } ?? []) + savedCars + CarDesign.presets + [secondDesign].compactMap { $0 })
            .filter { seen.insert($0.id).inserted }
        seen.removeAll()
        drivers = ((selectedDriver.map { [$0] } ?? []) + savedDrivers + DriverProfile.presets
                   + [secondDesign?.driver].compactMap { $0 })
            .filter { seen.insert($0.id).inserted }
        secondCarIndex = secondDesign.flatMap { saved in cars.firstIndex { $0.id == saved.id } }
            ?? (cars.count > 1 ? 1 : 0)
        secondDriverIndex = secondDesign?.driver.flatMap { saved in drivers.firstIndex { $0.id == saved.id } }
            ?? (drivers.count > 1 ? 1 : 0)
    }

    static func index(_ index: Int, offset: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return (index + count + offset) % count
    }

    static func config(robots: Int, skill: AIDifficulty, twoPlayers: Bool = false) -> MatchConfig {
        if twoPlayers {
            let count = min(2, max(0, robots))
            return MatchConfig(mode: .twoPlayer, aiDifficulty: count == 0 ? nil : skill, opponentCount: count)
        }
        guard robots > 0 else { return MatchConfig(mode: .solo) }
        var settings = MatchConfig(mode: .onePlayer, aiDifficulty: skill)
        settings.opponentCount = min(3, robots)
        return settings
    }
}

struct TVRaceDayView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \TrackBlueprintRecord.name) private var tracks: [TrackBlueprintRecord]
    @Query(sort: \CarDesignRecord.name) private var cars: [CarDesignRecord]
    @Query(sort: \DriverProfileRecord.name) private var drivers: [DriverProfileRecord]
    @State private var deck: TVRaceDeck?
    var initialRobots = 0

    var body: some View {
        Group {
            if let deck {
                TVRaceGrid(deck: deck, robots: initialRobots)
            } else {
                ProgressView().onAppear {
                    // Decode the local garage once per visit, not per focus move.
                    deck = TVRaceDeck(selectedTrack: app.selectedBlueprint, selectedCar: app.selectedDesign,
                                      savedTracks: tracks.compactMap { record in
                                          guard let plan = record.blueprint, plan.trackId == record.id else { return nil }
                                          return (record.name, plan)
                                      }, savedCars: cars.compactMap(\.design),
                                      selectedDriver: app.selectedDriver,
                                      savedDrivers: drivers.compactMap { record in
                                          guard let id = app.selectedProfile?.id,
                                                record.ownerProfileID == id else { return nil }
                                          return record.profile
                                      },
                                      recentTrackIDs: TrackEditorSelection.recentIDs(profile: app.selectedProfile?.id),
                                      secondDesign: app.playerTwoDesign)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { TVStuntStage(recipe: .selection).ignoresSafeArea() }
        .foregroundStyle(.white)
    }
}

private struct TVRaceGrid: View {
    let deck: TVRaceDeck
    @Environment(AppModel.self) private var app
    @State private var track = 0
    @State private var car = 0
    @Environment(\.modelContext) private var context
    @State private var driver = 0
    @State var robots: Int
    @State private var twoPlayers = false
    @State private var editingSecondSeat = false
    @State private var couchBots = 0
    @State private var secondCar: Int?
    @State private var secondDriver: Int?
    @State private var racing = false
    @State private var saveFailed = false
    @State private var skill: AIDifficulty = .medium
    @FocusState private var startFocused: Bool

    private var course: WorldCourses.Starter { deck.tracks[track] }
    private var vehicle: CarDesign { deck.cars[car] }

    private var racer: DriverProfile { deck.drivers[driver] }
    private var botCount: Int { twoPlayers ? couchBots : robots }
    private var carChoice: Binding<Int> {
        editingSecondSeat ? Binding(get: { secondCar ?? deck.secondCarIndex }, set: { secondCar = $0 }) : $car
    }
    private var driverChoice: Binding<Int> {
        editingSecondSeat ? Binding(get: { secondDriver ?? deck.secondDriverIndex }, set: { secondDriver = $0 }) : $driver
    }
    private var raceDesigns: [CarDesign] {
        let first = app.stampedRaceDesign(car: vehicle, driver: racer)
        return twoPlayers
            ? [first, app.stampedRaceDesign(car: deck.cars[secondCar ?? deck.secondCarIndex],
                                             driver: deck.drivers[secondDriver ?? deck.secondDriverIndex])]
            : [first]
    }

    var body: some View {
        let plan = course.blueprint
        let issue = BlueprintValidator.validate(plan).reasons.first
        let theme = ArenaEnvironment.theme(named: plan.worldTheme, for: plan.trackId)
        let benchCar = deck.cars[carChoice.wrappedValue]
        let benchDriver = deck.drivers[driverChoice.wrappedValue]
        VStack(spacing: 20) {
            HStack {
                Label("Race Day", systemImage: "flag.checkered.2.crossed")
                    .font(TVStuntStage.TypeRamp.title)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                playerOption("1 Player", duo: false)
                playerOption("2 Players", duo: true)
                Label(!twoPlayers && botCount == 0 ? "Time trial" : "\(botCount + (twoPlayers ? 2 : 1)) cars",
                      systemImage: !twoPlayers && botCount == 0 ? "stopwatch" : "car.2.fill")
                    .font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(.yellow)
                    .accessibilityIdentifier("tv-grid-field-size")
            }
            .focusSection()
            if twoPlayers {
                HStack(spacing: 18) {
                    Text("Choose a car and driver for").foregroundStyle(.white.opacity(0.8))
                    benchOption("Player 1", second: false)
                    benchOption("Player 2", second: true)
                    Spacer(minLength: 0)
                }
                .focusSection()
            }
            HStack(spacing: 28) {
                picker(.track, name: course.name, index: $track, total: deck.tracks.count) {
                    TrackCanvasView(layout: TrackLayoutSolver.solve(plan))
                        .padding(.horizontal, 14).padding(.vertical, 22)
                        .background(Color(cgColor: theme.skyTop).opacity(0.22))
                        .overlay(alignment: .bottom) {
                            Label(theme.displayName, systemImage: theme.symbol)
                                .padding(10).background(.black.opacity(0.7), in: Capsule()).padding(8)
                        }
                }
                picker(.car, name: benchCar.name, index: carChoice, total: deck.cars.count) {
                    CarTurntableView(design: benchCar)
                        .id(benchCar.id)
                        .background(halo(benchCar.paint.colorHex))
                }
                picker(.driver, name: benchDriver.name, index: driverChoice, total: deck.drivers.count) {
                    DriverPreviewView(driver: benchDriver)
                        .id(benchDriver.id)
                        .background(halo(benchDriver.suitColorHex))
                }
            }
            HStack(spacing: 18) {
                ForEach(0...(twoPlayers ? 2 : 3), id: \.self) { count in
                    Button { if twoPlayers { couchBots = count } else { robots = count } } label: {
                        Label(count == 0 ? (twoPlayers ? "No Bots" : "Solo") : count == 1 ? "1 Bot" : "\(count) Bots",
                              systemImage: count == 0 ? "stopwatch" : "cpu")
                            .frame(minWidth: 155, minHeight: 72)
                    }
                    .buttonStyle(TVWorkshopButtonStyle(selected: botCount == count))
                    .accessibilityAddTraits(botCount == count ? .isSelected : [])
                    .accessibilityIdentifier("tv-grid-robots-\(count)")
                }
                Spacer()
                ForEach([AIDifficulty.easy, .medium, .hard], id: \.rawValue) { level in
                    Button(level.rawValue.capitalized) { skill = level }
                        .buttonStyle(TVWorkshopButtonStyle(selected: botCount > 0 && level == skill))
                        .disabled(botCount == 0)
                        .accessibilityAddTraits(botCount > 0 && level == skill ? .isSelected : [])
                        .accessibilityIdentifier("tv-grid-skill-\(level.rawValue)")
                }
            }
            .focusSection()
            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).frame(minHeight: 90)
            } else {
                Button {
                    do {
                        try TVRaceSelection.remember(car: vehicle, driver: racer, track: plan,
                                                     in: context, app: app)
                        startRace()
                    } catch { saveFailed = true }
                } label: {
                    Label("Start Race", systemImage: "play.fill")
                        .font(.system(size: 34, weight: .black, design: .rounded))
                        .frame(maxWidth: .infinity, minHeight: 90)
                }
                .buttonStyle(TVWorkshopButtonStyle(selected: true))
                .focused($startFocused)
                .accessibilityIdentifier("tv-grid-start")
            }
        }
        .frame(maxWidth: 1540, maxHeight: 805)
        .font(.system(size: 22, weight: .bold, design: .rounded))
        .defaultFocus($startFocused, true)
        .navigationDestination(isPresented: $racing) {
            SoloArenaView(designs: raceDesigns, blueprint: plan,
                          config: TVRaceDeck.config(robots: botCount, skill: skill, twoPlayers: twoPlayers))
        }
        .alert("Couldn’t remember this setup", isPresented: $saveFailed) {
            Button("Race Anyway") { startRace() }
            Button("Back", role: .cancel) {}
        }
    }

    private func startRace() {
        if twoPlayers { app.playerTwoDesign = raceDesigns[1] }
        racing = true
    }

    private func playerOption(_ title: LocalizedStringKey, duo: Bool) -> some View {
        Button(title) {
            twoPlayers = duo
            editingSecondSeat = false
        }
        .buttonStyle(TVWorkshopButtonStyle(selected: twoPlayers == duo))
        .accessibilityAddTraits(twoPlayers == duo ? .isSelected : [])
        .accessibilityIdentifier(duo ? "tv-grid-player-count-2" : "tv-grid-player-count-1")
    }

    private func benchOption(_ title: LocalizedStringKey, second: Bool) -> some View {
        Button(title) { editingSecondSeat = second }
            .buttonStyle(TVWorkshopButtonStyle(selected: editingSecondSeat == second))
            .accessibilityAddTraits(editingSecondSeat == second ? .isSelected : [])
            .accessibilityIdentifier(second ? "tv-grid-player-2-setup" : "tv-grid-player-1-setup")
    }

    private func halo(_ hex: String) -> some View {
        RadialGradient(colors: [Color(hex: hex).opacity(0.32), .clear],
                       center: .center, startRadius: 12, endRadius: 260)
    }

    private func picker(_ item: TVRaceBrowser.Kind, name: String, index: Binding<Int>, total: Int,
                        @ViewBuilder art: () -> some View) -> some View {
        let kind = item.rawValue
        return VStack(spacing: 14) {
            NavigationLink {
                TVRaceBrowser(deck: deck, kind: item, selection: index)
            } label: {
                VStack(spacing: 0) {
                    HStack {
                        Label("Browse \(kind.capitalized)s", systemImage: "square.grid.2x2.fill")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .padding(.horizontal, 10).frame(height: 60)
                    art()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .padding(.bottom, 14)
            }
            .buttonStyle(TVWorkshopButtonStyle(cornerRadius: 28))
            .accessibilityLabel("Browse \(kind)s")
            .accessibilityValue(name)
            .accessibilityIdentifier("tv-grid-\(kind)-browse")
            HStack(spacing: 12) {
                arrow(-1, for: kind, index: index, total: total)
                VStack(spacing: 4) {
                    Text(name).font(.system(size: 29, weight: .heavy, design: .rounded))
                        .multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.72)
                        .accessibilityIdentifier("tv-grid-\(kind)")
                    Text("\(kind.capitalized) \(index.wrappedValue + 1) / \(total)")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75)).monospacedDigit()
                }
                .frame(maxWidth: .infinity, minHeight: 92)
                arrow(1, for: kind, index: index, total: total)
            }
        }
        .frame(maxWidth: .infinity)
        .focusSection()
    }

    private func arrow(_ step: Int, for kind: String, index: Binding<Int>, total: Int) -> some View {
        let direction = step == 1 ? "Next" : "Previous"
        return Button {
            index.wrappedValue = TVRaceDeck.index(index.wrappedValue, offset: step, count: total)
            SoundBank.shared.play("ui_tap")
        } label: {
            Image(systemName: step == 1 ? "chevron.right" : "chevron.left")
                .frame(width: 56, height: 74)
        }
        .buttonStyle(TVWorkshopButtonStyle())
        .accessibilityLabel("\(direction) \(kind)")
        .accessibilityIdentifier("tv-grid-\(kind)-\(direction.lowercased())")
    }
}
#endif
