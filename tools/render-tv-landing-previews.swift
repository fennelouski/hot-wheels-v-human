// Render the TV menu's cinematic scenes from Pocket Stunt Lab's original
// bundled USDZ game models. Run at the repository root on macOS:
//   swift tools/render-tv-landing-previews.swift
// Optional: --variant 0 or --key quickPlay for a quick design iteration.
// No external assets, gameplay state, or network access is used.
import AppKit
import SceneKit
import simd

let source = URL(fileURLWithPath: "Hot Wheels v Human/Resources/Models3D")
let destination = URL(fileURLWithPath: "Hot Wheels v Human/Resources/Thumbs")
let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
let cars = ["vehicle-speedster", "vehicle-racer", "vehicle-monster-truck",
            "vehicle-drag-racer", "vehicle-vintage-racer", "vehicle-suv"]
let drivers = ["character-male-a-idle", "character-female-d-idle", "character-male-d-idle",
               "character-female-b-idle", "character-male-e-idle", "character-female-f-idle"]
let width: CGFloat = 1200, height: CGFloat = 480
let keys = ["quickPlay", "raceDay", "iPad", "robot", "car", "track", "twoPlayer", "garage", "racers"]
let origin = SIMD3<Float>.zero

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
}

func bounds(_ node: SCNNode) -> (SIMD3<Float>, SIMD3<Float>) {
    let box = node.boundingBox
    return (SIMD3(Float(box.min.x), Float(box.min.y), Float(box.min.z)),
            SIMD3(Float(box.max.x), Float(box.max.y), Float(box.max.z)))
}

var modelCache: [String: SCNNode] = [:]
func model(_ name: String, size: Float, x: Float, z: Float, angle: Float = 0) throws -> SCNNode {
    if modelCache[name] == nil {
        let raw = try SCNScene(url: source.appendingPathComponent(name + ".usdz"), options: nil)
        let root = SCNNode()
        for child in raw.rootNode.childNodes { root.addChildNode(child.clone()) }
        modelCache[name] = root
    }
    let node = modelCache[name]!.clone()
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
    holder.name = name
    return holder
}

func material(_ shade: NSColor, glow: CGFloat = 0, metallic: CGFloat = 0) -> SCNMaterial {
    let m = SCNMaterial()
    m.diffuse.contents = shade
    m.lightingModel = .physicallyBased
    m.roughness.contents = 0.53
    m.metalness.contents = metallic
    if glow > 0 { m.emission.contents = shade; m.emission.intensity = glow }
    return m
}

func box(_ size: [CGFloat], shade: NSColor, position: SIMD3<Float>,
         radius: CGFloat = 0.025, glow: CGFloat = 0, metallic: CGFloat = 0) -> SCNNode {
    let chamfer = min(radius, min(size[0], min(size[1], size[2])) * 0.45)
    let g = SCNBox(width: size[0], height: size[1], length: size[2], chamferRadius: chamfer)
    g.materials = [material(shade, glow: glow, metallic: metallic)]
    let n = SCNNode(geometry: g); n.simdPosition = position; return n
}

func cylinder(radius: CGFloat, height: CGFloat, shade: NSColor, position: SIMD3<Float>) -> SCNNode {
    let g = SCNCylinder(radius: radius, height: height)
    g.radialSegmentCount = 24
    g.materials = [material(shade)]
    let n = SCNNode(geometry: g); n.simdPosition = position; return n
}

func linearSky(top: NSColor, horizon: NSColor) -> NSImage {
    let img = NSImage(size: NSSize(width: 800, height: 480))
    img.lockFocus()
    NSGradient(starting: horizon, ending: top)?.draw(in: NSRect(x: 0, y: 0, width: 800, height: 480), angle: 90)
    img.unlockFocus()
    return img
}

func contactShadowTexture() -> NSImage {
    let image = NSImage(size:NSSize(width:256,height:256))
    image.lockFocus()
    let center=NSPoint(x:128,y:128)
    NSGradient(starting:NSColor(white:0,alpha:0.60),ending:NSColor(white:0,alpha:0))?
        .draw(fromCenter:center,radius:18,toCenter:center,radius:128,options:[])
    image.unlockFocus()
    return image
}

let shadowTexture=contactShadowTexture()

func letterbox(_ image: NSImage?, width: CGFloat, height: CGFloat) -> NSImage {
    let out = NSImage(size: NSSize(width: width, height: height))
    out.lockFocus()
    color(0.035, 0.05, 0.08).setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
    if let image {
        let scale = min(width / image.size.width, height / image.size.height)
        let w = image.size.width * scale, h = image.size.height * scale
        image.draw(in: NSRect(x: (width - w) / 2, y: (height - h) / 2, width: w, height: h))
    }
    out.unlockFocus()
    return out
}

