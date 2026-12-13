#if os(tvOS)
import SwiftUI

/// Remote-native shelf, four across. Focus moves the white ring; only Select
/// updates the race. Recycled tiles never hold a live RealityKit scene.
struct TVRaceBrowser: View {
    enum Kind: String { case track, car, driver }

    let deck: TVRaceDeck
    let kind: Kind
    @Binding var selection: Int
    @FocusState private var focus: Int?
    @Environment(\.dismiss) private var dismiss

    private var count: Int {
        switch kind {
        case .track: deck.tracks.count
        case .car: deck.cars.count
        case .driver: deck.drivers.count
        }
    }

    private func name(_ index: Int) -> String {
        switch kind {
        case .track: deck.tracks[index].name
        case .car: deck.cars[index].name
        case .driver: deck.drivers[index].name
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Choose a \(kind.rawValue)")
                    .font(.system(size: 48, weight: .black, design: .rounded))
                Spacer()
                Text("\((focus ?? selection) + 1) / \(count)")
                    .monospacedDigit().foregroundStyle(.yellow)
            }
            .padding(.horizontal, 30)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 26), count: 4),
                              spacing: 26) {
                        ForEach(0..<count, id: \.self) { index in
                            choice(index).id(index)
                        }
                    }
                    .padding(30)
                }
                .task {
                    proxy.scrollTo(selection, anchor: .center)
                    await Task.yield()
                    focus = selection
                }
            }
        }
        .font(.system(size: 26, weight: .heavy, design: .rounded))
        .frame(maxWidth: 1620)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .background(Color(red: 0.065, green: 0.08, blue: 0.14).ignoresSafeArea())
    }

    private func choice(_ index: Int) -> some View {
        let selected = selection == index
        return Button {
            selection = index
            SoundBank.shared.play("ui_tap")
            dismiss()
        } label: {
            VStack(spacing: 12) {
                thumbnail(index)
                    .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 150)
                    .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 16))
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 30)).foregroundStyle(.yellow, .black).padding(10)
                        }
                    }
                Text(name(index))
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .lineLimit(2).minimumScaleFactor(0.73)
                    .multilineTextAlignment(.center).frame(height: 58)
            }
            .padding(.vertical, 14)
        }
        .buttonStyle(TVWorkshopButtonStyle(selected: selected, cornerRadius: 22))
        .focused($focus, equals: index)
        .accessibilityLabel(name(index))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("tv-browser-\(kind.rawValue)-\(index)")
    }

    @ViewBuilder private func thumbnail(_ index: Int) -> some View {
        switch kind {
        case .track:
            let plan = deck.tracks[index].blueprint
            let theme = ArenaEnvironment.theme(named: plan.worldTheme, for: plan.trackId)
            VStack(spacing: 6) {
                HStack {
                    Label(theme.displayName, systemImage: theme.symbol)
                    Spacer()
                    Text("\(plan.segments.count) pcs")
                }
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                TrackCanvasView(layout: TrackLayoutSolver.solve(plan), isThumbnail: true)
            }
            .padding(13)
            .background(Color(cgColor: theme.skyTop).opacity(0.25), in: RoundedRectangle(cornerRadius: 16))
        case .car:
            CarSwatchView(design: deck.cars[index], size: 126)
        case .driver:
            DriverGridAvatar(driver: deck.drivers[index]).frame(width: 128, height: 128)
        }
    }
}
#endif
