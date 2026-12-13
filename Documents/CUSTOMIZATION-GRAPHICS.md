# Customization Graphics — full creative freedom (post-v1 flagship)

Kids will spend more time customizing than racing. This doc specs how deep car/driver
customization works on top of the existing stack. Read after ARCHITECTURE.md.

## Molded panels (current implementation)
The Kenney cars use palette-atlas UVs, not a continuous canvas. `CarPanels`
reads the **source swatch of each triangle** before remapping. Keep the
original UVs and texture on trim, lights, tires and other unpainted surfaces.
The two 8×4 palettes use different glass, enamel and tire swatches. If you add
a kit, check its atlas and wheel orientation against `ShellGeometryTests`.

`PaintShell.prepare` partitions each cloned, rigid mesh once, in place.
It keeps positions and artist-authored normals unchanged. No inflated shell,
transparent film or extra collision mesh. On these USDZs a parent rotates
the body: local **Z is up**, Y is length, and the two kits face opposite
directions. `PanelProjection` uses enamel bounds; u runs nose to tail,
v runs bottom to top on the doors and across the width on the hood/roof.
Livery covers both projections. Drawings and decals stay on the sides;
the far side reverses sticker glyphs so numbers read correctly.
`CarFactory.applyCustomization` is shared by the preview and race, and
discards stale asynchronous texture updates during fast edits.

### A. Per-part colors
Body and wheels have separate finishes; wheel paint changes the hub, not
the tire. On glazed cars, Windows gives glass its own swatch and Light,
Medium or Dark shade. Polished, smoked panes stay opaque because the
toy cabins are hollow. On iPad, a camera ray hits the actual mesh triangles,
so glass and painted doors can be selected independently. The same choices
are available via remote buttons on tvOS. Sparkle uses a generated normal
texture on projected enamel.

### B. Livery presets
6–10 patterns drawn procedurally in CGContext (racing stripes, flames, polka dots,
lightning bolt, checkerboard, star field, zigzag). Each = path drawing in one tint color
at chosen opacity. Kid picks pattern + color + slider for size. All patterns must look
good with ANY body color underneath — test on dark + light.

### C. Sticker stamping
Sticker sheet: numbers 0–9, stars, eyes, mouths, lightning, flame, heart, skull-but-cute,
paw, rainbow — rendered from SF Symbols or custom CGContext paths into the overlay
(no asset downloads; never emoji — see CLAUDE.md).
Interaction: tap sticker → tap car → project hit into side UVs. The nearest
paintable triangle in the guide catches taps on cutouts. Projected wheel
arches keep sticker centers off the tires; the same adjusted position is
shown on the pad and both doors without changing saved artwork. Drag to move, pinch
to scale, two-finger rotate (newest sticker; one undo entry per gesture).
Widths compensate for the panel aspect ratio so stamps stay round. ≥60 pt targets.

### D. Freehand drawing
The iPad PencilKit pad and tvOS remote drawing pad display a stencil of the
loaded body's side triangles. The drawing PNG fills the whole UV square;
the car maps it back at the guide's aspect. Drawings mirror across sides.
Pad stamps and turntable taps use the same `PanelGuide` and sticker format.
The optional `drawingCanvasSize` keeps editable strokes aligned across rotations and devices.
Strokes persist as `drawingStrokes` (PKDrawing data, ≤200 KB)
so reopened designs stay stroke-editable; the PNG still renders when strokes were too
big to keep. Driver drawing: the specced FaceDecals texture pipeline became procedural
vector faces (no emoji rule), so the kid instead draws **face paint** over the cartoon
face (`FaceDrawPad`, `faceDrawingPNG` ≤64 KB — moved to DriverProfile in C3, with
the CarDesign field kept as a read fallback) and the reaction cam composites it
over every expression. The driver texture pipeline that was deferred here shipped
in the C-series: the rig turned out to be colored by a 32×32 stripe-palette
texture, so `DriverPainter` paints the whole character from 5 generated stripes —
see `Documents/CHARACTER-SPEC.md`.

## Data model
```swift
struct StickerPlacement: Codable { var symbol: String; var uv: SIMD2<Float>; var scale: Float; var rotation: Float; var colorHex: String }
// CarDesign additions (all optional -> old designs keep decoding):
var partColors: [String: String]? // material-slot name -> hex
var windowTint: WindowTint?     // hue in partColors["windows"]; nil → medium
var livery: LiverySpec?           // pattern id + colorHex + scale
var stickers: [StickerPlacement]? 
var drawingPNG: Data?             // cap 200 KB (PNG, 1024 wide); nil = none
```
Wire sync: already covered — designs travel as Codable blobs over `.reliable`. Enforce the
200 KB cap at save time (downscale until it fits). SwiftData: same records, new fields.

## Kid-first rules (non-negotiable)
- Undo button always visible; unlimited undo within a session.
- No delete confirmations — undo instead.
- Every tap does something visible/audible (`paint_spray`, `customize_confirm_pop`,
  `confirm_sparkle` are already in Resources/Audio).
- No failure states: can't place a sticker "wrong", can't run out of anything.
- Live 3D preview updates < 100 ms after any edit (composite off-main, swap texture).
