//
//  ArenaView.swift
//  Hot Wheels v Human
//
//  The 3D race scene. Environment + chase camera live here; race logic
//  lives in the RaceCoordinator this view is attached to. Same view runs
//  on the TV (Multipeer host) and inside Solo Arena (loopback host).
//

import SwiftUI
import RealityKit

/// The nearby host already supplies camera, visibility and radio controls
/// in the navigation bar. Remove, rather than merely cover, the full dash.
private struct ArenaCockpit: ViewModifier {
    let mobileHost: Bool
    func body(content: Content) -> some View {
        if !mobileHost { content }
    }
}

/// SceneEvents.Update fires *before* DriveSystem, so a camera there reads
/// the previous frame's car even though the current car is rendered. Put
/// the lens and its markers on the same rendered step as the rail poses.
@MainActor private final class ArenaLens {
    var render: ((SceneUpdateContext) -> Void)?
}

private struct ArenaLensComponent: Component {
    weak var owner: ArenaLens?
}

private struct ArenaLensSystem: System {
    nonisolated static var dependencies: [SystemDependency] { [.after(DriveSystem.self)] }
    static let query = EntityQuery(where: .has(ArenaLensComponent.self))
    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            entity.components[ArenaLensComponent.self]?.owner?.render?(context)
        }
    }
}

struct ArenaView: View {
    let coordinator: RaceCoordinator
    var mobileHost = false

    @State private var lens = ArenaLens()
    @State private var reactionFeed = ReactionFeed()
    @State private var arenaAudio = ArenaAudio()
    @HWReduceMotion private var reduceMotion

    /// Does this collision hit belong to a car (its own body, a wheel, the
    /// driver) rather than to the track? Cars are the thing we're trying to
    /// see, so they never count as blocking the view of themselves.
    private static func isCar(_ entity: Entity) -> Bool {
        var node: Entity? = entity
        while let current = node {
            if current.components[CarComponent.self] != nil { return true }
            node = current.parent
        }
        return false
    }

    /// The car the driver camera rides in — same pick as the arena camera's.
    private var hero: RaceSession.Racer? {
        let racers = coordinator.session.racers
        return racers.first { !$0.isAI } ?? racers.first
    }
    /// Keep the orbiting world mounted behind TV setup, not the cockpit
    /// buttons. The results panel has its own controls too.
    private var showsCockpit: Bool {
        #if os(tvOS)
        coordinator.session.phase != .lobby && coordinator.session.phase != .results
        #else
        true
        #endif
    }

    private var showsRaceRadio: Bool {
        #if os(tvOS)
        panel.wrappedValue != nil
        #else
        coordinator.driverView || reduceMotion
        #endif
    }

    private var clockInset: CGFloat {
        guard showsRaceRadio && coordinator.session.phase != .results else { return 0 }
        #if os(tvOS)
        return panel.wrappedValue == .dashboard ? 208 : 124
        #else
        return 110
        #endif
    }

    /// Apple TV Look Around holds directional adjustments until Select or Back.
    @State private var camNudge = CameraNudge()
    #if os(tvOS)
    @State private var markers = TVWideRaceMarkers()
    @FocusState private var cameraPeekFocused: Bool
    @FocusState private var panelFocus: TVRacePanel?
    @Environment(\.racePanel) private var panel
    @Environment(\.raceLookingAround) private var lookingAround
    #endif

