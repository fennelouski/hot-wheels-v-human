//
//  RaceSession.swift
//  Hot Wheels v Human
//
//  Solo-arena race orchestration: countdown → racing → results.
//  Owns the per-car stats the HUD and Test Mode display. The networked
//  RaceCoordinator (Phase 3) will wrap this same logic behind GameTransport.
//

import Combine
import Foundation
import Observation
import RealityKit

@MainActor
@Observable
final class RaceSession {

    struct Racer: Identifiable {
        let id: UUID
        let design: CarDesign
        var entity: ModelEntity?
        var livesLeft: Int
        var boostMeter: Float = 0
        /// Burning right now (audio + reaction cam read this).
        var boosting = false
        var speed: Float = 0
        var topSpeed: Float = 0
        var progress: Float = 0
        var crashes = 0
        var finishTime: TimeInterval?
        var isOut = false
        var bestThird: RaceThird?
        var lastPieceIndex = 0
        var elapsedTime: TimeInterval?
        var lateralOffset: Float?
        var speedLabel: String {
            RaceReadout.speed(current: speed, peak: topSpeed, ended: finishTime != nil || isOut)
        }

        // Prefer the rail integrator even when RealityKit has attached a
        // motion component to a kinematic/parked entity. Its velocity is
        // not the car's speed on the course.
        mutating func sample(_ follow: LaneFollowComponent, bodySpeed: Float?) {
            if let line = follow.traffic {
                topSpeed = line.timing.peakSpeed
                bestThird = line.timing.bestThird
                speed = line.timing.finish == nil ? follow.speed : 0
                lateralOffset = -line.offset
                elapsedTime = line.timing.elapsed
                progress = min(1, max(0, (line.station - RaceTuning.startBeam)
                    / (line.road.finish - RaceTuning.startBeam)))
            } else {
                // Free physics has no comparable station clock after rescues.
                // Don't invent splits or turn a parked body's velocity into a peak.
                speed = 0
                if !isOut, finishTime == nil, let bodySpeed, bodySpeed.isFinite, bodySpeed >= 0 {
                    speed = bodySpeed
                    topSpeed = max(topSpeed, speed)
                }
                progress = follow.waypoints.count < 2 ? 0
                    : Float(follow.nextIndex) / Float(follow.waypoints.count - 1)
            }
        }

        var isAI: Bool { AIRoster.playerIDs.contains(id) }
    }

    private(set) var phase: RacePhase = .lobby
    /// Which track is (about to be) built — ArenaView themes the
    /// environment from this, so a TV series re-themes per race.
    private(set) var trackID: UUID?
    private(set) var bridgeAtFinish = false
    private(set) var landscapeStart = false
    /// Blend to a high oblique view for the climb and descent. The default
    /// 0.4 camera slope is shallower than the deck on the steepest grades.
    private var hillShot: [Float] = []
    private(set) var underpasses: [RaceTuning.Underpass] = []
    func hillWeight(at index: Int, fraction: Float) -> Float {
        guard hillShot.indices.contains(index) else { return 0 }
        return simd_mix(hillShot[max(0, index - 1)], hillShot[index], fraction)
    }
    /// The blueprint's picked world, if the kid chose one in the builder.
    private(set) var worldTheme: String?
    /// Hand-placed decorations riding the same blueprint.
    private(set) var scenery: [SceneryItem] = []
    /// Empty world: theme look only, no auto-placed props.
    private(set) var worldEmpty = false
    /// Ground-plane bounds of the whole track — ArenaEnvironment keeps
    /// its scattered props out of this rect.
    private(set) var trackFootprint: FootprintRect?
    private(set) var countdownValue = 3
    private(set) var raceClock: TimeInterval = 0
    private(set) var racers: [Racer] = []
    private(set) var completedResult: RaceShareResult?
    private var trackName = "My Track"
    var allDone: Bool {
        !racers.isEmpty && racers.allSatisfy { $0.finishTime != nil || $0.isOut }
    }

