# Core/Models/ — domain types & wire protocol (Phase 1)

Files to create
- `PlayerInfo.swift` — `id: UUID`, `name`, `deviceRole`.
- `CarDesign.swift` — `chassis: ChassisClass`, `tires: TireType`, `paint: PaintSpec (colorHex, finish: metallic|glossy|matte)`, `id`, `name`. Plus `ChassisClass`/`TireType` enums exposing `mass`, `dragCoefficient`, `modelName`, friction/restitution (values read from `RaceTuning`).
- `DriverProfile.swift` — helmet/suit colors, skinTone, hair, name.
- `TrackBlueprint.swift` — `trackId`, `lanes`, ordered `[SegmentSpec]` where `SegmentSpec = { index, type: PieceType }`. **No rotation field** — orientation is derived by `TrackLayoutSolver` (v1 PRD had explicit rotations; deriving kills invalid-data bugs).
- Hand-placed `SceneryItem` values, unlike track segments, have an explicit position and yaw. Their optional `finish` is a string, not a required enum: unpainted items still omit the key and unfamiliar finishes render with default colors.
- `MatchConfig.swift` — mode (solo/onePlayer/twoPlayer/test), laps, lives (default 5), aiDifficulty.
- `RaceState.swift` — `RaceSnapshot` (per-car: progress, speed, boostMeter, livesLeft, lane; raceClock, phase), `RaceEvent` enum (countdownTick, carDestroyed, respawned, finished, blueprintRejected(reason)).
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

| Environment | Starter | Pieces | Route |
|---|---|---:|---|
| Candy | Sugar Twist | 22 | Opposite loops flank a candy lane before the tight double turn home. |
| Sunny Day | Sunbeam Sprint | 26 | A speed bump, a dogleg and a flagged jump on the long return straight. |
| Sunset | Afterglow | 26 | Climb the far ridge, descend through a left turn, then roll into the final loop. |
| Space | Binary Orbit | 25 | Two orbital rings, a portal across open space and a floating return climb. |
| Big City | Skyline Express | 32 | Race underneath the expressway before climbing back across the city. |
| Hometown | School Run | 27 | Follow the neighborhood switchbacks past the houses and speed bump. |
| Park | Clover Chase | 21 | Two rounded lobes and a tight hairpin wind through the trees. |
| Speedway | Pit Lane Rush | 25 | A backstretch jump across the grandstands leads into a staggered finish. |
| Castle | Drawbridge | 27 | A rampart run takes the high road past twin towers and down into a hairpin. |
| Winter | Snowdrift | 27 | Climb the snow ridge, swoop around the summit and drop into a winding runout. |
| Pirate Cove | Treasure Hook | 24 | Jump into the cove, circle the ship and turn into the loop at the tip of the hook. |
| Spooky | Phantom Passage | 23 | Dip into a tunnel, warp across the graveyard and cross a ghost straight into a loop. |
| Putt-Putt | Windmill Bend | 24 | A narrow slalom, a bump and a long bend around the windmill. |
| Snack Land | Double Scoop | 24 | A pair of opposing loops gives way to a second hairpin and a hop. |
| Construction | Hard Hat Heights | 29 | Two successive climbs, a high corner and a return across the first straight. |
| Campground | Firefly Trail | 24 | A winding forest route curves around a campsite and a canoe. |
| Canyon | Mesa Plunge | 35 | A six-level bridge crosses the approach before a long drop and a final jump. |

When adding a world, give it an unused ID, add its route here and to the editor tour UI test. `WorldStarterTests` compares the shipped registries, loads the real landmark meshes to measure their bounds, checks flyover supports and camera coverage, drives the two demo cars down both rails and persists independently painted copies.
