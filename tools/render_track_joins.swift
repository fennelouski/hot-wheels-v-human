// Build with tools/render_track_joins.sh. Native SceneKit QA renderer using
// real USDZ assets and WideLoop triangle data, not screenshots from the app.
import AppKit
import SceneKit

typealias V = SIMD3<Float>

struct Join: Codable {
    var first: String
    var second: String
    var file: String
    var rise: Int
    var yaw: Int
    var note: String
}

@MainActor
final class Inspection {
    let folder: URL
    let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    var cache: [String: SCNNode] = [:]
    init(_ output: String) throws {
        folder = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func model(_ name: String, _ color: NSColor) throws -> SCNNode {
        if cache[name] == nil {
            if let frames = WideLoop.stations(for: name) {
                let p = WideLoop.sweep(frames)
                let vertices = p.map { SCNVector3($0.x, $0.y, $0.z) }
                var normals: [SCNVector3] = []
                for i in stride(from: 0, to: vertices.count, by: 3) {
                    let n = simd_normalize(simd_cross(p[i+1]-p[i],p[i+2]-p[i]))
                    normals += Array(repeating: SCNVector3(n.x,n.y,n.z), count: 3)
                }
                let source = SCNGeometrySource(vertices: vertices)
                let triangles = SCNGeometryElement(indices: Array(0..<Int32(vertices.count)), primitiveType: .triangles)
                let geo = SCNGeometry(sources: [source, SCNGeometrySource(normals: normals)], elements: [triangles])
                cache[name] = SCNNode(geometry: geo)
            } else {
                let url = URL(fileURLWithPath: "Hot Wheels v Human/Resources/Models3D/\(name).usdz")
                let scene = try SCNScene(url: url)
                cache[name] = scene.rootNode.clone()
            }
        }
        let node = cache[name]!.clone()
        let wrap = SCNNode()
        wrap.addChildNode(node)
        wrap.enumerateChildNodes { part,_ in
            if let geometry = part.geometry?.copy() as? SCNGeometry {
                let m = SCNMaterial()
                m.diffuse.contents = color
                m.lightingModel = .blinn
                m.specular.contents = NSColor(white:0.23,alpha:1)
                m.shininess = 0.38
                geometry.materials = [m]
                part.geometry = geometry
            }
        }
        return wrap
    }

    func render(_ pieces: [PlacedPiece], _ name: String, angle: String = "iso", detail: Bool = false, seam: Bool = false) throws {
        let scene = SCNScene()
        scene.background.contents = NSColor(srgbRed: 0.935, green: 0.956, blue: 0.968, alpha: 1)
        let stage = SCNNode()
        scene.rootNode.addChildNode(stage)
        let orange = NSColor(srgbRed: 0.98, green: 0.37, blue: 0.045, alpha: 1)
        for (i,piece) in pieces.enumerated() {
            let pieceNode = try model(piece.definition.modelName, orange)
            pieceNode.simdPosition = piece.modelPosition
            pieceNode.simdOrientation = simd_quatf(angle: piece.modelYaw,axis:[0,1,0])
                * simd_quatf(angle:piece.definition.modelPitch,axis:[1,0,0])
            pieceNode.simdScale = piece.definition.modelScale
            stage.addChildNode(pieceNode)
            if let o = piece.definition.overlayModelName {
                let overlay = try model(o, .darkGray)
                overlay.simdPosition = piece.overlayPosition
                overlay.simdOrientation = simd_quatf(angle:piece.entryYaw,axis:[0,1,0])
                stage.addChildNode(overlay)
            }
        }
        func light(_ kind: SCNLight.LightType, power: CGFloat, at position: V) {
            let node = SCNNode()
            node.light = SCNLight(); node.light!.type = kind
            node.light!.intensity = power
            node.simdPosition = position
            node.simdLook(at: .zero)
            scene.rootNode.addChildNode(node)
        }
        light(.ambient,power:430,at:[1,1,1])
        light(.directional,power:910,at:[-4,6,-3])
        light(.directional,power:380,at:[4,4,4])
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera!.usesOrthographicProjection = true
        camera.camera!.zNear = 0.01
        camera.camera!.zFar = 50
        scene.rootNode.addChildNode(camera)
        let heading = pieces[0].entryYaw
        let vector: V = switch angle {
        case "side": [-1,0,0]
        case "top": [-0.0001,1,0]
        default: [-1,0.72,-0.46]
        }
        let direction = simd_normalize(rotated(vector,by:heading))
        let right = simd_normalize(simd_cross(V(0,1,0),direction))
        let up = simd_cross(direction,right)
        var low = V(repeating: 1000), high = -low
        stage.enumerateChildNodes { node,_ in
            guard let g = node.geometry else { return }
            let (a,b) = g.boundingBox
            for x in [a.x,b.x] { for y in [a.y,b.y] { for z in [a.z,b.z] {
                let p = node.simdConvertPosition([Float(x), Float(y), Float(z)], to:nil)
                let r = V(simd_dot(p,right),simd_dot(p,up),simd_dot(p,direction))
                low = simd_min(low,r); high = simd_max(high,r)
            }}}
        }
        let center = (low + high) / 2
        var target = right*center.x + up*center.y + direction*center.z
        let extent = high-low
        var scale = max(extent.x/1.6,extent.y)*0.59
        if detail {
            // Both fixtures use two identical lengths of straight runway
            // outside their respective ports. Fix view scale and ring center.
            target = [pieces.contains { $0.definition.type == .loopLeft } ? 0.1 : -0.1,angle == "top" ? 0 : 0.52,1.6]
            scale = 1.13
        }
        if seam {
            target = pieces[1].entryPosition + [0,0.015,0]
            scale = 0.126
        }
        camera.camera!.orthographicScale = Double(scale)
        camera.simdPosition = target + direction*8
        camera.simdLook(at: target)
        renderer.scene = scene
        renderer.pointOfView = camera
        let size = (detail || seam) ? CGSize(width:1440,height:900) : CGSize(width:512,height:320)
        let image = renderer.snapshot(atTime:0,with:size,antialiasingMode:.multisampling4X)
        let bitmap = NSBitmapImageRep(data:image.tiffRepresentation!)!
        let bytes = bitmap.representation(using:.png,properties:[:])!
        try bytes.write(to:folder.appendingPathComponent(name+".png"))
    }
}

@main struct Build {
    @MainActor static func main() throws {
        let tool = try Inspection(CommandLine.arguments[1])
        for hill in [PieceType.hillUp, .hillDown] {
            let path = blueprint([.straight, hill, hill, hill, .straight])
            let parts = TrackLayoutSolver.solve(path).pieces
            for i in 0..<4 {
                for angle in ["side","iso"] {
                    try tool.render(Array(parts[i...i+1]),"\(hill.rawValue)-\(i)-\(angle)",angle:angle,seam:true)
                }
            }
        }
        if CommandLine.arguments.contains("--seams-only") { return }
        for hand in [PieceType.loopLeft, .loop] {
            let bp = blueprint([.straight,hand,.straight])
            let side = hand == .loopLeft ? "left" : "right"
            for angle in ["iso","top","side"] {
                try tool.render(TrackLayoutSolver.solve(bp).pieces,"\(side)-\(angle)",angle:angle,detail:true)
            }
        }
        try catalogue(tool)
    }

