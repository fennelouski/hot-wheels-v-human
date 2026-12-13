// Material partitions on the actual toy shell. No offset copy, no z-fighting,
// and no change to the car's outer dimensions when a sticker is added.

import CoreGraphics
import Foundation
import RealityKit
import simd
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Pure geometry helpers — unit-tested.
nonisolated enum ShellGeometry {

    /// Keep a stamp's center just inside the pad. A high stamp no longer
    /// smears across the roof because that has its own material and UVs.
    static func clampStickerUV(_ uv: SIMD2<Float>) -> SIMD2<Float> {
        simd_clamp(uv, SIMD2(repeating: 0.04), SIMD2(repeating: 0.96))
    }
}

/// Screen-point → world ray for a PerspectiveCamera (raycast stamping).
/// Pure math — unit-tested.
nonisolated enum CameraRay {
    /// `point` in view coords (origin top-left), vertical `fovDegrees`.
    static func direction(point: CGPoint, viewSize: CGSize, fovDegrees: Float,
                          cameraTransform: simd_float4x4) -> SIMD3<Float> {
        let tanHalf = tan(fovDegrees * .pi / 360)
        let aspect = Float(viewSize.width / viewSize.height)
        let ndcX = Float(point.x / viewSize.width) * 2 - 1
        let ndcY = 1 - Float(point.y / viewSize.height) * 2
        // Camera space: +x right, +y up, looks down -z.
        let local = SIMD3<Float>(ndcX * tanHalf * aspect, ndcY * tanHalf, -1)
        let rotated = simd_float3x3(
            SIMD3(cameraTransform.columns.0.x, cameraTransform.columns.0.y, cameraTransform.columns.0.z),
            SIMD3(cameraTransform.columns.1.x, cameraTransform.columns.1.y, cameraTransform.columns.1.z),
            SIMD3(cameraTransform.columns.2.x, cameraTransform.columns.2.y, cameraTransform.columns.2.z)
        ) * local
        return simd_normalize(rotated)
    }
}

/// Kept on the visual, not on cached AssetStore prototypes. Geometry is
/// partitioned once; subsequent paint edits swap materials in place.
struct PanelLayout: Component {
    let surfaces: [CarPanels.Surface]
    let projection: PanelProjection
    let guide: PanelGuide
}

@MainActor
enum PaintShell {
    static func bodyEntity(of visual: Entity) -> Entity? {
        visual.descendantsAndSelf().first {
            $0.components.has(ModelComponent.self) &&
                ($0.name == "body" || $0.name.hasPrefix("vehicle_") || $0.name.hasPrefix("kart_"))
        }
    }

    static func prepare(_ entity: Entity, panels: CarPanels, isBody: Bool, wheels: [Entity]) {
        guard !entity.components.has(PanelLayout.self),
              var model = entity.components[ModelComponent.self],
              let original = model.materials.first else { return }
        let mesh = model.mesh
        // The shipping rigid parts have one mesh and one palette. Leave any
        // future skinned / multipart part intact rather than flattening it.
        guard mesh.contents.models.count == 1,
              let source = mesh.contents.models.first, source.parts.count == 1,
              let part = source.parts.first,
              let indices = part.triangleIndices?.elements,
              !indices.isEmpty, indices.count.isMultiple(of: 3),
              let st = part.textureCoordinates?.elements,
              let normals = part.normals?.elements else { return }
        let positions = part.positions.elements
        guard st.count == positions.count, normals.count == positions.count else { return }

        var vertices: [SIMD3<Float>] = []
        var shading: [SIMD3<Float>] = []
        var uv: [SIMD2<Float>] = []
        var roles: [CarPanels.Surface] = []
        var faces: [UInt32] = []
        vertices.reserveCapacity(indices.count)
        shading.reserveCapacity(indices.count)
        uv.reserveCapacity(indices.count)
        faces.reserveCapacity(indices.count / 3)
        // The toy kit shares black between the tread and the inner bevel
        // of the hub. Restore the bevel to the rim without coloring tires.
        let wheel = panels.toy && entity.name.hasPrefix("wheel")
        let rimRadius = max(mesh.bounds.extents.y, mesh.bounds.extents.z) * 0.25
        func withinHub(_ index: Int) -> Bool {
            let p = positions[index] - mesh.bounds.center
            return p.y * p.y + p.z * p.z <= rimRadius * rimRadius
        }
        var low = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var high = -low
        for i in stride(from: 0, to: indices.count, by: 3) {
            let a = Int(indices[i]), b = Int(indices[i+1]), c = Int(indices[i+2])
            let normal = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            var role = panels.surface(uv: st[a], part: entity.name, normal: normal, isBody: isBody)
            if wheel && withinHub(a) && withinHub(b) && withinHub(c) { role = .rim }
            if !roles.contains(role) { roles.append(role) }
            faces.append(UInt32(roles.firstIndex(of: role)!))
            // Split vertices at material seams; retain the artist's normals.
            for j in [a, b, c] {
                vertices.append(positions[j])
                shading.append(normals[j])
                uv.append(st[j])
                if role == .side || role == .reverseSide || role == .deck {
                    low = simd_min(low, positions[j])
                    high = simd_max(high, positions[j])
                }
            }
        }
        guard roles != [.original] else { return }
        // Exclude unpainted undercarriages, especially the monster truck's
        // deep suspension. A stamp at the middle should land on a door.
        if low.z >= high.z || low.y >= high.y {
            low = mesh.bounds.min
            high = mesh.bounds.max
        }
        let projection = PanelProjection(minPoint: low, maxPoint: high, noseAtPositiveY: panels.toy)
        var guide = PanelGuide(aspect: projection.aspect)
        if isBody, projection.span.z > 0 {
            for wheel in wheels {
                let bounds = wheel.visualBounds(relativeTo: entity)
                let center = projection.uv(bounds.center)
                let radius = max(bounds.extents.y, bounds.extents.z) / (2 * projection.span.z)
                if !guide.wheels.contains(where: { simd_distance($0.center, center) < 0.01 }) {
                    guide.wheels.append(.init(center: center, radius: radius))
                }
            }
        }
        for i in vertices.indices {
            let role = roles[Int(faces[i / 3])]
            switch role {
            case .side, .reverseSide, .deck:
                uv[i] = projection.uv(vertices[i], deck: role == .deck)
                if role == .side { guide.triangles.append(uv[i]) }
            default: break
            }
        }
        var mapped = MeshDescriptor(name: entity.name)
        mapped.positions = .init(vertices)
        mapped.normals = .init(shading)
        mapped.textureCoordinates = .init(uv)
        mapped.primitives = .triangles(Array(0..<UInt32(vertices.count)))
        mapped.materials = .perFace(faces)
        guard let painted = try? MeshResource.generate(from: [mapped]) else { return }
        model.materials = roles.map { _ in original }
        model.mesh = painted
        entity.components.set(model)
        entity.components.set(PanelLayout(surfaces: roles, projection: projection, guide: guide))
    }