/// Each outdoor scene uses a real floor extending beyond perspective's
/// entire visible frustum, not an isolated pedestal suspended in a void.
final class SceneArt {
    let scene = SCNScene()
    let set = SCNNode()
    let variant: Int
    var cameraPosition: SIMD3<Float> = [0.75, 1.78, 5.55]
    var cameraTarget: SIMD3<Float> = [0, 0.72, -0.28]
    var fov: CGFloat = 30
    init(_ variant: Int) {
        self.variant = variant
        scene.rootNode.addChildNode(set)
    }

    func shape(_ size: [CGFloat], _ shade: NSColor, _ p: SIMD3<Float>,
               radius: CGFloat = 0.025, glow: CGFloat = 0, metal: CGFloat = 0) {
        set.addChildNode(box(size, shade: shade, position: p, radius: radius, glow: glow, metallic: metal))
    }

    @discardableResult
    func add(_ name: String, _ size: Float, _ x: Float, _ z: Float, _ angle: Float = 0,
             y: Float = 0, stretchX: Float = 1) throws -> SCNNode {
        let n = try model(name, size: size, x: x, z: z, angle: angle)
        n.simdPosition.y = y
        n.simdScale.x = stretchX
        set.addChildNode(n)
        if name.hasPrefix("vehicle-") || name.hasPrefix("character-") {
            // Directional lighting supplies form and environmental light;
            // a translucent contact patch anchors the feet/wheels even when
            // stage lighting is soft and SceneKit snapshot shadows diffuse.
            let isVehicle=name.hasPrefix("vehicle-")
            let plane=SCNPlane(width:CGFloat(size)*(isVehicle ? 0.88 : 0.66),
                               height:CGFloat(size)*(isVehicle ? 1.12 : 0.64))
            let m=SCNMaterial(); m.diffuse.contents=shadowTexture
            m.lightingModel = .constant; m.isDoubleSided=true
            m.writesToDepthBuffer=false; m.blendMode = .alpha
            plane.materials=[m]
            let patch=SCNNode(geometry:plane)
            patch.simdEulerAngles.x = -.pi/2
            let shadow=SCNNode()
            shadow.simdPosition=[x,y+0.006,z];shadow.simdEulerAngles.y=angle
            shadow.addChildNode(patch);set.addChildNode(shadow)
        }
        return n
    }

    /// USDZ orientation sheet confirms every vehicle's radiator/front bumper
    /// points towards -Z at yaw zero. The camera sits at +Z. Add a half turn
    /// first, then only a modest quarter-view tilt, never a rear-facing car.
    func car(_ name: String, _ size: Float, _ x: Float, _ z: Float,
             turn: Float = 0, y: Float = 0) throws {
        precondition(abs(turn) < .pi / 3)
        try add(name, size, x, z, .pi + turn, y: y)
    }

    func outdoors(top: NSColor, horizon: NSColor, ground: NSColor, fog: NSColor) {
        scene.background.contents = linearSky(top: top, horizon: horizon)
        scene.fogColor = fog
        scene.fogStartDistance = 13
        scene.fogEndDistance = 48
        scene.fogDensityExponent = 1
        shape([80, 0.16, 80], ground, [0, -0.09, 0], radius: 0)
    }

    func raceTrack(widthScale: Float = 2.35) throws {
        // The straight sections are the authentic track mesh (including its
        // rounded orange side rails); only width is increased to support a
        // two-car camera composition. The straight modular pieces extend
        // visibly towards the horizon and foreground.
        for z: Float in [-8, -4, 0, 4] {
            try add("track-wide-straight", 4, 0, z, y: 0, stretchX: widthScale)
        }
        for z: Float in stride(from: -7.0, through: 5.0, by: 1.15) {
            shape([0.09, 0.013, 0.60], color(1,0.88,0.44), [0,0.108,z], radius: 0.006)
        }
        // Original track edge cones on solid shoulders, no isolated props.
        for x: Float in [-2.45, 2.45] {
            try add("item-cone", 0.43, x, 1.9)
            try add("item-cone", 0.40, x, -2.5)
        }
    }

