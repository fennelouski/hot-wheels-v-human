#if os(tvOS)
import SwiftUI

extension EnvironmentValues {
    @Entry var raceRadioExpanded: Binding<Bool> = .constant(false)
    @Entry var raceLookingAround: Binding<Bool> = .constant(false)
}

/// Install once around the whole race: Boost and Rematch are siblings of
/// ArenaView, so an exit handler just on the cockpit misses those controls.
struct TVRaceBack: ViewModifier {
    let coordinator: RaceCoordinator
    @Environment(\.dismiss) private var dismiss
    @HWReduceMotion private var reduceMotion
    @State private var radioExpanded = false
    @State private var lookingAround = false
    @State private var confirmingExit = false

    func body(content: Content) -> some View {
        content
            .environment(\.raceRadioExpanded, $radioExpanded)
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
                    radioExpanded = false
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
            if radioExpanded {
                radioExpanded = false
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
