# Core/Models/ — domain types & wire protocol (Phase 1)

Files to create
- `PlayerInfo.swift` — `id: UUID`, `name`, `deviceRole`.
- `CarDesign.swift` — `chassis: ChassisClass`, `tires: TireType`, `paint: PaintSpec (colorHex, finish: metallic|glossy|matte)`, `id`, `name`. Plus `ChassisClass`/`TireType` enums exposing `mass`, `dragCoefficient`, `modelName`, friction/restitution (values read from `RaceTuning`).
- `DriverProfile.swift` — helmet/suit colors, skinTone, hair, name.
- `TrackBlueprint.swift` — `trackId`, `lanes`, ordered `[SegmentSpec]` where `SegmentSpec = { index, type: PieceType }`. **No rotation field** — orientation is derived by `TrackLayoutSolver` (v1 PRD had explicit rotations; deriving kills invalid-data bugs).
- Hand-placed `SceneryItem` values, unlike track segments, have an explicit position and yaw. Their optional `finish` is a string, not a required enum: unpainted items still omit the key and unfamiliar finishes render with default colors.
- `MatchConfig.swift` — mode (solo/onePlayer/twoPlayer/test), laps, lives (default 5), aiDifficulty.
- `RaceState.swift` — `RaceSnapshot` (per-car: progress, speed, boostMeter, livesLeft, lane; optional elapsedTime, finishTime and lateralOffset; raceClock, phase), `RaceEvent` enum (countdownTick, carDestroyed, respawned, finished, blueprintRejected(reason)).
- `GameMessage.swift` — the enum from ARCHITECTURE.md §Key protocols; version field `protocolVersion: Int` in `hello` for forward compat.
- `SwiftDataRecords.swift` — `@Model` wrappers (`CarDesignRecord`, `TrackBlueprintRecord`, `DriverProfileRecord`, `KidProfileRecord`) storing the Codable structs as JSON blobs (simplest, migration-proof). iPad-only usage. `DriverProfileRecord.ownerProfileID` links characters to their kid profile (nil = pre-profile orphan, never shown); `KidProfileRecord.lastUsedDriverID` remembers who's racing.

