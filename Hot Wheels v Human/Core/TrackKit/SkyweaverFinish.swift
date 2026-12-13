import RealityKit
import UIKit

/// One snap-on kit. Choose the mould/print by geometry, never by segment
/// number: edits to the starter, including moved portals, keep working.
/// These are purely visual children added *after* collision generation.
@MainActor
enum SkyweaverFinish {
    private typealias Part = Midway.Part
    private typealias V = SIMD3<Float>

    /// One injected plastic compound for the entire running surface, including
    /// elevated decks. Stunt landmarks are separate snap-on parts.
    static func applyTrackMaterial(to root: Entity, paint: RoadStyle.Paint) {
        let color = paint.tint
        let finish = SimpleMaterial(color: color, roughness: 0.36, isMetallic: false)
        func tint(_ node: Entity) {
            if var model = node.components[ModelComponent.self] {
                model.materials = model.materials.map { _ in finish }
                node.components.set(model)
            }
            for child in node.children { tint(child) }
        }
        tint(root)
    }

    static func dress(_ model: Entity, pieceAt index: Int, in layout: TrackLayout) throws {
        let piece = layout.pieces[index]
        let type = piece.definition.type
        let previous = index > 0 ? layout.pieces[index - 1].definition.type : nil
        let upper = piece.entryLevel > 0 || piece.entryLevel + piece.definition.elevationDelta > 0
        var trim = Part()
        switch type {
        case .startGate, .finishGate:
            let finish = type == .finishGate
            addGate(to: &trim, finish: finish)
        case .straight where upper && piece.entryLevel >= 3:
            addTruss(to: &trim)
        case .portalIn, .portalOut:
            addRing(to: &trim, at: type == .portalIn ? 0.65 : 0.15)
            if type == .portalIn, index + 1 < layout.pieces.count {
                let next = layout.pieces[index + 1]
                let gap = rotated(next.entryPosition - piece.entryPosition, by: -piece.entryYaw)
                if next.definition.type == .portalOut && !next.isGhost && abs(gap.x) < 0.015
                    && gap.z > 1.1 && gap.z < 2.4 {
                    for i in 1...5 {
                        let z = 0.8 + Float(i) * (gap.z - 0.8) / 6
                        // Never lay a portal breadcrumb across another
                        // live road underneath the teleported path.
                        let p = piece.entryPosition + rotated([0, 0, z], by: piece.entryYaw)
                        let occupied = layout.pieces.contains { other in
                            guard other.index != piece.index, other.index != next.index else { return false }
                            let rect = other.worldFootprint
                            return p.x > rect.minX - 0.09 && p.x < rect.maxX + 0.09
                                && p.z > rect.minZ - 0.09 && p.z < rect.maxZ + 0.09
                        }
                        if !occupied { trim.box([0, 0.03, z], [0.16, 0.014, 0.048], .lamp) }
                    }
                }
            }
        case .rampJump:
            for x: Float in [-0.22, 0.22] {
                trim.box([x, 0.028, 0.4], [0.052, 0.07, 0.8], .ink)
                for i in 0...4 {
                    let z = 0.08 + Float(i) * 0.16
                    trim.box([x, 0.081, z], [0.053, 0.042, 0.08], .lamp)
                }
                trim.rod([x,0.045,0.53], [x,0.395,0.53], 0.021, .ink)
                trim.box([x * 1.43,0.347,0.53], [0.2,0.127,0.034], .coral)
            }
        case .straight where previous == .rampJump && piece.style.decal == .auto:
            for x: Float in [-0.134, 0.134] {
                trim.box([x,0.013,0.4], [0.034,0.004,0.76], .shell)
            }
            for (i, r) in [Float(0.108), 0.076, 0.045].enumerated() {
                let y = 0.013 + Float(i) * 0.002
                trim.rod([0,y,0.4], [0,y+0.002,0.4], r, i == 1 ? .ink : .shell, sides: 20)
            }
        default: break
        }
        guard !trim.faces.isEmpty else { return }
        let trimEntity = try MidwayFactory.assemble(trim, finish: .carnival)
        if type == .straight, piece.entryLevel >= 3, let paint = piece.style.support {
            applyTrackMaterial(to:trimEntity,paint:paint)
        }
        trimEntity.name = "skyweaver-trim"
        trimEntity.position = -piece.definition.modelOffset
        model.addChild(trimEntity)
    }

    private static func addGate(to part: inout Part, finish: Bool) {
        for side: Float in [-1, 1] {
            let x = side * 0.305
            part.box([x,0.305,0.15], [0.078,0.61,0.094], .ink)
            part.box([x,0.055,0.15], [0.134,0.12,0.155], .honey)
            part.box([x,0.324,0.15], [0.079,0.13,0.098], finish ? .coral : .turquoise)
        }
        part.box([0,0.59,0.15], [0.86,0.245,0.135], .ink)
        if finish {
            for i in 0..<8 {
                for j in 0..<2 where (i + j).isMultiple(of: 2) {
                    let x = Float(i) * 0.1 - 0.35
                    let y = Float(j) * 0.1 + 0.54
                    part.box([x,y,0.15], [0.10,0.10,0.145], .shell)
                }
            }
        } else {
            for x: Float in [-0.225, 0, 0.225] {
                part.rod([x,0.59,0.07], [x,0.59,0.23], 0.092, .turquoise, sides: 16)
                part.rod([x,0.59,0.064], [x,0.59,0.236], 0.065, .lamp, sides: 16)
            }
        }
    }

    private static func addTruss(to part: inout Part) {
        for x: Float in [-0.202, 0.202] {
            part.box([x,-0.035,0.4], [0.044,0.072,0.8], .ink)
            part.box([x,-0.239,0.4], [0.043,0.048,0.8], .ink)
            part.box([x,0.048,0.4], [0.038,0.023,0.776], .shell)
            for i in 0..<4 {
                let p = V(x, -0.052, Float(i) * 0.2)
                let q = V(x, -0.233, Float(i) * 0.2)
                let step = V(0,0,0.2)
                part.rod(i.isMultiple(of: 2) ? p : q, (i.isMultiple(of: 2) ? q : p) + step,
                         0.018, .turquoise, sides: 5)
            }
        }
    }

    private static func addRing(to part: inout Part, at z: Float) {
        for i in 0..<14 {
            let a = Float(i) * .pi / 14
            let b = Float(i + 1) * .pi / 14
            func point(_ t: Float) -> V { [0.32 * cos(t), 0.41 * sin(t), z] }
            part.rod(point(a), point(b), 0.043, i.isMultiple(of: 2) ? .pink : .lamp)
        }
    }
}
