#if os(tvOS)
import Testing
@testable import Hot_Wheels_v_Human

@Suite @MainActor struct TVCameraNudgeTests {
    @Test func positionHoldsAndCanBeReset() {
        let nudge = CameraNudge()
        nudge.move(horizontal: 1, vertical: 1)
        #expect(nudge.isAdjusted)
        #expect(nudge.yaw == RaceTuning.camNudgeYawStep)
        #expect(nudge.height == RaceTuning.camNudgeHeightStep)
        nudge.reset()
        #expect(!nudge.isAdjusted)
    }

    @Test func remoteRepeatsCannotPushAngleBeyondItsBounds() {
        let nudge = CameraNudge()
        for _ in 0..<40 { nudge.move(horizontal: -1, vertical: -1) }
        #expect(nudge.yaw == -.pi / 2)
        #expect(nudge.height == -0.35)
        for _ in 0..<40 { nudge.move(horizontal: 1, vertical: 1) }
        #expect(nudge.yaw == .pi / 2)
        #expect(nudge.height == 3)
    }
}
#endif