C-series additions (character creation — `Documents/CHARACTER-SPEC.md`)
- `DriverProfile` grew hair/eye/pants colors, hat, glasses, and faceDrawingPNG — all optional so old JSON decodes. `CarDesign.driver: DriverProfile?` carries the character over the wire inside the design (stamped by `AppModel.stampedRaceDesign()`).
- `DriverPalette.swift` — every editor swatch, the rig's 32×32 stripe-row ranges, and `nearest(hex:in:)` snapping (shared by the editor and the camera lookalike).
- `KidProfile.swift` — the local "Who's playing?" profile {id, name, colorHex}.
- `StarterPresets.swift` — the ready-on-first-launch lineup: 7 preset tracks (serpentine sprints, 20/27/35/42/50/60/75 pieces, loop or jump in every track from #3 on), 10 preset cars, 5 preset characters. Fixed UUIDs (`90000000-…` tracks, `CA90…` cars, `DA90…` characters) keep selection identity stable. Lengths + thrill rule asserted in `StarterPresetTests`.
- `TrackBlueprint.starters` puts the Skyweaver and Midway Dash showcases ahead of `presets` in the builder and race draft. Keep numbered races on `presets` to retain their original IDs and order.

Tests (`Hot Wheels v HumanTests/ModelTests.swift`): Codable round-trips for every message case; blueprint JSON matches PRD §4 sample; enum raw-value stability (wire compat).

`SegmentSpec.wideLoop` marks newly placed two-lane loops. A missing flag on the original loop case means the compact original, so an older route's ports and all subsequent placements are preserved through edits and saves. `TrackBlueprint.trackFinish` selects additional snap-on landmarks independent of track ID. All pieces share one deck finish.

## Paint on the wire

Optional `TrackBlueprint.roadStyle` sets a uniform default for the road, guards, support structures, line pattern and decal. Optional `SegmentSpec.roadOverride` stores a complete local look. Missing keys preserve historical saves: uniform orange plastic, the original supports, no extra lines and stock Auto marks. Absent overrides inherit any new default; copying a track still creates an independent record ID.

## World Tour

`WorldCourses.swift` authors one named starter for every entry in `ArenaEnvironment.themes`. The 17 courses follow the two showcases and seven numbered races in `TrackBlueprint.starters`. The course UUID suffix is permanent; it is **not** derived from the current order. Each entry uses ordinary editable segments, a single two-lane palette, and placed scenery. Warp exits are measured from the approach's solved exit, not a fixed world axis. The environment still supplies its own ambient scenery.

When adding a world, give it an unused ID, add its route here and to the editor tour UI test. `WorldStarterTests` compares the shipped registries, loads the real landmark meshes to measure their bounds, checks flyover supports and camera coverage, drives the two demo cars down both rails and persists independently painted copies.

### Expanded courses

The courses use the same IDs and themes, not an additional tier of tracks. The selector still matches the **entire** original blueprint before switching routes; a previously saved shorter course is not replaced. One continuous paint finish per starter is the default; save a fork to change paint, decals or individual pieces.

Drivable metres use the solver's sampled centreline through the stunts, including jump ramps but excluding the non-driven span between paired portals. Multipliers compare to the first World Tour release, 9562b3d. Flyovers count distinct crossing sites, not overlapping rectangles at the seams.

| World | Track | Original m | Now m | Ratio | Pieces | Flyovers | Route |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| Candy | Sugar Twist | 26.71 | 53.98 | 2.02× | 54 | 1 | Opposing loops, the first flyover and a hop on the way home. |
| Sunny Day | Sunbeam Sprint | 19.99 | 62.76 | 3.14× | 72 | 0 | Two small ridges, speed bumps and a rightward loop. |
| Sunset | Afterglow | 25.69 | 83.80 | 3.26× | 91 | 1 | Three separate climbs, twin loops and a crossing at sunset. |
| Space | Binary Orbit | 30.68 | 109.41 | 3.57× | 102 | 2 | Five orbital loops, two warp pairs and two flyovers. |
| Big City | Skyline Express | 26.59 | 99.09 | 3.73× | 117 | 1 | A looping elevated expressway with three climbs and a crossing. |
| Hometown | School Run | 20.42 | 71.76 | 3.51× | 91 | 1 | School-zone speed bumps and an overpass; no inversions. |
| Park | Clover Chase | 17.96 | 63.84 | 3.55× | 70 | 0 | Eleven broad sweepers through the park and a rightward loop. |
| Speedway | Pit Lane Rush | 21.05 | 78.07 | 3.71× | 89 | 2 | Two jumps and two separate crossings around the pits. |
| Castle | Drawbridge | 21.50 | 85.10 | 3.96× | 100 | 1 | Two rampart climbs, a bridge and a tunnel below the grounds. |
| Winter | Snowdrift | 22.16 | 92.58 | 4.18× | 107 | 0 | Two ski jumps, a ridge and a descent beneath the snow. |
| Pirate Cove | Treasure Hook | 24.78 | 107.37 | 4.33× | 121 | 0 | Three jumps along the shore, mirrored loops and a portal. |
| Spooky | Phantom Passage | 24.26 | 104.76 | 4.32× | 117 | 0 | Ghost sections, two warps and three descents below ground. |
| Putt-Putt | Windmill Bend | 18.93 | 91.90 | 4.85× | 105 | 1 | Twin loops, a bridge and a pair of bumps around the windmill. |
| Snack Land | Double Scoop | 27.08 | 134.65 | 4.97× | 135 | 1 | Three loops in each direction and a warp between bends. |
| Construction | Hard Hat Heights | 23.41 | 124.46 | 5.32× | 142 | 2 | A stepped ascent, two flying junctions and a dive underground. |
| Campground | Firefly Trail | 20.53 | 116.18 | 5.66× | 132 | 0 | Two jumps, two loops and an underground detour through camp. |
| Canyon | Mesa Plunge | 29.36 | 197.52 | 6.73× | 219 | 2 | Five loops, four jumps and two bridges across the approach. |


Race timing: `raceClock` is the host's shared simulation clock, **not** the winner metric. Each rail entrant's elapsed time begins as it rolls through the same start beam, and freezes at the finish arch. A nil finish time means still racing, or out if lives have expired. The final snapshot and `finished` event use that elapsed value. `lateralOffset` is signed metres to the right of the centreline. All additions to the wire payload are optional. `MatchConfig.opponentCount` selects zero through three bots with a difficulty in one-player mode (nil retains the previous one-bot behaviour); human entrants always take priority.
