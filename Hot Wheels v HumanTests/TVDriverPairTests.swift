#if os(tvOS)
import Foundation
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct TVDriverPairTests {
    @Test func fixedSeatsSurviveTheLeadChangingAndAPause() {
        let first = RaceSession.Racer(id: UUID(), design: CarDesign.demoPair[0], livesLeft: 3)
        var second = RaceSession.Racer(id: UUID(), design: CarDesign.demoPair[1], livesLeft: 3)
        second.progress = 0.85
        for phase: RacePhase in [.countdown, .racing, .paused] {
            let pair = TVDriverInset.pinned([first, second], mode: .twoPlayer, phase: phase)
            #expect(pair.map(\.id) == [first.id, second.id])
        }
        for phase: RacePhase in [.lobby, .collectingDesigns, .buildingTrack, .finished, .results] {
            #expect(TVDriverInset.pinned([first, second], mode: .twoPlayer, phase: phase).isEmpty)
        }
    }

    @Test func secondCarIsNotNecessarilyAnotherHuman() {
        let first = RaceSession.Racer(id: UUID(), design: CarDesign.demoPair[0], livesLeft: 3)
        let second = RaceSession.Racer(id: UUID(), design: CarDesign.demoPair[1], livesLeft: 3)
        let robot = RaceSession.Racer(id: AIRoster.playerIDs[0], design: CarDesign.demoPair[1], livesLeft: 3)
        for mode: GameMode in [.solo, .test] {
            #expect(TVDriverInset.pinned([first, second], mode: mode, phase: .racing).map(\.id) == [first.id])
        }
        #expect(TVDriverInset.pinned([first, robot], mode: .onePlayer, phase: .racing).map(\.id) == [first.id])
    }
}
#endif
