# Race controllers

- `RaceOnTVView.swift` — Race Nearby on phones and tablets. Pick the car, driver and course before choosing Host or Join. Mobile hosts retain the live arena and boost dial, with camera, radio and track controls in the navigation bar. A guest pairs with the displayed alias and code, and sees progress, timing, boost, and results from the host. The same join flow receives an explicitly shared photo from a standalone TV.
- `RaceSetupView.swift` — optional ranked track draft on wider screens. Confirming the draft returns to the Host/Join screen.
- [Room protocol, reconnection and testing](../../Core/Networking/README.md)

Other components
- `DashboardView.swift` — full-screen "cockpit": center-bottom **BoostButton**, top progress strip, left garage (5 car slots, destroyed = wreck icon + shake), right speedometer, corner **Up** (reaction cam) hold-button. 2P mode = `DashboardSplitView` mirroring the customizer split.
- `DashboardModel.swift` — consumes `RaceSnapshot` stream; exposes meter %, lives, progress, speed, phase; sends `.boost` (with retry+token), `.reactionCam(on:)` and `.trackVisibility(_:)`. The track switch is host-owned and mirrored here: `setTrackVisibility` sets it locally so the button answers without a round trip, and every snapshot re-syncs it — which is how a flip made on the TV (or by the other iPad) reaches this one. The picker itself is the arena's `TrackVisibilityPicker`, reused rather than rebuilt, so both ends look identical. `submit` sends the ranked track draft (`.trackBlueprint(rank:ownerID:)` per pick) and caches the kid's own design in `myDesign` for the lobby's car swatch.
- `ConnectionLadder` (in `DashboardView.swift`) — the pre-race "what do I do now?" checklist. Backdrop is `App/LobbyBackground.swift` (shared with the TV lobby), driven by an `energy` DashboardView computes from `model.transportState` + `model.readySent` — the iPad only sees its own connection, not the other iPad's, so its energy reads searching → connected → ready off itself alone.
- `BoostButtonView` (in `DashboardView.swift`) — the NOS bottle gauge: a 270° dial reading 0–200% with ticks, needle, and a red overcharge zone above 100%. Armed at 100% (pulse + one rising-edge haptic). **Press and HOLD to burn** — the boost starts on touch DOWN, the needle falls while held, the dial jitters (`TimelineView`) and thumps a haptic every 110 ms. THE tactile centerpiece.
- `GarageStripView.swift` — 5 slots with the player's actual car thumbnail; destruction event = slot explodes into mini debris emoji shower.
- `CountdownOverlay.swift` — mirrors TV countdown so eyes can stay anywhere.

On Apple TV, `BoostButtonView` is a focusable button. Select or Play/Pause starts boost at 100% or more; a second press stops it. Emptying the meter and leaving the screen end the boost heartbeat. The iPad retains its press-and-hold gauge.

`DashboardModel.stop()` ends boost and reaction-cam state before stopping transport. Only the host runs the simulation; guests consume snapshots.
