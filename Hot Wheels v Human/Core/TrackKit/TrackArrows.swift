import RealityKit
import UIKit

/// Printed chevrons on the deck, not extra collision shapes: guide the eye
/// over a bridge and announce takeoff before a jump or a loop. Everything
/// is in the traversal frame, so a child can rebuild the course in any order.
@MainActor
enum TrackArrows {
    private static let stencil: MeshResource? = {
        var mesh = MeshDescriptor(name: "Forward twin chevrons")
        var vertices: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for z: Float in [0.25, 0.43] {
            let base = UInt32(vertices.count)
            for x: Float in [-0.113, 0, 0.113] {
                let back = z - abs(x) * 0.76
                vertices += [[x, 0.012, back], [x, 0.012, back + 0.058]]
            }
            indices += [0,1,2, 1,3,2, 2,3,4, 3,5,4].map { base + UInt32($0) }
        }
        mesh.positions = .init(vertices)
        mesh.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [mesh])
    }()

    static func stencil(for piece: PlacedPiece, before next: PieceType?) -> Entity? {
        guard piece.definition.type == .straight, !piece.isGhost, piece.entryLevel >= 0 else { return nil }
        let stunt = next == .rampJump || next?.isLoop == true
        guard (stunt || piece.entryLevel > 0), let mesh = stencil else { return nil }
        let stock = stunt ? UIColor(red: 1, green: 0.92, blue: 0.2, alpha: 1) : .white
        let color = piece.style.road == .orange ? stock : piece.style.road.contrast.tint
        let arrows = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: color)])
        arrows.name = "forward-marks"
        arrows.position = piece.entryPosition - piece.modelPosition
        return arrows
    }
}