    /// Stable sort: equal times keep the original grid order, like
    /// RaceShareResult. DNFs can't win even if they led at retirement.
    var rankedRacers: [Racer] {
        racers.sorted {
            (RaceShareResult.validTime($0.finishTime) ?? .infinity)
                < (RaceShareResult.validTime($1.finishTime) ?? .infinity)
        }
    }

    private var updateSubscription: (any Cancellable)?
    private var trackEntity: Entity?

    /// Hand-placed scenery deliberately has no collider. A physics ray never
    /// sees a mesa sitting between the car and its chase camera. Cache each
    /// fixed landmark once: no hierarchy scans or new collision bodies per frame.
    @ObservationIgnored private var landmarks: [(entity: Entity, bounds: BoundingBox, opacity: Float, structure: Bool)] = []

    static func landmarkOpacity(_ box: BoundingBox, eye: SIMD3<Float>, target: SIMD3<Float>,
                                structure: Bool = false) -> Float {
        // Trusses are shallow and very wide. A bounding sphere would fade
        // them even when we are racing ON the upper deck or clear below it.
        if structure, min(eye.y, target.y) >= box.max.y - 0.01 { return 1 }
        let axis = target - eye
        let along = simd_dot(box.center - eye, axis) / max(simd_length_squared(axis), 0.0001)
        let nearest = eye + axis * min(max(along, 0), 1)
        if structure {
            let gap = simd_abs(nearest - box.center) - 0.5 * box.extents
            return 0.04 + 0.96 * simd_smoothstep(0.08, 0.25, gap.max())
        }
        let surface = simd_distance(nearest, box.center) - 0.5 * simd_length(box.extents)
        return 0.055 + 0.945 * simd_smoothstep(0.10, 0.42, surface)
    }