    func canyon() throws {
        let sky = [color(0.12,0.36,0.65), color(0.28,0.48,0.70), color(0.45,0.30,0.57)][variant]
        let sunset = [color(1,0.62,0.29), color(1,0.79,0.39), color(0.98,0.51,0.27)][variant]
        outdoors(top: sky, horizon: sunset, ground: color(0.64,0.38,0.23), fog: color(0.86,0.55,0.34))
        try add("canyon-cliff-large", 3.5, -5.2, -7.2, 0.42)
        try add("canyon-mesa", 3.1, 5.5, -7.8, -0.24)
        try add("canyon-mesa", 4.2, -3.4, -15, 0.13)
        try add("canyon-cliff", 3.0, 4.0, -12.0, 0.1)
        try add("canyon-cliff", 3.8, 8.5, -12, -0.4)
        try add("canyon-cactus-tall", 2.4, -3.2, -0.9)
        try add("canyon-cactus-short", 1.25, 3.3, 0.1)
        try add("canyon-rock-a", 1.3, -3.7, 2.6)
        try add("canyon-rock-c", 1.45, 3.8, -2.2)
        for i in 0..<11 {
            let x: Float = (i % 2 == 0 ? -1 : 1) * (3.0 + Float(i % 4) * 0.57)
            let z: Float = 2.7 - Float(i) * 1.03
            try add(["canyon-rock-a","canyon-rock-b","canyon-rock-c"][i%3], 0.35 + Float(i%3)*0.24, x, z, Float(i)*0.41)
        }
        let sun = SCNNode(geometry: SCNSphere(radius: 1.35))
        sun.geometry?.materials = [material(color(1,0.76,0.25), glow: 1.0)]
        sun.simdPosition = [8.0, 4.8, -27]
        set.addChildNode(sun)
    }

    func woodland(snow: Bool) throws {
        outdoors(top:snow ? color(0.27,0.49,0.72) : color(0.14,0.49,0.67),
                 horizon:snow ? color(0.82,0.91,1) : color(0.77,0.90,0.56),
                 ground:snow ? color(0.75,0.86,0.96) : color(0.22,0.46,0.18),
                 fog:snow ? color(0.76,0.85,0.96) : color(0.51,0.69,0.44))
        let trees = snow ? ["winter-tree-a","winter-tree-b","winter-tree-c"] :
                           ["park-tree-oak","park-tree-detailed","park-tree-default"]
        for i in 0..<12 {
            let side:Float=i % 2 == 0 ? -1 : 1
            let x:Float=side*(3.35+Float(i%3)*1.45)
            let z:Float=0.25-Float(i/2)*2.5
            try add(trees[i%3],3.1+Float(i%3)*0.68,x,z,Float(i)*0.24)
        }
        let accents=snow ? ["winter-snow-pile","winter-lantern","winter-snowman-hat"] :
                           ["park-flower-yellow","park-flower-red","park-stump"]
        for i in 0..<8 {
            let x:Float=(i%2 == 0 ? -1 : 1)*(2.9+Float(i%3)*0.56)
            let z:Float=2.0-Float(i/2)*1.9
            try add(accents[i%3],i%3 == 2 ? 1.15 : 0.58,x,z,Float(i)*0.13)
        }
        if snow {
            try add("winter-snowman",1.65,-3.2,-2.0,0.4)
            try add("winter-sled",1.6,3.65,-1.2,0.4)
        } else {
            try add("camp-tent-open",2.0,3.7,-2.75,0.4)
            try add("camp-fire-stones",0.90,-3.45,-1.6)
        }
    }

    func stadium() throws {
        let sky = [color(0.16,0.48,0.75), color(0.28,0.55,0.83), color(0.26,0.40,0.67)][variant]
        outdoors(top: sky, horizon: color(0.77,0.88,0.97), ground: color(0.20,0.43,0.24), fog: color(0.67,0.80,0.85))
        shape([25,0.05,18], color(0.20,0.24,0.29), [0,-0.016,-3], radius: 0)
        for x: Float in [-5.3,5.3] {
            try add("race-grandstand-covered", 4.6, x, -3.9, x < 0 ? 0.70 : -0.70)
            try add("race-lightpost", 4.8, x, -6)
            try add("race-banner-tower-green", 2.3, x * 0.76, -2.2)
        }
        try add("race-pits-office", 4.8, 0.2, -9, .pi)
        for x: Float in [-6,-4.3,4.3,6] {
            try add("park-tree-oak", 3.2, x, -9.0)
        }
        for x: Float in [-3.15,3.15] {
            for z: Float in [2.5,1.0,-0.5,-2.0,-3.5] {
                shape([0.42,0.02,0.7],color(0.88,0.13,0.22),[x,0.04,z],radius:0.03)
                shape([0.42,0.02,0.42],color(0.90,0.94,0.93),[x,0.04,z-0.56],radius:0.02)
            }
        }
        try add("race-pylon", 3.2, -2.9, -5.0)
        for x: Float in [-3.4,3.4] {
            shape([0.20,0.10,8], color(0.92,0.92,0.86), [x,0.045,-1], radius: 0)
        }
    }

