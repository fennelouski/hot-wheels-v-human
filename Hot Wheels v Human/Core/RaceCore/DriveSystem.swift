//
//  DriveSystem.swift
//  Hot Wheels v Human
//
//  Two propulsion modes, picked per car by its physics body mode (set at
//  spawn from RaceTuning.railPinned):
//
//  RAIL (kinematic, default): the car is pinned to its lane spline and can
//  never leave the track. One scalar speed integrates drive/drag/slope/loop
//  motor; the car is PLACED at spline(d) each frame, oriented by the track
//  frame (so loops roll it upside down correctly). Corners read as
//  stat-driven drift (lateral offset + slip-angle yaw); crests and ramp
//  lips launch a ballistic arc that stays above the lane line and lands
//  when the arc meets the bed — jump length falls out of speed/boost/stats.
//
//  CHAOS (dynamic): the original slot-car force model — constant drive
//  force along the spline, PD steering, soft magnet, recovery reel-in,
//  unstick shove. Kept as the Test Mode A/B alternative.
//
//  All gains live in RaceTuning.
//

import RealityKit

struct DriveSystem: nonisolated System {
    static let query = EntityQuery(where: .has(CarComponent.self) && .has(LaneFollowComponent.self))

    init(scene: Scene) {}

    func update(context: SceneUpdateContext) {
        guard RaceEventBus.shared.raceActive else { return }
        // Clamped: an asset-load hitch delivers a multi-second frame; raw dt
        // would teleport a rail car metres ahead (or burn chaos mode's whole
        // recovery grace window) in one step.
        let dt = Float(min(context.deltaTime, RaceTuning.maximumRailStep))
        #if os(visionOS)
        // The table renders miniature copies. Schedule from those visible models,
        // then advance the real simulation cars in their original metre space.
        _ = context.entities(matching: EntityQuery(where: .has(SpatialRaceDisplayComponent.self)), updatingSystemWhen: .rendering)
        let cars = context.scene.performQuery(Self.query)
        #else
        let cars = context.entities(matching: Self.query, updatingSystemWhen: .rendering)
        #endif
        var pack = [RailCar]()
        var bodies = [ModelEntity]()
        for entity in cars {
            guard let car = entity as? ModelEntity,
                  var follow = car.components[LaneFollowComponent.self],
                  var state = car.components[CarComponent.self],
                  !state.finished, follow.waypoints.count > 1 else { continue }

            if car.physicsBody?.mode == .kinematic {
                if let line = follow.traffic {
                    guard line.timing.finish == nil else { continue }
                    pack.append(RailCar(state: state, follow: follow))
                    bodies.append(car)
                    continue
                }
                let pose = Self.railStep(follow: &follow, state: &state, dt: dt)
                car.setPosition(pose.position, relativeTo: nil)
                car.orientation = simd_slerp(car.orientation, pose.orientation,
                                             RaceTuning.orientationEase(dt: dt))
            } else {
                chaoticStep(car: car, follow: &follow, state: &state, dt: dt)
            }

            car.components.set(follow)
            car.components.set(state)
        }
        Self.stepPack(&pack, dt: dt)
        for (car, entry) in zip(bodies, pack) {
            guard let pose = entry.pose else { continue }
            car.setPosition(pose.position, relativeTo: nil)
            car.orientation = simd_slerp(car.orientation, pose.orientation, RaceTuning.orientationEase(dt: dt))
            car.components.set(entry.follow)
            car.components.set(entry.state)
        }
    }

    // MARK: Boost

    /// A controller heartbeat refreshes a hold; only the first packet
    /// chooses the power. A full bottle is maximum thrust, not a minimum.
    @discardableResult
    static func requestBoost(_ state: inout CarComponent, phase: RacePhase,
                             computer: Bool = false) -> Bool {
        guard phase == .racing, state.livesLeft > 0, !state.finished,
              AIRoster.playerIDs.contains(state.playerID) == computer,
              state.boostMeter.isFinite, state.boostMeter > 0 else { return false }
        if !state.boosting {
            state.boostPower = min(1, state.boostMeter)
            state.boostSeconds = 0
            state.boosting = true
        }
        state.boostHoldGrace = RaceTuning.boostHoldGrace
        return true
    }

