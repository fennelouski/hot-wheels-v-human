import Foundation
import RealityKit
import Testing
@testable import Hot_Wheels_v_Human

@MainActor
struct CarFacingTests {
    /// Measure the actual rendered wheels, not just the transform of the
    /// physics root: it was facing forward even as the car drove tail-first.
    private func axles(of visual: Entity, relativeTo frame: Entity?) throws -> (front: SIMD3<Float>, rear: SIMD3<Float>) {
        let parts = visual.descendantsAndSelf().filter { $0.components.has(ModelComponent.self) }
        func wheel(_ long: String, _ short: String) throws -> SIMD3<Float> {
            let wheel = try #require(parts.first { $0.name == long || $0.name == short })
            return wheel.visualBounds(relativeTo: frame).center
        }
        let front = try (wheel("wheel_front_left", "wheel_fl") + wheel("wheel_front_right", "wheel_fr")) / 2
        let rear = try (wheel("wheel_back_left", "wheel_bl") + wheel("wheel_back_right", "wheel_br")) / 2
        return (front, rear)
    }

    @Test func allWorkshopBodiesFaceForwardAndRepaintsDoNotFlipThem() async throws {
        let assets = AssetStore()
        let names = ChassisClass.allCases.map(\.modelName) + CarDesign.bodyShop.map(\.model)
        for name in names {
            var design = CarDesign.presets[0]
            design.modelOverride = name
            let visual = try await CarFactory.makeVisual(design: design, assets: assets)
            let wheel = try axles(of: visual, relativeTo: nil)
            #expect(wheel.front.z > wheel.rear.z, "\(name) faces backwards")
            let body = try #require(PaintShell.bodyEntity(of: visual))
            let layout = try #require(body.components[PanelLayout.self])
            let frontU = layout.projection.uv(body.convert(position: wheel.front, from: nil)).x
            let rearU = layout.projection.uv(body.convert(position: wheel.rear, from: nil)).x
            #expect(frontU < rearU, "\(name) has reversed artwork")
            design.paint.colorHex = "#3366CC"
            await CarFactory.applyCustomization(to: visual, design: design)
            let repainted = try axles(of: visual, relativeTo: nil)
            #expect(simd_distance(repainted.front, wheel.front) < 0.00001, "\(name) moved on repaint")
        }
    }

    @Test func checkerChampTravelsNoseFirstOnTheActualRailPose() async throws {
        let checker = try #require(CarDesign.presets.first { $0.name == "Checker Champ" })
        #expect(checker.modelName == "vehicle-racer")
        let assets = AssetStore()
        for direction in [SIMD3<Float>(0, 0, 1), [1, 0, 0], [0, 0, -1], [-1, 0, 0]] {
            let lane = (0...30).map { direction * (Float($0) / 10) }
            let car = try await CarFactory.makeCar(design: checker, playerID: UUID(), lane: lane, lives: 3, assets: assets)
            var follow = try #require(car.components[LaneFollowComponent.self])
            var state = try #require(car.components[CarComponent.self])
            let start = DriveSystem.railStep(follow: &follow, state: &state, dt: 1 / 60)
            let end = DriveSystem.railStep(follow: &follow, state: &state, dt: 1 / 60)
            car.position = end.position
            car.orientation = end.orientation
            let wheel = try axles(of: car, relativeTo: nil)
            let travel = simd_normalize(end.position - start.position)
            #expect(simd_dot(travel, direction) > 0.99)
            #expect(simd_dot(simd_normalize(wheel.front - wheel.rear), travel) > 0.99)
        }
    }
}
