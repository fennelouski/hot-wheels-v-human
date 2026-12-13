# Features/Home/ — entry screens

iPad (`HomeView`, Phase 0 stub → Phase 3 full)
- Big kid-friendly buttons: **Race on TV** (1P / 2P, shown only when a TV is advertising), **Solo Race** (no TV), **Garage** (saved cars/tracks). The tiles are a flowing list, not a fixed grid — a tile that isn't available closes the gap behind it rather than leaving a hole mid-board.
- The physics A/B bench has **no tile**: it is a tuning tool, not a kid feature, and it is reached with `--test-mode`. See RootView.
- Tiles are **picture cards**: a render of the actual toy above the label (`tools/render_tile_art.py` → `Resources/Thumbs/tile-*.png`), 320 × 140. "Race on TV" and "Garage" keep SF Symbols — no pack ships a TV, and the pit garage art carries "TANKCO." branding.
- Connection chip: searching / found "Living Room" / connected (drives from `TransportState`).
- Chooses `MatchConfig` (mode, laps, AI difficulty as emoji faces 😀😼🤖).

tvOS (`TVWorkshopHome` and `ArenaLobbyView`)
- The normal TV entry is the profile picker and full remote workshop. Choose **Race Nearby** to open `ArenaLobbyView`, which starts advertising `hwvh-race` on appear. Shows: room name, join code, iPhone/iPad instructions, connected player cards (name + car preview once designs sync), ready checkmarks, then hands off to `ArenaView` on `matchConfig` + all-ready.
- `ArenaView` is mounted unconditionally underneath the lobby overlay (not gated on `phase != .lobby`) — it's what calls `RaceCoordinator.attach(root:)`, and `startRaceIfReady()` can never leave `.lobby` without a root already attached. Gating it behind phase was a deadlock: the phase could never change because the thing that changes it was waiting on this view to appear first.
- **Race Day** is a local draft. A map of the selected blueprint and a turntable of the chosen car sit above focusable previous/next controls. Choose Solo or 1–3 robot opponents, set their difficulty and start a race. Back returns to this grid, keeping selections without overwriting any workshop draft. World Tour, classics and local saves share a deck keyed by ID. The validator blocks incomplete builds, but their saved data is untouched.
- **Race Nearby** is the only TV route advertising the racing room. Join from the mobile app using the TV's name and code. Each companion submits a car and track and controls its own boost and reaction camera. The host start shortcut requires every connected racer to have a car and track. The lobby has a visible exit and an empty dropped room can retry with a new coordinator. The covered attract scene stays mounted for the host, but its controls cannot steal focus.
- Background is `App/LobbyBackground.swift` (`.ignoresSafeArea()` — edge to edge, including TV overscan), driven by an `energy` value computed from `coordinator.players`/readiness so the room visibly "fills up" as racers join and ready. Shared with Dashboard's `ConnectionLadder`, which computes its own `energy` from its one connection instead.