    var body: some View {
        ZStack {
            RealityView { content in
                #if !os(visionOS)
                content.camera = .virtual
                content.renderingEffects.dynamicRange = .standard
                content.renderingEffects.customPostProcessing = .effect(ArenaSnapshotEffect(capture: coordinator.frameCapture))
                #endif

                let root = Entity()
                content.add(root)

                // Never rename this holder: RaceSession looks it up by name
                // even while the lobby is preparing an asynchronous preview.
                let environmentHolder = Entity()
                environmentHolder.name = "environment"
                root.addChild(environmentHolder)

                let light = DirectionalLight()
                light.light.intensity = 4000
                light.look(at: .zero, from: [1, 3, 2], relativeTo: nil)
                root.addChild(light)

                DriveSystem.registerSystem()
                RaceRulesSystem.registerSystem()
                ArenaLensSystem.registerSystem()
                root.components.set(ArenaLensComponent(owner: lens))

                #if os(visionOS)
                // This legacy chase-view is never the headset scene root. Its
                // camera math uses an entity while SpatialRaceTable supplies
                // the native view of the real simulation.
                let cameraEntity = Entity()
                #else
                let cameraEntity = PerspectiveCamera()
                cameraEntity.camera.near = RaceTuning.driverCamNear
                #endif
                content.add(cameraEntity)

                let session = coordinator.session
                let feed = reactionFeed
                let audio = arenaAudio
                let nudge = camNudge
                #if os(tvOS)
                let pins = markers
                let preferences = GamePreferences.shared
                #endif
                let coord = coordinator
                var smoothed = SIMD3<Float>(0, 2.2, -3)
                var loopBias: Float = 0   // 0 = chase from behind, 1 = 3/4 side (loops)
                var loopSide = SIMD3<Float>(1, 0, 0)
                var loopAim = RaceTuning.LoopAim()
                var lastLoopFocus = SIMD3<Float>.zero
                var blockedFor: Double = 0   // seconds of track between us and the cars
                var idleAngle: Float = 0  // lobby attract-orbit around the empty arena
                // Smoothed framing so a new showcase track glides in, not snaps.
                var idleCenter = SIMD3<Float>(0, 0, 0)
                var idleR = RaceTuning.lobbyCamRadius
                var idleH = RaceTuning.lobbyCamHeight
                cameraEntity.look(at: [0, 0, 1], from: smoothed, relativeTo: nil)
                lens.render = { [coordinator] event in
                    feed.tick(session: session, dt: event.deltaTime,
                              animateReactions: GameEffectsPolicy.shared.motionEnabled)

                    // Driver's-eye view: sit where the little human sits.
                    // Rolled with the car (upVector: its own up), so a loop
                    // really does go upside down. Falls through to the chase
                    // camera if that car is wrecked or out.
                    let hero = session.racers.first { !$0.isAI && $0.entity?.isEnabled == true }
                        ?? session.racers.first { $0.entity?.isEnabled == true }
                    // The listener rides with the camera, so the cockpit's own
                    // engine has to duck — ArenaAudio needs to know whose.
                    let inCar = GameEffectsPolicy.shared.motionEnabled && coordinator.driverView && session.phase != .results
                        ? hero?.id : nil
                    audio.tick(session: session, station: coordinator.radioStation,
                               radioOn: coordinator.radioOn, driverCarID: inCar)
                    // The flag ends the ride: from here the camera watches the
                    // cars, because the finish is where the loser falls apart
                    // and the cockpit points the other way.
                    let atTheFlag = session.phase == .results
                    #if os(tvOS)
                    if !GameEffectsPolicy.shared.motionEnabled || coordinator.driverView || session.phase != .racing {
                        pins.hide()
                    }
                    #endif
                    if !GameEffectsPolicy.shared.motionEnabled {
                        session.revealCar()
                        if cameraEntity.parent !== root { root.addChild(cameraEntity) }
                        let rect = session.trackFootprint ?? coord.lobbyFootprint
                        let center = SIMD3<Float>((rect?.minX ?? 0) + (rect?.maxX ?? 0), 0,
                                                  (rect?.minZ ?? 0) + (rect?.maxZ ?? 0)) / 2
                        let span = max((rect?.maxX ?? 2) - (rect?.minX ?? -2),
                                       (rect?.maxZ ?? 2) - (rect?.minZ ?? -2), 3)
                        cameraEntity.look(at: center, from: center + SIMD3<Float>(span * 0.65, span * 0.85, -span * 0.9), relativeTo: nil)
                        return
                    }
                    if coordinator.driverView, !atTheFlag, let car = hero?.entity,
                       let ride = car.components[CarComponent.self]?.rideHeight {
                        // BOLTED to the car, not re-aimed at it every frame:
                        // a world-space look() reads the car's transform one
                        // frame stale, so the hood juddered against the near
                        // plane. As a child, the camera composes with the
                        // car's CURRENT pose — the hood is nailed in place,
                        // and a loop rolls the view upside down for free.
                        // CarFactory pinned rideHeight to half the visual
                        // height plus the bed offset — read it back out.
                        if cameraEntity.parent !== car {
                            car.addChild(cameraEntity)
                            // Height off rideHeight, not the bounds: the bounds
                            // include the driver, whose head clears the roof.
                            let height = (ride - RaceTuning.bedSurfaceHeight) * 2
                            let length = car.visualBounds(relativeTo: car).extents.z
                            #if os(tvOS)
                            // Clear the windscreen crossbar and the driver's head
                            // even on low open-wheel builds (e.g. Banana Bolt).
                            let eye = SIMD3<Float>(0, height * 0.84, length * 0.32)
                            let pitch = RaceTuning.tvDriverCamPitch
                            #else
                            let eye = SIMD3<Float>(0, height * RaceTuning.driverCamEyeRatio,
                                                  length * RaceTuning.driverCamNoseRatio)
                            let pitch = RaceTuning.driverCamPitch
                            #endif
                            cameraEntity.transform = Transform(
                                // A camera looks down its own −Z and the car's
                                // forward is +Z, hence the half turn; then apply
                                // the signed, car-local pitch.
                                rotation: simd_quatf(angle: .pi, axis: [0, 1, 0])
                                    * simd_quatf(angle: -pitch,
                                                 axis: [1, 0, 0]),
                                translation: eye)
                        }
                        session.revealCar()
                        smoothed = cameraEntity.position(relativeTo: nil)
                        return   // chase eases out from here if the hero drops
                    }
                    // Back to the world: a camera left parented to a car
                    // vanishes with it on the next respawn.
                    if cameraEntity.parent !== root { root.addChild(cameraEntity) }

                    let positions = session.racers.compactMap {
                        $0.entity.flatMap { $0.isEnabled ? $0.position(relativeTo: nil) : nil }
                    }
                    guard !positions.isEmpty else {
                        #if os(tvOS)
                        pins.hide()
                        #endif
                        // No car yet: slowly circle the current showcase track
                        // (or the default box) so the lobby has a living backdrop.
                        idleAngle += Float(event.deltaTime) * RaceTuning.lobbyCamSpin
                        let fp = coord.lobbyFootprint ?? RaceTuning.lobbyFootprint
                        let center = SIMD3<Float>((fp.minX + fp.maxX) / 2, 0,
                                                  (fp.minZ + fp.maxZ) / 2)
                        let size = max(fp.maxX - fp.minX, fp.maxZ - fp.minZ)
                        // Ease framing toward the current track's size/position.
                        idleCenter += (center - idleCenter) * 0.02
                        idleR += (max(RaceTuning.lobbyCamRadius, size * 0.9) - idleR) * 0.02
                        idleH += (max(RaceTuning.lobbyCamHeight, size * 0.35) - idleH) * 0.02
                        let eye = idleCenter + SIMD3<Float>(sin(idleAngle) * idleR,
                                                            idleH, cos(idleAngle) * idleR)
                        cameraEntity.look(at: idleCenter + [0, 0.4, 0], from: eye,
                                          relativeTo: nil)
                        return
                    }
                    let pack = positions.reduce(SIMD3<Float>.zero, +) / Float(positions.count)
                    let spread = positions.map { simd_length($0 - pack) }.max() ?? 0
                    var distance = max(1.6, spread * 2.2)
                    #if os(tvOS)
                    // Never quietly designate an AI car as the player's car.
                    let subjectToFollow = session.racers.first(where: { !$0.isAI }).flatMap { racer -> SIMD3<Float>? in
                        guard !racer.isOut, racer.finishTime == nil, !atTheFlag, let car = racer.entity,
                              car.isEnabled else { return nil }
                        return car.position(relativeTo: nil)
                    }
                    let shot = TVChaseFrame(pack: pack, distance: distance, subject: subjectToFollow,
                                            framing: preferences.tvChaseFraming)
                    let mid = shot.center
                    distance = shot.distance
                    #else
                    let mid = pack
                    #endif
                    if atTheFlag { distance *= RaceTuning.finishCamZoom }
                    // 0.4 keeps the horizon + sky dome in the top of the
                    // frame (0.65 looked straight down at the play mat).
                    // A loop's circle lies in the plane of travel, so from
                    // straight behind it's edge-on — it reads as a wall, not
                    // a loop ("facing the wrong way"). Swing to a 3/4 side
                    // angle while a car is on or nearing a loop so the ring
                    // reads as the circle it is. loopBias eases the swing;
                    // detection is via the loopRanges the follower carries.
                    // Use the entry frame, not the car's current lateral:
                    // the helical ring banks through the inversion. Retain
                    // that frame during the ease back to the regular chase.
                    var loopEntry: Int?
                    var focus = mid
                    for racer in session.racers {
                        #if os(tvOS)
                        // A distant opponent entering a loop must not drag the
                        // shot off the player (or off the pack in wide mode).
                        if shot.wide >= 1 && (shot.follow == 0 || racer.id != hero?.id) { continue }
                        #endif
                        guard let e = racer.entity, e.isEnabled,
                              let f = e.components[LaneFollowComponent.self],
                              let ring = f.loopRanges.first(where: {
                                  f.nextIndex >= $0.lowerBound - RaceTuning.loopCamLead
                                      && f.nextIndex <= $0.upperBound
                              }) else { continue }
                        let entry = max(0, ring.lowerBound - 1)
                        if f.laterals.indices.contains(entry) { loopSide = f.laterals[entry] }
                        focus = RaceTuning.loopFocus(f.waypoints, range: ring, index: f.nextIndex, fraction: f.fraction, pack: mid)
                        #if os(tvOS)
                        if shot.follow == 0 || racer.id != hero?.id {
                            focus += (mid - focus) * shot.wide
                        }
                        #endif
                        loopEntry = entry
                        break
                    }
                    let nearLoop = loopEntry != nil
                    focus = loopAim.resolve(focus, entry: loopEntry, dt: event.deltaTime)
                    let swing = RaceTuning.loopEase(dt: event.deltaTime, rate: RaceTuning.loopSwingRate)
                    loopBias = simd_mix(loopBias, nearLoop ? 1 : 0, swing)
                    if nearLoop { lastLoopFocus = focus }
                    if !nearLoop && !atTheFlag && loopBias > 0.001 {
                        focus = mid + (lastLoopFocus - mid) * loopBias
                    }
                    let behind = SIMD3<Float>(0, distance * 0.4, -distance)
                    let side = RaceTuning.loopCameraOffset(entryLeft: loopSide, distance: distance)
                    var offset = simd_mix(behind, side, SIMD3<Float>(repeating: loopBias))
                    // Open from the side of the scenery. Following directly
                    // behind drives through the non-colliding start banner.
                    if session.landscapeStart, !atTheFlag, session.raceClock < 2.8 {
                        let early = 1 - simd_smoothstep(1.4, 2.8, Float(session.raceClock))
                        let strength = early * (1 - loopBias)
                        offset = simd_mix(offset, SIMD3<Float>(-1, 0.81, -0.52) * distance,
                                          SIMD3<Float>(repeating: strength))
                    }
                    let hillWeight = hero?.entity?.components[LaneFollowComponent.self].map {
                        session.hillWeight(at: $0.nextIndex, fraction: $0.fraction)
                    } ?? 0
                    let highSide = SIMD3<Float>(-0.86, 0.82, -0.61) * distance
                    let lift = atTheFlag ? 0 : hillWeight * (1 - loopBias)
                    offset = simd_mix(offset,highSide,SIMD3<Float>(repeating:lift))
                    // Begin the sideline shot on approach, not behind the
                    // non-colliding truss legs when the results already cover it.
                    let sideline = session.bridgeAtFinish && (atTheFlag || hero?.entity.flatMap {
                        $0.components[LaneFollowComponent.self].map { $0.nextIndex >= $0.waypoints.count - 24 }
                    } == true)
                    if sideline { offset = SIMD3<Float>(0.65, 0.44, 0.84) * distance }
                    let yaw = nudge.yaw
                    offset = SIMD3<Float>(
                        offset.x * cos(yaw) - offset.z * sin(yaw),
                        offset.y + nudge.height,
                        offset.x * sin(yaw) + offset.z * cos(yaw))
                    var goal = focus + offset

                    // Elevated track parks itself between the camera and the
                    // cars, and from behind a deck the race is an orange wall.
                    // Ask the physics whether anything that isn't a car is in
                    // the way; if the normal framing is still blocked a few
                    // seconds later, go stand somewhere it isn't.
                    //
                    // The test is on the DEFAULT spot, not on where the camera
                    // currently is — testing the current spot makes the escape
                    // undo itself the moment it works, and the camera flaps
                    // back and forth between the two.
                    let subject = hero?.entity?.position(relativeTo: nil) ?? mid
                    @MainActor func clear(_ from: SIMD3<Float>) -> Bool {
                        !event.scene.raycast(from: from, to: subject, query: .nearest,
                                             mask: .all, relativeTo: nil)
                            .contains { !Self.isCar($0.entity) }
                    }
                    blockedFor = clear(goal) ? 0 : blockedFor + event.deltaTime
                    let follow = RaceTuning.loopEase(dt: event.deltaTime, rate: RaceTuning.loopFollowRate)
                    let chase = RaceTuning.loopEase(dt: event.deltaTime, rate: RaceTuning.chaseEaseRate)
                    var ease = sideline ? follow : simd_mix(chase, follow, max(loopBias, lift))
                    if nudge.isAdjusted {
                        // Match directional presses promptly while keeping the camera eased.
                        ease = max(ease, RaceTuning.loopEase(dt: event.deltaTime, rate: 11))
                    }
                    if blockedFor > RaceTuning.camBlockedGrace {
                        let offset = goal - mid
                        let flat = SIMD3<Float>(offset.x, 0, offset.z)
                        for escape in RaceTuning.camEscapes {
                            let turned = simd_quatf(angle: escape.x, axis: [0, 1, 0]).act(flat)
                            let spot = mid + turned * escape.z
                                + SIMD3<Float>(0, distance * escape.y, 0)
                            if clear(spot) {
                                goal = spot
                                // The lazy drift is for framing, not rescue —
                                // at 0.04 the trip to the escape spot ate two
                                // more seconds of not seeing the race.
                                ease = RaceTuning.loopEase(dt: event.deltaTime, rate: RaceTuning.escapeEaseRate)
                                break
                            }
                        }
                    }

                    if !atTheFlag, spread < 0.32, !session.underpasses.isEmpty {
                        for bridge in session.underpasses {
                            let weight = bridge.weight(at: subject)
                            guard weight > 0 else { continue }
                            goal = simd_mix(goal, subject + bridge.eyeOffset, SIMD3(repeating: weight))
                            ease = max(ease, weight * RaceTuning.loopEase(dt: event.deltaTime, rate: 12))
                        }
                    }
                    smoothed = simd_mix(smoothed, goal, SIMD3<Float>(repeating: ease))
                    // Aiming BESIDE the pack slides it across the frame, which
                    // is what leaves the results panel a lane of its own.
                    var aim = focus
                    if atTheFlag {
                        let dir = simd_normalize(mid - smoothed)
                        let right = simd_cross(SIMD3<Float>(0, 1, 0), dir)
                        let length = simd_length(right)
                        if length > 1e-5 {
                            aim -= right / length * distance * RaceTuning.finishCamSideBias
                        }
                    }
                    #if os(tvOS)
                    // A rapidly stretching field can outrun the eased camera,
                    // especially while pulling out of the cockpit.
                    if preferences.tvChaseFraming == .allRacers && shot.wide > 0 && !atTheFlag {
                        smoothed = TVChaseFrame.fittingField(positions, eye: smoothed, aim: aim,
                            tanHalfFov: tan(cameraEntity.camera.fieldOfViewInDegrees * .pi / 360))
                    }
                    #endif
                    session.revealCar(from: smoothed, at: subject)
                    cameraEntity.look(at: aim, from: smoothed, relativeTo: nil)
                    #if os(tvOS)
                    let strength = TVChaseFrame.markerStrength(
                        framing: preferences.tvChaseFraming,
                        markers: preferences.tvWideRaceMarkers && !coordinator.driverView,
                        phase: session.phase, count: positions.count, distance: distance,
                        eye: simd_distance(smoothed, mid))
                    pins.update(session.racers, camera: cameraEntity, strength: strength)
                    #endif
                }

                coordinator.attach(root: root)
            } update: { content in
                if reduceMotion {
                    for entity in content.entities { entity.stopAllAnimations(recursive: true) }
                }
                // RaceSession owns the entire world once a course is selected.
                // A late unsculpted lobby must never overwrite the finished
                // race environment or temporarily hide its holder by renaming it.
                guard coordinator.session.trackID == nil,
                      let holder = content.entities.first?.findEntity(named: "environment") else { return }
                let trackID = coordinator.lobbyTrackID
                let footprint = coordinator.lobbyFootprint ?? RaceTuning.lobbyFootprint
                let wanted = ArenaEnvironment.name(for: trackID, theme: nil)
                let pending = "building-\(wanted)"
                guard holder.children.first?.name != wanted,
                      Array(holder.children).last?.name != pending else { return }
                let ticket = Entity()
                ticket.name = pending
                holder.addChild(ticket)
                Task { @MainActor in
                    defer { ticket.removeFromParent() }
                    guard coordinator.session.trackID == nil else { return }
                    let environment = await ArenaEnvironment.make(for: trackID, around: footprint)
                    guard coordinator.session.trackID == nil, coordinator.lobbyTrackID == trackID,
                          Array(holder.children).last === ticket else { return }
                    holder.children.removeAll()
                    holder.addChild(environment)
                }
            }
            #if (os(iOS) || os(tvOS)) && targetEnvironment(simulator)
            #if os(iOS)
            .modifier(SimulatorArenaBuffer())
            #endif
            .overlay { SimulatorArenaDisplay(presenter: coordinator.frameCapture.presenter)
                .allowsHitTesting(false).accessibilityHidden(true) }
            #endif
            // The scene runs edge to edge (under the status bar, out to the
            // TV's overscan); everything below stays inside the safe area.
            .ignoresSafeArea()
            #if os(tvOS)
            .task {
                if GamePreferences.shared.tvChaseFraming == .allRacers && GamePreferences.shared.tvWideRaceMarkers {
                    await markers.prepare()
                }
            }
            #endif
            ArenaHUDView(session: coordinator.session,
                         mobileHost: mobileHost,
                         seriesLabel: coordinator.raceCount > 1
                             ? "Race \(coordinator.raceNumber) of \(coordinator.raceCount)"
                             : nil,
                         // Lift the race clock over the dash when it's up.
                         bottomInset: clockInset)
            #if os(tvOS)
                .environment(markers)
            #endif

            #if os(tvOS)
            let drivers = pinnedDrivers
            if !drivers.isEmpty {
                VStack(spacing: 40) {
                    ForEach(Array(drivers.enumerated()), id: \.element.id) { seat, driver in
                        TVDriverInset(design: driver.design, director: reactionFeed.directors[driver.id],
                                      seat: drivers.count == 2 ? seat : nil)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .allowsHitTesting(false)
            }
            #endif

            // TV keeps its radio available beneath the chase view as well.
            if showsCockpit, showsRaceRadio, coordinator.session.phase != .results {
                VStack {
                    Spacer()
                    DriverDashboardView(
                        station: coordinator.radioStation,
                        speed: hero?.speed ?? 0,
                        powered: coordinator.radioOn,
                        style: DashStyle(design: hero?.design ?? CarDesign.demoPair[0]),
                        volume: Binding(
                            get: { coordinator.musicLevel },
                            set: {
                                coordinator.musicLevel = $0
                                SoundBank.shared.musicLevel = Float($0)
                            }),
                        onPick: { preset in
                            coordinator.radioStation = preset
                            coordinator.radioOn = true
                            SoundBank.shared.play("ui_tap")
                            SoundBank.shared.playMusic(preset.track)
                        },
                        onPower: {
                            coordinator.radioOn.toggle()
                            SoundBank.shared.play("ui_tap")
                            if coordinator.radioOn {
                                SoundBank.shared.playMusic(coordinator.radioStation.track)
                            } else {
                                SoundBank.shared.stopMusic()
                            }
                        })
                    .modifier(ArenaCockpit(mobileHost: mobileHost))
                }
            }

            // Top-right keeps track visibility and, on Apple TV, the optional
            // look-around control for the main chase view only.
            VStack(alignment: .trailing, spacing: 12) {
                HStack {
                    Spacer()
                    #if os(tvOS)
                    VStack(alignment: .trailing, spacing: 12) {
                        tvCameraControl
                        if !coordinator.driverView && !reduceMotion { cameraPeekControl }
                    }
                    #else
                    Button {
                        coordinator.driverView.toggle()
                    } label: {
                        Label(reduceMotion ? "Calm Cam" : coordinator.driverView ? "Driver View" : "Chase Cam",
                              systemImage: reduceMotion ? "camera.fill" : coordinator.driverView ? "steeringwheel" : "video.fill")
                            .font(.system(size: 22, weight: .heavy, design: .rounded))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 60)
                    }
                    .buttonStyle(.bordered)
                    .tint(.yellow)
                    .accessibilityIdentifier("race-camera")
                    .accessibilityValue(reduceMotion ? "Calm Cam" : coordinator.driverView ? "Driver View" : "Chase Cam")
                    .disabled(reduceMotion)
                    #endif
                }
                TrackVisibilityPicker(selection: coordinator.trackVisibility) {
                    coordinator.trackVisibility = $0
                }
                #if os(tvOS)
                .opacity(lookingAround.wrappedValue ? 0 : 1)
                .disabled(lookingAround.wrappedValue)
                .accessibilityHidden(lookingAround.wrappedValue)
                #endif
                Spacer()
            }
            .modifier(ArenaCockpit(mobileHost: mobileHost))
            .padding(24)
            .opacity(showsCockpit ? 1 : 0)
            .disabled(!showsCockpit)
            .accessibilityHidden(!showsCockpit)

            // Reaction Cam PiPs — bottom-left for player 1, bottom-right
            // for player 2, while they hold the cam button on their iPad.
            VStack {
                Spacer()
                HStack {
                    ForEach(Array(coordinator.session.racers.enumerated()), id: \.element.id) { index, racer in
                        // `--show-cams`: sim/dev arg — PiPs on without a held button.
                        if !isPinned(racer.id), !reduceMotion && (coordinator.reactionCamsOn.contains(racer.id)
                            || ProcessInfo.processInfo.arguments.contains("--show-cams")),
                           let director = reactionFeed.directors[racer.id] {
                            ReactionCamView(director: director, design: racer.design)
                                .frame(maxWidth: .infinity,
                                       alignment: index % 2 == 0 ? .leading : .trailing)
                        }
                    }
                }
                .padding(24)
            }
            #if os(tvOS)
            if showsCockpit {
                HStack(spacing: 14) {
                    panelButton(.radio)
                    panelButton(.dashboard)
                }
                .focusSection()
                .onChange(of: panel.wrappedValue) { previous, current in
                    if current == nil && showsCockpit && !lookingAround.wrappedValue { panelFocus = previous }
                }
                .padding(.leading, 24)
                .padding(.bottom, 46)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            #endif
            if let rejection = coordinator.lastRejection {
                Text(rejection).font(.title2).padding()
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.white)
            }
        }
        .background(Color(red: 0.09, green: 0.10, blue: 0.16).ignoresSafeArea())
        .task(id: coordinator.session.completedResult?.id) {
            guard coordinator.session.completedResult != nil else { coordinator.clearShare(); return }
            #if os(tvOS)
            // Only an actual nearby device needs a finish image. Local TV
            // results have no Share action or transfer to prepare.
            guard !coordinator.needsNearbyShareHost else { return }
            #endif
            // Let the real finish camera settle; this doesn't delay race input
            // or any computer move. The copied frame remains immutable.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            coordinator.captureResult(using: coordinator.frameCapture)
        }
        #if os(tvOS)
        .onChange(of: lookingAround.wrappedValue) { _, enabled in
            if !enabled { camNudge.reset() }
        }
        .onChange(of: reduceMotion) { _, calm in
            if calm {
                lookingAround.wrappedValue = false
                camNudge.reset()
            }
        }
        #endif
        .onDisappear {
            if !coordinator.isPresentingResultShare { coordinator.frameCapture.cancel() }
        }
    }

    private func isPinned(_ id: UUID) -> Bool {
        #if os(tvOS)
        return pinnedDrivers.contains { $0.id == id }
        #else
        return false
        #endif
    }

    #if os(tvOS)
    private var pinnedDrivers: [RaceSession.Racer] {
        let session = coordinator.session
        return TVDriverInset.pinned(session.racers, mode: session.config.mode, phase: session.phase)
    }

    private var tvCameraControl: some View {
        let current = reduceMotion ? "Calm Cam" : coordinator.driverView ? "Driver View" : "Chase Cam"
        let action = reduceMotion ? "Calm Cam" : coordinator.driverView ? "Chase Cam" : "Driver View"
        return Button {
            coordinator.driverView.toggle()
        } label: {
            Label(action, systemImage: reduceMotion ? "camera.fill" : coordinator.driverView ? "video.fill" : "steeringwheel")
                .frame(width: 252, height: 60)
        }
        .buttonStyle(TVWorkshopButtonStyle())
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier("race-camera")
        .accessibilityLabel(reduceMotion ? current : "Switch to \(action)")
        .accessibilityValue(current)
        .disabled(reduceMotion || hero?.finishTime != nil)
        // Don't leave the camera bolted to a parked car while the rest
        // of a multi-car grid is still coming through the gate.
        .onChange(of: hero?.finishTime != nil) { _, crossed in
            if crossed && coordinator.driverView { coordinator.driverView = false }
        }
    }

    private func panelButton(_ kind: TVRacePanel) -> some View {
        let selected = panel.wrappedValue == kind
        let radio = kind == .radio
        return Button {
            panel.wrappedValue = selected ? nil : kind
        } label: {
            HStack(spacing: 10) {
                Image(systemName: radio ? "radio" : "gauge.with.dots.needle.67percent")
                    .accessibilityHidden(true)
                Text(radio ? "Radio" : "Dashboard").fixedSize()
            }
            .frame(width: radio ? 122 : 164, height: 64)
        }
        .buttonStyle(TVWorkshopButtonStyle(selected: selected))
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
        .focused($panelFocus, equals: kind)
        .accessibilityIdentifier(radio ? "race-radio-controls" : "race-dashboard-controls")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(selected ? "Hide controls" : radio ? "Show music controls" : "Show speed and music controls")
    }

    private var cameraPeekControl: some View {
        let active = lookingAround.wrappedValue
        return VStack(alignment: .trailing, spacing: 0) {
            Button {
                if active { camNudge.reset() }
                lookingAround.wrappedValue.toggle()
                if !active { cameraPeekFocused = true }
            } label: {
                Label(active ? "Done looking around" : "Look Around",
                      systemImage: active ? "checkmark" : "move.3d")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .frame(width: 252, height: 60)
            }
            .accessibilityValue(active ? "On" : "Off")
            .buttonStyle(TVWorkshopButtonStyle(selected: active))
            .background { RoundedRectangle(cornerRadius: 16).fill(Color.black.opacity(0.72)) }
            .accessibilityIdentifier("race-camera-peek")
            .focused($cameraPeekFocused)
            .onMoveCommand(perform: active ? { direction in
                switch direction {
                case .left: camNudge.move(horizontal: 1)
                case .right: camNudge.move(horizontal: -1)
                case .up: camNudge.move(vertical: 1)
                case .down: camNudge.move(vertical: -1)
                default: break
                }
            } : nil)
            .onChange(of: cameraPeekFocused) { _, focused in
                if lookingAround.wrappedValue && !focused { cameraPeekFocused = true }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if active {
                Text("Use the arrows to look around. Press Back to reset.")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15).padding(.vertical, 9)
                    .fixedSize()
                    .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 11))
                    .accessibilityIdentifier("race-camera-peek-guide")
                    .offset(y: 60)
                    .allowsHitTesting(false)
            }
        }
    }
    #endif
}