    func city() throws {
        outdoors(top: color(0.11,0.38,0.60), horizon: color(0.75,0.86,0.91),
                 ground: color(0.20,0.26,0.32), fog: color(0.52,0.69,0.78))
        let buildings = ["city-skyscraper-a", "city-skyscraper-c", "city-skyscraper-d", "city-skyscraper-b", "city-skyscraper-e"]
        for (i,name) in buildings.enumerated() {
            try add(name, 4.2 + Float((i+variant)%3) * 1.3, Float(i-2)*3.5, -8.0 - Float(i%2)*2.1, .pi)
        }
        try add("city-shop-a", 3.3, -4, -2.8, .pi)
        try add("city-shop-c", 3.0, 4.4, -3.1, .pi)
        try add("city-tree-large", 3.1, -3.4, -1.2)
        try add("city-tree-small", 2.3, 3.8, -1.0)
        try add("city-streetlight", 3.0, 3.4, -0.1)
        try add("city-streetlight", 3.0, -3.4, -4.1)
        try add("city-planter", 1.15, -3.4, 1.6)
        try add("city-planter", 1.15, 3.4, -2.6)
        for x: Float in [-3,3] {
            shape([1.1,0.10,16], color(0.48,0.52,0.55), [x,0.03,-4], radius: 0.03)
            shape([0.06,0.018,6], color(1,0.82,0.27), [x*0.73,0.01,0.3], radius: 0)
        }
    }

    func future() throws {
        outdoors(top: color(0.035,0.065,0.18), horizon: color(0.26,0.19,0.48),
                 ground: color(0.20,0.19,0.32), fog: color(0.17,0.15,0.31))
        let crystals = ["space-crystals-a","space-crystals-b","space-crater-large"]
        try add(crystals[variant], 3.0, -3.6, -1.4, 0.3)
        try add("space-crystals-b", 2.1, 3.4, -0.4)
        try add("space-dish", 5.3, -4.9, -7, 0.4)
        try add("race-future", 5.5, 3.2, -7, -.pi/5)
        try add("space-crater-large", 3, 6.8, -4)
        try add("space-crystals-a", 2.5, -5.0, -5.2)
        try add("space-crystals-b", 3.4, 4.8, -7.6)
        try add("space-meteor-detailed", 3.4, 7.6, -13.0)
        try add("space-crater-large", 4.0, -8.7, -15.0)
        try add("space-meteor-detailed", 1.65, -5, -3)
        for x: Float in [-2.9,2.9] {
            for z: Float in [-5,-2,1,4] {
                shape([0.12,0.075,1.1], color(0.18,0.90,0.98), [x,0.03,z], glow: 0.75)
            }
        }
        let moon = SCNNode(geometry: SCNSphere(radius: 3))
        moon.geometry?.materials = [material(color(0.58,0.67,0.95), glow: 0.24)]
        moon.simdPosition = [-5, 10, -29]; set.addChildNode(moon)
        // Real 3D distant star points, varied by variant but deterministic.
        for i in 0..<24 {
            let star = SCNNode(geometry: SCNSphere(radius: 0.036 + CGFloat(i % 3) * 0.009))
            star.geometry?.materials = [material(color(0.70,0.88,1), glow: 1.4)]
            let x = Float((i * 17 + variant * 5) % 69 - 34) * 0.8
            let y = Float((i * 11) % 17 + 3) * 0.85
            star.simdPosition = SIMD3<Float>(x, y, -38)
            set.addChildNode(star)
        }
    }

    func constructionYard() throws {
        outdoors(top: color(0.22,0.53,0.78), horizon: color(0.91,0.94,0.99),
                 ground: color(0.41,0.44,0.46), fog: color(0.78,0.84,0.89))
        try add("city-shop-d", 4.0, -5.6, -7, .pi)
        try add("city-shop-b", 4.6, 4.5, -8, .pi)
        try add("city-skyscraper-d", 7.0, 0, -14, .pi)
        for x: Float in [-3.8,3.8] {
            try add("build-fence", 2.7, x, -2, x < 0 ? .pi/8 : -.pi/8)
            try add("build-barrier", 1.45, x, 0.3)
            try add("build-lightpost", 2.4, x, -3.4)
        }
        try add("build-dumpster", 1.8, -3.2, -3)
        try add("city-shop-e",4.4,-2.5,-9.2,.pi)
        try add("city-shop-f",4.7,2.6,-9.6,.pi)
        for i in 0..<4 {
            try add("build-barrier",1.1,Float(i-2)*0.96,-4.2,.pi/2)
        }
        try add("item-box", 0.9, 3.0, -2.1)
        shape([8.0,0.025,9.0], color(0.34,0.38,0.41), [0,0.006,-0.5], radius: 0)
        for x: Float in [-3.0,3.0] {
            shape([0.10,0.025,8], color(0.99,0.77,0.20), [x,0.02,-0.7], radius: 0)
        }
        try add("build-cone",0.65, -2.6,1.5)
        try add("build-cone",0.65, 2.6,1.5)
    }

