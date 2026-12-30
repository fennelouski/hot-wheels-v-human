# Features/TrackBuilder/ — iPad and Apple TV 3D snap editor

Files
- `TrackBuilderView.swift` — layout: piece palette (bottom scroll), 3D scene up top with an overhead mini-map in the corner (a Button: tap toggles corner-size ↔ reading-size), toolbar. Toolbar = icon-only undo/clear/shuffle + **"Race it!"** + "Save it!". Icon-only is load-bearing, not styling: spelled out, five labelled buttons overflow an iPad in portrait and every one wraps into an unreadable stack (`Label` still hands the words to VoiceOver). "Race it!" races the blueprint *currently on the canvas* via `.racePreview` — no save required, because peeking mid-build is the point; "Save it!" is what persists the track and makes it race next.
- `TrackBuilder3DView.swift` — shared RealityKit canvas with real USDZ pieces and the selected arena world. iPad retains orbit, pinch, pan and ground hit testing. Apple TV reads optional `TVTrackControls` for camera movement, a yellow ground-placement cross and a cyan selected-piece marker. Camera fit still follows the track footprint. Async track/world/decoration rebuilds check their request key after loading, so older work cannot replace a newer edit.
- `TrackBuilderModel.swift` — shared working blueprint and validator-safe append/remove-last track editing. Segment indices stay stable until the last piece or portal pair is removed. Blueprint identity stays stable while previewing and editing; new builds and iPad saves create independent library records; TV updates use the session below. Loading restores world/theme/Empty World, portals, ghosts and scenery, and clears any held selection. Decorations have editor-only stable row identities, with move/rotate/remove-selected methods in addition to undo-last. The optional scenery finish is omitted for unpainted pieces.
- `TVTrackBuilderView.swift` — remote-native editor with permanent Pieces, Decorate, Worlds, Camera and Library inspectors. The iPad uses the original touch layout. The TV uses the shared workshop button style, persistent selected states, explicit labels, 64 pt or larger controls and separate directional focus sections.
- `TVTrackDraft.swift` — TV editing session. A placement history records successful additions only, keyed by ending piece count (portal pairs count as one action) or by decoration ID. Loading a track, starting over or saving establishes a new Back boundary. Save forks an unsaved build once. Subsequent saves update only the explicitly selected library record after checking that its title and data still match; a matching title alone never targets another record. No schema change.
- `TVTrackControls.swift` — observable, testable camera and cursor input. Cursor directions follow the camera, with 0.7 m or 0.35 m steps. Placement covers the complete track footprint plus a 30 m surrounding margin, including exits on long tracks. Camera buttons expose orbit/tilt/pan/zoom/reset; editor input never alters race physics.
- `PiecePaletteView.swift` — cards per `PieceType` (icon + name); cards gray out when appending them would fail validation (e.g. overlap) — try-validate on the fly. The row LEADS with the **Ghost** card (`circle.dashed`, `ghostToggle`): a sticky mode, not a one-shot, so a whole invisible stretch is one tap here then normal piece taps. Pieces appended while it's lit get `SegmentSpec.isGhost` and come out see-through in the builder (30%, `TrackSpawner.setOpacity`) and dashed on the mini-map — invisible only once the arena hides them. Ghosts are visuals-only: the bed, the spline and the checkpoints are identical, so the car drives the piece it can't see. **Tap a piece already on the track to flip it** (`toggleGhost(at:)`) — ghost mode is for laying a run of them, the tap is for changing your mind about one, which is most of what building actually is. The tap hit-tests the track's collision (`TrackSpawner.makeTappable`/`pieceIndex(of:)`), so it picks the right piece at any elevation and a see-through ghost is exactly as tappable as a solid one.
- `TrackCanvasView.swift` — the overhead schematic (mini-map + preset/saved thumbnails): colored segments per piece type, lane centerline, piece badges in full-size mode. Auto-fits the layout; no pan/zoom of its own — zoom = the mini-map size toggle.
- Blueprint network submission belongs to `Features/Dashboard/DashboardModel.swift`, which sends the selected ranked tracks through the existing local transport. This folder does not create another networking path.

