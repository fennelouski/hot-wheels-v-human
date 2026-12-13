import AVFoundation
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct RaceStartMixTests {
    @Test func countdownTracksVisibleBeatsWithoutReplayingOrDoublingGo() {
        let sequence = [3, 3, 2, 2, 1, 1, 0]
        let cues = sequence.enumerated().compactMap { index, number in
            RaceStartMix.countdownCue(number: number, previous: index > 0 ? sequence[index - 1] : nil)
        }
        #expect(cues == ["launch_cue_three", "launch_cue_two", "launch_cue_one"])
        #expect(RaceStartMix.countdownCue(number: 1, previous: 3) == "launch_cue_one")
        #expect(RaceStartMix.launchCue(from: .countdown) == "launch_cue_go")
        #expect(RaceStartMix.launchCue(from: .paused) == nil)
    }

    @Test func eachCueIsBundledAndShortEnoughNotToRunIntoTheNext() throws {
        let sounds = [3, 2, 1].compactMap { RaceStartMix.countdownCue(number: $0, previous: nil) }
            + [try #require(RaceStartMix.launchCue(from: .countdown))]
        for sound in sounds {
            let url = try #require(Bundle.main.url(forResource: sound, withExtension: "wav"))
            let player = try AVAudioPlayer(contentsOf: url)
            #expect(player.duration >= 0.1 && player.duration < 0.4)
        }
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