/// The three-way track switch. Icon only, per the ask — and it has to read
/// at 3 m from a sofa anyway; `Label` still hands the words to VoiceOver.
/// The eye opens, half-closes, shuts, which is the same progression the
/// track makes. The SAME control sits over the arena and on the iPad
/// controller, because whichever one the kid grabs should look identical.
struct TrackVisibilityPicker: View {
    let selection: TrackVisibility
    var size: CGFloat = 60
    let onPick: (TrackVisibility) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(TrackVisibility.allCases, id: \.self) { mode in
                Button {
                    onPick(mode)
                    SoundBank.shared.play("ui_tap")
                } label: {
                    Label(mode.title, systemImage: mode.symbolName)
                        .labelStyle(.iconOnly)
                        .font(.system(size: size * 0.43, weight: .bold))
                        .frame(width: size, height: size)
                }
                #if os(tvOS)
                .buttonStyle(TVWorkshopButtonStyle(selected: selection == mode))
                .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 16))
                #else
                .buttonStyle(.bordered)
                .tint(selection == mode ? .yellow : .gray)
                #endif
                .accessibilityIdentifier("race-track-\(mode.rawValue)")
                .accessibilityAddTraits(selection == mode ? .isSelected : [])
            }
        }
    }
}

/// SF Symbols + the words VoiceOver reads (CLAUDE.md: no emoji).
extension TrackVisibility {
    var symbolName: String {
        switch self {
        case .all: "eye.fill"
        case .hideGhosts: "eye.half.closed.fill"
        case .hideAll: "eye.slash.fill"
        }
    }

