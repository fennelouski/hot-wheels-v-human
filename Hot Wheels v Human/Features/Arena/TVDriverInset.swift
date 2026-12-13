#if os(tvOS)
import SwiftUI

/// A window into the car, not a second view of the race. The director
/// belongs to this seat's actual simulation. It may not exist yet during
/// countdown, or at all when motion is disabled: still show the same racer.
struct TVDriverInset: View {
    let design: CarDesign
    let director: ReactionDirector?
    var seat: Int? = nil
    @HWReduceMotion private var reduceMotion
    @State private var resting = ReactionDirector()

    // Both local and nearby pairs use the fixed grid seats. A two-car
    // benchmark or an AI rival is not a second person. Never follow rank.
    static func pinned(_ racers: [RaceSession.Racer], mode: GameMode, phase: RacePhase) -> [RaceSession.Racer] {
        guard [.countdown, .racing, .paused].contains(phase) else { return [] }
        if mode == .twoPlayer, racers.count == 2, racers.allSatisfy({ !$0.isAI }) { return racers }
        return (racers.first { !$0.isAI } ?? racers.first).map { [$0] } ?? []
    }

    var body: some View {
        let driver = design.driver ?? DriverProfile.presets[0]
        let boosting = director?.boostEffectActive == true
        ReactionCamView(director: reduceMotion ? resting : (director ?? resting),
                        design: design, pinnedDriver: true, boostEffectOverride: boosting)
            .overlay(alignment: .topLeading) {
                if let seat { TVRacerBadge(seat: seat) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(seat.map { Text("Player \($0 + 1) driver camera") } ?? Text("Driver camera"))
            .accessibilityValue(boosting ? Text("\(driver.name), Boosting") : Text(driver.name))
            .accessibilityIdentifier(seat == 1 ? "race-driver-inset-2" : "race-driver-inset")
            .allowsHitTesting(false)
    }
}
#endif
