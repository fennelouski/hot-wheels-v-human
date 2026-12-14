# Night Circuit: Apple TV stage language

Pocket Stunt Lab feels like a toy stunt workshop after closing time: matte
ink, marked asphalt, little tooling holes and warm finish hardware. Azure
flags orient the race setup, mint distinguishes car/garage shelves, and
lilac lights the driver shelves. An amber finish is the first lane's accent;
other winning lanes keep their own accents. A no-finisher result is cooler.

Shared component: `TVStuntStage(recipe:)` is a purely decorative background.
The caller owns focus sections, spacing, safe areas and clipping. Use the title,
plate and readout type roles, the existing TVWorkshop button style and white
type on dark plates. Keep original content geometry when adopting the stage
unless the actual interaction layout needs a redesign. The environment's
Increase Contrast setting dims decorative luminance. No information relies
on hue or motion.

- **Idle:** one static vector canvas and one independent light wash at 8 Hz.
  No animated value travels into controls, preview cars or row layout.
- **Finish:** static geometry plus arrivals for three seconds at up to 24 Hz,
  then no timeline. Winner/data/rematch appear immediately; the 3D replay
  remains visible to the left. Replays and idle states draw no motion behind
  the gameplay controls. No blur filters, per-frame texture loads or extra 3D scene.
- **Reduced Motion / app Animations off:** no timeline; the fully composed
  still is the same visual priority. Off-screen/suspended stage clocks stop.

## tvOS coverage inventory

| Flow | Surface | This adoption |
| --- | --- | --- |
| Entry | Profiles / Pit Lane / manage profiles | Existing artwork; not edited |
| Home | Night Circuit workshop, actions and showroom | Existing praised redesign; preserved |
| Race setup | Race Day / one- and two-player race grid | Shared selection stage and title role |
| Race shelf | Track, car and driver browser | Three differentiated shared recipes |
| Nearby | Lobby / ready and connection states | Translucent shared stage; real orbit still visible |
| Arena | Chase, driver view, HUD, Radio, Dashboard, countdown and boost | No live stage / input changes |
| Finish | Solo, couch and Nearby results via common HUD | Result-specific shared stage, distinct winner/header hierarchy and finite celebration |
| Build a Car | Main editor and subordinate paint, tire and decals sheets | Isolated editor work owned separately |
| Two-player build | Shared car/racer setup | Not edited |
| Build a Track | Constructor, world/piece selectors, workshop race preview | Not edited; shared results when a preview finishes |
| Garage | Saved builds, car details and management | Not edited |
| My Racers | Character roster, detail and editor | Not edited |
| System/user flows | Settings, release/confirmation dialogs, errors and empty states | Not edited; native focus preserved |
