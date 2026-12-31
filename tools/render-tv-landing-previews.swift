// Render compact native previews from Pocket Stunt Lab's bundled USDZs.
// Run at repo root: swift tools/render-tv-landing-previews.swift
// No external art, dependencies, or gameplay state required.
import AppKit
import SceneKit
import simd

let source = URL(fileURLWithPath: "Hot Wheels v Human/Resources/Models3D")
let destination = URL(fileURLWithPath: "Hot Wheels v Human/Resources/Thumbs")
let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
let cars = ["vehicle-speedster", "vehicle-racer", "vehicle-monster-truck", "vehicle-drag-racer", "vehicle-vintage-racer", "vehicle-suv"]
let drivers = ["character-male-a-idle", "character-female-d-idle", "character-male-d-idle", "character-female-b-idle", "character-male-e-idle", "character-female-f-idle"]
let hues = [
    NSColor(red: 0.16, green: 0.75, blue: 0.95, alpha: 1),
    NSColor(red: 0.97, green: 0.36, blue: 0.15, alpha: 1),
    NSColor(red: 0.67, green: 0.34, blue: 0.93, alpha: 1)
]
let width: CGFloat = 900, height: CGFloat = 360

func bounds(_ node: SCNNode) -> (SIMD3<Float>, SIMD3<Float>) {
    let box = node.boundingBox
    return (SIMD3(Float(box.min.x), Float(box.min.y), Float(box.min.z)),
            SIMD3(Float(box.max.x), Float(box.max.y), Float(box.max.z)))
}

func model(_ name: String, size: Float, x: Float, z: Float, angle: Float = 0) throws -> SCNNode {
    let raw = try SCNScene(url: source.appendingPathComponent(name + ".usdz"), options: nil)
    let node = SCNNode()
    for child in raw.rootNode.childNodes { node.addChildNode(child.clone()) }
    let (lo, hi) = bounds(node)
    let ext = hi - lo
    let scale = size / max(ext.x, ext.y, ext.z, 0.001)
    node.simdScale = .init(repeating: scale)
    node.simdPosition = -(lo + hi) * scale / 2
    node.simdPosition.y = -lo.y * scale
    let holder = SCNNode()
    holder.addChildNode(node)
    holder.simdPosition = [x, 0, z]
    holder.simdEulerAngles.y = angle
    return holder
}

func material(_ color: NSColor) -> SCNMaterial {
    let m = SCNMaterial(); m.diffuse.contents = color; m.lightingModel = .physicallyBased
    m.roughness.contents = 0.48; return m
}

func box(_ size: [CGFloat], color: NSColor, position: SIMD3<Float>, radius: CGFloat = 0.035) -> SCNNode {
    let g = SCNBox(width: size[0], height: size[1], length: size[2], chamferRadius: radius)
    g.materials = [material(color)]
    let n = SCNNode(geometry: g); n.simdPosition = position; return n
}

