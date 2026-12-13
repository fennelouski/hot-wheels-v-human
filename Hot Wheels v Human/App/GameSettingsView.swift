import SwiftUI

struct GameSettingsView: View {
    @State private var preferences = GamePreferences.shared
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Label("Game Feel", systemImage: "slider.horizontal.3")
                    .font(.system(.largeTitle, design: .rounded, weight: .black))
                setting("Animation", id: "animation", icon: "sparkles", value: $preferences.animationsEnabled,
                        detail: systemReduceMotion ? "Reduce Motion is on for this device." : "World motion, lively buttons and driver camera.")
                #if os(tvOS)
                chaseCamera
                #else
                setting("Haptics", id: "haptics", icon: "hand.tap.fill", value: $preferences.hapticsEnabled,
                        detail: "Tap and boost feedback on supported iPads.")
                #endif
                Label("Race timing and controls stay the same.", systemImage: "flag.checkered")
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(32)
            #if os(tvOS)
            .frame(maxWidth: 1000, alignment: .leading)
            #else
            .frame(maxWidth: 880, alignment: .leading)
            #endif
            .frame(maxWidth: .infinity)
        }
        .background(Color(red: 0.09, green: 0.10, blue: 0.16).ignoresSafeArea())
        .foregroundStyle(.white)
        .navigationTitle("Settings")
        .accessibilityIdentifier("game-settings")
    }

    #if os(tvOS)
    private var chaseCamera: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Chase Camera", systemImage: "video.fill")
                .font(.system(.largeTitle, design: .rounded, weight: .black))
            HStack(spacing: 24) {
                framing(.followMyCar, title: "Follow My Car", icon: "car.fill")
                framing(.allRacers, title: "All Racers", icon: "arrow.up.left.and.arrow.down.right")
            }
            .focusSection()
            Text(preferences.tvChaseFraming == .followMyCar
                 ? "Follow the field once you finish or go out."
                 : "Keep all the racers in view as they spread out.")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 20)
            if preferences.tvChaseFraming == .allRacers {
                setting("Racer Markers", id: "wide-markers", icon: "mappin.circle.fill",
                        value: $preferences.tvWideRaceMarkers,
                        detail: "Show a small marker above each car in wide shots.")
            }
        }
    }

    private func framing(_ mode: TVChaseFraming, title: String, icon: String) -> some View {
        let selected = preferences.tvChaseFraming == mode
        return Button { preferences.tvChaseFraming = mode } label: {
            HStack(spacing: 12) {
                Label(title, systemImage: icon)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 6)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .accessibilityHidden(true)
            }
            .font(.system(size: 32, weight: .heavy, design: .rounded))
            .frame(maxWidth: .infinity, minHeight: 72)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(TVWorkshopButtonStyle(selected: selected))
        .accessibilityIdentifier("game-setting-\(mode.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    #endif

    private func setting(_ title: String, id: String, icon: String, value: Binding<Bool>, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { value.wrappedValue.toggle() } label: {
                HStack(spacing: 18) {
                    Image(systemName: icon).frame(width: 36)
                    Text(title).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Label(value.wrappedValue ? "On" : "Off", systemImage: value.wrappedValue ? "checkmark.circle.fill" : "circle")
                }
                #if os(tvOS)
                .font(.system(size: 32, weight: .heavy, design: .rounded))
                #else
                .font(.system(.title2, design: .rounded, weight: .heavy))
                #endif
                .frame(minHeight: 72)
                .padding(.horizontal, 20)
                .contentShape(Rectangle())
            }
            #if os(tvOS)
            .buttonStyle(TVWorkshopButtonStyle(selected: value.wrappedValue))
            #else
            .buttonStyle(.plain)
            .foregroundStyle(value.wrappedValue ? Color.black : .white)
            .background(value.wrappedValue ? Color.yellow : .white.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
            #endif
            .accessibilityIdentifier("game-setting-\(id)")
            .accessibilityValue(value.wrappedValue ? "On" : "Off")
            .accessibilityAddTraits(value.wrappedValue ? .isSelected : [])
            Text(detail).font(.system(.body, design: .rounded)).foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 20)
        }
    }
}