    /// Full architectural interiors: oversize floor, real wall plane and
    /// pilasters; windows, ceiling luminaires, shelves and benches make the
    /// foreground models belong to a space rather than a floating platform.
    func indoor(wall: NSColor, floor: NSColor, accent: NSColor, workshop: Bool) {
        scene.background.contents = color(0.10,0.12,0.16)
        shape([80,0.16,80], floor, [0,-0.10,0], radius:0)
        shape([26,7.0,0.23], wall, [0,3.4,-4.8], radius: 0)
        shape([26,0.18,0.14], accent, [0,0.16,-4.60], radius: 0.04)
        shape([26,0.20,0.13], accent, [0,3.20,-4.58], radius: 0.03)
        // A receding ceiling truss and broad window/panel banks establish scale.
        shape([26,0.16,0.28],color(0.10,0.14,0.20),[0,3.55,-4.28],radius:0)
        for x: Float in [-6,-2,2,6] {
            shape([0.12,0.18,5.5],color(0.21,0.24,0.28),[x,3.45,-1.7],radius:0)
        }
        for x: Float in [-7,-3.55,0,3.55,7] {
            shape([0.15,4.5,0.26], color(0.16,0.20,0.24), [x,2.25,-4.52], radius: 0.025)
        }
        for x: Float in [-5.3,-1.75,1.75,5.3] {
            let panel = workshop ? color(0.18,0.22,0.27) : color(0.13,0.20,0.31)
            shape([3.04,1.8,0.08], panel, [x,2.2,-4.48], radius: 0.06)
            shape([2.60,0.08,0.08], accent, [x,3.01,-4.37], radius: 0.03, glow: workshop ? 0.16 : 0.9)
            shape([0.10,1.5,0.09], accent, [x-1.30,2.2,-4.40], glow: 0.18)
            shape([0.10,1.5,0.09], accent, [x+1.30,2.2,-4.40], glow: 0.18)
            if workshop {
                // Workshop pegboards, shelves and color-coded storage bins.
                for row in 0..<4 {
                    for col in 0..<8 {
                        shape([0.055,0.055,0.025],color(0.47,0.51,0.55),
                              [x-1.02+Float(col)*0.29,1.59+Float(row)*0.37,-4.415],radius:0.014)
                    }
                }
                shape([2.42,0.10,0.45],color(0.45,0.30,0.19),[x,1.32,-4.21])
                for i in 0..<3 {
                    shape([0.45,0.34,0.35],[color(0.16,0.45,0.63),color(0.72,0.28,0.11),color(0.78,0.65,0.20)][i],
                          [x+Float(i-1)*0.57,1.54,-4.14],radius:0.04)
                }
            } else {
                // Lit architectural window panes, not a blank door-sized void.
                for i in 0..<3 {
                    let glass=[color(0.13,0.32,0.48),color(0.20,0.43,0.58),color(0.12,0.26,0.41)][i]
                    shape([0.70,1.22,0.045],glass,[x+Float(i-1)*0.78,2.20,-4.39],glow:0.13)
                }
            }
        }
        let tileColor = workshop ? color(0.32,0.34,0.36) : color(0.22,0.29,0.37)
        for x in -7...7 {
            shape([0.018,0.012,15],tileColor,[Float(x)*0.85,-0.012,-2],radius:0)
        }
        for z in -8...4 {
            shape([15,0.012,0.018],tileColor,[0,-0.012,Float(z)*0.85],radius:0)
        }
        // Ceiling fixtures sit outside the crop but light the interior.
        for x: Float in [-3,0,3] {
            shape([2.05,0.08,0.28],color(0.90,0.97,1),[x,3.8,-1.8],glow:0.9)
        }
    }

    func workbench(x: Float, z: Float, width: CGFloat, accent: NSColor) {
        shape([width,0.17,1.1],color(0.51,0.30,0.17),[x,0.65,z],radius:0.055)
        for dx: Float in [-Float(width)*0.40,Float(width)*0.40] {
            shape([0.12,0.62,0.14],color(0.18,0.21,0.23),[x+dx,0.31,z-0.34])
            shape([0.12,0.62,0.14],color(0.18,0.21,0.23),[x+dx,0.31,z+0.34])
        }
        shape([width*0.9,0.07,0.05],accent,[x,0.61,z+0.54])
    }

