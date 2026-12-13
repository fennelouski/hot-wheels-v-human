import RealityKit
import UIKit

extension RoadStyle.Paint {
    var tint: UIColor {
        UIColor(red: CGFloat(rgb >> 16)/255, green: CGFloat((rgb >> 8) & 255)/255,
                blue: CGFloat(rgb & 255)/255, alpha: 1)
    }
}

/// One open extrusion for the wide kit. Even the USDZ-backed pieces use the
/// same visible skin: no buried tabs, caps, baked ambient occlusion or split
/// smoothing groups at a port. Physics still uses the original collision.
nonisolated struct RoadSkin {
    typealias Frame = WideLoop.Frame
    typealias V = SIMD3<Float>
    let stations: [Frame]
    let distances: [Float]
    var length: Float { distances.last! }

    init?(_ def: TrackPieceDefinition) {
        if let path = WideLoop.stations(for: def.modelName) {
            stations = path
        } else {
            switch def.shape {
            case .line(let length, _):
                stations = [Frame(.zero,[0,0,1],[0,1,0]),Frame([0,0,length],[0,0,1],[0,1,0])]
            case .arc(let radius, let left):
                let sign: Float = left ? 1 : -1
                stations = (0...32).map { i in
                    let a = Float(i) * .pi / 64
                    return Frame([sign * radius * (1-cos(a)),0,radius * sin(a)],
                                 [sign * sin(a),0,cos(a)], [0,1,0])
                }
            case .crest(let length, let height):
                stations = (0...32).map { i in
                    let t = Float(i)/32, a = 2 * Float.pi * t
                    let slope = height * Float.pi / length * sin(a)
                    return Frame([0,height * 0.5 * (1-cos(a)),length * t], [0,slope,1], [0,1,-slope])
                }
            default: return nil // archived, single-file legacy loop
            }
        }
        var d: [Float] = [0]
        for (a,b) in zip(stations,stations.dropFirst()) {
            d.append(d.last! + simd_distance(a.center,b.center))
        }
        distances = d
    }

    struct Strip {
        var xyz: [V] = []
        var normals: [V] = []
        var tex: [SIMD2<Float>] = []
        var triangles: [UInt32] = []
        mutating func edge(_ a: V, _ b: V, _ n: V, _ uv: SIMD2<Float>, _ v: Float, connect: Bool) {
            let i = UInt32(xyz.count)
            xyz += [a,b]
            normals += [n,n]
            tex += [[uv.x,v],[uv.y,v]]
            if connect { triangles += [i-2,i-1,i+1,i-2,i+1,i] }
        }

        @MainActor func mesh(_ name: String) throws -> MeshResource {
            var desc = MeshDescriptor(name:name)
            desc.positions = .init(xyz)
            desc.normals = .init(normals)
            desc.textureCoordinates = .init(tex)
            desc.primitives = .triangles(triangles)
            return try MeshResource.generate(from:[desc])
        }
    }

    /// U is physical width (one texel/mm). V is cumulative surface distance;
    /// the extruded grain is invariant along V, so arbitrary lengths, inverted
    /// loops and both travelling directions meet at exactly the same phase.
    func profile(guardrail: Bool) -> Strip {
        var strip = Strip()
        let shape = WideLoop.section
        for face in shape.indices where (face != 0 && face != 4) == guardrail {
            let a = shape[face], b = shape[(face+1)%shape.count]
            let u = SIMD2<Float>(a.x,b.x) / 0.4 + 0.5
            for (i,frame) in stations.enumerated() {
                let p = frame.point(a), q = frame.point(b)
                let normal = simd_normalize(simd_cross(q - p, frame.forward))
                strip.edge(p,q,normal,u,distances[i]/0.4,connect:i > 0)
            }
        }
        return strip
    }

    /// Interpolate the precise edge on the *same* station spans as the deck.
    /// A print on a bend is a ribbon, never a floating flat plane.
    private func ink(_ strip: inout Strip, from a: Float, to b: Float,
                     _ lo: Float, _ hi: Float, _ loEnd: Float, _ hiEnd: Float, lift: Float) {
        let samples = [a] + distances.filter { $0 > a && $0 < b } + [b]
        var j = 1
        for (i,s) in samples.enumerated() {
            while j < distances.count-1 && distances[j] < s { j += 1 }
            let w = (s-distances[j-1])/(distances[j]-distances[j-1])
            let f = stations[j-1], g = stations[j]
            func pt(_ x: Float) -> V {
                let uv = SIMD2<Float>(x,0.01+lift)
                return f.point(uv)*(1-w) + g.point(uv)*w
            }
            let t = (s-a)/(b-a)
            let n = simd_normalize(f.up*(1-w) + g.up*w)
            strip.edge(pt(hi*(1-t) + hiEnd*t), pt(lo*(1-t) + loEnd*t), n, [0,1], s, connect:i>0)
        }
    }

    func lines(_ kind: RoadStyle.Lines) -> Strip {
        var s = Strip()
        let xs: [Float]
        switch kind {
        case .off: return s
        case .center: xs = [0]
        case .edges: xs = [-0.15,0.15]
        case .twin: xs = [-0.014,0.014]
        }
        for x in xs {
            ink(&s,from:0,to:length,x-0.005,x+0.005,x-0.005,x+0.005,lift:0.0007)
        }
        return s
    }

    func decal(_ kind: RoadStyle.Decal) -> Strip {
        var s = Strip()
        guard kind != .off && kind != .auto else { return s }
        let count = max(1,Int((length/0.85).rounded()))
        for i in 0..<count {
            let center = (Float(i)+0.5)*length/Float(count)
            func mark(_ a: Float, _ b: Float, _ x: Float, _ y: Float, _ u: Float, _ v: Float) {
                ink(&s, from:center+a,to:center+b,x,y,u,v,lift:0.0014)
            }
            switch kind {
            case .arrows:
                for k: Float in [-0.085,0.025] {
                    mark(k,k+0.06,-0.111,-0.085,-0.026,0)
                    mark(k,k+0.06,0.085,0.111,0,0.026)
                    mark(k+0.06,k+0.078,-0.026,0.026,0,0)
                }
            case .checks:
                for j in 0..<6 {
                    let x = Float(j-3)*0.04, z: Float = j.isMultiple(of:2) ? -0.04 : 0
                    mark(z,z+0.04,x,x+0.04,x,x+0.04)
                }
            case .bolt:
                mark(-0.13,0.017,-0.085,-0.085,-0.016,0.073)
                mark(0.017,0.13,-0.058,0.016,0.08,0.08)
            default: break
            }
        }
        return s
    }
}