## Apple TV interaction parity

| iPad action | Apple TV remote action |
| --- | --- |
| Tap a piece in the shelf | Select its Pieces button; invalid appends are disabled |
| Tap a placed track piece | Select its numbered row and Make ghost / Make solid |
| Pick a portal and tap the ground | Pick Portal, move the yellow target and Place here; overlap keeps the current exit and offers another try |
| Tap a placed portal exit | Select its row and Move portal exit |
| Pick a decoration and tap the ground | Pick its thumbnail, move the target and Place here |
| Tap a prop to pick up, move or spin | Pick its placed-item row, move the target or Rotate quarter turn; Remove selected is explicit |
| Drag, pinch or pan the canvas | Camera inspector buttons; Fit track restores the original framing |
| Select world / Empty World | Worlds inspector, with persistent yellow selection |
| Expand the mini-map | Enlarge map / Shrink map button |
| Load a starter or saved track | Library, available during every build rather than only on a fresh canvas |
| Save / scrap a saved track | Optional Track name, then Save in Library or the footer. Remove requires confirmation. |
| Undo / clear / shuffle / preview race | Permanent footer; clear confirms and preserves the library |

The target can move through individual buttons or a dedicated remote input mode.
In remote input mode, directions move the target, Select places it and Back
returns to the inspector. Back closes a pending placement, expanded map, alert or
race preview before it can affect the build. In the editor it removes one
addition at a time, never camera changes or loaded pieces. With no additions
left it exits to the workshop, confirming before discarding other unsaved changes.
The close button offers that exit directly. Footer Undo still allows explicitly
removing a loaded piece or reverting paint in Style. Decoration selection opens a focused placement inspector so users do
not have to navigate past every prop to reach the placement controls. Both
platforms share street/path grid snapping, portal validation, scenery limits,
local persistence and unsaved race previews. Track pieces keep their derived
orientation on both platforms; free track rotation is not an iPad capability.

`Hot Wheels v HumanTests/TVTrackBuilderTests.swift` adds eight focused checks for
identity, restored settings, selected-decoration deletion, road snapping,
non-finite portal rejection, camera-relative cursor motion, long-track reach,
and camera bounds/reset. TVTrackDraftTests covers interleaved Back history,
portal pairs, manual removals, same-name records and stale/deleted saves.
TVRemoteUITests.testTVTrackBackUndoesOnlyAdditionsAndThenReturnsHome starts
from the live profile picker; testTVTrackSaveUpdatesOnlyTheEditedLibraryRecord
checks both Save controls, then cold-reopens the edited starter by its library ID.