    struct Variant {
        var type: PieceType
        var role: HillRole?
        var name: String {
            let names: [PieceType:String] = [
                .startGate:"Start", .finishGate:"Finish", .curve90L:"Left 90°", .curve90R:"Right 90°",
                .curveLarge:"Wide right", .hillUp:"Up", .hillDown:"Down", .portalIn:"Portal in",
                .portalOut:"Portal out", .rampJump:"Jump", .loop:"Right loop", .loopLeft:"Left loop", .bump:"Bump", .straight:"Straight"
            ]
            return names[type]! + (role.map { " \($0)" } ?? "")
        }
        var definition: TrackPieceDefinition { PieceCatalog.definition(for:type, role:role ?? .solo) }
        var needsPrior: Bool { role == .middle || role == .exit }
        var needsNext: Bool { role == .middle || role == .entry }
    }

    static let variants = PieceType.allCases.flatMap { type -> [Variant] in
        if type == .hillUp || type == .hillDown {
            return [HillRole.solo, .entry, .middle, .exit].map { Variant(type:type, role:$0) }
        }
        return [Variant(type:type)]
    }

    // Validate every rigid copy represented by an atlas thumbnail. Fixed
    // USDZ kit pieces use their declared flat mouths; the generated pieces
    // use the actual first/last section swept into the rendered mesh.
    static func checkPorts(_ layout: TrackLayout, at i: Int) {
        let a = layout.pieces[i], b = layout.pieces[i+1]
        let exit = WideLoop.stations(for:a.definition.modelName)?.last ??
            WideLoop.Frame(a.definition.exitOffset, rotated([0,0,1], by:a.definition.headingChange), [0,1,0])
        let entry = WideLoop.stations(for:b.definition.modelName)?.first ??
            WideLoop.Frame(.zero, [0,0,1], [0,1,0])
        let lanes = layout.lanes, j = lanes.pieceStartIndices[i+1] - 1
        precondition(!lanes.teleports.contains(j))
        for n in 0..<4 {
            let yaw = Float(n) * .pi / 2
            for level in -1...1 {
                let lift = SIMD3<Float>(0, Float(level) * RaceTuning.elevationLevelHeight, 0)
                func copy(_ v: SIMD3<Float>) -> SIMD3<Float> { lift + rotated(v, by:yaw) }
                func point(_ piece: PlacedPiece, _ local: SIMD3<Float>) -> SIMD3<Float> {
                    copy(piece.entryPosition) + rotated(local, by:piece.entryYaw+yaw)
                }
                func match(_ u: SIMD3<Float>, _ v: SIMD3<Float>) {
                    precondition(simd_distance(u,v) < 0.0001, "\(a.definition.type) to \(b.definition.type): \(u) vs \(v)")
                }
                match(rotated(exit.forward, by:a.entryYaw+yaw),rotated(entry.forward, by:b.entryYaw+yaw))
                for uv in WideLoop.section { match(point(a,exit.point(uv)),point(b,entry.point(uv))) }
                match(copy(lanes.center[j]),point(b,entry.center))
                match(copy(lanes.left[j]),point(b,entry.point([b.definition.laneHalfWidth,0])))
                match(copy(lanes.right[j]),point(b,entry.point([-b.definition.laneHalfWidth,0])))
            }
        }
    }

