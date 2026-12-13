#if os(tvOS)
import SwiftUI

/// One optional presentation, never two independent overlays. Hiding the
/// controls is not a power command and must not stop the current station.
enum TVRacePanel: Hashable { case radio, dashboard }

extension EnvironmentValues {
    @Entry var racePanel: Binding<TVRacePanel?> = .constant(nil)
    @Entry var raceLookingAround: Binding<Bool> = .constant(false)
}

/// Install once around the whole race: Boost and Rematch are siblings of
/// ArenaView, so an exit handler just on the cockpit misses those controls.
struct TVRaceBack: ViewModifier {
    let coordinator: RaceCoordinator
    @Environment(\.dismiss) private var dismiss
    @HWReduceMotion private var reduceMotion
    @State private var panel: TVRacePanel?
    @State private var lookingAround = false
    @State private var confirmingExit = false

    func body(content: Content) -> some View {
        content
            .environment(\.racePanel, $panel)
            .environment(\.raceLookingAround, $lookingAround)
            .onExitCommand(perform: goBack)
            .alert("Leave this race?", isPresented: $confirmingExit) {
                Button("Keep Racing", role: .cancel) {}
                Button("Leave Race", role: .destructive) { dismiss() }
            }
            .onChange(of: coordinator.session.phase) { _, phase in
                // The race can finish while the choice is on screen. Do not
                // cover the results or carry a dashboard into the rematch.
                if phase == .results || phase == .finished || phase == .lobby {
                    confirmingExit = false
                    panel = nil
                    lookingAround = false
                    if phase != .lobby && coordinator.driverView { coordinator.driverView = false }
                }
            }
    }

    private func goBack() {
        if confirmingExit {
            confirmingExit = false
            return
        }
        switch coordinator.session.phase {
        case .lobby, .finished, .results:
            dismiss()
        case .collectingDesigns, .buildingTrack, .countdown, .racing, .paused:
            if panel != nil {
                panel = nil
            } else if lookingAround {
                lookingAround = false
            } else if coordinator.driverView && !reduceMotion {
                coordinator.driverView = false
            } else {
                confirmingExit = true
            }
        }
    }
}
#endif
