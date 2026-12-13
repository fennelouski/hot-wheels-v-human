#if os(tvOS)
import SwiftUI

/// A window into the car, not a second view of the race. The director
/// belongs to this seat's actual simulation. It may not exist yet during
/// countdown, or at all when motion is disabled: still show the same racer.
struct TVDriverInset: View {
    let design: CarDesign
    let director: ReactionDirector?
    @HWReduceMotion private var reduceMotion
    @State private var resting = ReactionDirector()

    var body: some View {
        let driver = design.driver ?? DriverProfile.presets[0]
        let boosting = director?.boostEffectActive == true
        ReactionCamView(director: reduceMotion ? resting : (director ?? resting),
                        design: design, pinnedDriver: true, boostEffectOverride: boosting)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Driver camera")
            .accessibilityValue(boosting ? Text("\(driver.name), Boosting") : Text(driver.name))
            .accessibilityIdentifier("race-driver-inset")
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
    }
}
#endif
