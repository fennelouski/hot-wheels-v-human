import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct DriverBoostEffectTests {
    @Test func auraFollowsOnlyTheActiveSeatAndOutlastsTheCheer() {
        let driver = ReactionDirector()
        let rival = ReactionDirector()
        driver.fire(.boosted)
        driver.updateBoostActivity(boosting: true, phase: .racing, finished: false, isOut: false)
        rival.updateBoostActivity(boosting: false, phase: .racing, finished: false, isOut: false)
        #expect(driver.boostEffectActive)
        #expect(!rival.boostEffectActive)

        driver.update(dt: Double(RaceTuning.reactionOverrideHold) + 0.5, yawRate: 0, loopAhead: false)
        #expect(driver.state != .boosted)
        #expect(driver.boostEffectActive)
        driver.updateBoostActivity(boosting: false, phase: .racing, finished: false, isOut: false)
        #expect(!driver.boostEffectActive)

        rival.updateBoostActivity(boosting: true, phase: .racing, finished: false, isOut: false)
        #expect(!driver.boostEffectActive)
        #expect(rival.boostEffectActive)
    }

    @Test func countdownPauseFinishAndEliminationNeverKeepTheAura() {
        let driver = ReactionDirector()
        for phase: RacePhase in [.countdown, .paused, .finished, .results] {
            driver.updateBoostActivity(boosting: true, phase: .racing, finished: false, isOut: false)
            #expect(driver.boostEffectActive)
            driver.updateBoostActivity(boosting: true, phase: phase, finished: false, isOut: false)
            #expect(!driver.boostEffectActive)
        }
        driver.updateBoostActivity(boosting: true, phase: .racing, finished: true, isOut: false)
        #expect(!driver.boostEffectActive)
        driver.updateBoostActivity(boosting: true, phase: .racing, finished: false, isOut: true)
        #expect(!driver.boostEffectActive)
    }
}