    func paintWorkshop() throws {
        let accent = [color(0.98,0.56,0.20),color(0.98,0.39,0.16),color(0.86,0.66,0.24)][variant]
        indoor(wall: color(0.42,0.24,0.14), floor: color(0.22,0.25,0.28), accent: accent, workshop:true)
        workbench(x: -3.4,z: -3.2,width: 2.65,accent: accent)
        workbench(x: 3.4,z: -3.2,width: 2.65,accent: accent)
        try add("debris-drivetrain",1.25,-3.3,-3.2,y:0.74)
        try add("debris-spoiler-a",0.83,3.5,-3.2,y:0.74)
        try add("wheel-racing",0.78,2.82,-3.1,y:0.74)
        try add("wheel-large",0.75,-2.8,-3.16,y:0.74)
        try add("item-box",0.9,-3.6,-1.7)
        try add("debris-tire",0.92,-2.6,-1.6)
        try add("wheel-racing",0.75,3.0,-1.4)
        // Tool-chest and paint can rack in the visible right flank.
        shape([0.92,0.84,0.66],color(0.86,0.22,0.12),[2.8,0.42,-1.98],radius:0.06)
        for row in 0..<4 {
            shape([0.79,0.07,0.045],color(0.22,0.25,0.28),[2.8,0.19+Float(row)*0.17,-1.63],radius:0.02)
        }
        // Grounded service lift with visible feet, not a floating stand.
        shape([3.05,0.14,2.45],color(0.15,0.20,0.25),[0,0.075,0],radius:0.08)
        shape([2.75,0.07,2.20],accent,[0,0.17,0],radius:0.04)
        for x: Float in [-1.20,1.20] {
            shape([0.22,0.15,1.6],color(0.26,0.30,0.33),[x,0.28,-0.06],radius:0.05)
        }
        let swatches = [color(0.10,0.77,0.95),color(1,0.35,0.12),color(0.66,0.30,0.92),color(0.25,0.82,0.43)]
        for i in 0..<4 {
            shape([0.37,0.09,0.37],swatches[(i+variant)%4],[Float(i-1)*0.46-0.24,0.065,1.74],radius:0.06)
        }
    }

    func sharedWorkshop() throws {
        let accent = [color(0.98,0.64,0.25),color(0.55,0.83,0.63),color(0.34,0.73,0.94)][variant]
        indoor(wall: color(0.43,0.34,0.25), floor: color(0.23,0.29,0.34), accent: accent, workshop:true)
        workbench(x: -2.8,z: -3.0,width: 2.5,accent: color(1,0.49,0.19))
        workbench(x: 2.8,z: -3.0,width: 2.5,accent: color(0.19,0.74,0.96))
        try add("debris-bumper",1.08,-3.0,-3.05,y:0.75)
        try add("wheel-racing",0.65,2.6,-3.0,y:0.74)
        try add("item-box",0.6,0,-2.9)
        // Two clearly separate build bays, each car in front of its driver.
        shape([2.38,0.045,2.8],color(0.66,0.31,0.17),[-1.28,0.016,0.25],radius:0.08)
        shape([2.38,0.045,2.8],color(0.12,0.36,0.52),[1.28,0.016,0.25],radius:0.08)
        shape([0.07,0.025,4.0],accent,[0,0.012,0],radius:0)
    }

    func showroom() {
        let accent = [color(0.20,0.75,0.94),color(0.75,0.36,0.96),color(0.18,0.90,0.72)][variant]
        indoor(wall: color(0.11,0.18,0.30),floor:color(0.15,0.20,0.27),accent:accent,workshop:false)
        // Three real parking bays and back-wall display sections.
        for x: Float in [-2.04,0,2.04] {
            shape([1.91,0.04,3.0],color(0.27,0.35,0.43),[x,0.016,0.12],radius:0.075)
            for dx: Float in [-0.9,0.9] {
                shape([0.045,0.02,2.85],accent,[x+dx,0.035,0.12],radius:0,glow:0.30)
            }
            shape([1.65,0.045,0.07],accent,[x,0.055,1.57],glow:0.30)
        }
    }

    func paddock() throws {
        let sky = [color(0.17,0.48,0.76),color(0.33,0.54,0.78),color(0.44,0.37,0.68)][variant]
        outdoors(top:sky,horizon:color(0.84,0.90,0.96),
                 ground:color(0.24,0.45,0.29),fog:color(0.67,0.79,0.86))
        shape([9,0.08,7],color(0.35,0.42,0.49),[0,0.012,-0.4],radius:0.10)
        try add("race-pits-garage",4.3,-4.4,-4.5,0.36)
        try add("race-pits-office",4.5,4.4,-5,-0.31)
        try add("race-banner-tower-red",2.1,-3.05,-2.0)
        try add("race-banner-tower-green",2.1,3.05,-2.0)
        try add("park-tree-oak",5.4,-5.7,-7)
        try add("park-tree-detailed",4.1,5,-7)
        try add("race-flag-checkers",2.4,0,-2.7)
        try add("race-grandstand-covered",4.4,0,-7.9,0.15)
        for x: Float in [-3.8,3.8] {
            try add("item-cone",0.55,x,1.1)
            try add("city-planter",1.3,x,-2.0)
        }
        // Grounded double portrait/roster spots.
        for (i,x) in [Float(-1.02),Float(1.02)].enumerated() {
            set.addChildNode(cylinder(radius:0.89,height:0.17,
                                      shade:i == 0 ? color(0.18,0.67,0.91) : color(0.98,0.48,0.25),
                                      position:[x,0.11,0.26]))
        }
    }