    /// Charge / burn / release, one frame. Returns the boost acceleration
    /// to add this frame, m/s² (0 when not boosting). Pure — both drive
    /// modes call it, so the meter behaves identically on rails and in chaos.
    static func stepBoost(_ state: inout CarComponent, dt: Float) -> Float {
        state.boostHoldGrace = max(0, state.boostHoldGrace - dt)

        guard state.boosting else {
            // Make exhaustion visible to the 10 Hz controller and let its
            // last held packets expire before we begin charging again.
            if state.boostMeter == 0, state.boostHoldGrace > 0 { return 0 }
            // Overcharge past 1 at half rate — waiting is the trade.
            let rate = state.boostMeter < 1 ? 1 : RaceTuning.boostOverchargeRate
            state.boostMeter = min(RaceTuning.boostMaxCharge,
                                   state.boostMeter + rate * dt / RaceTuning.boostChargeTime)
            return 0
        }

        // A near-empty bottle must not buy a whole slow frame of thrust.
        let burn = min(dt, state.boostMeter * RaceTuning.boostDrainTime)
        state.boostMeter = burn < dt ? 0 : max(0, state.boostMeter - burn / RaceTuning.boostDrainTime)
        state.boostSeconds += burn
        // Thrust builds over the hold: a stab kicks, a long hold pulls.
        let ramp = 0.5 + 0.5 * min(1, state.boostSeconds / RaceTuning.boostRampTime)
        let fraction = dt > 0 ? burn / dt : 0
        let accel = (RaceTuning.boostAccel[state.design.chassis] ?? 0) * ramp * state.boostPower * fraction

        let owed = state.boostSeconds < RaceTuning.boostMinDuration
        if state.boostMeter <= 0 || (state.boostHoldGrace <= 0 && !owed) {
            state.boosting = false
            state.boostSeconds = 0
        }
        return accel
    }

    /// Extra fraction of the current burn, not an impulse or a stored perk.
    /// Read the grade *under this car*: a nearby flyover, a portal or the
    /// descending half of a ring must never earn the climbing bonus.
    static func climbGain(_ follow: LaneFollowComponent, rise: Float, inLoop: Bool) -> Float {
        guard !follow.airborne, rise > RaceTuning.boostClimbFloor else { return 0 }
        let i = follow.nextIndex
        if let line = follow.line {
            guard line.spans.indices.contains(i), let piece = line.spans[i]?.type,
                  piece == .hillUp || piece.isLoop else { return 0 }
        } else if follow.jumps.contains(where: { $0.launch.contains(i) }) {
            return 0
        }
        let grade = simd_smoothstep(RaceTuning.boostClimbFloor, RaceTuning.boostClimbPitch, rise)
        if inLoop { return grade * RaceTuning.boostLoopGain }
        let hill = grade * RaceTuning.boostHillGain
        guard let ring = follow.loopRanges.first(where: { $0.lowerBound > i }),
              follow.waypoints.indices.contains(ring.lowerBound) else { return hill }
        // Only a short uphill run *into* this ring qualifies. Measure the
        // remaining road in metres: hill moulds have unequal knot spacing.
        let points = follow.waypoints
        var distance = (1 - follow.fraction) * simd_distance(points[i-1], points[i])
        for j in (i + 1)..<ring.lowerBound {
            guard distance < RaceTuning.boostLoopRunUp, !follow.teleports.contains(j - 1),
                  points[j].y >= points[j-1].y else { return hill }
            distance += simd_distance(points[j-1], points[j])
        }
        let proximity = 1 - simd_smoothstep(0, RaceTuning.boostLoopRunUp, distance)
        return hill + proximity * grade * (RaceTuning.boostLoopGain - RaceTuning.boostHillGain)
    }

    // MARK: Rail mode

