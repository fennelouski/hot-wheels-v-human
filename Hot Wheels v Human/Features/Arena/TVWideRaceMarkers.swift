#if os(tvOS)
import SwiftUI
import RealityKit

/// Compose the pins into the same RealityKit frame as the cars. A SwiftUI
/// overlay can present several frames ahead of the scene on sharp turns.
/// Reuse four small quads and their stems. No extra camera, physics bodies,
/// focusable controls or per-frame textures.
@MainActor @Observable
final class TVWideRaceMarkers {
    private(set) var strength: Float = 0
    @ObservationIgnored private let layer = Entity()
    @ObservationIgnored private var badges: [Int: (dot: ModelEntity, stem: ModelEntity)] = [:]

    func prepare() async {
        let mesh = MeshResource.generatePlane(width: 1, height: 1)
        for seat in 0..<RaceCoordinator.maxPlayers where badges[seat] == nil {
            let artwork = ImageRenderer(content: TVRacerBadge(seat: seat).frame(width: 42, height: 42))
            artwork.scale = 3
            guard let bitmap = artwork.cgImage,
                  let texture = try? await TextureResource(image: bitmap, options: .init(semantic: .color))
            else { continue }
            var material = UnlitMaterial()
            material.color = .init(texture: .init(texture))
            material.blending = .transparent(opacity: 1.0)
            material.readsDepth = false
            material.writesDepth = false
            let dot = ModelEntity(mesh: mesh, materials: [material])
            dot.scale = [42, 42, 1]
            var ink = UnlitMaterial(color: .black)
            ink.readsDepth = false
            ink.writesDepth = false
            let stem = ModelEntity(mesh: mesh, materials: [ink])
            layer.addChild(stem)
            layer.addChild(dot)
            badges[seat] = (dot, stem)
        }
    }

    func hide() {
        guard layer.parent != nil else { return }
        layer.removeFromParent()
        strength = 0
    }

    func update(_ racers: [RaceSession.Racer], camera: PerspectiveCamera, strength: Float) {
        guard strength > 0, !badges.isEmpty else { hide(); return }
        let tangent = tan(camera.camera.fieldOfViewInDegrees * .pi / 360)
        // The TV viewport is 16:9. Scale from its vertical field of view so
        // badges have the same apparent size at 720p, 1080p and 4K.
        let depth: Float = 0.12
        let size = CGSize(width: 1920, height: 1080)
        if layer.parent !== camera {
            layer.position = [0, 0, -depth]
            layer.scale = SIMD3(repeating: depth * tangent / 540)
            camera.addChild(layer)
        }
        var occupied: [CGPoint] = []
        for seat in 0..<RaceCoordinator.maxPlayers {
            guard let (dot, stem) = badges[seat] else { continue }
            guard racers.indices.contains(seat), let car = racers[seat].entity,
                  car.isEnabled, !racers[seat].isOut,
                  let pin = TVRacePin(seat: seat, cameraPoint: car.position(relativeTo: camera),
                                      tanHalfFov: tangent) else {
                dot.isEnabled = false
                stem.isEnabled = false
                continue
            }
            let point = pin.point(in: size)
            let center = TVRacePin.label(above: point, occupied: occupied)
            occupied.append(center)
            let x = Float(center.x - size.width / 2)
            let top = Float(size.height / 2 - center.y)
            let bottom = Float(size.height / 2 - point.y + 17)
            dot.position = [x, top, 0]
            dot.isEnabled = true
            stem.position = [x, (top - 18 + bottom) / 2, 0]
            stem.scale = [4, top - 18 - bottom, 1]
            stem.isEnabled = true
        }
        if occupied.isEmpty { hide(); return }
        if self.strength != strength {
            self.strength = strength
            layer.components.set(OpacityComponent(opacity: strength))
        }
    }
}

/// Seat numbers, not race positions. Use the very same artwork for both
/// the projected pin and the key on each nameplate.
private struct TVRacerBadge: View {
    let seat: Int

    var color: Color {
        switch seat {
        case 0: .yellow
        case 1: .cyan
        case 2: .mint
        default: Color(red: 1, green: 0.56, blue: 0.82)
        }
    }

    var body: some View {
        Text(verbatim: String(seat + 1))
            .font(.system(size: 25, weight: .black, design: .rounded))
            .foregroundStyle(.black)
            .frame(width: 40, height: 40)
            .background(color, in: Circle())
            .overlay(Circle().strokeBorder(.black.opacity(0.85), lineWidth: 3))
    }
}

struct TVRacerKey: View {
    @Environment(TVWideRaceMarkers.self) private var markers
    let seat: Int
    var body: some View {
        if markers.strength > 0 {
            TVRacerBadge(seat: seat)
                .scaleEffect(0.7).frame(width: 28, height: 28)
                .offset(x: -9, y: -8)
                .opacity(Double(markers.strength))
                .accessibilityLabel("Car number \(seat + 1)")
                .accessibilityIdentifier("race-marker-seat-\(seat + 1)")
        }
    }
}
#endif
