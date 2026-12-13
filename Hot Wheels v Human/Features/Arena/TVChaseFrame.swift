#if os(tvOS)
import Foundation
import simd

nonisolated extension RaceTuning {
    /// Metres along the chase offset. A close group uses the normal 1.6 m
    /// lens. By 3.6 m the seat being followed should own the entire shot.
    static let tvPackPullback: Float = 1.8
    static let tvIndividualShot: Float = 3.6
    static let tvFollowDistance: Float = 2.2
    static let tvWideShot: Float = 2.5
    static let tvFullPin: Float = 3.35
}

/// Composition targets, not an extra camera. The chase rig still owns the
/// final eased move, occlusion handling, look-around, loops and hill shots.
nonisolated struct TVChaseFrame {
    let center: SIMD3<Float>
    let distance: Float
    let follow: Float
    let wide: Float

    init(pack: SIMD3<Float>, distance: Float, subject: SIMD3<Float>?, framing: TVChaseFraming) {
        wide = simd_smoothstep(RaceTuning.tvPackPullback, RaceTuning.tvIndividualShot, distance)
        follow = framing == .followMyCar && subject != nil ? wide : 0
        center = pack + ((subject ?? pack) - pack) * follow
        self.distance = distance + (min(distance, RaceTuning.tvFollowDistance) - distance) * follow
    }

    /// Extend the existing eye-to-target ray just enough for every car to
    /// clear the clock and HUD. Don't change the angle, snap the zoom back
    /// in, or replace the rig's normal easing when everything already fits.
    static func fittingField(_ positions: [SIMD3<Float>], eye: SIMD3<Float>,
                             aim: SIMD3<Float>, tanHalfFov: Float) -> SIMD3<Float> {
        let view = aim - eye
        guard simd_length_squared(view) > 0.0001, tanHalfFov > 0 else { return eye }
        let forward = simd_normalize(view)
        let horizontal = simd_cross(forward, [0, 1, 0])
        guard simd_length_squared(horizontal) > 0.0001 else { return eye }
        let right = simd_normalize(horizontal)
        let up = simd_cross(right, forward)
        var retreat: Float = 0
        for position in positions {
            let relative = position - eye
            let y = abs(simd_dot(relative, up)) / 0.62
            let x = abs(simd_dot(relative, right)) / (0.86 * 16 / 9)
            retreat = max(retreat, max(y, x) / tanHalfFov - simd_dot(relative, forward))
        }
        return eye - forward * retreat
    }

    /// Use the current eye, not just the eventual target, so the numbers
    /// don't pop in before the cars become small or linger in a close-up.
    static func markerStrength(framing: TVChaseFraming, markers: Bool, phase: RacePhase,
                               count: Int, distance: Float, eye: Float) -> Float {
        guard framing == .allRacers, markers, phase == .racing, count > 1 else { return 0 }
        return simd_smoothstep(RaceTuning.tvWideShot, RaceTuning.tvFullPin, min(distance, eye))
    }
}

/// The inverse of CameraRay.direction. Keep the aspect ratio out of the
/// scene tick; the overlay knows its own actual full-bleed viewport.
nonisolated struct TVRacePin: Identifiable {
    let id: Int
    let coordinate: SIMD2<Float>

    init?(seat: Int, cameraPoint p: SIMD3<Float>, tanHalfFov: Float) {
        guard p.z < -RaceTuning.driverCamNear, tanHalfFov > 0 else { return nil }
        id = seat
        coordinate = SIMD2(p.x, -p.y) / (-p.z * tanHalfFov)
    }

    func point(in size: CGSize) -> CGPoint {
        CGPoint(x: (size.width + CGFloat(coordinate.x) * size.height) / 2,
                y: (1 + CGFloat(coordinate.y)) * size.height / 2)
    }

    /// The same seat keeps the same position in the stacking order when
    /// cars pass. Avoid covering an adjacent car's number in a tight pair.
    static func label(above car: CGPoint, occupied: [CGPoint]) -> CGPoint {
        var center = CGPoint(x: car.x, y: car.y - 49)
        while occupied.contains(where: { abs($0.x - center.x) < 43 && abs($0.y - center.y) < 43 }) {
            center.y -= 44
        }
        return center
    }
}
#endif
