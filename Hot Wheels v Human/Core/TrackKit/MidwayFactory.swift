import RealityKit
import UIKit

/// Only pivots that move independently get their own entities. The immutable
/// prototypes stay out of the scene: builder hit boxes, selection transforms
/// and motion clocks must not leak into other copies or into a race.
@MainActor
enum MidwayFactory {
    private struct Key: Hashable {
        let piece: Midway
        let finish: Midway.Finish
    }
    private static var prototypes: [Key: Entity] = [:]

    static func make(_ piece: Midway, finish: Midway.Finish = .carnival) throws -> Entity {
        let key = Key(piece: piece, finish: finish)
        if let prototype = prototypes[key] {
            return prototype.clone(recursive: true)
        }
        let prototype = try assemble(piece.geometry, finish: finish)
        prototypes[key] = prototype
        return prototype.clone(recursive: true)
    }

    private static func paint(_ paint: Midway.Paint, finish: Midway.Finish) -> any Material {
        let hex = finish.rgb(paint)
        let tint = UIColor(red: CGFloat(hex >> 16) / 255,
                           green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        if paint == .lamp { return UnlitMaterial(color: tint) }
        return SimpleMaterial(color: tint, roughness: 0.43, isMetallic: false)
    }

    private static func assemble(_ part: Midway.Part, finish: Midway.Finish) throws -> Entity {
        let entity: Entity
        if part.faces.isEmpty {
            entity = Entity()
        } else {
            var mesh = MeshDescriptor(name: "Midway")
            // Split face vertices on purpose: the molded, faceted edges want
            // hard normals. Keep each batch's material indices contiguous.
            let palette = Midway.Paint.allCases.filter { tint in
                part.faces.contains { $0.color == tint }
            }
            let vertices = part.faces.flatMap { [$0.a, $0.b, $0.c] }
            mesh.positions = .init(vertices)
            mesh.primitives = .triangles(Array(0..<UInt32(vertices.count)))
            mesh.materials = .perFace(part.faces.map { UInt32(palette.firstIndex(of: $0.color)!) })
            entity = ModelEntity(mesh: try MeshResource.generate(from: [mesh]),
                                 materials: palette.map { paint($0, finish: finish) })
        }
        entity.position = part.pivot
        if part.spin != 0 || part.lift != 0 {
            entity.components.set(AmbientMotionComponent(
                spin: part.spin, spinAxis: part.axis, bobAmplitude: part.lift,
                bobRate: part.rate, baseY: part.pivot.y))
        }
        for child in part.children {
            entity.addChild(try assemble(child, finish: finish))
        }
        return entity
    }
}