func render(_ key: String, _ variant: Int) throws {
    let scene = SCNScene()
    let tone = key == "car" || key == "track" || key == "twoPlayer" ? NSColor(srgbRed: 0.22, green: 0.12, blue: 0.085, alpha: 1) :
        key == "garage" || key == "racers" ? NSColor(srgbRed: 0.08, green: 0.15, blue: 0.27, alpha: 1) :
        NSColor(srgbRed: 0.035, green: 0.18, blue: 0.20, alpha: 1)
    scene.background.contents = tone
    let stage = SCNNode(); scene.rootNode.addChildNode(stage)
    let dark = NSColor(srgbRed: 0.17, green: 0.20, blue: 0.24, alpha: 1)
    stage.addChildNode(box([5.7, 0.14, 3.4], color: dark, position: [0, -0.10, 0], radius: 0.12))
    let a = cars[variant*2], b = cars[variant*2+1]
    func add(_ name: String, _ size: Float, _ x: Float, _ z: Float, _ angle: Float = 0, y: Float = 0) throws {
        let node = try model(name, size: size, x: x, z: z, angle: angle)
        node.simdPosition.y = y
        stage.addChildNode(node)
    }
    switch key {
    case "quickPlay":
        try add(a, 2.1, -0.45, 0.1, 0.35)
        try add("gate-finish", 1.8, 0.8, -0.85)
        try add("item-cone", 0.45, 1.45, 0.85)
    case "raceDay":
        try add("track-wide-straight", 3.5, 0, 0, .pi/2)
        try add(a, 0.98, -0.65, 0.15, .pi/2, y: 0.27)
        try add(b, 0.98, 0.68, -0.15, .pi/2, y: 0.27)
        try add("gate", 1.35, 1.4, -0.3, .pi/2, y: 0.20)
    case "iPad":
        // Solid tablet & phone props show two nearby controllers, with an
        // actual race preview rendered from these same bundled assets on
        // their glass screens (not an invented screenshot of the UI).
        try add(a, 1.28, -1.2, 0.82, .pi/3)
        try add(b, 1.2, 0.9, 0.82, -.pi/3)
        for (x, scale) in [(Float(-0.65), CGFloat(1)), (Float(1.15), CGFloat(0.62))] {
            let device = SCNNode()
            let body = box([1.88 * scale, 1.15 * scale, 0.10], color: .darkGray, position: [0,0,0], radius: 0.09)
            device.addChildNode(body)
            let screen = SCNPlane(width: 1.72 * scale, height: 0.99 * scale)
            let m = SCNMaterial()
            m.diffuse.contents = NSImage(contentsOf: destination.appendingPathComponent("tv-preview-raceDay-\(variant).png"))
            m.lightingModel = .constant; screen.materials = [m]
            let glass = SCNNode(geometry: screen); glass.position.z = 0.052
            device.addChildNode(glass)
            device.simdPosition = [x, Float(scale)*0.58, -0.75]
            stage.addChildNode(device)
        }
    case "robot":
        try add(a, 1.6, -0.7, 0.4, .pi/5)
        try add(b, 1.5, 1.0, -0.45, -.pi/6)
        // A real trackside checkered flag makes the head-to-head race clear.
        try add("race-flag-checkers", 1.35, 0.1, -1.15)
    case "car":
        try add(a, 2.2, 0, 0, .pi/6)
        for i in 0..<3 {
            stage.addChildNode(box([0.48, 0.07, 0.48], color: hues[(i+variant)%3],
                                   position: [Float(i-1)*0.63, 0.03, 1.05]))
        }
    case "track":
        let tracks = ["track-narrow-looping", "track-wide-straight-hill-complete", "track-wide-corner-large"]
        try add(tracks[variant], 2.6, 0, 0, .pi/5)
        try add("track-wide-straight", 1.4, -1.4, 0.3, .pi/2)
        try add("item-cone", 0.45, 1.55, 0.65)
    case "twoPlayer":
        try add(drivers[variant*2], 1.15, -1.48, -0.6)
        try add(drivers[variant*2+1], 1.15, 1.48, -0.6)
        try add(a, 1.5, -0.85, 0.58, .pi/4)
        try add(b, 1.5, 0.88, 0.58, -.pi/4)
    case "garage":
        try add(cars[(variant*2+2)%6], 1.48, -1.6, 0.05, .pi/5)
        try add(a, 1.62, 0, 0.1, .pi/5)
        try add(b, 1.48, 1.6, 0.05, .pi/5)
    default:
        try add(drivers[variant*2], 1.65, -0.85, 0, .pi/12)
        try add(drivers[variant*2+1], 1.65, 0.85, 0, -.pi/12)
    }
    func light(_ type: SCNLight.LightType, intensity: CGFloat, from: SIMD3<Float>) {
        let n = SCNNode(); n.light = SCNLight(); n.light?.type = type
        n.light?.intensity = intensity; if type == .directional && intensity > 800 { n.light?.castsShadow = true; n.light?.shadowRadius = 5; n.light?.shadowColor = NSColor(white: 0, alpha: 0.35) }; n.simdPosition = from; n.simdLook(at: .zero)
        scene.rootNode.addChildNode(n)
    }
    light(.ambient, intensity: 600, from: [0, 3, 0])
    light(.directional, intensity: 1000, from: [-3, 5, 5])
    light(.directional, intensity: 450, from: [4, 3, -3])
    let cam = SCNNode(); cam.camera = SCNCamera()
    cam.camera?.usesOrthographicProjection = true
    cam.camera?.orthographicScale = key == "track" && variant == 0 ? 2.0 : 1.50
    cam.camera?.zNear = 0.01; cam.camera?.zFar = 50
    cam.simdPosition = [Float(variant-1)*0.52+0.8, 2.9, 7]
    cam.simdLook(at: [0, key == "track" && variant == 0 ? 1.06 : 0.53, 0]); scene.rootNode.addChildNode(cam)
    renderer.scene = scene; renderer.pointOfView = cam
    let img = renderer.snapshot(atTime: 0, with: CGSize(width: width, height: height), antialiasingMode: .multisampling4X)
    guard let data = img.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
          let png = bitmap.representation(using: .png, properties: [:]) else { return }
    try png.write(to: destination.appendingPathComponent("tv-preview-\(key)-\(variant).png"))
    print("Rendered \(key)-\(variant)")
}
for key in ["quickPlay", "raceDay", "iPad", "robot", "car", "track", "twoPlayer", "garage", "racers"] {
    for variant in 0..<3 { try render(key, variant) }
}