    /// Pure spline-pinned integration step — no scene access, unit-testable.
    /// Advances `follow` by dt and returns where the car body belongs.
    static func railStep(follow: inout LaneFollowComponent, state: inout CarComponent,
                         dt: Float, travelLimit: Float = .infinity) -> (position: SIMD3<Float>, orientation: simd_quatf) {
        let wp = follow.waypoints
        let chassis = state.design.chassis
        let tires = state.design.tires
        let g: Float = 9.81 * RaceTuning.gravityScale
        // Segment is [nextIndex−1, nextIndex]; index 0 has no previous.
        if follow.nextIndex < 1 { follow.nextIndex = 1 }

        func tangent(at i: Int) -> SIMD3<Float> {
            let d = wp[min(i, wp.count - 1)] - wp[max(i - 1, 0)]
            let l = simd_length(d)
            return l > 1e-6 ? d / l : [0, 0, 1]
        }
        follow.line?.enter(index: follow.nextIndex, speed: follow.speed,
                           lap: follow.lapsDone, airborne: follow.airborne)
        var t = tangent(at: follow.nextIndex)
        var inLoop = follow.loopRanges.contains { $0.contains(follow.nextIndex) }
        let scale = RaceTuning.railSpeedScale
        let top = RaceTuning.maxSpeed[chassis]! * RaceTuning.tireSpeedFactor[tires]!
            * scale * state.paceScale

        // Rolling rows neither charge nor spend until their timing beam.
        // Only multiply thrust already bought: charge, overcharge duration
        // and partial-frame burn stay identical for every seat.
        let started = follow.traffic == nil || follow.traffic?.timing.start != nil
        let burn = started ? Self.stepBoost(&state, dt: dt) : 0
        let gain = burn > 0 ? Self.climbGain(follow, rise: t.y, inLoop: inLoop) : 0
        let thrust = burn * (1 + gain)

        // ── Scalar speed: target-speed model. Terrain shapes an effective
        // cruise target — uphill/ramps lower it, downhill raises it,
        // corners (via last frame's drift) ease it — drive pushes toward
        // it from below, the return bleed settles overshoot back onto it
        // on the straights. One mechanism, all the pacing behaviors.
        var accel: Float = 0
        if follow.airborne {
            // No drive in the air; the arc owns the pacing.
        } else if inLoop {
            // The slot would brake away a well-timed boost at the usual
            // ceiling. Open the band just on the climb, proportional to
            // this frame's burn. Bound the shove even on a slow frame.
            let cap = RaceTuning.loopSpeedCap * scale
            if follow.speed < RaceTuning.loopCarrySpeed * scale {
                accel += RaceTuning.loopMotorAccel
            }
            if gain > 0, dt > 0 {
                // Settle back inside the band before the last paid frame
                // hands control back to the slot. Otherwise the next frame
                // can apply a full motor brake and erase a tap at low FPS.
                let power = state.boosting ? burn / RaceTuning.boostAccel[chassis]! : 0
                let ceiling = cap + RaceTuning.boostLoopHeadroom * gain * power
                // Include the impending thrust when limiting motor output.
                // Don't alternate between a full brake and full acceleration.
                let room = max(-RaceTuning.loopMotorAccel, (ceiling - follow.speed) / dt)
                accel = min(accel, room - thrust)
            } else if follow.speed > cap {
                accel -= RaceTuning.loopMotorAccel
            }
        } else {
            let terrain = 1 - RaceTuning.railSlopeSpeedFactor * t.y
                - RaceTuning.railCornerSlowFactor * min(1, abs(follow.drift) / RaceTuning.driftMax)
            let cruise = top * max(0.3, terrain)
            if follow.speed < cruise {
                accel += RaceTuning.driveForce[chassis]! / chassis.mass * scale
            } else {
                accel -= (follow.speed - cruise) * RaceTuning.railReturnRate
            }
            // Real gravity along the slope: downhill (t.y < 0) speeds up,
            // uphill slows down. The target model above only shifts the cruise
            // cap — this is the actual plunge, so drops feel like drops.
            accel += -g * t.y * RaceTuning.railGravityAccelFactor
            // Jump ramp = booster: the climbing half throws the car at the lip.
            if let z = follow.jumps.first(where: { $0.launch.contains(follow.nextIndex) }),
               follow.nextIndex <= (z.launch.lowerBound + z.launch.upperBound) / 2 {
                accel += RaceTuning.jumpRampAccel
            }
        }
        accel -= chassis.dragCoefficient * follow.speed * follow.speed / chassis.mass
        // Ordinary boost still works in the air and on the descent.
        accel += thrust
        follow.speed += accel * dt
        if follow.airborne {
            // Never negative: a steep climb's drag can out-pull the drive
            // mid-jump, and a negative speed would walk the car back down
            // its own lane. Rail progress only ever goes forward.
            follow.speed = max(0, follow.speed)
        } else {
            // Kid-first floor: no seam or slope ever strands a pinned car.
            follow.speed = max(follow.speed, RaceTuning.minCrawlSpeed)
        }
        follow.speed = min(follow.speed,
                           RaceTuning.maxSpeed[chassis]! * RaceTuning.speedCeilingFactor * scale)

        // ── Advance along the spline (airborne too: the "imaginary line"
        // above the lane is the lane's own path, so jumps always land on it).
        // Rolling start: both rows cross the same beam at the same pace.
        if let traffic = follow.traffic, traffic.timing.start == nil {
            follow.speed = RaceTuning.rollingStartSpeed
        }
        var travel = min(travelLimit, follow.speed * dt)
        if travelLimit.isFinite, dt > 0 { follow.speed = min(follow.speed, travel / dt) }
        while travel > 0 {
            let len = max(simd_length(wp[follow.nextIndex] - wp[follow.nextIndex - 1]), 1e-6)
            let remaining = (1 - follow.fraction) * len
            if travel < remaining {
                follow.fraction += travel / len
                break
            }
            travel -= remaining
            if follow.nextIndex < wp.count - 1 {
                follow.nextIndex += 1
                follow.fraction = 0
                follow.line?.enter(index: follow.nextIndex, speed: follow.speed,
                                   lap: follow.lapsDone, airborne: follow.airborne)
                follow.speed += follow.speedKicks[follow.nextIndex] ?? 0
                // Arm the jump on ENTERING its piece: a fast car crosses
                // several waypoints a frame and can be past the lip by the
                // time the launch check below runs.
                if !follow.airborne,
                   let z = follow.jumps.first(where: { $0.launch.contains(follow.nextIndex) }) {
                    follow.jumpLandBy = z.landBy
                }
                // Portal: the segment just entered is a teleport gap —
                // cross it instantly (into one ring, out of the other).
                if follow.teleports.contains(follow.nextIndex - 1),
                   follow.nextIndex < wp.count - 1 {
                    follow.nextIndex += 1
                    follow.line?.enter(index: follow.nextIndex, speed: follow.speed,
                                       lap: follow.lapsDone, airborne: follow.airborne)
                }
            } else {
                follow.fraction = 1   // end of lane — rules catch the finish
                break
            }
        }

        // ── Track frame at the new position.
        let a = wp[follow.nextIndex - 1], b = wp[follow.nextIndex]
        var position = simd_mix(a, b, SIMD3(repeating: follow.fraction))
        t = tangent(at: follow.nextIndex)
        var lateral: SIMD3<Float>
        if follow.laterals.count == wp.count {
            lateral = simd_mix(follow.laterals[follow.nextIndex - 1],
                               follow.laterals[follow.nextIndex],
                               SIMD3(repeating: follow.fraction))
        } else {
            lateral = [t.z, 0, -t.x]   // horizontal left of the tangent
        }
        let lateralLength = simd_length(lateral)
        lateral = lateralLength > 1e-5 ? lateral / lateralLength : [1, 0, 0]

        // ── Vertical: ballistic arc vs the bed. Grounded cars inherit the
        // bed height; when a gravity-only arc would clear the bed (crest,
        // ramp lip — the track falling away faster than gravity) the car
        // flies it, and lands where the arc meets the bed again.
        inLoop = follow.loopRanges.contains { $0.contains(follow.nextIndex) }
        let bedY = position.y
        if inLoop {
            // The slot owns the loop — no air on the ring.
            follow.airborne = false
            follow.height = bedY
            follow.verticalVelocity = follow.speed * t.y
        } else if follow.airborne {
            follow.verticalVelocity -= g * dt
            follow.height += follow.verticalVelocity * dt
            // Touchdown: the arc meets the bed, or the landing piece ran out
            // (the next piece can't host a landing — corner, loop, portal).
            if follow.height <= bedY || follow.nextIndex > (follow.jumpLandBy ?? .max) {
                follow.height = bedY
                follow.airborne = false
                follow.jumpLandBy = nil
                follow.verticalVelocity = follow.speed * t.y
            }
        } else {
            let ballisticVY = follow.verticalVelocity - g * dt
            if ballisticVY > follow.speed * t.y + RaceTuning.launchThreshold {
                // Gravity can't pull the car down as fast as the bed falls
                // away — crest or ramp lip. Comparing VELOCITIES is frame-
                // phase independent; a height check only sampled the one
                // frame that crossed the lip and missed at slow speeds.
                follow.airborne = true
                follow.verticalVelocity = ballisticVY
                    * (follow.jumpLandBy == nil ? RaceTuning.railLaunchBoost : RaceTuning.jumpLaunchBoost)
                follow.height += ballisticVY * dt
                if follow.height <= bedY {
                    // Micro-hop resolved in-frame — but KEEP the ballistic
                    // velocity: snapping to bed velocity here glued cars to
                    // crest tops (the bed is near-flat at the peak, so the
                    // launch never re-fired as it fell away).
                    follow.airborne = false
                    follow.height = bedY
                    follow.verticalVelocity = ballisticVY
                }
            } else {
                follow.height = bedY
                follow.verticalVelocity = follow.speed * t.y
            }
        }

        // ── Drift: corners demand v²·κ of grip; what the stats can't hold
        // becomes a lateral slide (capped inside the rails) + slip yaw.
        var driftTarget: Float = 0
        if !follow.airborne, !inLoop, follow.nextIndex + 1 < wp.count,
           !follow.teleports.contains(follow.nextIndex) {   // gap ≠ a corner
            let ahead = wp[follow.nextIndex + 1] - b
            let aheadLength = simd_length(ahead)
            let segLength = simd_length(b - a)
            if aheadLength > 1e-5, segLength > 1e-5 {
                let turn = ahead / aheadLength - t
                let signedCurvature = simd_dot(turn, lateral) / ((segLength + aheadLength) / 2)
                let response = follow.speed * follow.speed * signedCurvature
                    * RaceTuning.driftFactor[chassis]! / RaceTuning.tireGripFactor[tires]!
                    / RaceTuning.driftSaturationAccel
                // Turning left (+response) slides the car right (−lateral).
                driftTarget = -RaceTuning.driftMax * max(-1, min(1, response))
            }
        }
        follow.drift += (driftTarget - follow.drift) * min(1, RaceTuning.driftResponse * dt)

        // ── Pose. Keep the chord and its slope authoritative for timing,
        // drift, takeoff and touchdown. The body, though, rides on a frame
        // shared by both sides of each knot. Otherwise the ride-height arm
        // kicks the car ahead/back every time the chord changes under it.
        let i = follow.nextIndex
        func join(_ neighbour: Int) -> SIMD3<Float> {
            guard neighbour > 0, neighbour < wp.count,
                  !follow.teleports.contains(neighbour - 1) else { return t }
            let sum = t + tangent(at: neighbour)
            return simd_length_squared(sum) > 1e-6 ? simd_normalize(sum) : t
        }
        let entering = join(i - 1), leaving = join(i + 1)
        let heading = simd_normalize(simd_mix(entering, leaving, SIMD3(repeating: follow.fraction)))
        let normal = simd_cross(heading, lateral)
        var up = simd_length_squared(normal) > 1e-10 ? simd_normalize(normal) : [0, 1, 0]

        if follow.airborne { position.y = follow.height }
        let line = follow.line?.sample(index: follow.nextIndex, fraction: follow.fraction,
                                       airborne: follow.airborne)
        // The rear still slews through bends, but never spend the same
        // lateral clearance twice on drift and on a line choice.
        let slide = line == nil ? follow.drift : follow.drift * 0.05
        var offset = slide + (line?.offset ?? 0)
        var steering = line?.steering ?? 0
        if var traffic = follow.traffic {
            let marks = traffic.road.stations
            let distance = marks[i-1] + (marks[i] - marks[i-1]) * follow.fraction
            steering = traffic.advance(to: distance, dt: dt, speed: follow.speed, cut: offset, steer: steering)
            offset = traffic.offset
            // Round the pack's flat corner chords with a cubic Hermite
            // correction projected across the road only. Zero at both ends;
            // no shift in station, altitude, pass timing or in-flight arc.
            // Bound even malformed bends inside the existing 86 mm envelope.
            if !follow.airborne, !inLoop, abs(t.y) < 0.00001 {
                let u = follow.fraction
                // The off-centre line has its own velocity: in an S bend
                // the outside car becomes the inside car in one knot.
                // Interpolate that frame with shared distance derivatives,
                // independently of the lateral used by the drift model.
                let axes = follow.laterals
                if axes.count == wp.count {
                    let change = axes[i] - axes[i-1]
                    func derivative(at k: Int) -> SIMD3<Float> {
                        guard k > 0, k + 1 < axes.count, !follow.teleports.contains(k - 1),
                              !follow.teleports.contains(k), abs(axes[k-1].y) < 1e-5,
                              abs(axes[k+1].y) < 1e-5 else { return change }
                        let span = max(1e-5, marks[k+1] - marks[k-1])
                        return (axes[k+1] - axes[k-1]) * ((marks[i] - marks[i-1]) / span)
                    }
                    let d0 = derivative(at: i-1) - change
                    let d1 = derivative(at: i) - change
                    let correction = (d0 * (1 - u) - d1 * u) * (u * (1 - u))
                    let axis = axes[i-1] + change * u + correction
                    if simd_length_squared(axis) > 1e-6 { lateral = simd_normalize(axis) }
                }
                let start = simd_dot(entering - t, lateral)
                let end = simd_dot(leaving - t, lateral)
                let bend = simd_length(b - a) * u * (1 - u) * ((1 - u) * start - u * end)
                let room = max(0, min(0.004, 0.086 - abs(offset)))
                offset += min(room, max(-room, bend))
            }
            follow.traffic = traffic
        }
        position += lateral * offset + up * state.rideHeight

        var forward = simd_normalize(heading + lateral * steering)
        if follow.airborne {
            // Nose follows the arc: up over the lip, down into the landing.
            let flat = SIMD3<Float>(t.x, 0, t.z)
            let flatLength = simd_length(flat)
            if flatLength > 1e-5 {
                forward = simd_normalize(flat / flatLength * follow.speed
                                         + SIMD3<Float>(0, follow.verticalVelocity, 0))
            }
            up = [0, 1, 0]
        }
        var right = simd_cross(up, forward)
        let rightLength = simd_length(right)
        right = rightLength > 1e-5 ? right / rightLength : [1, 0, 0]
        up = simd_cross(forward, right)
        var orientation = simd_quatf(simd_float3x3(columns: (right, up, forward)))
        if abs(follow.drift) > 0.001 {
            // Oversteer look: nose points into the turn while sliding out.
            let slip = RaceTuning.driftSlipAngle * (-follow.drift / RaceTuning.driftMax) * (line == nil ? 1 : 0.32)
            orientation = simd_quatf(angle: slip, axis: up) * orientation
        }
        return (position, orientation)
    }

