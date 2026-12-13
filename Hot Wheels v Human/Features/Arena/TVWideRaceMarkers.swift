#if os(tvOS)
import SwiftUI
import RealityKit

/// The camera already knows each pose. Only this passive overlay subscribes
/// to projected coordinates; it never drives layout or focus on the HUD.
@MainActor @Observable
final class TVWideRaceMarkers {
    private(set) var pins: [TVRacePin] = []
    private(set) var strength: Float = 0

    func hide() {
        guard strength > 0 || !pins.isEmpty else { return }
        pins = []
        strength = 0
    }

    func update(_ racers: [RaceSession.Racer], camera: PerspectiveCamera, strength: Float) {
        guard strength > 0 else { hide(); return }
        let inverse = camera.transformMatrix(relativeTo: nil).inverse
        let tangent = tan(camera.camera.fieldOfViewInDegrees * .pi / 360)
        pins = racers.enumerated().compactMap { seat, racer in
            guard let car = racer.entity, car.isEnabled, !racer.isOut else { return nil }
            let point = inverse * SIMD4(car.position(relativeTo: nil), 1)
            return TVRacePin(seat: seat, cameraPoint: [point.x, point.y, point.z], tanHalfFov: tangent)
        }
        let strength = pins.isEmpty ? 0 : strength
        if self.strength != strength { self.strength = strength }
    }
}

struct TVRacePinOverlay: View {
    let markers: TVWideRaceMarkers

    static func color(_ seat: Int) -> Color {
        switch seat {
        case 0: .yellow
        case 1: .cyan
        case 2: .mint
        default: Color(red: 1, green: 0.56, blue: 0.82)
        }
    }

    var body: some View {
        let pins = markers.pins
        if !pins.isEmpty {
            Canvas { context, size in
                var occupied = [CGPoint]()
                for pin in pins {
                    let car = pin.point(in: size)
                    let center = TVRacePin.label(above: car, occupied: occupied)
                    occupied.append(center)
                    let color = Self.color(pin.id)
                    let tip = CGPoint(x: car.x, y: car.y - 17)
                    let dot = Path(ellipseIn: CGRect(x: center.x - 18, y: center.y - 18, width: 36, height: 36))
                    let stem = Path { line in
                        line.move(to: center)
                        line.addLine(to: tip)
                    }
                    context.stroke(stem, with: .color(.black.opacity(0.8)), lineWidth: 6)
                    context.stroke(stem, with: .color(color), lineWidth: 3)
                    context.stroke(dot, with: .color(.black.opacity(0.8)), lineWidth: 6)
                    context.fill(dot, with: .color(color))
                    context.draw(Text(verbatim: String(pin.id + 1))
                        .font(.system(size: 24, weight: .black, design: .rounded)).foregroundStyle(.black),
                                 at: center)
                }
            }
            .opacity(Double(markers.strength))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("race-field-markers")
            .accessibilityLabel("Racer markers")
            .accessibilityValue(String(pins.count))
        }
    }
}

/// Seat numbers, not race positions. Reuse the same number and hue on the
/// existing car nameplate so two identically painted cars stay distinct.
struct TVRacerKey: View {
    @Environment(TVWideRaceMarkers.self) private var markers
    let seat: Int
    var body: some View {
        if markers.strength > 0 {
            Text(verbatim: String(seat + 1))
                .font(.system(size: 19, weight: .black, design: .rounded))
                .foregroundStyle(.black)
                .frame(width: 28, height: 28)
                .background(TVRacePinOverlay.color(seat), in: Circle())
                .overlay(Circle().strokeBorder(.black.opacity(0.7), lineWidth: 2))
                .offset(x: -9, y: -8)
                .opacity(Double(markers.strength))
                .accessibilityLabel("Car number \(seat + 1)")
        }
    }
}
#endif