    /// Random-normal noise sampled at UV 1:1, built once — the "glitter" of
    /// sparkle paint. 512² ⇒ each glitter fleck is ~1/500 of the car side.
    private static var cachedSparkleNormal: TextureResource?
    static func sparkleNormalTexture() async -> TextureResource? {
        if let cachedSparkleNormal { return cachedSparkleNormal }
        let size = 512
        var bytes = [UInt8]()
        bytes.reserveCapacity(size * size * 4)
        for _ in 0..<(size * size) {
            let nx = Float.random(in: -0.55...0.55)
            let ny = Float.random(in: -0.55...0.55)
            let nz = max(0, 1 - nx * nx - ny * ny).squareRoot()
            for component in [nx, ny, nz] {
                bytes.append(UInt8((component * 0.5 + 0.5) * 255))
            }
            bytes.append(255)
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: size, height: size, bitsPerComponent: 8,
                                  bitsPerPixel: 32, bytesPerRow: size * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil,
                                  shouldInterpolate: false, intent: .defaultIntent),
              let texture = try? await TextureResource(
                image: image, options: .init(semantic: .normal)) else { return nil }
        cachedSparkleNormal = texture
        return texture
    }
}

extension PaintShell {
    /// The automatic convex collision hull bridges wheel wells, mirrors and
    /// windscreens. Test the actual posed triangles instead. Both ray endpoints
    /// use the same transform so t is comparable even with scaled mesh parents.
    static func pick(in visual: Entity, origin: SIMD3<Float>, direction: SIMD3<Float>)
        -> (SIMD2<Float>, String)? {
        guard let body = bodyEntity(of: visual),
              let layout = body.components[PanelLayout.self] else { return nil }
        var nearest: Float = 5
        var slot: String?
        for entity in visual.descendantsAndSelf() {
            guard let shape = entity.components[PanelLayout.self],
                  let mesh = entity.components[ModelComponent.self]?.mesh else { continue }
            let start = entity.convert(position: origin, from: nil)
            let ray = entity.convert(position: origin + direction, from: nil) - start
            for model in mesh.contents.models {
                for part in model.parts {
                    guard let indices = part.triangleIndices?.elements else { continue }
                    let vertices = part.positions.elements
                    for i in stride(from: 0, to: indices.count, by: 3) {
                        let a = vertices[Int(indices[i])]
                        let ab = vertices[Int(indices[i + 1])] - a
                        let ac = vertices[Int(indices[i + 2])] - a
                        let p = simd_cross(ray, ac)
                        let det = simd_dot(ab, p)
                        guard abs(det) > 1e-8 else { continue }
                        let delta = start - a
                        let u = simd_dot(delta, p) / det
                        guard u >= 0, u <= 1 else { continue }
                        let q = simd_cross(delta, ab)
                        let v = simd_dot(ray, q) / det
                        guard v >= 0, u + v <= 1 else { continue }
                        let t = simd_dot(ac, q) / det
                        guard t > 0, t < nearest else { continue }
                        nearest = t
                        slot = shape.surfaces[part.materialIndex] == .glass
                            ? CarPaintSlot.windows : CarPaintSlot.slot(forPartName: entity.name)
                    }
                }
            }
        }
        guard let slot else { return nil }
        let local = body.convert(position: origin + direction * nearest, from: nil)
        return (layout.guide.stamp(at: layout.projection.uv(local)), slot)
    }
}
