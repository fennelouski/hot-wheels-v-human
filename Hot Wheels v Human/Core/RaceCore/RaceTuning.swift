//
//  RaceTuning.swift
//  Hot Wheels v Human
//
//  EVERY gameplay constant lives here (CLAUDE.md rule). Phase 1 seeds the
//  values that Models + TrackKit need; Phase 2 adds drive forces, boost,
//  destruction thresholds, etc. Tune feel by editing THIS file only.
//

import Foundation
import simd

nonisolated enum RaceTuning {

    // MARK: World

    /// Toy loops feel best under real gravity (PRD §3.3). Multiplies −9.81 m/s².
    static let gravityScale: Float = 0.8

    /// Vertical height of one elevation level, metres. Measured from the
    /// Kenney hill-COMPLETE piece at 0.2 conversion scale (Blender: bed
    /// surface −0.18 at entry → +0.02 at exit).
    static let elevationLevelHeight: Float = 0.2

    /// Steady slope of a RUN of hills — two or more of the same hill piece
    /// in a row, which lay out like real Hot Wheels track: a transition
    /// piece that bends into the slope, straight track pitched down the
    /// middle of it, and a transition piece that flattens out at the
    /// bottom. Only the middles use this; a lone hill is one S-shaped
    /// piece and never reaches a steady slope at all.
    ///
    /// 30° is picked, not measured: sin 30° = ½ makes a 0.8 m straight
    /// gain exactly two elevation levels, which keeps every height in the
    /// track a whole number of support legs. The Kenney transition meshes
    /// happen to bend to ~37°, so a middle meets them with a ~7° crease —
    /// invisible next to the beds' own 6–10° faceting.
    static let hillRunSlope: Float = .pi / 6

    // MARK: Track

    /// Not a design limit — just a sanity ceiling so a runaway loop can't
    /// hand the solver an unbounded blueprint. Build as big as you want.
    static let maxTrackPieces = 2048

    /// Races in a TV series: players draft ranked tracks, the host
    /// interleaves picks to fill this many, READY advances through them.
    static let raceSeriesLength = 5

    /// Lane spline waypoint spacing, metres (~0.1 per TrackKit README).
    static let waypointSpacing: Float = 0.1

    /// How far the DRAWN bed surface sits above a lane waypoint, metres.
    /// PieceCatalog.bedLift raises every model so its bed lands near the
    /// piece origin, but the residual is 0.013 — so lane y = 0 is 13 mm
    /// UNDER the surface a kid sees. Cars add this to their ride height,
    /// TrackSpawner puts the flat slabs' top face here; without it wheels
    /// sink into the bed. One number, both users.
    static let bedSurfaceHeight: Float = 0.013

    /// Ground and invisible wreck-collision surface must sit BELOW the
    /// track, including its extrusion underside. These tolerances cover
    /// seam/legacy collision uncertainty without levelling distant scenery.
    static let terrainRoadClearance: Float = 0.012
    static let terrainRoadLateralMargin: Float = 0.025
    static let terrainLegacyUnderhang: Float = 0.028
    static let terrainPhysicsBedHalfWidth: Float = 0.20
    static let terrainFlatCollisionAllowance: Float = 0.06

    /// Lane centerline offset on wide (dual-lane) pieces. PRD sketched
    /// ±0.09 but the monster truck grinds the side rails there. 0.07
    /// cleared an older box; the C-series models grew it (0.10 wide → edge
    /// at 0.12, inside the rail face) and spawning there catapulted the
    /// truck off the map — sim drills. 0.05 keeps the edge at 0.10.
    static let laneOffsetWide: Float = 0.05
    /// Historical narrow loops are single-file — the 0.2 m bed with side
    /// rails can't fit two lanes of monster truck.
    static let laneOffsetNarrow: Float = 0.0

    /// Original tuning: the legacy loop needs v = √(5·g·r) at the 0.4 m radius ≈ 4.4 m/s — the
    /// chassis maxSpeed spread sits right around this on purpose.
    static let loopMinEntrySpeed: Float = 4.4
    /// Placeholder until jumps go live in Phase 2.
    static let rampMinEntrySpeed: Float = 2.0
    /// How high the ramp's centreline crests above its level entry/exit,
    /// metres. Measured off the bump-up mesh (OBJ at 0.2 scale: bed top
    /// 0.06 at both ends, 0.16 at mid-piece) so the spline sits ON the
    /// model. Raising it makes bigger air — but the car then floats over
    /// the mesh on the way up, so a taller ramp needs taller geometry.
    static let rampCrestHeight: Float = 0.10

    // MARK: Tunnels

    /// How far apart lamps hang down a buried run, metres. 0.6 m is
    /// roughly one lamp per three-quarters of a straight — close enough
    /// to read as a lit tunnel from the chase cam, far enough that a long
    /// dig doesn't turn into a bead curtain.
    static let tunnelLampSpacing: Float = 0.6

    /// How high a lamp sits above the lane, metres.
    ///
    /// Bounded from above by the SHALLOWEST tunnel, not by the mounded
    /// one: a one-level dig puts the bed at −0.2 and the terrain at
    /// −0.03, which is only 0.17 m of headroom. Don't count on the dirt
    /// mound for more — `TunnelMound` crests 0.5 m but the terrain mesh
    /// samples every ~0.75 m, so a 1.2 m dome barely survives the grid
    /// and the ground over a tunnel is nearly flat in practice. At 0.16
    /// the bulbs poked up through the field like mushrooms; 0.10 leaves
    /// them a clear 5 cm under it, and they still read as wall lamps.
    static let tunnelLampHeight: Float = 0.10

    /// How far a lamp sits OUT from the lane centre, metres — lamps line
    /// the tunnel wall, alternating sides, rather than hanging down the
    /// middle. Dead-centre lamps read fine from outside, but the chase cam
    /// drives straight THROUGH them, and a bulb passing through the lens
    /// fills the screen with a yellow blob. Just past the 0.2 m
    /// half-width, so a car never clips one either.
    static let tunnelLampSideOffset: Float = 0.24

    /// Radius of the pool of light a lamp throws on the bed, metres.
    /// Wider than the 0.4 m bed on purpose — the glow washes off the
    /// track instead of sitting on it like a sticker.
    static let tunnelLampGlowRadius: Float = 0.26

    // MARK: Drive (Phase 2 — the feel lives here)

    /// Constant forward drive force per chassis, newtons. Slot-car model:
    /// heavier cars get more force but not proportionally — heavy = momentum
    /// through loops, light = quick but flingable.
    static let driveForce: [ChassisClass: Float] = [
        .heavyMuscle: 20,
        .balancedFormula: 12,
        .superlightDrift: 9,
    ]
    /// Top speed clamp per chassis, m/s (drive force stops above this).
    // The loop needs ~4.4 m/s THEORETICAL — but the loop MODEL's lead-in
    // ramp starts 0.3 m early and bleeds ~0.5 m/s (sim drills), so the
    // practical bar is ~4.9. Heavy carries real margin over it (momentum
    // through loops — the PRD fantasy), balanced just makes it, light
    // falls off without slicks.
    static let maxSpeed: [ChassisClass: Float] = [
        .heavyMuscle: 5.5,
        .balancedFormula: 4.6,
        .superlightDrift: 4.2,
    ]
    /// Spline follow: how far ahead on the lane to aim, metres.
    static let steeringLookahead: Float = 0.3
    /// PD steering gains (proportional on lateral error, damping on lateral velocity).
    static let steeringKp: Float = 18
    static let steeringKd: Float = 4
    /// Soft "magnet" toward the lane while within this offset — the
    /// slot-car feel close in. Big violations are handled further out by
    /// the recovery gains below, not by surrendering the car.
    static let laneMagnetRange: Float = 0.15
    static let laneMagnetStrength: Float = 8
    /// Steering can never exceed this force — an unclamped PD controller
    /// catapults any car that strays far from its spline.
    static let steeringMaxForce: Float = 12
    /// Further than this from the lane = off the rails: no drive, no
    /// steering — the recovery gains below take over instead.
    static let offSplineCutoff: Float = 0.5

    // MARK: Pack racing (metres and simulation seconds)

    static let gridFront: Float = 0.5
    static let gridRear: Float = 0.1
    static let startBeam: Float = 0.7
    static let rollingStartSpeed: Float = 1.0
    static let finishRunout: Float = 0.65  // finish arch is 0.15 into the 0.8 m tile
    static let sideLine: Float = 0.078
    static let noseGap: Float = 0.32       // includes clearance on inside of tight bends
    static let mergeRun: Float = 0.8
    static let passLookahead: Float = 1.45
    static let passRearGap: Float = 0.62
    static let passFrontGap: Float = 1.2
    static let passSpan: Float = 1.9
    static let passRecovery: Float = 1.25
    static let passPaceMargin: Float = 0.07
    static let soloLineScale: Float = 1.5
    static let packLineScale: Float = 0.45

    // MARK: Rail mode (cars pinned to the track)

    /// ON (default): cars ride the lane spline kinematically — they can
    /// NEVER leave the track. Corners read as stat-driven drift, jumps as a
    /// ballistic arc above the lane line. OFF: the original chaotic
    /// force-based physics (everything under "Staying on the track" below).
    /// Flipped from the `--test-mode` A/B bench before a run; races started
    /// while it's set use it for their whole duration (body mode is fixed at
    /// spawn). The bench is launch-arg only precisely because this is a
    /// session-wide global — a player flipping it would silently change the
    /// physics of every race afterwards.
    nonisolated(unsafe) static var railPinned = true

    /// Kid-first floor: a pinned car always crawls forward at least this
    /// fast (m/s), so no seam, hill, or tuning mistake can ever strand it.
    /// Replaces the whole unstick/rescue apparatus in rail mode.
    static let minCrawlSpeed: Float = 0.6

    /// Global rail-mode pace: scales cruise speed, drive accel, the loop
    /// band, and the speed ceiling. The chassis tables below stay at chaos
    /// mode's values; races read best on TV at toy speeds (~0.4 ≈ the
    /// "half to a third" of the original pace).
    static let railSpeedScale: Float = 0.4
    /// Terrain shapes the cruise target: effective cruise = top × (1 −
    /// slopeFactor·tangent.y − cornerFactor·|drift|/driftMax), floored at
    /// 0.3×. Uphill and ramps slow the car, downhill raises the target
    /// (cars visibly pick up speed), corners ease off a little.
    static let railSlopeSpeedFactor: Float = 1.2
    static let railCornerSlowFactor: Float = 0.25
    /// Above-target bleed rate, 1/s of the overshoot: downhill or
    /// post-jump overspeed eases back to the average instead of coasting
    /// forever. 1.5 killed it within a piece; 0.35 (~3 s time constant,
    /// ~6 s to mostly settle) lets a hill's speed carry through the next
    /// few straights — going fast for a while is the fun.
    static let railReturnRate: Float = 0.35
    /// Real gravity along the lane slope, added on top of the terrain-target
    /// model: downhill genuinely accelerates the car (g·sinθ) instead of only
    /// raising a cruise cap the car crept up to. Uphill it bites back. A knob
    /// because rail pace is scaled and the feel is human-tuned. 1 = full g.
    static let railGravityAccelFactor: Float = 1.0

    /// Launch-velocity multiplier at a ramp lip. Air already scales with speed
    /// (launch VV = speed·slope), this exaggerates it so a fast downhill
    /// run-up visibly throws the car higher. A knob — feel is human-tuned.
    static let railLaunchBoost: Float = 1.5
    /// Jump pieces throw harder than a plain crest: a bump is a tiny hop
    /// (railLaunchBoost), a jump is AIR. Knob — human-tuned.
    static let jumpLaunchBoost: Float = 3.0
    /// Extra forward accel, m/s², through the climbing half of a jump piece
    /// — the ramp is a booster, so the car visibly speeds up onto the lip.
    static let jumpRampAccel: Float = 8

    /// Speed kick, m/s, on entering a downhill tile. Each consecutive
    /// downhill tile kicks `downhillKickDecay`× the previous one, so a long
    /// descent keeps getting faster but converges (sum < kick/(1−decay)).
    static let downhillKick: Float = 0.3
    static let downhillKickDecay: Float = 0.6

    /// Ballistic launch margin, m/s of VERTICAL VELOCITY: the car goes
    /// airborne when gravity lets it fall slower than following the bed
    /// would demand, by more than this (the track dropping away faster
    /// than gravity — a crest or ramp lip). A velocity margin is
    /// frame-phase independent — the earlier height-difference check only
    /// sampled the one frame that crossed the lip, and at rail-scale
    /// speeds the per-frame bed drop often missed the bar, gluing cars
    /// down cliffs. Big enough that waypoint kinks at crawl speeds don't
    /// jitter micro-hops.
    static let launchThreshold: Float = 0.15

    /// Max lateral drift offset from lane center, metres. Lane edges sit at
    /// ±0.05 (laneOffsetWide) with rail faces near ±0.12 — 0.04 slides wide
    /// without visually clipping the rails.
    static let driftMax: Float = 0.04
    /// Lateral acceleration (v²·κ, m/s²) at which a factor-1.0 chassis on
    /// factor-1.0 tires reaches full drift. Sized to railSpeedScale pace:
    /// the small curve (r 0.4) at balanced rail cruise (~1.8 m/s) demands
    /// ~8 — so everyone visibly drifts the tight corners at speed, scaled
    /// by the stats below.
    static let driftSaturationAccel: Float = 8
    /// Chassis drift personality: the superlight drift car earns its name,
    /// the heavy muscle car stays planted.
    static let driftFactor: [ChassisClass: Float] = [
        .heavyMuscle: 0.5,
        .balancedFormula: 1.0,
        .superlightDrift: 1.8,
    ]
    /// Nose-into-the-turn slip angle at full drift, radians (~17°) — the
    /// oversteer look that sells the slide.
    static let driftSlipAngle: Float = 0.3
    /// Per-second blend rate for drift building up / relaxing.
    static let driftResponse: Float = 6
    /// Per-frame slerp factor keeping the visual chasing the rail frame —
    /// high enough to track the loop's fast tangent rotation.
    static let railOrientationBlend: Float = 0.35
    /// Match the original 60 Hz response even across uneven frame intervals.
    static func orientationEase(dt: Float) -> Float {
        1 - pow(1 - railOrientationBlend, max(0, dt) * 60)
    }
    static let chaseEaseRate: Float = -60 * log(1 - 0.04)
    static let escapeEaseRate: Float = -60 * log(1 - camEscapeEase)

    // MARK: Staying on the track

    // Kid-first, same bargain as the loop motor: the track cheats in the
    // player's favour. Losing a car to a physics accident isn't a skill
    // check, it's a kid watching their car disappear for no reason.

    /// Hard ceiling on car speed, × the chassis top speed. Depenetration
    /// and similar solver artifacts hand back velocities an order of
    /// magnitude past anything the drive force can produce (25–38 m/s
    /// against a 4–5 m/s car, in sim drills) — no force-side guard can
    /// undo that after the fact, so the velocity itself is clamped. This
    /// is what turns "the car vanished off the map" into a wobble. 2.5×
    /// leaves boost (worth ~2.5 m/s on the light chassis) well clear.
    static let speedCeilingFactor: Float = 2.5

    /// How long a car may stay past `offSplineCutoff` before the track
    /// reels it in. Deliberate air — a ramp jump, a boost off a lip — is
    /// over well inside this, so jumps still fly; anything still out there
    /// afterwards was an accident.
    static let laneRecoveryGrace: Float = 0.7
    /// Reel-in spring/damper toward the lane, applied only after the grace
    /// window. Deliberately far stronger than the in-lane PD gains: this
    /// isn't steering feel, it's the "you don't get to leave" rule.
    static let laneRecoveryKp: Float = 40
    static let laneRecoveryKd: Float = 12
    /// …still clamped, or a car far out gets slingshotted back through the
    /// track and out the other side.
    static let laneRecoveryMaxForce: Float = 60

    /// A car making no progress gets an escalating shove along its lane,
    /// starting this long after the stuck counter begins. Short enough to
    /// resolve wedges well inside `stuckTime`, long enough not to fight a
    /// car that's merely crawling out of a loop.
    static let unstickDelay: Float = 0.4
    /// Shove acceleration gained per further second stuck, m/s²·s, and its
    /// ceiling. Escalating rather than fixed because the gentlest nudge
    /// that works is the one that doesn't fling the car; the ceiling is
    /// deliberately enormous (~10 g) because by then nothing else has
    /// worked and a wedged car is a dead race.
    static let unstickRamp: Float = 40
    static let unstickMaxAccel: Float = 80
    /// Fraction of the shove applied upward. A car at a dead 0.0 m/s is
    /// usually interpenetrating geometry rather than merely blocked, and
    /// pure tangent force just presses it further in.
    static let unstickLift: Float = 0.35

    /// Cornering "slot grip": the track feeds the car the centripetal force
    /// a curve demands (m·v²·κ, DriveSystem feedforward) but never more than
    /// this. Sized `gripMargin` above what the small curve (r 0.4) needs at
    /// cruise maxSpeed — so plain driving corners clean, while a BOOSTED car
    /// exceeds grip and flies off the curve. Flying off is the game; flying
    /// off without touching the boost button was a bug (long straights let
    /// cars reach cruise, and the 12 N steering clamp can't corner above
    /// ~1.7 m/s).
    static let smallCurveRadius: Float = 0.4
    static let gripMargin: Float = 1.1
    static func corneringGrip(_ chassis: ChassisClass, _ tires: TireType) -> Float {
        let top = maxSpeed[chassis]! * tireSpeedFactor[tires]!
        return chassisMass[chassis]! * top * top
            / smallCurveRadius * gripMargin * tireGripFactor[tires]!
    }

    // MARK: Tire performance

    /// Tires are the track-choice tradeoff: slicks trade grip for top speed,
    /// grippy trades top speed for grip, standard is the 1.0 baseline (so
    /// "Balanced + Standard clears the loop" — RaceCore README — still holds).
    /// Slicks let the light chassis clear the loop (4.2 → 4.54 vs the 4.4
    /// bar). Grippy stays at 1.0: its high tire friction ALREADY bleeds the
    /// most speed in contact-heavy pieces (loop normal force), and sim
    /// drills showed even a 0.97 factor sends heavy+grippy under the
    /// practical loop entry speed — 4 straight loop deaths, all lives lost.
    /// Grippy's cost is physical; don't stack a numeric one on top.
    static let tireSpeedFactor: [TireType: Float] = [
        .standard: 1.0, .slickRacing: 1.08, .grippyOffroad: 1.0,
    ]
    /// Multiplies corneringGrip (already scaled to the tire's own top speed).
    /// Slicks stay at 1.0: their cornering risk comes from boost overspeed
    /// at a higher absolute speed, and anything below 1 flirts with the
    /// "flies off without boosting" bug. Grippy holds most boosted corners.
    static let tireGripFactor: [TireType: Float] = [
        .standard: 1.0, .slickRacing: 1.0, .grippyOffroad: 1.35,
    ]

    // MARK: Loop motor

    /// Kid-first guarantee: every car makes it through every loop. Real
    /// Hot Wheels sets cheat the same way — powered booster wheels grab
    /// the car and fling it around. While a car is on a loop piece and
    /// slower along the lane than this, the motor pushes. Deliberately
    /// LOW: the ring rides best as a slow crawl (traced clean at
    /// 1.2–2.9 m/s), and a motor that held 4.6 through the climb sent the
    /// car off the ring top at 5.9 m/s — backwards over the start gate.
    /// Faster cars keep their own physics; the motor only rescues.
    static let loopCarrySpeed: Float = 3.0
    /// A car FASTER along the lane than this inside a loop gets braked by
    /// the same motor — entering the ring at cruise (5.5) flung the heavy
    /// chassis off the top without any boost. The slot grips both ways:
    /// loops normalise everyone into the 3–4 m/s band that rides clean.
    static let loopSpeedCap: Float = 4.0
    /// Motor/brake strength as an acceleration (× car mass → force).
    /// ~2.5 g: comfortably beats gravity + tire friction on the climb for
    /// every chassis, gentle enough that the ride still reads as physics.
    static let loopMotorAccel: Float = 25

    // MARK: Boost

    /// Boost is HELD, not tapped: the meter charges to 1 (full power), keeps
    /// charging to 2 at half rate (overcharge — waiting pays), and burns
    /// down while the button is down. Sustained thrust, not an impulse, so
    /// the length of the hold is the skill.

    /// Sustained boost acceleration, m/s², at full ramp. The chassis knob
    /// the kid tunes in the garage: the muscle car is built around the
    /// bottle (biggest shove), the drift car trades it for handling.
    /// Sized so terminal boosted speed lands well under
    /// `maxSpeed × speedCeilingFactor` — clip that clamp and boost reads
    /// as a dead button (RailFollowerTests.boostStaysUnderTheSpeedClamp).
    static let boostAccel: [ChassisClass: Float] = [
        .heavyMuscle: 8,
        .balancedFormula: 5.5,
        .superlightDrift: 3.5,
    ]
    /// Extra thrust at the sustained hill pitch; the last two road tiles
    /// before a loop blend toward the ring's stronger climbing pull. Ignore
    /// near-level seams at both ends (rise per metre, not a slope angle).
    static let boostClimbFloor: Float = 0.08
    static let boostClimbPitch = sin(hillRunSlope)
    static let boostHillGain: Float = 0.55
    static let boostLoopGain: Float = 1.0
    static let boostLoopRunUp: Float = 1.6
    /// m/s of extra headroom in the pinned loop motor's braking band,
    /// scaled by actual thrust. No change to the rescue floor or hard cap.
    static let boostLoopHeadroom: Float = 0.85
    /// Seconds for the meter to charge 0 → 1 (full power).
    static let boostChargeTime: Float = 8
    /// Overcharge ceiling — 2 = two full bottles' worth of burn time.
    static let boostMaxCharge: Float = 2
    /// Charge rate above 1, as a fraction of the normal rate. Half speed:
    /// overcharging costs more track than it gives back, so it's a choice.
    static let boostOverchargeRate: Float = 0.5
    /// Seconds of burn one full meter buys — the depletion rate.
    static let boostDrainTime: Float = 2.5
    /// A tap burns this long if enough charge remains, so a stab of the button is
    /// still a real (small) boost rather than a single-frame nothing.
    static let boostMinDuration: Float = 0.5
    /// Thrust ramps from half to full over this long: hold longer,
    /// accelerate harder.
    static let boostRampTime: Float = 1.0
    /// The controller heartbeats "still holding" over the unreliable
    /// channel; the boost keeps burning this long after the last packet.
    /// Wide enough to ride out a few dropped packets, short enough that
    /// letting go stops the burn on the same breath.
    static let boostHoldGrace: Float = 0.35

    // MARK: Race robustness

    /// A frame longer than this is a stall (asset/shader warmup); the race
    /// rolls cars back to their pre-stall poses because one stalled frame
    /// integrates seconds of physics and teleports moving cars off the
    /// lane. Above the Simulator's chuggy-but-normal ~0.1 s frames.
    static let hitchRollbackThreshold: Double = 0.2

    /// The race clock, rail driver and race rules must advance together.
    /// Free physics still receives the raw delta to detect hitch rollback.
    static let maximumRailStep: TimeInterval = 0.1
    static func raceDelta(_ frame: TimeInterval, pinned: Bool) -> TimeInterval {
        pinned ? min(frame, maximumRailStep) : frame
    }
    /// Crossing radius around the last waypoint that counts as finishing.
    /// 0.4 missed a 5 m/s car between frames at low frame rates.
    static let finishCatchRadius: Float = 0.7

    /// Precompute once per course. Ease across both shoulders; adjoining
    /// moulds stay at full weight instead of pumping at every tile edge.
    /// Buried hills keep their tunnel shot and never cue an overhead view.
    static func hillCameraWeights(_ layout: TrackLayout) -> [Float] {
        let starts = layout.lanes.pieceStartIndices
        var weights = Array(repeating: Float.zero, count:layout.lanes.center.count)
        let fade = 12
        for (i,piece) in layout.pieces.enumerated() {
            let delta = piece.definition.elevationDelta
            guard delta != 0, min(piece.entryLevel,piece.entryLevel + delta) >= 0 else { continue }
            let first = starts[i]
            let last = i+1 < starts.count ? starts[i+1] : weights.count - 1
            for j in max(0,first-fade)..<min(weights.count,last+fade+1) {
                let t = 1 - Float(max(0,first-j,j-last)) / Float(fade)
                weights[j] = max(weights[j],t * t * (3 - 2 * t))
            }
        }
        return weights
    }

    /// Cue a low shot down the lower road BEFORE reaching a flying
    /// junction. A physics ray alone reacts too late, especially while
    /// easing down from a high shot, and cannot see cosmetic posts.
    struct Underpass {
        let center: SIMD3<Float>
        let alongX: Bool

        var eyeOffset: SIMD3<Float> { alongX ? [-1.25, 0.29, 0] : [0, 0.29, -1.25] }

        func weight(at p: SIMD3<Float>) -> Float {
            let v = simd_abs(p - center)
            let sideways = alongX ? v.z : v.x
            let ahead = alongX ? v.x : v.z
            return (1 - simd_smoothstep(0.15, 0.38, v.y))
                * (1 - simd_smoothstep(0.15, 0.50, sideways))
                * (1 - simd_smoothstep(1.50, 2.65, ahead))
        }
    }

    static func underpasses(_ layout: TrackLayout) -> [Underpass] {
        guard layout.trackFinish == WorldCourses.finish else { return [] }
        let flat = layout.pieces.filter { $0.definition.type == .straight }.map { ($0, $0.worldFootprint) }
        var shots: [Underpass] = []
        for (span, a) in flat where span.entryLevel > 0 {
            for (road, b) in flat where road.entryLevel == 0 {
                guard span.entryPosition.y - road.entryPosition.y > 0.79,
                      abs(cos(road.entryYaw - span.entryYaw)) < 0.001,
                      a.minX < b.maxX - 0.01, a.maxX > b.minX + 0.01,
                      a.minZ < b.maxZ - 0.01, a.maxZ > b.minZ + 0.01 else { continue }
                let alongX = abs(sin(road.entryYaw)) > 0.99
                let x = alongX ? span.entryPosition.x : road.entryPosition.x
                let z = alongX ? road.entryPosition.z : span.entryPosition.z
                let point = SIMD3<Float>(x, road.entryPosition.y, z)
                if !shots.contains(where: { simd_distance($0.center, point) < 0.01 }) {
                    shots.append(Underpass(center: point, alongX: alongX))
                }
            }
        }
        return shots
    }

    /// Waypoints of lead-in before a loop where the chase camera starts
    /// swinging to its 3/4 side angle, so the loop reads as a circle rather
    /// than the edge-on wall it is from straight behind. ~2 m at 0.1 spacing.
    static let loopCamLead: Int = 20

    /// Frame a loop across its local axes, not the fixed world X direction.
    /// Choose the side nearest the default (-Z) chase. A quarter turn of
    /// track must not turn the camera's view of the ring into a solid wall.
    static func loopCameraOffset(entryLeft: SIMD3<Float>, distance: Float) -> SIMD3<Float> {
        var side = SIMD3<Float>(entryLeft.x, 0, entryLeft.z)
        if simd_length_squared(side) < 0.0001 { side = [1, 0, 0] }
        side = simd_normalize(side)
        let flip = abs(side.z) > 0.01 ? side.z > 0 : side.x < 0
        if flip { side = -side }
        let oblique = SIMD3<Float>(side.z, 0, -side.x)
        return (side * 1.04 + oblique * 0.22 + SIMD3<Float>(0, 0.32, 0)) * max(1.9, distance)
    }

    /// Hold the ring in frame while the car runs around it. Looking
    /// directly at the car here cuts off the far half at the apex and foot.
    static func loopFocus(_ points: [SIMD3<Float>], range: ClosedRange<Int>,
                          index: Int, fraction: Float = 1, pack: SIMD3<Float>) -> SIMD3<Float> {
        let entry = max(0, range.lowerBound - 1)
        let exit = min(points.count - 1, range.upperBound - 1)
        guard exit > entry else { return pack }
        let foot = (points[entry] + points[exit]) / 2
        let top = points[entry + (exit - entry) / 2]
        let center = SIMD3<Float>(foot.x, (foot.y + top.y) * 0.5, foot.z)
        // A waypoint can take several frames to cross: pull the aim from
        // its actual sub-segment location, not a staircase of 20 steps.
        let remaining = Float(entry - index + 1) - fraction
        let weight = 1 - simd_smoothstep(0, Float(loopCamLead), remaining)
        return pack + (center - pack) * weight
    }

    /// A short straight can be within both loops' shot windows. The regular
    /// ease-out never runs there: preserve only the discontinuity at handoff
    /// and let it decay, without adding lag to normal in-ring tracking.
    struct LoopAim {
        private var ring: Int?
        private var previous = SIMD3<Float>.zero
        private var residual = SIMD3<Float>.zero

        mutating func resolve(_ target: SIMD3<Float>, entry: Int?, dt: Double) -> SIMD3<Float> {
            if entry == nil {
                residual = .zero
            } else if ring != nil && entry != ring {
                residual = previous - target
            }
            ring = entry
            residual *= 1 - RaceTuning.loopEase(dt: dt, rate: RaceTuning.loopSwingRate)
            previous = target + residual
            return previous
        }
    }

    /// Smooth camera timing in seconds so a slow device still swings
    /// into place during the approach, before the first vertical section.
    static func loopEase(dt: Double, rate: Float) -> Float {
        1 - exp(-rate * Float(min(max(dt, 0), maximumRailStep)))
    }
    static let loopSwingRate: Float = 6
    static let loopFollowRate: Float = 5

    /// Driver's-eye camera, scaled off the car's own body so a monster truck
    /// sits high and a formula car low. Eye = above the centre, about where
    /// the seated driver's head is; nose = forward of it, past the driver's
    /// own head so the kid sees track instead of a haircut.
    ///
    /// Eye height in car heights (recovered from `CarComponent.rideHeight`),
    /// tuned on the monster truck (the tallest
    /// car, and the one whose own body most fills the frame): 0.45 buried
    /// the bottom half of the screen in hood, 0.55 left a 9% sliver.
    static let driverCamEyeRatio: Float = 0.52
    /// Nose offset is in car LENGTHS, not heights. Heights vary 2:1 across the
    /// roster (speedster 0.075, monster truck 0.15) while every model is the
    /// same 0.175 long — so a height-scaled nose put the tall cars' camera out
    /// past their own bumper, with the whole hood behind the lens.
    static let driverCamNoseRatio: Float = 0.18
    /// Look farther down the course without moving the driver's eye point.
    /// The raised tvOS seat needs more nose-down tilt than the touch layout.
    static let driverCamPitch: Float = 0.14 - 22 * .pi / 180
    static let tvDriverCamPitch: Float = 0.31 - 22 * .pi / 180
    /// At the flag the camera leaves the cockpit and frames the finish, with
    /// the pack pushed this far off-centre (in units of the camera's distance
    /// from the pack) so the results panel can dock beside them instead of on
    /// top of them. The whole point is watching the loser fall apart.
    static let finishCamSideBias: Float = 0.22
    /// …and closes in, because the whole race just ended and the wreck is
    /// small: the chase distance is sized for two cars in motion, not for
    /// looking at one that has come apart.
    static let finishCamZoom: Float = 0.7

    /// Near clip, metres. RealityKit's 0.01 default is life-sized: at toy
    /// scale the hood is 5–20 mm from the driver's eye, so the default plane
    /// sliced it — and every wobble popped the slice in and out of view.
    static let driverCamNear: Float = 0.004

    /// Chase cam: how long track may sit between the camera and the cars
    /// before the camera goes looking for a spot it can see them from,
    /// seconds. Plus the ~1 s ease into that spot, that lands well under the
    /// 5 s the view may ever be lost.
    static let camBlockedGrace: Double = 3
    /// Where to look, in order: (yaw around the pack, height, distance) with
    /// the last two as multiples of the chase distance. Climb over it, duck
    /// under it, then walk around it — the first clear spot wins. Lifting
    /// alone isn't enough: half the time the cars are UNDER the deck that's
    /// in the way, and climbing puts more track between you and them.
    static let camEscapes: [SIMD3<Float>] = [
        [0, 1.5, 1.0],          // straight up and over
        [0, 0.08, 0.8],         // down under the deck, in close
        [.pi / 2, 0.4, 1.0],    // round one side…
        [-.pi / 2, 0.4, 1.0],   // …or the other
        [.pi, 0.4, 1.0],        // head-on
        [0, 2.6, 1.5],          // last resort: high and wide
    ]
    /// Per-frame blend into an escape spot, 0…1 — three times the chase
    /// cam's own drift, so getting the cars back on screen takes under half
    /// a second once the search has picked somewhere.
    static let camEscapeEase: Float = 0.12
    /// Apple TV remote camera peek: one touchpad swipe orbits the chase cam
    /// this many radians (~14°) or lifts/drops it this many metres. The nudge
    /// eases back to the auto-cam by this per-frame factor (~0.3 left after a
    /// second at 60 fps), so a swipe is a peek, not a takeover.
    static let camNudgeYawStep: Float = 0.25
    static let camNudgeHeightStep: Float = 0.6

    /// Lobby attract camera: with no car on the track (waiting for iPads to
    /// join), the chase cam slowly orbits the empty themed arena so there's a
    /// living scene behind the lobby. Slow enough (~52 s/loop) to be calm, not
    /// dizzying. `lobbyFootprint` is a small centred box so the trackside props
    /// (spinning coins, toy clutter) scatter around the origin the orbit circles.
    static let lobbyCamSpin: Float = 0.12    // radians/second
    static let lobbyCamRadius: Float = 7
    static let lobbyCamHeight: Float = 3
    static let lobbyFootprint = FootprintRect(minX: -3, minZ: -3, maxX: 3, maxZ: 3)
    /// Seconds each real starter track lingers in the lobby attract parade
    /// before the next one spawns in.
    static let lobbyTrackDwell: Float = 9

    // MARK: Destruction & respawn (PRD §3.3 five-chance system)

    /// Car is destroyed when it falls this far below the track plane, metres.
    static let destructionFallDepth: Float = 1.0
    /// …or makes no net progress: a car that hasn't moved `stuckRadius`
    /// from its anchor within `stuckTime` is stuck no matter its
    /// instantaneous speed — speed thresholds kept being dodged by cars
    /// wobbling in place at ~0.2 m/s forever (sim drills).
    static let stuckRadius: Float = 0.5
    static let stuckTime: Float = 3
    /// …or upside-down for this long.
    static let flippedTime: Float = 3
    static let respawnDelay: Float = 2
    /// Debris entities despawn after this many seconds.
    static let debrisLifetime: Float = 3
    static let debrisCount = 6
    /// Pre-warmed pool cap (P7): 3 simultaneous crashes' worth; a crash
    /// while the pool is empty just spawns fewer chunks.
    static let debrisPoolSize = 18
    /// Random impulse magnitude range for debris chunks, N·s.
    static let debrisImpulse: ClosedRange<Float> = 0.05...0.25

    // MARK: Breakdown show (losers cross the line, then fall apart)

    /// Pause between the results appearing and the first breakdown, seconds
    /// — the finish has to read before the comedy starts.
    static let breakdownDelay: Float = 1.2
    /// Stagger between each wheel popping off, seconds.
    static let breakdownWheelStagger: Float = 0.35
    /// Random impulse magnitude range for popped wheels, N·s.
    static let breakdownWheelImpulse: ClosedRange<Float> = 0.03...0.12
    /// How far the wheel-less body drops onto the deck, metres, and the
    /// lopsided roll it settles at, radians.
    static let breakdownSag: Float = 0.035
    static let breakdownSagRoll: Float = 0.10
    /// Sputter hops: metres of bounce, rad/s, and how long the car coughs
    /// before the flop.
    static let breakdownSputterAmplitude: Float = 0.02
    static let breakdownSputterRate: Float = 16
    static let breakdownSputterSeconds: Float = 1.8
    /// The flop: how far over on its side the sputterer ends up, radians.
    static let breakdownFlopRoll: Float = 1.25

    // MARK: AI opponent (PRD §6.4)

    /// Easy AI: probability per second of firing a full boost meter.
    static let aiEasyBoostChancePerSecond: Float = 0.25
    /// Hard AI refuses to boost if a loop appears within this many pieces ahead.
    static let aiLoopLookaheadPieces = 2

    // MARK: AI rubber band (the kid's win rate)
    //
    // The bot no longer just races — it PACES. Every race it rolls for
    // whether it's allowed to win, then rubber-bands itself to hover just
    // behind (or just ahead of) the kid's car, so the finish is always a
    // photo finish and the winner is the roll, not a stat table. Boost
    // policy above still decides where it spends its meter, so easy and
    // hard still look different on the way round.

    /// Chance the bot is allowed to take the race, per difficulty — the
    /// kid asked for "I win basically always on easy, most of the time on
    /// hard". 0.01 = the kid wins 99 races in 100.
    static let aiWinChance: [AIDifficulty: Float] = [
        .easy: 0.01, .medium: 0.10, .hard: 0.10,
    ]
    /// Where the bot tries to sit, in fractions of the lane: this far
    /// behind the kid on races it must lose, this far ahead on the ones
    /// it's allowed to win. Small = photo finish, and small enough that a
    /// lead change still happens several times a lap.
    static let aiTrailMargin: Float = 0.03
    static let aiLeadMargin: Float = 0.03
    /// How hard the bot corrects toward that gap: pace multiplier per
    /// fraction-of-lane of error. 6 closes a 5% gap at ~1.3× pace.
    static let aiRubberBandGain: Float = 6
    /// Clamp on the correction. The floor keeps a losing bot moving (a
    /// crawling opponent is no fun to beat); the ceiling keeps a winning
    /// one from teleporting away when the kid wrecks.
    static let aiPaceRange: ClosedRange<Float> = 0.55...1.35

    // MARK: Drivers & reactions (Phase 6)

    /// Quaternius rig exports at 5.54 m tall; drivers ride hip-deep in the
    /// chassis (legs hidden inside the body — no seated pose needed).
    static let driverSourceHeight: Float = 5.54
    /// Driver height as a fraction of the car's visual height.
    static let driverHeightRatio: Float = 0.9
    /// How far below the car's roofline the driver sinks (fraction of car height).
    static let driverSinkRatio: Float = 0.5
    /// Car models with a CLOSED cab — a driver sunk into these pokes out
    /// through the roof, so CarFactory seats nobody (they're driving
    /// inside, you just can't see them). Verified by rendering every
    /// body-shop GLB: the rest are open-cockpit/open-top.
    /// Hand-placed decoration cap — enough for a whole toy town, small
    /// enough that the TV keeps its frame rate.
    static let maxSceneryItems = 80

    // MARK: World themes (shared with Features/Arena/ArenaEnvironment)

    /// The auto-dealt themes, in wire order — a track with no picked world
    /// hashes into THESE four only, so appending new worlds can't re-theme
    /// existing tracks. Lives here (not ArenaEnvironment) because
    /// RaceSession also needs to resolve a track's world (groundless
    /// tracks lose their support legs) and Core can't see Features.
    static let hashedThemeNames = ["candy", "day", "sunset", "space"]

    /// Worlds with no ground: the track floats (no visual floor, no
    /// support legs), only the invisible physics floor remains.
    static let groundlessThemes: Set<String> = ["space"]

    /// The world a blueprint actually races in: the picked name, else the
    /// trackId byte-sum hash over the auto-dealt four.
    static func resolvedThemeName(_ name: String?, for trackID: UUID?) -> String {
        if let name { return name }
        guard let trackID else { return "day" }   // lobby default
        let sum = withUnsafeBytes(of: trackID.uuid) { bytes in
            bytes.reduce(0) { $0 + Int($1) }
        }
        return hashedThemeNames[sum % hashedThemeNames.count]
    }
    static let closedCabModels: Set<String> = [
        "race-future", "sedan-sports", "suv", "truck",
        "vehicle-monster-truck", "vehicle-racer", "vehicle-racer-low",
        "vehicle-truck",
        // Around-town rides — all boxed cabs. (The tractor stays open:
        // its driver perches on the seat, which is the whole charm.)
        "taxi", "police", "ambulance", "firetruck", "garbage-truck",
        "delivery", "van", "sedan", "suv-luxury", "hatchback-sports",
    ]
    /// Head JOINT (neck top) height as a fraction of the rig's source
    /// height — the dress-up wardrobe's bind-pose fallback anchor when
    /// HeadPinSystem can't find the skinned joint. Matches the reaction
    /// cam's bust framing.
    static let driverHeadHeightRatio: Float = 0.82
    /// Head radius as a fraction of the rig's source height.
    static let driverHeadRadiusRatio: Float = 0.068
    /// Reaction states hold at least this long so the PiP never flickers.
    static let reactionMinHold: Float = 0.4
    /// Event reactions (boost push-back, crash facepalm) play this long.
    static let reactionOverrideHold: Float = 1.5
    /// Yaw rate (rad/s) that reads as "leaning into a turn".
    static let reactionSteerThreshold: Float = 0.8
    /// Brace when a loop is closer than this many seconds at current speed.
    static let loopBraceLookahead: Float = 0.5
    /// PiP bust rolls up to this many radians into a full-rate turn.
    static let reactionLeanAngle: Float = 0.3
    /// Per-second blend rate for the PiP's smoothed lean/speed readouts.
    static let reactionMotionSmoothing: Float = 8

    // MARK: Reaction-cam cockpit

    /// The PiP steering wheel swings this many radians at full lean. Well
    /// past the car's own roll (reactionLeanAngle) — a real wheel turns far
    /// more than the car does, and the exaggeration is what reads at 180 pt.
    static let cockpitWheelAngle: Float = 1.0
    /// Wheel radius as a fraction of the PiP's width. Bigger than the PiP so
    /// only the top arc shows — the rest sits below the driver's chest.
    static let cockpitWheelRadiusRatio: Float = 0.233
    /// Wheel centre below the PiP's bottom edge, fraction of height. Deep
    /// enough that only the top arc shows across the driver's chest — any
    /// higher and the rim cuts across their face.
    static let cockpitWheelCenterY: Float = 0.898
    /// How far the key light on the driver's face is washed toward white
    /// before it hits them. Straight `daylight` is fully saturated, and a
    /// saturated key flattens the low-poly rig into single-colour slabs.
    static let cockpitKeyLightWash: Float = 0.455
    /// Spoke count per chassis — the wheel is the car's face from inside.
    static let cockpitWheelSpokes: [ChassisClass: Int] = [
        .heavyMuscle: 2,          // fat two-spoke muscle bar
        .balancedFormula: 3,      // flat-bottom formula tiller
        .superlightDrift: 4,      // skinny four-spoke drift wheel
    ]
    /// Rim thickness as a fraction of the wheel radius.
    static let cockpitWheelRimWidth: [ChassisClass: Float] = [
        .heavyMuscle: 0.30,
        .balancedFormula: 0.20,
        .superlightDrift: 0.13,
    ]
    /// Chassis whose wheel is cut flat across the bottom.
    static let cockpitWheelFlatBottom: Set<ChassisClass> = [.balancedFormula]
    /// Bottom edge of the rear window, as a fraction of the PiP's height.
    /// We're looking BACK at the driver from the hood, so what's behind them
    /// is their own seat, the rear bench, then glass — never the road.
    static let cockpitHorizonRatio: Float = 0.482
    /// How far the view through the rear glass slides on a full-lean turn,
    /// fraction of width. This is the whole sense of "we're cornering".
    static let cockpitVanishShift: Float = 0.283
    /// Scenery slabs drawn behind the glass, and how fast they slide at top
    /// speed. They travel with the car's motion — i.e. the opposite way a
    /// forward view would scroll, because we're facing the wrong way.
    static let cockpitSceneryCount = 6
    static let cockpitSceneryDrift: Float = 1.4
    /// The driver's seatback width as a fraction of the PiP — the interior
    /// is part of the car's character, so a muscle bench and a drift bucket
    /// read differently from inside.
    static let cockpitSeatWidth: [ChassisClass: Float] = [
        .heavyMuscle: 0.66,       // wide vinyl bench
        .balancedFormula: 0.42,   // narrow formula tub
        .superlightDrift: 0.36,   // skinny bucket
    ]
    /// Chassis with a roll cage barring the rear glass.
    static let cockpitRollCage: Set<ChassisClass> = [.balancedFormula, .superlightDrift]
    /// PiP camera distance and drop below the head, as fractions of the
    /// rig's own measured height — NOT of driverSourceHeight. The reaction
    /// bust is a different rig from the roster characters in the car, and
    /// body types rescale it further, so anything anchored to a constant
    /// frames a different part of a different person on each of them.
    /// How far the PiP driver is scaled so head AND torso fit the circle.
    /// This is the knob that actually works: the PiP's RealityView renders
    /// with its own automatic camera and ignores the PerspectiveCamera in
    /// the scene, so moving a camera changes nothing and scaling the rig is
    /// the only lever. Erring small is fine — too big is a face filling the
    /// glass with no room for the reaction to land.
    ///
    /// Per body type: the female roster rigs (`BodyType.scale` narrows them
    /// to ~0.8×) sit smaller in frame at the same multiplier, so they want a
    /// gentler scale and a shallower drop than the men. Tuned on the
    /// `--pip-tuner` bench, one pin per sex.
    static func cockpitBustScale(for body: BodyType?) -> Float {
        (body?.isFemale ?? false) ? 4.101 : 4.807
    }
    /// How far the scaled driver is moved down, in BODY HEIGHTS of the
    /// scaled rig (see DriverPoser.applyFraming) — scale is about the rig's
    /// FEET, so growing them pushes the head out of the top of the circle
    /// and this puts it back. Body heights rather than metres so one number
    /// means the same thing on every roster character.
    static func cockpitBustLift(for body: BodyType?) -> Float {
        (body?.isFemale ?? false) ? -0.441 : -0.587
    }
    /// Camera distance as a fraction of the rig's MEASURED world height (see
    /// DriverPoser.frameOnHead). Tuned by eye against the `--reaction-cam`
    /// bench rather than derived: the measured bounds don't map to body
    /// height as cleanly as the FOV maths would suggest, so the number that
    /// matters is the one that puts head-and-torso in the circle. Erring
    /// small is fine — too close is a face filling the glass with no room
    /// for the reaction to land.
    static let cockpitCameraDistanceRatio: Float = 6.0
    static let cockpitCameraDropRatio: Float = 0.036
    /// Per-update blend for the camera chasing the posed head. Low enough
    /// that a snappy crash clip doesn't whip the framing around.
    static let cockpitHeadTrackBlend: Float = 0.22

    // MARK: Audio (Phase 6)

    static let musicVolume: Float = 0.6
    /// −8 dB ≈ ×0.4 while countdown/fanfare play (Audio/README).
    static let musicDuckFactor: Float = 0.4
    /// Engine loop per chassis (SFX-SPEC "cars racing around").
    static let engineLoopName: [ChassisClass: String] = [
        .heavyMuscle: "engine_loop_heavy",
        .balancedFormula: "car_engine_loop",
        .superlightDrift: "engine_loop_light",
    ]
    /// Engine loop playback-rate range mapped over 0…max speed (Audio/README).
    static let enginePitchRange: ClosedRange<Double> = 0.8...1.6
    static let engineGain: Double = -12   // dB, under the music/SFX
    /// The engine of the car you're SITTING IN, dB. The driver camera is
    /// bolted inside the car, so the listener sits on top of its own engine
    /// and the race mix's −12 arrives as a roar over everything else.
    static let engineGainInCar: Double = -30

    // MARK: Networking cadence

    /// RaceSnapshot broadcast rate, Hz (TV → iPads).
    static let snapshotRate: Float = 10

    // MARK: Match

    static let defaultLives = 5

    // MARK: Chassis (PRD §3.1)

    static let chassisMass: [ChassisClass: Float] = [
        .heavyMuscle: 1.6,
        .balancedFormula: 1.0,
        .superlightDrift: 0.6,
    ]
    static let chassisDrag: [ChassisClass: Float] = [
        .heavyMuscle: 0.5,
        .balancedFormula: 0.3,
        .superlightDrift: 0.15,
    ]
    static let chassisModelName: [ChassisClass: String] = [
        .heavyMuscle: "vehicle-monster-truck",   // converted in Phase 2 (CarFactory)
        .balancedFormula: "vehicle-racer",       // converted in Phase 2
        .superlightDrift: "vehicle-speedster",   // already in Resources/Models3D
    ]

    // MARK: Tires (PRD §3.1 table ÷ 24)

    // Cars are sliding boxes, not rolling wheels — at the PRD's grip values
    // static friction beats the drive force and nothing moves. First scaled
    // ÷8; sim drills then showed loop normal force (m·v²/r ≈ 100 N for the
    // monster truck) made grippy's 0.13 burn ~13 N against a 16 N drive —
    // heavy+grippy STALLED mid-loop every run and stuck-destructed. ÷3 more
    // keeps the slick<standard<grippy spread while loop friction stays a
    // fraction of drive force.
    static let tireStaticFriction: [TireType: Float] = [
        .standard: 0.035, .slickRacing: 0.02, .grippyOffroad: 0.045,
    ]
    static let tireDynamicFriction: [TireType: Float] = [
        .standard: 0.025, .slickRacing: 0.015, .grippyOffroad: 0.04,
    ]
    static let tireRestitution: [TireType: Float] = [
        .standard: 0.1, .slickRacing: 0.05, .grippyOffroad: 0.15,
    ]
}