    @MainActor static func catalogue(_ tool: Inspection) throws {
        var entries: [Join] = []
        for a in variants {
            for b in variants {
                var chain: [PieceType] = a.type == .startGate ? [] : [.startGate]
                if a.needsPrior { chain.append(a.type) }
                if a.type == .portalOut { chain.append(.portalIn) }
                let i = chain.count
                chain += [a.type,b.type]
                if b.needsNext { chain.append(b.type) }
                if b.type == .portalIn { chain.append(.portalOut) }
                var bp = blueprint(chain)
                let sameHill = a.role != nil && a.type == b.type
                let check = BlueprintValidator.validate(bp,requireEnding:false)
                let layout = TrackLayoutSolver.solve(bp)
                let pair = Array(layout.pieces[i...i+1])
                var item = Join(first:a.name, second:b.name, file:"",
                                rise:a.definition.elevationDelta+b.definition.elevationDelta,
                                yaw:Int(((a.definition.headingChange+b.definition.headingChange)/(.pi/2)).rounded())*90,
                                note:"")
                if a.needsNext != sameHill || b.needsPrior != sameHill {
                    item.note = "Hill run changes shape here"
                } else if let reason = check.reasons.first {
                    item.note = reason
                } else {
                    precondition(pair[0].definition.modelName == a.definition.modelName)
                    precondition(pair[1].definition.modelName == b.definition.modelName)
                    let seam = pair[0].entryPosition + rotated(a.definition.exitOffset, by:pair[0].entryYaw)
                    precondition(simd_distance(seam,pair[1].entryPosition) < 0.0001)
                    checkPorts(layout,at:i)
                    item.file = "join-\(entries.count+1)"
                    try autoreleasepool { try tool.render(pair,item.file) }
                    if a.type == .portalIn {
                        bp.segments[i+1].portalX = 0.6
                        bp.segments[i+1].portalZ = seam.z+0.9
                        precondition(BlueprintValidator.validate(bp,requireEnding:false).isValid)
                        let offset = Array(TrackLayoutSolver.solve(bp).pieces[i...i+1])
                        try tool.render(offset,"offset")
                        item.note = "Inline or displaced exit"
                    }
                }
                entries.append(item)
            }
        }
        let data = try JSONEncoder().encode(entries)
        try data.write(to:tool.folder.appendingPathComponent("matrix.json"))
        print("\(variants.count) physical forms, \(entries.filter { !$0.file.isEmpty }.count) ordered joins; plus one displaced portal.")
    }

    static func blueprint(_ types:[PieceType]) -> TrackBlueprint {
        TrackBlueprint(trackId: UUID(),lanes:2,segments:types.enumerated().map { SegmentSpec(index:$0.offset,type:$0.element) })
    }
}