    func revealCar(from eye: SIMD3<Float>? = nil, at target: SIMD3<Float> = .zero) {
        for i in landmarks.indices {
            let landmark = landmarks[i]
            let next = eye.map { Self.landmarkOpacity(landmark.bounds, eye: $0, target: target, structure: landmark.structure) } ?? 1
            guard abs(landmark.opacity - next) > 0.005 || (next == 1 && landmark.opacity != 1) else { continue }
            if next == 1 { landmark.entity.components.remove(OpacityComponent.self) }
            else { landmark.entity.components.set(OpacityComponent(opacity: next)) }
            landmarks[i].opacity = next
        }
    }
    private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var finishShowTasks: [Task<Void, Never>] = []
    private var runID = UUID()
    /// Readable so the HUD can tell a real race from a Test Mode run — test
    /// times are runs of `CarDesign.demoPair` on infinite lives and must
    /// never land in a kid's track records.
    private(set) var config = MatchConfig(mode: .solo)
    private(set) var lineSeed: UInt64 = 0
    /// Piece types in track order + where each starts on the spline —
    /// the AI policy and reaction camera read these.
    private var pieceTypes: [PieceType] = []
    private var pieceStartIndices: [Int] = []
    private struct BotRandom: RandomNumberGenerator {
        var state: UInt64
        nonisolated mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var x = state
            x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
            x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
            return x ^ (x >> 31)
        }
    }
    private var aiRNG = BotRandom(state: 0)
    /// This race's roll: may the bot take it? Rolled once in `start`, then
    /// the rubber band spends the whole race making the result look earned.
    private var botMayWin = false

    /// Show or hide the track under the arena's switch. Visuals only —
    /// collision, splines and checkpoints are untouched, so a hidden piece
    /// still drives, still counts and still catches you.
    func applyTrackVisibility(_ visibility: TrackVisibility) {
        guard let trackEntity else { return }
        TrackSpawner.setOpacity(on: trackEntity,
                                ghosts: visibility.ghostOpacity,
                                solid: visibility.solidOpacity)
    }

    /// Forwarded discrete events (countdown, crash, respawn, finish) —
    /// RaceCoordinator relays these onto the transport.
    var onEvent: ((RaceEvent) -> Void)?

    /// CLI drill breadcrumbs: print AND append to Documents/drill-log.txt —
    /// `simctl launch --console-pty` drops output often enough that sim
    /// drills need the file (read via `simctl get_app_container … data`).
    ///
    /// Debug builds only. This is dev tooling: a shipped app has no business
    /// writing a race trace into a kid's Documents folder on every frame.
    /// Drills run debug builds, so nothing is lost. Callers stay unguarded —
    /// one `#if` here beats one at each of the eight call sites.
    nonisolated static func drillLog(_ line: String, reset: Bool = false) {
        #if DEBUG
        print(line)
        let directory = HWTestSession.isActive ? HWTestSession.directory
            : FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory
            .appendingPathComponent("drill-log.txt")
        let data = Data((line + "\n").utf8)
        if !reset, let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
        #endif
    }
    private var lastTraceSecond = -1
    @MainActor private static var drillLogStarted = false
    /// Last known good pose per racer — restored after a hitch frame.
    private var lastPoses: [UUID: (position: SIMD3<Float>, velocity: SIMD3<Float>)] = [:]

    enum GridError: Error { case invalidEntrants }

    /// Builds the whole arena scene into `root` and starts the countdown.
    /// `entries` pair each design with the owning player's stable ID.
    func start(blueprint: TrackBlueprint, entries: [(playerID: UUID, design: CarDesign)],
               config: MatchConfig, root: Entity,
               lineSeed: UInt64 = .random(in: .min ... .max)) async throws {
        try Task.checkCancellation()
        guard (1...RaceCoordinator.maxPlayers).contains(entries.count),
              Set(entries.map(\.playerID)).count == entries.count else { throw GridError.invalidEntrants }
        reset()
        let runID = self.runID
        var didStart = false
        defer {
            if !didStart, self.runID == runID { reset() }
        }
        phase = .buildingTrack
        // Append across a TV series' races; fresh file per app launch.
        Self.drillLog("[race] building \(blueprint.trackId)",
                      reset: !Self.drillLogStarted)
        Self.drillLogStarted = true
        self.config = config
        // The kid asked to win ~99% on easy and ~90% on the harder bots.
        // One roll per race decides it; `AIBoostPolicy.pace` below keeps it
        // a photo finish either way.
        aiRNG = BotRandom(state: lineSeed)
        botMayWin = Float.random(in: 0..<1, using: &aiRNG)
            < (config.aiDifficulty.flatMap { RaceTuning.aiWinChance[$0] } ?? 0)
        trackID = blueprint.trackId
        trackName = TrackBlueprint.starters.first { $0.blueprint.trackId == blueprint.trackId }?.name ?? "My Track"
        worldTheme = blueprint.worldTheme
        scenery = blueprint.scenery ?? []
        worldEmpty = blueprint.worldEmpty ?? false
        let layout = TrackLayoutSolver.solve(blueprint)
        let dressed = blueprint.terrainDressed == true
        let resolvedTheme = ArenaEnvironment.theme(named: blueprint.worldTheme, for: blueprint.trackId).name
        landscapeStart = (dressed || !worldEmpty)
            && WorldRelief.applies(to: layout, theme: resolvedTheme, dressed: dressed)
        // Truss legs are intentionally non-colliding. The usual raycast
        // cannot see them between the default chase position and the flag.
        let flag = layout.exitPosition
        bridgeAtFinish = layout.pieces.last?.definition.type == .finishGate && layout.pieces.contains {
            guard $0.entryLevel > layout.exitLevel, $0.definition.elevationDelta == 0 else { return false }
            let f = $0.worldFootprint
            return f.minX < flag.x + 0.4 && f.maxX > flag.x - 0.4 &&
                   f.maxZ > flag.z - 2 && f.maxZ < flag.z - 0.25
        }
        let rects = layout.pieces.map(\.worldFootprint)
        trackFootprint = FootprintRect(
            minX: rects.map(\.minX).min() ?? 0, minZ: rects.map(\.minZ).min() ?? 0,
            maxX: rects.map(\.maxX).max() ?? 0, maxZ: rects.map(\.maxZ).max() ?? 0)
        pieceTypes = layout.pieces.map(\.definition.type)
        pieceStartIndices = layout.lanes.pieceStartIndices
        hillShot = RaceTuning.hillCameraWeights(layout)
        underpasses = RaceTuning.underpasses(layout)
        // The world must be IN PLACE before the countdown starts.
        // ArenaView's async re-theme used to handle this, but a full world
        // build (20+ cold USDZ loads, terrain, horizon ring) lags behind
        // the 3-second countdown and the race opened on the lobby's green
        // field. Building it here, awaited, closes that gap; ArenaView's
        // update sees the wanted holder name already present and skips.
        if let holder = root.findEntity(named: "environment") {
            // Pieces buried at BOTH ends get a hill mounded over them —
            // the tunnel the car drives through. The dive and climb ramps
            // are left bare on purpose: dirt over a ramp buries the mouth
            // it leads into (see TunnelPlan.moundFootprints).
            let tunnels = TunnelPlan.moundFootprints(in: layout)
            let environment = await ArenaEnvironment.make(
                for: blueprint.trackId, theme: blueprint.worldTheme,
                scenery: scenery, empty: blueprint.worldEmpty ?? false,
                tunnels: tunnels, openings: TunnelPlan.openings(in: layout),
                relief: trackFootprint.flatMap { WorldRelief(
                    theme: resolvedTheme, bounds: $0, layout: layout, props: scenery, dressed: dressed) },
                layout: layout, around: trackFootprint)
            try checkRun(runID)
            holder.children.removeAll()
            holder.addChild(environment)
            if layout.trackFinish == WorldCourses.finish,
               let decor = environment.findEntity(named: SceneryPlacer.name(for: scenery)) {
                for (index, item) in scenery.enumerated() {
                    guard !SceneryPlacer.isPerson(item.model), !SceneryPlacer.isVehicle(item.model),
                          let prop = decor.findEntity(named: "decor-item-\(index)"),
                          !prop.components.has(OpacityComponent.self) else { continue }
                    let box = prop.visualBounds(relativeTo: root)
                    guard box.max.y > 0.18 && box.extents.x.isFinite else { continue }
                    landmarks.append((prop, box, 1, false))
                }
            }
        }
        let track = try await TrackSpawner.spawn(layout: layout)
        try checkRun(runID)
        // Groundless worlds (space): the track FLOATS — support legs
        // standing on a ground that isn't there break the picture.
        if RaceTuning.groundlessThemes.contains(
            RaceTuning.resolvedThemeName(blueprint.worldTheme,
                                         for: blueprint.trackId)) {
            for child in Array(track.children)
            where child.name.hasPrefix("support-") || child.name.hasPrefix("tunnel-") {
                child.removeFromParent()
            }
        }
        trackEntity = track
        await DebrisPool.shared.warmUp()
        try checkRun(runID)
        track.components.set(RaceTrackComponent(lanes: layout.lanes, laps: config.laps))
        root.addChild(track)
        if layout.trackFinish == WorldCourses.finish {
            // Do not alter the roadway, lane paint or collision bed. Only
            // cosmetic bridgework can obscure a car passing behind a span.
            for node in track.children {
                let detail: Entity?
                if node.name.hasPrefix("support-") { detail = node }
                else if node.name.hasPrefix("piece-"), node.name.hasSuffix("-straight") {
                    detail = node.findEntity(named: "skyweaver-trim")
                } else { continue }
                guard let detail, !detail.components.has(OpacityComponent.self) else { continue }
                landmarks.append((detail, detail.visualBounds(relativeTo: root), 1, true))
            }
        }
        // ponytail: scene default gravity (-9.81) for now — a custom
        // PhysicsSimulationComponent on the root stopped simulation dead in
        // the Simulator. Revisit RaceTuning.gravityScale wiring in tuning.

        let lives = config.mode == .test ? Int.max : config.lives
        racers = []
        lastPoses = [:]   // stale poses must not survive into a new track
        let course = RailCourse(layout: layout)
        let road = RacingRoad(layout: layout)
        self.lineSeed = lineSeed
        Self.drillLog("[race] line seed \(lineSeed)")
        for (i, entry) in entries.enumerated() {
            let (playerID, design) = entry
            let left = i.isMultiple(of: 2)
            let lane = RaceTuning.railPinned ? layout.lanes.center
                : (left ? layout.lanes.left : layout.lanes.right)
            let line = RaceTuning.railPinned ? DrivingLine(layout: layout, lane: lane,
                seed: lineSeed ^ (UInt64(i) &* 0xDB4F0B9175AE2165), centered: true) : nil
            let car = try await CarFactory.makeCar(
                design: design, playerID: playerID, lane: lane,
                lives: lives, loopRanges: course.loopRanges,
                laterals: layout.lanes.laterals,
                teleports: layout.lanes.teleports, jumps: course.jumps,
                speedKicks: course.speedKicks, line: line)
            try checkRun(runID)
            // Keep the visual pose and the follower at the same station:
            // a legacy grid moved the body but snapped every car back to
            // waypoint zero on the first frame.
            if car.physicsBody?.mode == .kinematic, var follow = car.components[LaneFollowComponent.self] {
                let traffic = RacingLineState(road: road, slot: i, count: entries.count)
                let n = road.stations.firstIndex { $0 >= traffic.station } ?? 1
                let start = road.stations[n-1]
                follow.nextIndex = n
                follow.fraction = (traffic.station - start) / (road.stations[n] - start)
                follow.traffic = traffic
                car.components.set(follow)
                let lift = car.components[CarComponent.self]?.rideHeight ?? 0
                car.position = layout.startPosition + [traffic.offset, lift, traffic.station]
            } else {
                let slot = min(i * 4 + 1, max(lane.count - 1, 0))
                car.position = lane[slot] + [0, car.spawnLift, 0]
            }
            // Visible AND dynamic through the countdown: rendering compiles
            // the shaders and the physics world builds NOW — both stall for
            // seconds in the Simulator, and any stall after cars start
            // moving integrates one giant step that teleports them off the
            // lane. During the countdown DriveSystem/rules are inert
            // (RaceEventBus.raceActive) so the stalls land on parked cars.
            track.addChild(car)
            racers.append(Racer(id: playerID, design: design, entity: car, livesLeft: lives))
        }

        countdown(root: root)
        didStart = true
    }

    private func checkRun(_ runID: UUID) throws {
        try Task.checkCancellation()
        guard self.runID == runID else { throw CancellationError() }
    }

    private func countdown(root: Entity) {
        phase = .countdown
        countdownValue = 3
        let runID = self.runID
        countdownTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.runID == runID else { return }
                guard self.countdownValue > 0 else {
                    self.onEvent?(.countdownTick(0))
                    self.countdownTask = nil
                    self.go(root: root)
                    return
                }
                self.onEvent?(.countdownTick(self.countdownValue))
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
                guard !Task.isCancelled, self.runID == runID else { return }
                self.countdownValue -= 1
            }
        }
    }

    private func go(root: Entity) {
        phase = .racing
        raceClock = 0
        // Free-physics cars wait until the tick loop sees a normal-length frame:
        // the frames around GO stall for seconds in the Simulator (asset /
        // shader / audio warmup), one stalled frame integrates seconds of
        // physics in a single step, and a moving car teleports metres off
        // its lane. Static cars shrug stalls off; the green flag drops on
        // the first proven-fast frame.
        // Finishers park as static bodies BEFORE posting the finish event;
        // sampling their mode in tick would switch this race back to the
        // free-physics hitch gate just as the queue needs to drain.
        railClock = !racers.isEmpty && racers.allSatisfy { $0.entity?.physicsBody?.mode == .kinematic }
        awaitingGreenFlag = true
        guard let scene = root.scene else { return }
        updateSubscription = scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            self?.tick(dt: event.deltaTime)
        }
    }

    private var railClock = false
    private var awaitingGreenFlag = false

    private func dropGreenFlag() {
        awaitingGreenFlag = false
        RaceEventBus.shared.raceActive = true
        for racer in racers {
            guard let car = racer.entity else { continue }
            // A dynamic body resting since the countdown may be ASLEEP and
            // DriveSystem's addForce never wakes it. An impulse does.
            // (Kinematic rail cars have no physicsMotion — nothing to wake.)
            if car.physicsMotion != nil {
                car.applyLinearImpulse([0, 0.001, 0], relativeTo: nil)
            }
            // Seed the hitch-rollback cache so even an immediate spike
            // frame has a pose to restore.
            lastPoses[racer.id] = (car.position(relativeTo: nil), .zero)
        }
    }

    private func tick(dt frame: TimeInterval) {
        guard phase == .racing else { return }

        // Rail cars advance even on a slow frame. Dropping all those ticks
        // froze the HUD, camera target and finish-event queue while their
        // actual followers drove on. Free physics still needs rollback.
        let dt = RaceTuning.raceDelta(frame, pinned: railClock)
        if awaitingGreenFlag {
            if railClock || dt < RaceTuning.maximumRailStep { dropGreenFlag() }
            return
        }

        // Hitch rollback: a stalled frame (asset/shader/audio warmup in the
        // Simulator) integrates seconds of physics in ONE step — a moving
        // car teleports metres off its lane, and no force-side guard can
        // prevent that. The screen was frozen through the stall anyway, so
        // restoring last frame's poses reads as nothing at all.
        if dt > RaceTuning.hitchRollbackThreshold, !lastPoses.isEmpty {
            for r in racers {
                guard let car = r.entity, let pose = lastPoses[r.id] else { continue }
                // Rail (kinematic) cars are EXEMPT. They can't be teleported
                // by a stall — DriveSystem clamps dt to 0.1 s and caps speed,
                // so one spike frame advances them a few cm at most. Rolling
                // one back moved the entity while its follower kept the
                // arc-length it had already integrated, so the next frame
                // snapped it forward again: the car visibly jittered backward
                // on every stalled frame, which in the Simulator is often.
                // Rail progress is monotonic; nothing may push it back.
                if car.physicsBody?.mode == .kinematic { continue }
                car.setPosition(pose.position, relativeTo: nil)
                car.physicsMotion?.linearVelocity = pose.velocity
                car.physicsMotion?.angularVelocity = .zero
            }
            return   // the spike contributes no race clock either
        }
        for r in racers {
            if let car = r.entity {
                lastPoses[r.id] = (car.position(relativeTo: nil),
                                   car.physicsMotion?.linearVelocity ?? .zero)
            }
        }

        raceClock += dt

        for event in RaceEventBus.shared.drain() {
            switch event {
            case .carDestroyed(let id):
                withRacer(id) {
                    $0.crashes += 1
                    Self.drillLog("[race] \($0.design.name) crashed at piece \($0.lastPieceIndex) (crash #\($0.crashes))")
                }
                onEvent?(event)
            case .finished(let id, let measured):
                guard let index = racers.firstIndex(where: { $0.id == id }),
                      racers[index].finishTime == nil, !racers[index].isOut else { continue }
                let elapsed = railClock ? measured : raceClock
                racers[index].finishTime = elapsed
                racers[index].elapsedTime = elapsed
                onEvent?(.finished(playerID: id, time: elapsed))
                parkFinisher(at: index)
            default:
                onEvent?(event)
            }
        }

        // 1 Hz drill trace: where every car is, each second of the race.
        if Int(raceClock * 4) != lastTraceSecond {
            lastTraceSecond = Int(raceClock * 4)
            for r in racers {
                if let p = r.entity?.position(relativeTo: nil) {
                    Self.drillLog(String(format: "[race] t%.2f %@ (%.2f, %.2f, %.2f) %.1f m/s wp %d",
                                         Float(lastTraceSecond) / 4, r.design.name, p.x, p.y, p.z, r.speed,
                                         r.entity?.components[LaneFollowComponent.self]?.nextIndex ?? -1))
                }
            }
        }
        // Who the bot is pacing off (nil in 2P/test, or once the kid is out —
        // then it just drives). Last tick's value; 100 ms of stale is fine.
        let kidProgress = racers.first { !$0.isAI && !$0.isOut }?.progress
        for i in racers.indices {
            guard let car = racers[i].entity,
                  let state = car.components[CarComponent.self],
                  let follow = car.components[LaneFollowComponent.self] else { continue }
            racers[i].livesLeft = state.livesLeft
            racers[i].boostMeter = state.boostMeter
            racers[i].boosting = state.boosting
            racers[i].isOut = state.livesLeft <= 0
            racers[i].sample(follow, bodySpeed: car.physicsMotion.map { simd_length($0.linearVelocity) })

            let piece = pieceStartIndices.lastIndex { $0 <= follow.nextIndex } ?? 0
            racers[i].lastPieceIndex = piece

            // Rubber band: hover just behind the kid (or just ahead on the
            // races the roll gave the bot). Written before the boost block
            // below, which re-reads the component.
            if racers.count == 2, racers[i].isAI, let kidProgress {
                var paced = state
                paced.paceScale = AIBoostPolicy.pace(
                    gap: kidProgress - racers[i].progress, botMayWin: botMayWin)
                car.components.set(paced)
            }

            // Bots deliberately save for full power; people can spend early.
            // Once it commits, it holds the button down until the bottle
            // runs dry, exactly like a kid who found the fun part.
            if racers[i].isAI, racers[i].boosting {
                requestBoost(playerID: racers[i].id, computer: true)
            } else if racers[i].isAI, racers[i].boostMeter >= 1,
               let difficulty = config.aiDifficulty {
                let upcoming = Array(pieceTypes[min(piece + 1, pieceTypes.count)...])
                if AIBoostPolicy.shouldBoost(
                    difficulty: difficulty,
                    previous: piece > 0 ? pieceTypes[piece - 1] : nil,
                    current: piece < pieceTypes.count ? pieceTypes[piece] : nil,
                    upcoming: upcoming, dt: Float(dt), rng: &aiRNG) {
                    requestBoost(playerID: racers[i].id, computer: true)
                }
            }
        }

        if allDone {
            completedResult = Self.freezeResult(id: runID, trackID: trackID ?? UUID(),
                                               name: trackName, clock: raceClock, racers: racers)
            phase = .results
            RaceEventBus.shared.raceActive = false
            // The finish show is separate presentation, using a seeded
            // draw per racer (and changing seed on each rematch).
            let winner = completedResult?.winner?.id
            for r in racers where r.finishTime != nil {
                if let car = r.entity, let show = BreakdownShow.play(
                    on: car, seed: lineSeed, playerID: r.id, winner: r.id == winner) {
                    finishShowTasks.append(show)
                }
            }
            for r in racers {
                let time = RaceReadout.elapsed(r.finishTime)
                Self.drillLog("[race] result \(r.design.name): \(time), top \(RaceReadout.peak(r.topSpeed)), best third \(r.bestThird?.label ?? "—"), crashes \(r.crashes)")
            }
            updateSubscription?.cancel()
            updateSubscription = nil
        }
    }

    /// The finish gate has room for two rows beyond the timing beam.
    /// Move the parked cars clear of the next finisher without modifying ET.
    private func parkFinisher(at index: Int) {
        guard railClock, let car = racers[index].entity,
              let lane = car.components[LaneFollowComponent.self],
              let end = lane.waypoints.last, let left = lane.laterals.last else { return }
        let forward = SIMD3<Float>(-left.z, 0, left.x)
        var target = car.transform
        let side: Float = racers.count == 1 ? 0 : (index.isMultiple(of: 2) ? 1 : -1)
        let height = car.components[CarComponent.self]?.rideHeight ?? 0
        target.translation = end - forward * (index < 2 ? 0.12 : 0.45)
            + left * side * RaceTuning.sideLine + [0, height, 0]
        car.move(to: target, relativeTo: car.parent, duration: 0.22, timingFunction: .easeOut)
    }

    static func freezeResult(id: UUID, trackID: UUID, name: String, clock: TimeInterval,
                             racers: [Racer]) -> RaceShareResult {
        RaceShareResult(id: id, trackID: trackID, trackName: name, raceClock: clock,
            entries: racers.map { .init(id: $0.id, carName: $0.design.name,
                finishTime: RaceShareResult.validTime($0.finishTime),
                topSpeed: $0.topSpeed.isFinite ? max(0, $0.topSpeed) : 0, crashes: $0.crashes,
                bestThird: $0.bestThird) })
    }

    func reset() {
        runID = UUID()
        finishShowTasks.forEach { $0.cancel() }
        finishShowTasks.removeAll()
        countdownTask?.cancel()
        countdownTask = nil
        updateSubscription?.cancel()
        updateSubscription = nil
        for racer in racers { racer.entity?.removeFromParent() }
        trackEntity?.removeFromParent()
        trackEntity = nil
        revealCar()
        landmarks.removeAll()
        racers = []
        completedResult = nil
        lastPoses.removeAll()
        awaitingGreenFlag = false
        raceClock = 0
        countdownValue = 3
        RaceEventBus.shared.raceActive = false
        _ = RaceEventBus.shared.drain()   // stale events must not leak into the next race
        // .buildingTrack, NOT .lobby — the TV shows ArenaView for every
        // non-lobby phase; dropping to .lobby would tear down the
        // RealityView whose root the next race builds into.
        phase = .buildingTrack
    }

    /// Leaving a preview or lobby releases the scene and cancels its countdown.
    /// Rematches continue to use reset(), preserving their existing transition.
    func stop() {
        reset()
        phase = .lobby
        trackID = nil
        worldTheme = nil
        scenery.removeAll()
        trackFootprint = nil
    }

    /// Is a loop piece coming up within `seconds` at current speed?
    /// (ReactionDirector's "brace" input.)
    func loopAhead(for racerID: UUID, within seconds: Float) -> Bool {
        guard let racer = racers.first(where: { $0.id == racerID }),
              let follow = racer.entity?.components[LaneFollowComponent.self],
              racer.speed > 0.1 else { return false }
        for (piece, type) in pieceTypes.enumerated() where type.isLoop {
            let start = pieceStartIndices[piece]
            guard start >= follow.nextIndex else { continue }
            let distance = Float(start - follow.nextIndex) * RaceTuning.waypointSpacing
            return distance / racer.speed < seconds
        }
        return false
    }

    /// Network and local player controls must never operate a CPU car.
    func requestBoost(playerID: UUID) {
        requestBoost(playerID: playerID, computer: false)
    }

    private func requestBoost(playerID: UUID, computer: Bool) {
        guard let racer = racers.first(where: { $0.id == playerID }),
              !racer.isOut, racer.finishTime == nil, let car = racer.entity,
              var state = car.components[CarComponent.self],
              DriveSystem.requestBoost(&state, phase: phase, computer: computer) else { return }
        car.components.set(state)
    }

    private func withRacer(_ id: UUID, _ mutate: (inout Racer) -> Void) {
        if let i = racers.firstIndex(where: { $0.id == id }) {
            mutate(&racers[i])
        }
    }
}
