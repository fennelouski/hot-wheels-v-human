import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct RaceStartMixTests {
    @Test func countdownAlreadyContainsGoAndPauseDoesNotReplayTheLaunch() {
        #expect(RaceStartMix.launchesRace(from: .countdown))
        #expect(!RaceStartMix.launchesRace(from: .paused))
        #expect(!RaceStartMix.usesGateFallback(heardCountdown: true))
        #expect(RaceStartMix.usesGateFallback(heardCountdown: false))
    }

    @Test func noBoostDialogueOverCountdownOrLaunch() {
        let otherPhases: [RacePhase] = [.lobby, .buildingTrack, .countdown, .paused, .results]
        for phase in otherPhases {
            #expect(!RaceStartMix.allowsBoostVoice(phase: phase, elapsed: 10))
        }
        #expect(!RaceStartMix.allowsBoostVoice(phase: .racing, elapsed: 0))
        #expect(!RaceStartMix.allowsBoostVoice(phase: .racing, elapsed: 1.24))
        #expect(RaceStartMix.allowsBoostVoice(phase: .racing, elapsed: 1.25))
    }
}