    func phoneScreen(_ image: NSImage?, center: SIMD3<Float>, scale: CGFloat, portrait: Bool) {
        let device=SCNNode()
        let w: CGFloat=(portrait ? 1.03 : 2.18)*scale
        let h: CGFloat=(portrait ? 1.65 : 1.34)*scale
        device.addChildNode(box([w,h,0.10],shade:color(0.05,0.08,0.12),position:origin,radius:0.08,metallic:0.40))
        let face=SCNPlane(width:w*0.91,height:h*0.88)
        let m=SCNMaterial()
        m.diffuse.contents=letterbox(image,width:w*220,height:h*220)
        m.lightingModel = .constant
        face.materials=[m]
        let glass=SCNNode(geometry:face);glass.simdPosition=[0,0,0.052];device.addChildNode(glass)
        device.simdPosition=center
        device.simdEulerAngles.y=portrait ? -0.12 : 0.14
        set.addChildNode(device)
    }

    func lighting(cool: Bool = false, indoor: Bool = false) {
        func light(_ type: SCNLight.LightType, intensity: CGFloat, from: SIMD3<Float>,
                   tint: NSColor, shadow: Bool = false) {
            let n=SCNNode(); n.light=SCNLight(); n.light?.type=type
            n.light?.intensity=intensity; n.light?.color=tint
            if shadow {
                n.light?.castsShadow=true
                n.light?.shadowRadius=8
                n.light?.shadowColor=NSColor(white:0,alpha:0.52)
                n.light?.shadowMapSize=CGSize(width:2048,height:2048)
                n.light?.orthographicScale=9
            }
            n.simdPosition=from; n.simdLook(at:origin); scene.rootNode.addChildNode(n)
        }
        light(.ambient,intensity:cool ? 240 : 270,from:[0,3,0],tint:color(0.79,0.88,1))
        // Warm or cool motivated key + face fill + rim, not three flat white
        // lights. The fill faces the nose/windshield of every hero model.
        light(.directional,intensity:indoor ? 710 : 880,from:[-4,6,4],
              tint:cool ? color(0.55,0.77,1) : color(1,0.87,0.69),shadow:true)
        light(.directional,intensity:350,from:[4,3,5],tint:color(0.72,0.88,1))
        light(.directional,intensity:500,from:[1,4,-5],tint:cool ? color(0.73,0.46,1) : color(1,0.69,0.36))
    }

    func capture() -> NSImage {
        let cam=SCNNode(); cam.camera=SCNCamera()
        cam.camera?.fieldOfView=fov
        cam.camera?.zNear=0.02;cam.camera?.zFar=100
        cam.simdPosition=cameraPosition;cam.simdLook(at:cameraTarget)
        scene.rootNode.addChildNode(cam)
        renderer.scene=scene;renderer.pointOfView=cam
        return renderer.snapshot(atTime:0,with:CGSize(width:width,height:height),antialiasingMode:.multisampling4X)
    }
}

