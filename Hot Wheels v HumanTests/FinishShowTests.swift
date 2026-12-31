import Foundation
import RealityKit
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct FinishShowTests {
    private let racer = UUID(uuidString: "29A0E372-B4AF-4C32-9BD4-4605201A9BE8")!

    @Test func randomizedBreakdownsDrawTwoDifferentPartsAndReplayExactly() {
        let initial = FinishShowPlan.make(seed: 17, playerID: racer, winner: false, partCount: 4)
        #expect(initial == FinishShowPlan.make(seed: 17, playerID: racer, winner: false, partCount: 4))
        let draws = (0..<64).map {
            FinishShowPlan.make(seed: UInt64($0), playerID: racer, winner: false, partCount: 4)
        }
        #expect(Set(draws.map(\.style)).count == 3)
        #expect(Set(draws.map { $0.parts.map(\.index) }).count >= 8)
        #expect(draws.allSatisfy {
            $0.parts.count == 2 && Set($0.parts.map(\.index)).count == 2 &&
                $0.parts[0].release < $0.parts[1].release &&
                $0.parts[1].release + $0.parts[1].duration < $0.duration
        })
        #expect(FinishShowPlan.make(seed: 1, playerID: racer, winner: false, partCount: 0).parts.isEmpty)
        #expect(FinishShowPlan.make(seed: 1, playerID: racer, winner: false, partCount: 1).parts.count == 1)
        #expect(FinishShowPlan.make(seed: 1, playerID: racer, winner: true, partCount: 4).parts.isEmpty)
    }

    @Test func fallingPartTravelsContinuouslyAndSettlesAboveDeck() throws {
        let p = try #require(FinishShowPlan.make(seed: 17, playerID: racer, winner: false, partCount: 4).parts.first)
        let start = SIMD3<Float>(0.05, 0.02, 0.08)
        let ground: Float = -0.025
        let radius: Float = 0.03
        let launch = FinishShowPlan.flight(at: 0, part: p, from: start, ground: ground, width: 0.09, radius: radius)
        let rest = FinishShowPlan.flight(at: p.duration, part: p, from: start, ground: ground, width: 0.09, radius: radius)
        #expect(simd_distance(launch.center, start) < 0.000001)
        #expect(launch.spin == 0)
        #expect(rest.center.x > start.x + 0.05)
        #expect(abs(rest.center.y - (ground + radius)) < 0.000001)
        var previous = launch.center
        var apex: Float = start.y
        for step in 1...100 {
            let point = FinishShowPlan.flight(at: p.duration * Float(step) / 100, part: p,
                                               from: start, ground: ground, width: 0.09, radius: radius).center
            #expect(simd_distance(previous, point) < 0.01)
            #expect(point.y >= min(start.y, ground + radius) - 0.000001)
            apex = max(apex, point.y)
            previous = point
        }
        #expect(apex > start.y + 0.01)
        #expect(FinishShowPlan.flight(at: p.duration + 5, part: p, from: start,
                                     ground: ground, width: 0.09, radius: radius).center == rest.center)
    }

    @Test func partClearingTheDeckFallsInsteadOfFloatingBesideIt() {
        let plan = FinishShowPlan.make(seed: 17, playerID: racer, winner: false, partCount: 4)
        let part = plan.parts[0]
        let start: SIMD3<Float> = [0.07, 0.03, 0]
        let deck: ClosedRange<Float> = -0.11...0.10
        let earlier = FinishShowPlan.flight(at: part.duration * 0.35, part: part, from: start,
            ground: 0, width: 0.12, radius: 0.025, deck: deck)
        let later = FinishShowPlan.flight(at: part.duration + 0.6, part: part, from: start,
            ground: 0, width: 0.12, radius: 0.025, deck: deck)
        #expect(earlier.center.x > deck.upperBound)
        #expect(later.center.y < earlier.center.y - 0.1)
        #expect(later.center.y < -0.2)
    }

    @Test func winnerWheelieRaisesNoseReturnsToParkAndUsesOnlyTwoLightPulses() {
        let plan = FinishShowPlan.make(seed: 17, playerID: racer, winner: true, partCount: 4)
        #expect(plan.winnerPitch(at: 0) == 0)
        #expect(plan.winnerPitch(at: 0.63) < -0.35)
        #expect(plan.winnerPitch(at: plan.duration) == 0)
        var last = false
        var rises = 0
        for step in 0...180 {
            let current = plan.headlightsAt(Float(step) / 100)
            if current && !last { rises += 1 }
            last = current
        }
        #expect(rises == 2)
        #expect(!last)
    }

    @Test func actualLoserMeshesRollAwayButPhysicsRootAndOriginalModelStayIntact() async throws {
        let stage = Entity()
        let car = try await makeParkedCar(in: stage)
        let visual = try #require(car.children.first)
        let wheels = BreakdownShow.detachableParts(in: visual)
        #expect(wheels.count >= 4)
        let root = car.transform
        let originalWheelPoses = wheels.map(\.transform)
        let centers = wheels.map { $0.visualBounds(relativeTo: car).center }
        let animation = try #require(BreakdownShow.Animation(car: car, seed: 17, playerID: racer, winner: false))

        var cues: [String] = []
        for step in 0...Int(ceil(animation.plan.duration * 60)) {
            cues += animation.advance(to: min(Float(step)/60, animation.plan.duration))
        }
        let selected = Set(animation.plan.parts.map(\.index))
        #expect(selected.count == 2)
        for i in wheels.indices {
            #expect(wheels[i].parent != nil)
            if selected.contains(i) {
                let end = wheels[i].visualBounds(relativeTo: car).center
                #expect(simd_distance(end, centers[i]) > 0.035)
            } else {
                #expect(wheels[i].transform.matrix == originalWheelPoses[i].matrix)
            }
        }
        #expect(cues.filter { $0 == "tire_bounce" }.count == 2)
        #expect(cues.last == "nice_try_kazoo")
        #expect(car.transform.matrix == root.matrix)
        #expect(car.physicsBody?.mode == .static)
        #expect(car.components[CarComponent.self]?.finished == true)
        #expect(!car.children.isEmpty)
        animation.restore()
        for i in wheels.indices {
            #expect(wheels[i].transform.matrix == originalWheelPoses[i].matrix)
        }
    }

    @Test func actualWinnerLiftsFrontAxleThenReturnsEveryVisualToOriginalPose() async throws {
        let stage = Entity()
        let car = try await makeParkedCar(in: stage)
        let visual = try #require(car.children.first)
        let wheels = BreakdownShow.detachableParts(in: visual)
        let front = try #require(wheels.max { $0.visualBounds(relativeTo: car).center.z < $1.visualBounds(relativeTo: car).center.z })
        let start = front.visualBounds(relativeTo: car).center
        let root = car.transform
        let initial = visual.transform
        let animation = try #require(BreakdownShow.Animation(car: car, seed: 17, playerID: racer, winner: true))
        #expect(animation.advance(to: 0).contains("car_select_vroom"))
        _ = animation.advance(to: 0.63)
        let raised = front.visualBounds(relativeTo: car).center
        #expect(raised.y > start.y + 0.015)
        #expect(car.children.first { $0.name == "finish-show-headlights" }?.isEnabled == true)
        _ = animation.advance(to: animation.plan.duration)
        #expect(visual.transform.matrix == initial.matrix)
        #expect(car.transform.matrix == root.matrix)
        #expect(car.children.first { $0.name == "finish-show-headlights" }?.isEnabled == false)
        #expect(car.physicsBody?.mode == .static)
    }

    @Test func reducedMotionSkipsPresentationAndCancellationDoesNotLeakParts() async throws {
        let stage = Entity()
        let car = try await makeParkedCar(in: stage)
        let previous = GameEffectsPolicy.shared.motionEnabled
        defer { GameEffectsPolicy.shared.motionEnabled = previous }
        GameEffectsPolicy.shared.motionEnabled = false
        #expect(BreakdownShow.play(on: car, seed: 17, playerID: racer, winner: false) == nil)
        GameEffectsPolicy.shared.motionEnabled = true
        let task = try #require(BreakdownShow.play(on: car, seed: 17, playerID: racer, winner: false))
        task.cancel()
        await task.value
        #expect(stage.children.count == 1)
        #expect(car.children.first { $0.name == "finish-show-headlights" }?.isEnabled == false)
    }

    private func makeParkedCar(in stage: Entity) async throws -> ModelEntity {
        var design = CarDesign.presets[0]
        design.modelOverride = "vehicle-racer"
        let car = try await CarFactory.makeCar(design: design, playerID: racer,
                                              lane: [[0,0,0], [0,0,1]], lives: 3, assets: AssetStore())
        car.position = [0.25, 0.06, -0.4]
        car.orientation = simd_quatf(angle: 0.9, axis: [0,1,0])
        car.physicsBody?.mode = .static
        var state = try #require(car.components[CarComponent.self])
        state.finished = true
        car.components.set(state)
        stage.addChild(car)
        return car
    }
}