    var title: String {
        switch self {
        case .all: "Show all track"
        case .hideGhosts: "Hide ghost track"
        case .hideAll: "Hide all track"
        }
    }
}

/// A bounded camera angle that holds until the player exits Look Around.
@MainActor final class CameraNudge {
    private(set) var yaw: Float = 0
    private(set) var height: Float = 0
    var isAdjusted: Bool { yaw != 0 || height != 0 }

    func move(horizontal: Float = 0, vertical: Float = 0) {
        yaw = min(max(yaw + horizontal * RaceTuning.camNudgeYawStep, -.pi / 2), .pi / 2)
        height = min(max(height + vertical * RaceTuning.camNudgeHeightStep, -0.35), 3.0)
    }

    func reset() { yaw = 0; height = 0 }
}

extension CarDesign {
    /// RaceCore README tuning pair: heavy+grippy must clear the loop,
    /// light+slick should get flung ~half the time.
    static let demoPair = [
        CarDesign(id: UUID(uuidString: "CA200000-0000-0000-0000-000000000001")!,
                  name: "Tank", chassis: .heavyMuscle, tires: .grippyOffroad,
                  paint: PaintSpec(colorHex: "#2266FF", finish: .glossy)),
        CarDesign(id: UUID(uuidString: "CA200000-0000-0000-0000-000000000002")!,
                  name: "Zoomie", chassis: .superlightDrift, tires: .slickRacing,
                  paint: PaintSpec(colorHex: "#FF6600", finish: .metallic)),
    ]
}