func render(_ key: String, _ variant: Int) throws {
    let s=SceneArt(variant)
    let a=cars[variant*2],b=cars[variant*2+1]
    let turn: Float = [0.84,-0.52,0.64][variant]
    switch key {
    case "quickPlay":
        // The quick-start carousel also previews different playable worlds.
        if variant == 0 { try s.canyon() }
        else { try s.woodland(snow: variant == 2) }
        try s.raceTrack()
        try s.add("gate-finish",3.65,0,-2.4,y:0.16)
        try s.car(a,variant == 1 ? 2.26 : 2.6,-0.62,0.98,turn:turn,y:0.12)
        s.cameraPosition=[1.05,2.04,5.9];s.cameraTarget=[0,0.96,-0.60];s.fov=33
        s.lighting(cool:variant == 2)
    case "raceDay":
        try s.stadium()
        try s.raceTrack()
        try s.add("gate",3.75,0,-2.25,y:0.15)
        try s.car(a,2.35,-1.08,0.78,turn:0.61,y:0.12)
        try s.car(b,2.30,1.08,0.34,turn:-0.53,y:0.12)
        s.cameraPosition=[0.64,2.12,6.0];s.cameraTarget=[0,0.98,-0.55];s.fov=33
        s.lighting()
    case "iPad":
        try s.city()
        let image = NSImage(contentsOf:destination.appendingPathComponent("tv-preview-raceDay-\(variant).png"))
        s.shape([5.6,0.07,2.6],color(0.27,0.34,0.42),[0,0.025,0.3],radius:0.13)
        s.phoneScreen(image,center:[-0.52,0.86,-0.8],scale:1.15,portrait:false)
        s.phoneScreen(image,center:[1.35,0.86,-0.7],scale:0.86,portrait:true)
        try s.car(a,1.75,-1.40,1.0,turn:0.47,y:0.06)
        try s.car(b,1.72,1.25,1.0,turn:-0.41,y:0.06)
        s.cameraPosition=[0.3,2.15,6.10];s.cameraTarget=[0,1.12,-0.2];s.fov=33
        s.lighting()
    case "robot":
        try s.future()
        try s.raceTrack()
        try s.add("gate-finish",3.3,0,-3.2,y:0.11)
        try s.car(a,2.28,-1.07,0.8,turn:0.61,y:0.12)
        try s.car(b,2.15,1.08,0.15,turn:-0.56,y:0.12)
        s.cameraPosition=[0.48,2.18,5.8];s.cameraTarget=[0,1.04,-0.5];s.fov=33
        s.lighting(cool:true)
    case "car":
        try s.paintWorkshop()
        try s.car(a,2.70,0,-0.10,turn:turn,y:0.36)
        s.cameraPosition=[0.9,2.36,5.55];s.cameraTarget=[0,1.07,-0.25];s.fov=34
        s.lighting(indoor:true)
    case "track":
        try s.constructionYard()
        let tracks=["track-narrow-looping","track-wide-straight-hill-complete","track-wide-corner-large"]
        let size: Float=variant == 0 ? 2.72 : 3.7
        try s.add(tracks[variant],size,0,-0.3,variant == 0 ? .pi/2-0.27 : .pi/5)
        try s.add("track-wide-straight",2.4,-1.95,0.58,.pi/2)
        try s.add("supports-wide",0.75,2.23,-0.14)
        try s.add("track-wide-straight",1.4,2.0,1.1,.pi/3)
        s.cameraPosition=[0.75,2.55,6.5];s.cameraTarget=[0,variant == 0 ? 1.25 : 0.95,-0.2];s.fov=32
        s.lighting()
    case "twoPlayer":
        try s.sharedWorkshop()
        try s.add(drivers[variant*2],1.82,variant == 1 ? -1.94 : -1.48,variant == 1 ? -0.75 : -1.30,0.10)
        try s.add(drivers[variant*2+1],1.82,1.48,-1.30,-0.10)
        try s.car(a,variant == 1 ? 1.42 : 1.88,variant == 1 ? -0.88 : -1.27,0.80,turn:0.42,y:0.045)
        try s.car(b,1.88,1.27,0.80,turn:-0.38,y:0.045)
        s.cameraPosition=[0.38,1.88,5.75];s.cameraTarget=[0,0.85,-0.2];s.fov=29
        s.lighting(indoor:true)
    case "garage":
        s.showroom()
        try s.car(cars[(variant*2+2)%6],1.79,-2.00,0.10,turn:0.64,y:0.04)
        try s.car(a,2.10,0,0.52,turn:0.79,y:0.04)
        try s.car(b,1.79,2.00,0.10,turn:0.59,y:0.04)
        s.cameraPosition=[0.72,1.95,5.95];s.cameraTarget=[0,0.70,-0.18];s.fov=30
        s.lighting(cool:true,indoor:true)
    default:
        try s.paddock()
        // Driver assets are already face-forward at yaw zero, as verified by
        // prior character screenshots; the car-specific half-turn is not
        // applied to people.
        try s.add(drivers[variant*2],2.0,-1.02,0.26,0.14,y:0.19)
        try s.add(drivers[variant*2+1],2.0,1.02,0.26,-0.11,y:0.19)
        s.cameraPosition=[0.15,1.98,5.75];s.cameraTarget=[0,1.17,-0.23];s.fov=33
        s.lighting()
    }
    let img=s.capture()
    guard let data=img.tiffRepresentation, let bitmap=NSBitmapImageRep(data:data),
          let png=bitmap.representation(using:.png,properties:[:]) else {
        fatalError("No pixels for \(key)-\(variant)")
    }
    try png.write(to:destination.appendingPathComponent("tv-preview-\(key)-\(variant).png"))
    print("Rendered \(key)-\(variant), \(png.count) bytes")
}

func option(_ name: String) -> String? {
    let args=CommandLine.arguments
    guard let i=args.firstIndex(of:name),args.indices.contains(i+1) else { return nil }
    return args[i+1]
}
for key in keys where option("--key") == nil || option("--key") == key {
    for variant in 0..<3 where option("--variant") == nil || option("--variant") == String(variant) {
        try render(key,variant)
    }
}