    // MARK: Chaos mode (the original force-based physics, unchanged)

    private func chaoticStep(car: ModelEntity, follow: inout LaneFollowComponent,
                             state: inout CarComponent, dt: Float) {
        // Burn the post-GO dt spike with zero force (see CarComponent).
        if state.warmupFrames > 0 {
            state.warmupFrames -= 1
            return
        }

        let position = car.position(relativeTo: nil)

        // Never target waypoint 0: previous == target there, the tangent
        // degenerates to zero, and the guard below skips the car — a car
        // spawned ≥ lookahead from waypoint 0 parked forever (sim drills).
        if follow.nextIndex == 0, follow.waypoints.count > 1 {
            follow.nextIndex = 1
        }

        // Re-acquire the lane: jump to the nearest UPCOMING waypoint
        // within a short window. A physics hitch can integrate ~0.1 s
        // in one frame and move the car past its target; a follower
        // that only advances within the lookahead then strands and
        // drives the car dead-straight forever (sim drills). The
        // window stays SMALL (1 m of lane) so a car at the loop's
        // base can never re-acquire the ground-level lane that passes
        // beside the ring and skip the climb.
        var nearest = follow.nextIndex
        var nearestDistance = simd_length(follow.waypoints[nearest] - position)
        for j in follow.nextIndex..<min(follow.nextIndex + 10, follow.waypoints.count) {
            let d = simd_length(follow.waypoints[j] - position)
            if d < nearestDistance { nearest = j; nearestDistance = d }
        }
        follow.nextIndex = nearest

        // Advance the target waypoint until it's ahead by the lookahead.
        while follow.nextIndex < follow.waypoints.count - 1,
              simd_length(follow.waypoints[follow.nextIndex] - position) < RaceTuning.steeringLookahead {
            follow.nextIndex += 1
        }
        let target = follow.waypoints[follow.nextIndex]
        let previous = follow.waypoints[max(follow.nextIndex - 1, 0)]
        var tangent = target - previous
        let tangentLength = simd_length(tangent)
        guard tangentLength > 1e-5 else { return }
        tangent /= tangentLength

        var velocity = car.physicsMotion?.linearVelocity ?? .zero
        var speed = simd_length(velocity)
        let chassis = state.design.chassis
        let tires = state.design.tires

        // Clamp the velocity itself, not just the forces: depenetration
        // hands back speeds no force-side guard can undo afterwards, and
        // that single frame is what launches a car off the map.
        let ceiling = RaceTuning.maxSpeed[chassis]! * RaceTuning.speedCeilingFactor
        if speed > ceiling, var motion = car.physicsMotion {
            velocity *= ceiling / speed
            speed = ceiling
            motion.linearVelocity = velocity
            car.components.set(motion)
        }

        let toCar = position - previous
        let along = simd_dot(toCar, tangent)
        let lateral = toCar - tangent * along
        let offset = simd_length(lateral)

        // Drive/steer only while near the lane — and never past its
        // END: lateral offset is measured against an infinite line, so
        // a car that overshot the finish would be driven dead-straight
        // to the edge of the world (sim drills).
        let pastEnd = follow.nextIndex >= follow.waypoints.count - 1
            && along > tangentLength + 0.1
        var force = SIMD3<Float>.zero
        if offset < RaceTuning.offSplineCutoff, !pastEnd {
            state.offLaneSeconds = 0
            if speed < RaceTuning.maxSpeed[chassis]! * RaceTuning.tireSpeedFactor[tires]! {
                force += tangent * RaceTuning.driveForce[chassis]!
            }
            // Loop motor: on a loop piece the slot grips the car like
            // the booster wheels in a real Hot Wheels set — slow cars
            // get pushed (every car makes the loop), hot cars get
            // braked (cruise entry flung them off the ring top).
            if follow.loopRanges.contains(where: { $0.contains(follow.nextIndex) }) {
                let alongSpeed = simd_dot(velocity, tangent)
                if alongSpeed < RaceTuning.loopCarrySpeed {
                    force += tangent * (chassis.mass * RaceTuning.loopMotorAccel)
                } else if alongSpeed > RaceTuning.loopSpeedCap {
                    force -= tangent * (chassis.mass * RaceTuning.loopMotorAccel)
                }
            }
            // PD steering, clamped — unclamped PD catapults stray cars.
            let lateralSpeed = velocity - tangent * simd_dot(velocity, tangent)
            var steer = -(lateral * RaceTuning.steeringKp
                          + lateralSpeed * RaceTuning.steeringKd) * chassis.mass
            if offset < RaceTuning.laneMagnetRange {
                steer -= lateral * RaceTuning.laneMagnetStrength
            }
            let magnitude = simd_length(steer)
            if magnitude > RaceTuning.steeringMaxForce {
                steer *= RaceTuning.steeringMaxForce / magnitude
            }
            force += steer

            // Centripetal feedforward — the slot pushes the car around
            // the curve (PD alone can't: it needs metres of error to
            // reach cornering force). (t₂−t₁)/ds = κ·n̂ toward the curve
            // center. Vertical stays with track contact (loops work
            // today); capped at corneringGrip so boosted cars still fly.
            if follow.nextIndex + 1 < follow.waypoints.count {
                var ahead = follow.waypoints[follow.nextIndex + 1] - target
                let aheadLength = simd_length(ahead)
                if aheadLength > 1e-5 {
                    ahead /= aheadLength
                    // Keep only the normal component: raw (t₂−t₁) has a
                    // small backward-tangential part that reads as brakes
                    // (~12 N at the loop entry — enough to stall the climb).
                    var turn = ahead - tangent
                    turn -= tangent * simd_dot(turn, tangent)
                    turn.y = 0
                    let ds = (tangentLength + aheadLength) / 2
                    var centripetal = turn * (chassis.mass * speed * speed / ds)
                    let need = simd_length(centripetal)
                    let grip = RaceTuning.corneringGrip(chassis, tires)
                    if need > grip {
                        centripetal *= grip / need
                    }
                    force += centripetal
                }
            }
        } else if !pastEnd {
            // Off the rails. The track reels the car back rather than
            // surrendering it — losing a car to a physics accident is a
            // kid watching it disappear for no reason, not a skill
            // check. Same bargain as the loop motor.
            //
            // The grace window is what keeps jumps: deliberate air (a
            // ramp, a boosted lip) is over long before it elapses, so
            // this never fights a jump — only a flight that has clearly
            // stopped being one.
            state.offLaneSeconds += dt
            if state.offLaneSeconds > RaceTuning.laneRecoveryGrace {
                let lateralSpeed = velocity - tangent * simd_dot(velocity, tangent)
                var recover = -(lateral * RaceTuning.laneRecoveryKp
                                + lateralSpeed * RaceTuning.laneRecoveryKd) * chassis.mass
                let magnitude = simd_length(recover)
                if magnitude > RaceTuning.laneRecoveryMaxForce {
                    recover *= RaceTuning.laneRecoveryMaxForce / magnitude
                }
                force += recover
            }
        }

        // Unstick. Escalating shove along the lane for a car that has
        // stopped making progress, wherever it is — the loop motor's
        // bargain applied to every seam. Without it the heavy chassis
        // burned all five lives on one spot and DNF'd every race (sim
        // drills: every death "stuck", near-identical coordinate).
        //
        // Reads the rules system's anchor-based counter rather than raw
        // speed, so a car jittering or spinning in place still counts as
        // stuck; it runs one frame behind (DriveSystem registers first),
        // which is nothing at these timescales.
        if state.stuckSeconds > RaceTuning.unstickDelay {
            let over = state.stuckSeconds - RaceTuning.unstickDelay
            let accel = min(over * RaceTuning.unstickRamp,
                            RaceTuning.unstickMaxAccel)
            force += tangent * (chassis.mass * accel)
            force.y += chassis.mass * accel * RaceTuning.unstickLift
        }

        force -= velocity * (chassis.dragCoefficient * speed)

        car.addForce(force, relativeTo: nil)

        let boostAccel = Self.stepBoost(&state, dt: dt)
        if boostAccel > 0 {
            car.addForce(tangent * (chassis.mass * boostAccel), relativeTo: nil)
        }

        // Keep the visual pointed along the travel direction (wheels are
        // decorative in v1 — the physics body is a box).
        if speed > 0.2 {
            let flat = simd_normalize(SIMD3<Float>(velocity.x, 0, velocity.z))
            let yaw = atan2(flat.x, flat.z)
            car.orientation = simd_slerp(car.orientation,
                                         simd_quatf(angle: yaw, axis: [0, 1, 0]),
                                         0.2)
        }
    }
}