**Decorate mode** (the paintbrush toggle): the palette becomes the decoration box — every world's props (`DecorPaletteView`, world filter row + thumbnail row; thumbnails are pre-rendered PNGs in `Resources/Thumbs`, loaded by explicit bundle URL because named-image lookup missed loose files). Extra shelves: **Streets** (road tiles snap to the FULL 0.7 m traffic grid so hand-laid roads join the street graph; paths snap to a half tile; both place unrotated so they butt cleanly), **Cars** (16 vehicles incl. firetruck/garbage truck/tractor; placed vehicles drive: they seek the nearest road — auto grid or hand-laid — join traffic, and respawn at road starts; NO roads → they wander lazy leashed curves near the placement spot, `WanderComponent`). People placed near ANY sidewalk — hand-laid pavement (`street-square` / `city-path-*`) or a city world's road edges — walk one joined 0.35 m network (`PedestrianComponent`; road cells add a ±0.26 side offset that fades out onto hand pavement), turn around at ends instead of fading, and share the city strollers' 1-in-100 shop-visit door list (auto blocks + hand-placed `city-house/shop/skyscraper`, `SceneryPlacer.handBuildingCells`); far from pavement they keep the little patrol and **People** (mini-characters with a baked walk clip; they patrol a little line from where they're placed — `WalkerComponent`). **Barrier roads** (`street-barrier-a/b`, composed dead-end tile + roadblock): placeable NPC roads where traffic TURNS AROUND instead of fading out (`TrafficComponent.barriers`). The piece shelf ends with **Portal**: one tap appends the ring PAIR (`portalIn` + `portalOut`), then the next ground tap places the exit ring (`placePortalExit`, validator-guarded; undo removes the pair). Tracks may DIG: hillDown below ground level is legal, and while the track has buried pieces the builder forces the terrain to ~30% opacity (`GroundFadeComponent.forced`) so the kid never fights the dirt. Tap a prop → tap the ground to place (`SceneryItem` on the blueprint, capped at `RaceTuning.maxSceneryItems`); tap a placed prop to pick it up (it lifts + scales) → tap to set down, or tap the HELD prop again to spin it a quarter turn; Undo removes the last placement. While decorating, one-finger drag PANS across the ground (orbit is build-mode's gesture) — you have to reach past the track to build a town. The world strip's **Empty** card (`TrackBlueprint.worldEmpty`, additive optional) keeps the theme's sky/terrain but none of the auto-placed stuff. The ground tap point comes from `TrackBuilder3DView.groundPoint` — our own frustum cast through `cameraPose` (iOS tap gestures are 2D; the targeted gesture only says WHICH entity was hit). Placed props are tap targets only in the builder (`SceneryPlacer.spawn(tappable:)`) — the arena spawns them collision-free.

UX guardrails (kid-first): no free placement/rotation for TRACK pieces — they always attach to the open exit with auto-derived orientation (this is why the builder is simple AND why the piece list has no rotation field). Decorations are the free-placement outlet, and they're cosmetic so nothing can break. Difficulty meter = count of loop/bump/ramp pieces as `flame.fill` SF Symbols (never emoji — CLAUDE.md). Empty state shows a ghost "start gate goes here" hint.

## Midway Dash

Start from **Midway Dash** on the fresh iPad canvas or under **Library → Starter tracks** on TV. This horseshoe is fully editable and does not renumber the seven original races. Choose **Decorate → Midway** in any world to add rides, booths, path tiles and trims. Major pieces snap to the 0.7 m grid, smaller pieces to 0.35 m. Select a placed Midway piece to turn or paint it in Carnival, Lagoon or Twilight colors. On iPad, Done puts it down without moving it. Each placement stores its own finish, including when saving a copy and reopening it.

The Midway tests cover the shared geometry and shelf, independently moving parts, hit targets, paint, legacy decoding and the connected promenade. Native UI cases are in `WorkshopTryItUITests.testMidwayWorkshopAndRace` and `TVRemoteUITests.testMidwayRemotePlacementAndRace`.

## Skyweaver

Choose **Skyweaver** on the iPad starter shelf, or **Library → Skyweaver** on Apple TV, and press **Race it!** No placement is required. It is a normal editable two-lane blueprint, also available as a race draft. Midway Dash is still the short introductory alternative.

All 14 piece types appear in one 53-piece sprint. Both the workshop map and the race show one orange running surface. Trusses, ring markers, takeoff pylons and a landing target identify the stunts. Go under the viaduct, over the small bump and through the Right Loop. Climb six levels and cross above both lower straights, descend, dive into the tunnel, take the portal and jump. There are three flat landing tiles before the next turn. The Left Loop feeds back under the viaduct and through the ghost straight into the final bends. Crossings are at deck seams, between stacks of supports. The workshop fades the ground when the world loads with a buried track.

`SkyweaverTests` checks editing and persistence, deck clearance, and the actual rail step for both demo cars on each lane. `WorkshopTryItUITests.testSkyweaverRace` and `TVRemoteUITests.testSkyweaverRace` open the starter, run to results and return to the editor.

## Style

Open **Style** in either workshop. Use the arrows to move by part, or tap the actual track on iPad; in Style a tap does not ghost the piece. The viewfinder inspects its incoming joint and follows selection around the track. Tap it again to restore the overview. Swatches and print choices apply live to just the selected part. The support reset swatch restores kit colors. **Apply to Whole Track** takes the selected look as the new default for existing and future parts, removing older exceptions. **Use Track Style** clears just the selection's override. Undo in Style restores the prior paint state, including every exception cleared by a whole-track apply; the session retains up to 32 edits. Exiting Style returns Undo to normal construction behavior.

`WorkshopTryItUITests.testSkyweaverStyle` checks the editor and joint camera, then races the painted version to the result and returns. `TVRemoteUITests.testSkyweaverStyle` uses the real focus engine to apply and undo a complete scheme.

## Pick a World / Worlds

On a fresh canvas, choose a named world and press **Race it!**. The iPad strip shows a map and the race title; the TV inspector shows the world and title. Surprise samples the four original random worlds. **Blank Track** explicitly starts a new, empty sandbox under the selected sky. The existing **Empty** toggle only disables automatic dressing; it does not remove the user's decorations.

An untouched World Tour course can be previewed and swapped. An edit, a saved fork or a different starter turns the world control back into a scenery selector. Comparing the full blueprint as well as its ID prevents losing local edits. Use the Library or the fresh-canvas shelf for explicit replacements. A new course ID re-seeds the builder's ambient dressing. On the five sculpted World Tour themes, moving scenery, changing the course outline or moving a portal also re-carves the ground after 110 ms without further edits. Paint, selection, orbit and zoom do not re-carve it. Other themes retain the original mat.

`coursePose` fits the World Tour routes to the usable perspective frustum, including the gates. It reserves space for the open world picker and shares its transform with the iPad ground tap calculation. Skyweaver and previous saved courses keep their existing framing.

For QA, `WorkshopTryItUITests.testWorldTour` visits every named choice. `testWorldRaceSave` in that class and in `TVRemoteUITests` selects a course, finishes a race, returns to change the whole road, saves a copy, terminates the app and loads the exact new record.

For the five sculpted worlds, `testTerrainTour` captures the matching iPad picker views. `testTerrainRaceSave` drives Treasure Hook on iPad and Binary Orbit on Apple TV, changes the road colour, saves a copy and cold-opens that copy. These are five of the 17 named choices, not additional presets.

For the short and long extremes of the expanded tour, run WorkshopTryItUITests.testWorldRaceSave / TVRemoteUITests.testCandyRaceSave (Sugar Twist), and testCanyonRaceSave on both platforms (Mesa Plunge). The tests return to the builder after the finish, repaint the road, save a copy and cold-open that copy. TV reveals later rows of its lazy world grid by navigating down from the first named course. The editor releases its hidden RealityView during race preview so a second renderer is not competing for drawables.

### TV editor persistence

**Race it!** writes the same playable blueprint that it previews. Returning with Back retains the current session's additions for undo; an explicit **Save** establishes a new baseline. Unnamed builds get a unique world-and-feature name. A built-in course is immutable; its first save creates an editable record and subsequent saves update that record. Successful playable saves update the active profile's Race Day selection.

Confirmed **Clear** first saves builds with 12 or more pieces, including gates. An unfinished design appears as **Continue building** in the editor library, not as a race. Its first playable save promotes the same record. If an existing playable track was shortened into an unfinished build, recovery keeps the playable version too. A failed save leaves the canvas intact. Clearing starts a new identity.

TV **Decorate → Auto Decorate** places a themed, editable set around the current road, including in Empty mode. Repeating it on an unchanged layout never adds duplicates. **Undo set** removes the untouched group in one step. Remote Back follows placement order, so a later manual prop comes off before the set; moved or repainted items are not unexpectedly removed.

One-tap **Auto Decorate** in both editors sculpts and dresses the selected theme from start to finish in multiple passes: landmarks throughout the route, larger vistas and a backdrop layer, and roadside details on alternating sides. It uses editable placed props, protects track and existing scenery, fills only available space within the shared scenery cap, and can undo the untouched batch as one step, including the terrain. Dry land themes gain hills, valleys and waterways without raising the road bed; Space stays groundless. Tapping twice or saving and reopening does not stack identical props.

Terrain is invalidated on exact solved track geometry changes (including moved portals) for every theme, not just sculpted World Tour landscapes. During async rebuild the previous terrain and wreck collision floor are disabled rather than letting them show through the edited road. Geometry refresh does not depend on paint/cursor changes.