@MainActor
enum RoadRenderer {
    // Only geometry enters the cache. A new paint scheme never multiplies
    // the number of meshes or touches the materials on another car's road.
    private static var meshes: [String: MeshResource] = [:]
    private static var grain: TextureResource?
    static func finish(_ paint: RoadStyle.Paint) async throws -> SimpleMaterial {
        if grain == nil {
            let row = (0..<400).flatMap { i -> [UInt8] in
                let x = abs(i-200)
                let hair = (x * 37 + x * x * 13) % 7
                let shade = UInt8((x == 169 || x == 166 || x == 181 ? 214 : 249) + hair)
                return [shade,shade,shade,255]
            }
            let provider = CGDataProvider(data:Data(Array(repeating:row,count:4).flatMap{$0}) as CFData)!
            let img = CGImage(width:400,height:4,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:1600,
                              space: CGColorSpace(name:CGColorSpace.sRGB)!,
                              bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.last.rawValue),
                              provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)!
            grain = try await TextureResource(image:img, options:.init(semantic:.color))
        }
        var mat = SimpleMaterial(color:paint.tint,roughness:0.36,isMetallic:false)
        mat.color = .init(tint:paint.tint,texture:grain.map { .init($0) })
        return mat
    }

    static func add(to model: Entity, piece: PlacedPiece) async throws {
        let def = piece.definition, style = piece.style
        guard let skin = RoadSkin(def) else {
            SkyweaverFinish.applyTrackMaterial(to:model, paint:style.road)
            return
        }
        let holder = Entity()
        holder.name = "mould"
        holder.orientation = simd_quatf(angle:-def.modelYaw,axis:[0,1,0])
        holder.position = rotated(-def.modelOffset,by:-def.modelYaw)
        let key = def.modelName+"."+def.type.rawValue
        func layer(_ name: String, _ material: any Material, _ strip: @autoclosure () -> RoadSkin.Strip) throws {
            let id = key + "." + name
            if meshes[id] == nil { meshes[id] = try strip().mesh(id) }
            let part = ModelEntity(mesh:meshes[id]!, materials:[material])
            part.name = name
            holder.addChild(part)
        }
        try layer("road",try await finish(style.road),skin.profile(guardrail:false))
        try layer("guard",try await finish(style.guardrail),skin.profile(guardrail:true))
        let ink = UnlitMaterial(color:style.road.contrast.tint)
        if style.lines != .off { try layer("lines."+style.lines.rawValue,ink,skin.lines(style.lines)) }
        if style.decal != .off && style.decal != .auto {
            try layer("decal."+style.decal.rawValue,ink,skin.decal(style.decal))
        }
        model.addChild(holder)
    }
}
