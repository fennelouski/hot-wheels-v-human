#if os(tvOS)
import Testing
import Foundation
import simd
@testable import Hot_Wheels_v_Human

struct TVChaseFrameTests {
    let origin = SIMD3<Float>.zero
    let hero = SIMD3<Float>(-4, 1, 3)

    @Test func sameCloseGroupAndOnlyFollowTheActiveDriverWhenWide() {
        let close = TVChaseFrame(pack: origin, distance: 1.6, subject: hero, framing: .followMyCar)
        #expect(close.center == origin && close.distance == 1.6)
        let spread = TVChaseFrame(pack: origin, distance: 12, subject: hero, framing: .followMyCar)
        #expect(spread.center == hero && abs(spread.distance - 2.2) < 0.001)
        let out = TVChaseFrame(pack: origin, distance: 12, subject: nil, framing: .followMyCar)
        let all = TVChaseFrame(pack: origin, distance: 12, subject: hero, framing: .allRacers)
        #expect(all.center == origin && all.distance == 12)
        #expect(all.center == out.center && all.distance == out.distance)
    }

    @Test func gradualHandoffToAndFromTheDriver() {
        var previous = TVChaseFrame(pack: origin, distance: 1.6, subject: hero, framing: .followMyCar)
        for step in 161...540 {
            let next = TVChaseFrame(pack: origin, distance: Float(step) / 100,
                                    subject: hero, framing: .followMyCar)
            #expect(next.follow >= previous.follow)
            #expect(simd_distance(next.center, previous.center) < 0.06)
            #expect(abs(next.distance - previous.distance) < 0.011)
            previous = next
        }
    }

    @Test func aSuddenGapStillFitsInsideTheSafeFrame() {
        let cars: [SIMD3<Float>] = [[-5, 0, 0], [5, 0, 0], [0, -2, 0], [0, 2, 0]]
        let eye = TVChaseFrame.fittingField(cars, eye: [0, 0, -1], aim: origin, tanHalfFov: 1)
        #expect(eye.z < -3.27 && eye.z > -3.28)
        #expect(eye.x == 0 && eye.y == 0)
        let distant = SIMD3<Float>(0, 0, -10)
        #expect(TVChaseFrame.fittingField(cars, eye: distant, aim: origin, tanHalfFov: 1) == distant)
    }

    @Test func onlyShowPinsForLiveWideViewsWithMultipleCars() {
        func strength(_ framing: TVChaseFraming = .allRacers, markers: Bool = true,
                      phase: RacePhase = .racing, count: Int = 2,
                      distance: Float = 4, eye: Float = 5) -> Float {
            TVChaseFrame.markerStrength(framing: framing, markers: markers, phase: phase,
                                        count: count, distance: distance, eye: eye)
        }
        #expect(strength() == 1)
        #expect(strength(.followMyCar) == 0)
        #expect(strength(markers: false) == 0)
        #expect(strength(count: 1) == 0)
        #expect(strength(phase: .results) == 0)
        #expect(strength(phase: .countdown) == 0)
        #expect(strength(distance: 1.6) == 0)
        #expect(strength(eye: 2) == 0)
        #expect(strength(eye: 3) > 0 && strength(eye: 3) < 1)
    }

    @Test func pinsProjectToTheCarAndDontCoverOneAnother() throws {
        let size = CGSize(width: 1920, height: 1080)
        let pin = try #require(TVRacePin(seat: 2, cameraPoint: [1, 1, -2], tanHalfFov: 1))
        let point = pin.point(in: size)
        #expect(point == CGPoint(x: 1230, y: 270))
        #expect(TVRacePin(seat: 0, cameraPoint: [0, 1, 1], tanHalfFov: 1) == nil)
        var occupied: [CGPoint] = []
        for _ in 0..<4 {
            let next = TVRacePin.label(above: point, occupied: occupied)
            #expect(occupied.allSatisfy { abs(next.y - $0.y) >= 43 })
            occupied.append(next)
        }
    }
}
#endif
