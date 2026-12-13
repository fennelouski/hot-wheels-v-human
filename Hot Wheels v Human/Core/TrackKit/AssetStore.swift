//
//  AssetStore.swift
//  Hot Wheels v Human
//
//  Caching loader for bundled USDZ models. Loads each model once,
//  vends clones. @MainActor (not a plain actor) because RealityKit
//  Entity is MainActor-bound — same isolation guarantee.
//

import RealityKit
import UIKit

@MainActor
final class AssetStore {
    static let shared = AssetStore()

    private var prototypes: [String: Entity] = [:]

    func entity(named name: String) async throws -> Entity {
        if let cached = prototypes[name] {
            return cached.clone(recursive: true)
        }
        let loaded: Entity
        if let frames = WideLoop.stations(for: name) {
            let vertices = WideLoop.sweep(frames)
            var mesh = MeshDescriptor(name: name)
            mesh.positions = .init(vertices)
            mesh.primitives = .triangles(Array(0..<UInt32(vertices.count)))
            loaded = ModelEntity(mesh: try MeshResource.generate(from: [mesh]),
                                 materials: [SimpleMaterial(color: .systemOrange, roughness: 0.4, isMetallic: false)])
        } else {
            loaded = try await Entity(named: name)
        }
        prototypes[name] = loaded
        return loaded.clone(recursive: true)
    }
}
