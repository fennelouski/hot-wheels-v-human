#if os(tvOS)
import SwiftUI
import SwiftData

/// A read-only race draft, separate from the builder and its unsaved edits.
/// Resolve duplicates by ID, with the current selection taking precedence.
struct TVRaceDeck {
    var tracks: [WorldCourses.Starter]
    var cars: [CarDesign]

    init(selectedTrack: TrackBlueprint?, selectedCar: CarDesign?,
         savedTracks: [WorldCourses.Starter], savedCars: [CarDesign]) {
        let courses = savedTracks + WorldCourses.starters + TrackBlueprint.starters
        var seen = Set<UUID>()
        var choices: [WorldCourses.Starter] = []
        if let selectedTrack {
            let title = courses.first { $0.blueprint.trackId == selectedTrack.trackId }?.name
            choices.append((title ?? "Your track", selectedTrack))
        }
        choices += courses
        tracks = choices.filter { seen.insert($0.blueprint.trackId).inserted }
        seen.removeAll()
        cars = ((selectedCar.map { [$0] } ?? []) + savedCars + CarDesign.presets)
            .filter { seen.insert($0.id).inserted }
    }

    static func index(_ index: Int, offset: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return (index + count + offset) % count
    }

    static func config(robots: Int, skill: AIDifficulty) -> MatchConfig {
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
    @State private var deck: TVRaceDeck?

    var body: some View {
        Group {
            if let deck {
                TVRaceGrid(deck: deck)
            } else {
                ProgressView().onAppear {
                    // Decode the local garage once per visit, not per focus move.
                    deck = TVRaceDeck(selectedTrack: app.selectedBlueprint, selectedCar: app.selectedDesign,
                                      savedTracks: tracks.compactMap { record in
                                          record.blueprint.map { (record.name, $0) }
                                      }, savedCars: cars.compactMap(\.design))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.065, green: 0.08, blue: 0.14).ignoresSafeArea())
        .foregroundStyle(.white)
    }
}

private struct TVRaceGrid: View {
    let deck: TVRaceDeck
    @Environment(AppModel.self) private var app
    @State private var track = 0
    @State private var car = 0
    @State private var robots = 0
    @State private var skill: AIDifficulty = .medium
    @FocusState private var startFocused: Bool

    private var course: WorldCourses.Starter { deck.tracks[track] }
    private var vehicle: CarDesign { deck.cars[car] }

    var body: some View {
        let plan = course.blueprint
        let issue = BlueprintValidator.validate(plan).reasons.first
        let theme = ArenaEnvironment.theme(named: plan.worldTheme, for: plan.trackId)
        VStack(spacing: 28) {
            HStack {
                Label("Race Day", systemImage: "flag.checkered.2.crossed")
                    .font(.system(size: 50, weight: .black, design: .rounded))
                Spacer()
                Label(robots == 0 ? "Time trial" : "\(robots + 1) cars", systemImage: robots == 0 ? "stopwatch" : "car.2.fill")
                    .font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(.yellow)
            }
            HStack(spacing: 40) {
                picker("track", name: course.name, index: $track, total: deck.tracks.count) {
                    TrackCanvasView(layout: TrackLayoutSolver.solve(plan))
                        .padding(22)
                        .background(Color(cgColor: theme.skyTop).opacity(0.22))
                        .overlay(alignment: .topLeading) {
                            Label(theme.displayName, systemImage: theme.symbol)
                                .padding(10).background(.black.opacity(0.7), in: Capsule()).padding(12)
                        }
                }
                picker("car", name: vehicle.name, index: $car, total: deck.cars.count) {
                    CarTurntableView(design: vehicle)
                        .id(vehicle.id)
                        .allowsHitTesting(false)
                }
            }
            HStack(spacing: 18) {
                ForEach(0...3, id: \.self) { count in
                    Button { robots = count } label: {
                        Label(count == 0 ? "Solo" : count == 1 ? "1 robot" : "\(count) robots",
                              systemImage: count == 0 ? "stopwatch" : "cpu")
                            .frame(minWidth: 155, minHeight: 72)
                    }
                    .buttonStyle(TVWorkshopButtonStyle(selected: robots == count))
                    .accessibilityAddTraits(robots == count ? .isSelected : [])
                    .accessibilityIdentifier("tv-grid-robots-\(count)")
                }
                Spacer()
                ForEach([AIDifficulty.easy, .medium, .hard], id: \.rawValue) { level in
                    Button(level.rawValue.capitalized) { skill = level }
                        .buttonStyle(TVWorkshopButtonStyle(selected: robots > 0 && level == skill))
                        .disabled(robots == 0)
                        .accessibilityAddTraits(robots > 0 && level == skill ? .isSelected : [])
                        .accessibilityIdentifier("tv-grid-skill-\(level.rawValue)")
                }
            }
            .focusSection()
            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).frame(minHeight: 90)
            } else {
                NavigationLink {
                    SoloArenaView(designs: [app.stampedRaceDesign(car: vehicle)], blueprint: plan,
                                  config: TVRaceDeck.config(robots: robots, skill: skill))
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
    }

    private func picker(_ kind: String, name: String, index: Binding<Int>, total: Int,
                        @ViewBuilder art: () -> some View) -> some View {
        VStack(spacing: 14) {
            art()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 28))
                .accessibilityHidden(true)
            HStack(spacing: 12) {
                arrow(-1, for: kind, index: index, total: total)
                VStack(spacing: 4) {
                    Text(name).font(.system(size: 30, weight: .heavy, design: .rounded))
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
                .frame(width: 62, height: 74)
        }
        .buttonStyle(TVWorkshopButtonStyle())
        .accessibilityLabel("\(direction) \(kind)")
        .accessibilityIdentifier("tv-grid-\(kind)-\(direction.lowercased())")
    }
}
#endif
