#if os(tvOS)
import RealityKit
import SwiftUI

/// A second, presentation-only view of the host's live race. Shares mesh and
/// material resources, not physics or ECS components. The inset cannot create
/// a second race, inherit focus, or drive the primary camera.
@MainActor
final class TVDriverProjection {
    weak var sourceRoot: Entity?
    let displayRoot = Entity()
    let camera = PerspectiveCamera()
    private struct Pair {
        weak var source: Entity?
        let display: Entity
    }
    private struct Branch {
        let root: Entity
        let pairs: [Pair]
    }
    private var branches: [UInt64: Branch] = [:]
    private var elapsed: TimeInterval = 0
    private var hasPose = false

    init() {
        camera.camera.near = RaceTuning.driverCamNear
        let light = DirectionalLight()
        light.light.intensity = 4000
        light.look(at: .zero, from: [1, 3, 2], relativeTo: nil)
        displayRoot.addChild(light)
    }

    func update(session: RaceSession, calm: Bool, dt: TimeInterval) {
        guard let sourceRoot else { return }
        // Update only the small secondary view at a bounded rate. Keep the
        // authoritative RealityKit simulation and main chase view untouched.
        elapsed += dt
        guard !hasPose || elapsed >= 1.0 / 30 else { return }
        elapsed = 0
        let sources = sourceRoot.children.filter {
            !($0 is PerspectiveCamera) && !($0 is DirectionalLight) && !$0.components.has(DebrisComponent.self)
        }
        let current = Set(sources.map(\.id))
        for id in Array(branches.keys) where !current.contains(id) {
            branches.removeValue(forKey: id)?.root.removeFromParent()
        }
        for source in sources where branches[source.id] == nil {
            var pairs = [Pair]()
            let copy = mirror(source, pairs: &pairs)
            displayRoot.addChild(copy)
            branches[source.id] = Branch(root: copy, pairs: pairs)
        }
        for branch in branches.values {
            for pair in branch.pairs {
                guard let original = pair.source else { continue }
                let pose = original.transform
                if pair.display.transform != pose { pair.display.transform = pose }
                if pair.display.isEnabled != original.isEnabled { pair.display.isEnabled = original.isEnabled }
            }
        }
        // Do not jump into another player's cockpit if the local racer wrecks.
        guard let car = session.racers.first(where: { !$0.isAI })?.entity,
              car.isEnabled, let ride = car.components[CarComponent.self]?.rideHeight else { return }
        let height = (ride - RaceTuning.bedSurfaceHeight) * 2
        // Car meshes keep one factory length; visual bounds may include decals,
        // wheels and the posed driver, so only use these on a new car.
        if car.id != lastCar {
            lastCar = car.id
            let length = car.visualBounds(relativeTo: car).extents.z
            localEye = [0, height * RaceTuning.driverCamEyeRatio,
                        length * RaceTuning.driverCamNoseRatio]
        }
        let world = car.transformMatrix(relativeTo: nil)
        let eye = world * SIMD4<Float>(localEye.x, localEye.y, localEye.z, 1)
        let position = SIMD3<Float>(eye.x, eye.y, eye.z)
        if calm {
            let flat = SIMD3<Float>(world.columns.2.x, 0, world.columns.2.z)
            if simd_length_squared(flat) > 0.01 { lastHeading = simd_normalize(flat) }
            camera.look(at: position + lastHeading - [0, 0.13, 0], from: position, relativeTo: nil)
        } else {
            camera.transform = Transform(matrix: world * Transform(
                rotation: simd_quatf(angle: .pi, axis: [0, 1, 0])
                    * simd_quatf(angle: -RaceTuning.driverCamPitch, axis: [1, 0, 0]),
                translation: localEye
            ).matrix)
        }
        hasPose = true
    }

    private var lastCar: UInt64?
    private var localEye = SIMD3<Float>.zero
    private var lastHeading = SIMD3<Float>(0, 0, 1)

    func reset() {
        for branch in branches.values { branch.root.removeFromParent() }
        branches.removeAll()
        hasPose = false
        elapsed = 0
        lastCar = nil
        lastHeading = [0, 0, 1]
    }

    private func mirror(_ source: Entity, pairs: inout [Pair]) -> Entity {
        let node = Entity()
        node.transform = source.transform
        node.isEnabled = source.isEnabled
        if let model = source.components[ModelComponent.self] { node.components.set(model) }
        if let opacity = source.components[OpacityComponent.self] { node.components.set(opacity) }
        pairs.append(Pair(source: source, display: node))
        for child in source.children where !(child is PerspectiveCamera) {
            node.addChild(mirror(child, pairs: &pairs))
        }
        return node
    }
}

struct TVDriverInset: View {
    let projection: TVDriverProjection
    let session: RaceSession
    @HWReduceMotion private var reduceMotion
    @State private var update: EventSubscription?
    #if targetEnvironment(simulator)
    @State private var capture = ArenaFrameCapture()
    #endif

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            content.renderingEffects.dynamicRange = .standard
            #if targetEnvironment(simulator)
            content.renderingEffects.customPostProcessing = .effect(ArenaSnapshotEffect(capture: capture))
            #endif
            content.add(projection.displayRoot)
            content.add(projection.camera)
            update = content.subscribe(to: SceneEvents.Update.self) { event in
                projection.update(session: session, calm: reduceMotion, dt: event.deltaTime)
            }
        }
        #if targetEnvironment(simulator)
        .overlay { SimulatorArenaDisplay(presenter: capture.presenter).accessibilityHidden(true) }
        #endif
        .background(Color(red: 0.07, green: 0.08, blue: 0.13))
        .frame(width: 352, height: 198)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.44), lineWidth: 2) }
        .shadow(color: .black.opacity(0.33), radius: 14, y: 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Driver view")
        .accessibilityIdentifier("race-driver-inset")
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .onDisappear {
            update?.cancel()
            update = nil
            projection.reset()
            projection.displayRoot.removeFromParent()
            projection.camera.removeFromParent()
        }
    }
}
#endif
