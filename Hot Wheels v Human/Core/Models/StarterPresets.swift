//
//  StarterPresets.swift
//  Hot Wheels v Human
//
//  Built-in starter content: preset tracks and preset cars so a kid who
//  just opened the app has something fun to race immediately. Fixed UUIDs
//  (PR90/CA90 prefixes) so selection identity is stable across launches.
//  Every track must pass BlueprintValidator — unit-tested in
//  StarterPresetTests, so a bad edit here fails CI, not a kid.
//

import Foundation

extension TrackBlueprint {

    /// The launch lineup: 7 ready-to-race tracks, shortest first
    /// (20 → 75 pieces), every track from #3 on has a loop or a jump.
    /// All serpentine sprints — rows of straights joined by U-turns, so
    /// rows sit 0.8 m apart and can never overlap (validator-proof by
    /// construction, still unit-tested). Names are kid-picked-sounding
    /// on purpose. Piece counts are asserted in StarterPresetTests.
    static let presets: [(name: String, blueprint: TrackBlueprint)] = [
        ("Wiggle Worm", preset(1, wiggleWorm)),          // 20 — flat & friendly
        ("Mount Kaboom", preset(2, mountKaboom)),        // 27 — first hills
        ("Loopy Louie", preset(3, loopyLouie)),          // 35 — first loop
        ("Jumpy Junction", preset(4, jumpyJunction)),    // 42 — ramp jumps
        ("Loop-de-Leap", preset(5, loopDeLeap)),         // 50 — loops AND jumps
        ("Thunder Mountain", preset(6, thunderMountain)),// 60 — two-level climb
        ("The Mega Mega Track", preset(7, megaMega)),    // 75 — everything
    ]

    // MARK: Track recipes

    private static func straights(_ n: Int) -> [PieceType] {
        Array(repeating: .straight, count: n)
    }
    /// U-turns: two same-way 90° corners flip the heading and step the
    /// serpentine sideways one row (0.8 m). Alternate R, L, R, … so the
    /// track always snakes into fresh ground.
    private static let uTurnR: [PieceType] = [.curve90R, .curve90R]
    private static let uTurnL: [PieceType] = [.curve90L, .curve90L]

    private static let wiggleWorm: [PieceType] = [.startGate]           // 20
        + straights(2) + [.bump] + straights(3)
        + uTurnR
        + straights(3) + [.bump] + straights(2)
        + uTurnL
        + straights(2)
        + [.finishGate]

    private static let mountKaboom: [PieceType] = [.startGate]          // 27
        + [.straight, .hillUp, .straight, .hillDown, .straight, .bump, .straight]
        + uTurnR
        + straights(2) + [.hillUp, .straight, .hillDown] + straights(2)
        + uTurnL
        + [.straight, .bump, .straight, .bump, .straight, .bump, .straight]
        + [.finishGate]

    private static let loopyLouie: [PieceType] = [.startGate]           // 35
        + straights(2) + [.hillUp, .bump, .hillDown] + straights(3)
        + uTurnR
        + straights(3) + [.loop] + straights(4)
        + uTurnL
        + straights(2) + [.bump] + straights(2) + [.bump] + straights(2)
        + uTurnR
        + straights(3)
        + [.finishGate]

    private static let jumpyJunction: [PieceType] = [.startGate]        // 42
        + straights(3) + [.rampJump] + straights(5)
        + uTurnR
        + straights(2) + [.hillUp] + straights(3) + [.hillDown] + straights(2)
        + uTurnL
        + straights(4) + [.rampJump] + straights(4)
        + uTurnR
        + straights(3) + [.bump] + straights(3)
        + [.finishGate]

    private static let loopDeLeap: [PieceType] = [.startGate]           // 50
        + straights(4) + [.loop] + straights(6)
        + uTurnR
        + straights(2) + [.hillUp] + straights(4) + [.hillDown] + straights(2)
        + uTurnL
        + straights(3) + [.loop] + straights(6)
        + uTurnR
        + straights(2) + [.rampJump] + straights(5) + [.bump] + straights(2)
        + [.finishGate]

    private static let thunderMountain: [PieceType] = [.startGate]      // 60
        + straights(2) + [.hillUp] + straights(2) + [.hillUp] + straights(2)
        + [.hillDown, .straight, .hillDown, .straight]
        + uTurnR
        + straights(4) + [.loop] + straights(7)
        + uTurnL
        + straights(2) + [.rampJump] + straights(2) + [.bump] + straights(2)
        + [.bump] + straights(3)
        + uTurnR
        + straights(3) + [.hillUp] + straights(4) + [.hillDown] + straights(3)
        + uTurnL
        + straights(2)
        + [.finishGate]

    private static let megaMega: [PieceType] = [.startGate]             // 75
        + straights(3) + [.hillUp] + straights(2) + [.bump] + straights(2)
        + [.hillDown] + straights(3)
        + uTurnR
        + straights(5) + [.loop] + straights(7)
        + uTurnL
        + straights(2) + [.hillUp, .straight, .hillUp] + straights(2)
        + [.hillDown, .straight, .hillDown] + straights(3)
        + uTurnR
        + straights(4) + [.loop] + straights(8)
        + uTurnL
        + straights(3) + [.rampJump] + straights(2) + [.bump] + straights(2)
        + [.bump] + straights(3)
        + [.finishGate]

    /// Every starter track launches DOWNHILL — the flag drops and the cars
    /// plunge, instead of pulling away from a flat line.
    ///
    /// Done by REPLACING the first straight after the start gate rather than
    /// inserting a piece: piece counts, footprints and headings are untouched,
    /// so all seven locked layouts stay valid to the centimetre.
    ///
    /// The solver USED to lift the whole track so its lowest point rested on
    /// the ground, leaving the start gate one level up on its legs. That lift
    /// is gone (down means down — see `TrackLayoutSolver.solve`), so the
    /// descent now DIGS. On its own that buried the whole lap: every piece
    /// after the plunge sat at level −1 and never came back, which made all
    /// seven starter tracks underground tracks (Wiggle Worm: 19 of 20
    /// pieces). So the descent is paired with a climb — the cars plunge off
    /// the line, run a short lit tunnel, and pop out onto a lap that sits on
    /// the ground the way it always did.
    ///
    /// The climb lands on a `straight` with no hill on either side of it.
    /// `TrackLayoutSolver.definitions(for:)` calls a RUN a stretch of the
    /// SAME piece type, and only a run of three or more grows a `.middle`,
    /// which is the role that moves ±2 levels over a shorter advance
    /// (`HillRole`). A lone neighbour would therefore be harmless — a pair
    /// resolves to `.entry` + `.exit`, still ±1 each — so this guard is
    /// deliberately stricter than it strictly needs to be. It costs a
    /// slightly longer tunnel and buys never having to re-derive that.
    ///
    /// The dig only happens if there IS somewhere to climb back out. A
    /// preset that dives with no matching climb is a buried track, which
    /// is the exact bug this function used to ship; better to launch flat
    /// than to bury the lap silently.
    private static func downhillStart(_ types: [PieceType]) -> [PieceType] {
        guard types.count > 1, types[1] == .straight else { return types }
        func isHill(_ i: Int) -> Bool {
            types.indices.contains(i) && (types[i] == .hillUp || types[i] == .hillDown)
        }
        // Index 1 becomes the dig, so it can never host the climb, and
        // index 2 would sit right beside it. `dropFirst`, not `3..<count`:
        // the guard above only proves there are two pieces, and `3..<2`
        // traps with "Range requires lowerBound <= upperBound".
        guard let climb = types.indices.dropFirst(3).first(where: {
            types[$0] == .straight && !isHill($0 - 1) && !isHill($0 + 1)
        }) else { return types }
        var types = types
        types[1] = .hillDown
        types[climb] = .hillUp
        return types
    }

    private static func preset(_ n: Int, _ types: [PieceType]) -> TrackBlueprint {
        TrackBlueprint(
            trackId: UUID(uuidString: String(format: "90000000-0000-0000-0000-%012d", n))!,
            lanes: 2,
            segments: downhillStart(types).enumerated()
                .map { SegmentSpec(index: $0.offset, type: $0.element) })
    }
}

extension CarDesign {

    /// Starter cars — each one shows off a different slice of the
    /// customization stack (per-part colors, liveries, stickers, finishes)
    /// so the garage doubles as a "look what you can make" gallery.
    static let presets: [CarDesign] = [
        preset(1, "Fire Chief", chassis: .heavyMuscle, tires: .grippyOffroad,
               paint: PaintSpec(colorHex: "#D62718", finish: .glossy),
               partColors: [CarPaintSlot.wheels: "#FFD500"],
               livery: LiverySpec(pattern: .flames, colorHex: "#FF9500", scale: 1.2),
               stickers: [StickerPlacement(symbol: "flame.fill", uv: [0.65, 0.45],
                                           scale: 1.1, rotation: 0, colorHex: "#FFD500")]),
        preset(2, "Banana Bolt", chassis: .superlightDrift, tires: .slickRacing,
               paint: PaintSpec(colorHex: "#FFD500", finish: .metallic),
               partColors: [CarPaintSlot.wheels: "#7A4A21"],
               livery: LiverySpec(pattern: .lightningBolt, colorHex: "#F2F2F7", scale: 1),
               stickers: [StickerPlacement(symbol: "bolt.fill", uv: [0.4, 0.5],
                                           scale: 1.2, rotation: 0.2, colorHex: "#2266FF")]),
        preset(3, "Disco Nova", chassis: .balancedFormula, tires: .slickRacing,
               paint: PaintSpec(colorHex: "#8E44AD", finish: .sparkle),
               partColors: [CarPaintSlot.wheels: "#FF2D95"],
               livery: LiverySpec(pattern: .polkaDots, colorHex: "#FF2D95", scale: 0.8),
               stickers: [StickerPlacement(symbol: "star.fill", uv: [0.3, 0.4],
                                           scale: 0.9, rotation: -0.3, colorHex: "#FFD500"),
                          StickerPlacement(symbol: "star.fill", uv: [0.7, 0.55],
                                           scale: 0.7, rotation: 0.4, colorHex: "#FFD500")]),
        preset(4, "Checker Champ", chassis: .balancedFormula, tires: .standard,
               paint: PaintSpec(colorHex: "#F2F2F7", finish: .matte),
               partColors: [CarPaintSlot.wheels: "#1C1C1E"],
               livery: LiverySpec(pattern: .checkerboard, colorHex: "#1C1C1E", scale: 1),
               stickers: [StickerPlacement(symbol: "1.circle.fill", uv: [0.55, 0.42],
                                           scale: 1.3, rotation: 0, colorHex: "#D62718")]),
        preset(5, "Sea Monster", chassis: .heavyMuscle, tires: .grippyOffroad,
               paint: PaintSpec(colorHex: "#0E7C6B", finish: .metallic),
               partColors: [CarPaintSlot.wheels: "#0A3D34"],
               livery: LiverySpec(pattern: .zigzag, colorHex: "#7FE7D2", scale: 1.4),
               stickers: [StickerPlacement(symbol: "skull", uv: [0.5, 0.45],
                                           scale: 1, rotation: 0, colorHex: "#F2F2F7")]),
        preset(6, "Star Captain", chassis: .superlightDrift, tires: .standard,
               paint: PaintSpec(colorHex: "#1B2A6B", finish: .sparkle),
               partColors: [CarPaintSlot.wheels: "#FFD500"],
               livery: LiverySpec(pattern: .starField, colorHex: "#FFD500", scale: 1),
               stickers: [StickerPlacement(symbol: "moon.stars.fill", uv: [0.62, 0.4],
                                           scale: 1.1, rotation: 0.15, colorHex: "#F2F2F7")]),
        preset(7, "Zebra Zoom", chassis: .balancedFormula, tires: .slickRacing,
               paint: PaintSpec(colorHex: "#1C1C1E", finish: .glossy),
               partColors: [CarPaintSlot.wheels: "#F2F2F7"],
               livery: LiverySpec(pattern: .racingStripes, colorHex: "#F2F2F7", scale: 1),
               stickers: [StickerPlacement(symbol: "pawprint.fill", uv: [0.6, 0.45],
                                           scale: 1, rotation: 0.2, colorHex: "#F2F2F7")]),
        preset(8, "Tiger Turbo", chassis: .heavyMuscle, tires: .grippyOffroad,
               paint: PaintSpec(colorHex: "#FF9500", finish: .glossy),
               partColors: [CarPaintSlot.wheels: "#1C1C1E"],
               livery: LiverySpec(pattern: .zigzag, colorHex: "#1C1C1E", scale: 1.2),
               stickers: [StickerPlacement(symbol: "hare.fill", uv: [0.55, 0.42],
                                           scale: 1.1, rotation: 0, colorHex: "#FFD500")]),
        preset(9, "Bubblegum Blast", chassis: .superlightDrift, tires: .slickRacing,
               paint: PaintSpec(colorHex: "#FF2D95", finish: .glossy),
               partColors: [CarPaintSlot.wheels: "#F2F2F7"],
               livery: LiverySpec(pattern: .polkaDots, colorHex: "#F2F2F7", scale: 1.1),
               stickers: [StickerPlacement(symbol: "heart.fill", uv: [0.45, 0.5],
                                           scale: 1.2, rotation: -0.2, colorHex: "#D62718")]),
        preset(10, "Robo Racer", chassis: .balancedFormula, tires: .standard,
               paint: PaintSpec(colorHex: "#8E8E93", finish: .metallic),
               partColors: [CarPaintSlot.wheels: "#1C1C1E"],
               livery: LiverySpec(pattern: .lightningBolt, colorHex: "#5AC8FA", scale: 1),
               stickers: [StickerPlacement(symbol: "gearshape.fill", uv: [0.6, 0.4],
                                           scale: 1.1, rotation: 0.3, colorHex: "#1C1C1E")]),
    ]

    private static func preset(_ n: Int, _ name: String, chassis: ChassisClass, tires: TireType,
                               paint: PaintSpec, partColors: [String: String],
                               livery: LiverySpec, stickers: [StickerPlacement]) -> CarDesign {
        CarDesign(id: UUID(uuidString: String(format: "CA900000-0000-0000-0000-%012d", n))!,
                  name: name, chassis: chassis, tires: tires, paint: paint,
                  partColors: partColors, livery: livery, stickers: stickers)
    }

    /// The body shop: every car body in the bundle that ISN'T already a
    /// chassis default, so the garage has new rides to go find. The pick
    /// rides in `modelOverride` (physics still comes from the chassis
    /// class), which `CarFactory` and the turntable have always honoured —
    /// the models were bundled and unreachable.
    ///
    /// ponytail: the symbol is a stand-in for a real thumbnail — rendering
    /// 15 USDZs offscreen needs RealityRenderer. Swap it in if kids can't
    /// tell the bodies apart from the name alone.
    static let bodyShop: [(name: String, model: String, symbol: String)] = [
        ("Drag Racer", "vehicle-drag-racer", "flame.fill"),
        ("Low Rider", "vehicle-racer-low", "car.side.fill"),
        ("Vintage Racer", "vehicle-vintage-racer", "steeringwheel"),
        ("Beach Buggy", "vehicle-suv", "sun.max.fill"),
        ("Pickup Truck", "truck", "truck.pickup.side.fill"),
        ("Sports Sedan", "sedan-sports", "bolt.car.fill"),
        ("Track Star", "race", "flag.checkered"),
        ("Future Racer", "race-future", "sparkles"),
        ("Family Wagon", "suv", "car.2.fill"),
        ("Big Rig", "vehicle-truck", "truck.box.fill"),
        ("Kart Oobi", "kart-oobi", "circle.hexagongrid.fill"),
        ("Kart Oodi", "kart-oodi", "circle.hexagongrid.fill"),
        ("Kart Ooli", "kart-ooli", "circle.hexagongrid.fill"),
        ("Kart Oopi", "kart-oopi", "circle.hexagongrid.fill"),
        ("Kart Oozi", "kart-oozi", "circle.hexagongrid.fill"),
        // Around-town rides (car kit) — same models the traffic drives.
        ("Taxi", "taxi", "car.fill"),
        ("Police Car", "police", "light.beacon.max.fill"),
        ("Ambulance", "ambulance", "cross.case.fill"),
        ("Fire Truck", "firetruck", "flame.circle.fill"),
        ("Garbage Truck", "garbage-truck", "trash.fill"),
        ("Delivery Van", "delivery", "shippingbox.fill"),
        ("Camper Van", "van", "bus.fill"),
        ("City Sedan", "sedan", "car.rear.fill"),
        ("Fancy SUV", "suv-luxury", "sparkle"),
        ("Speedy Hatchback", "hatchback-sports", "hare.fill"),
        ("Tractor", "tractor", "leaf.fill"),
    ]

    /// A blank car wearing one of the body-shop bodies, ready for the
    /// customizer. Random name so it lands in the garage already named.
    static func newCar(body: (name: String, model: String, symbol: String)) -> CarDesign {
        CarDesign(id: UUID(), name: body.name, chassis: .balancedFormula,
                  tires: .standard,
                  paint: PaintSpec(colorHex: "#FF6600", finish: .glossy),
                  modelOverride: body.model)
    }
}

extension DriverProfile {

    /// Starter characters — every color comes from DriverPalette (unit-tested)
    /// and together they show off hair styles, hats, and glasses so the
    /// character-select screen doubles as a "look what you can make" gallery.
    nonisolated static let presets: [DriverProfile] = [
        preset(1, "Ace", body: .man, skin: "#E0AC69", hair: .character, hairColor: "#1C1C1E",
               eyes: "#3B2716", shirt: "#FFD500", pants: "#2266FF",
               helmet: "#FF3B30", hat: HatStyle.none, hatColor: "#FF3B30", glasses: GlassesStyle.none),
        preset(2, "Nova", body: .woman, skin: "#FFDBB4", hair: .longHair, hairColor: "#E7C87B",
               eyes: "#2266FF", shirt: "#8E44AD", pants: "#1C1C1E",
               helmet: "#FFD500", hat: HatStyle.none, hatColor: "#FFD500", glasses: .roundShades),
        preset(3, "Juno", body: .woman, skin: "#8D5524", hair: .bun, hairColor: "#1C1C1E",
               eyes: "#3B2716", shirt: "#34C759", pants: "#FFD500",
               helmet: "#2266FF", hat: .cap, hatColor: "#2266FF", glasses: GlassesStyle.none),
        preset(4, "Bolt", body: .man, skin: "#C68642", hair: .bald, hairColor: "#1C1C1E",
               eyes: "#34C759", shirt: "#FF3B30", pants: "#F2F2F7",
               helmet: "#F2F2F7", hat: .crown, hatColor: "#FFD500", glasses: GlassesStyle.none),
        preset(5, "Pip", body: .boy, skin: "#F1C27D", hair: .spike, hairColor: "#D62718",
               eyes: "#5AC8FA", shirt: "#FF9500", pants: "#34C759",
               helmet: "#34C759", hat: .headphones, hatColor: "#1C1C1E", glasses: .round),
        preset(6, "Dot", body: .girl, skin: "#FFDBB4", hair: .buns, hairColor: "#B0793C",
               eyes: "#34C759", shirt: "#2266FF", pants: "#FF3B30",
               helmet: "#8E44AD", hat: HatStyle.none, hatColor: "#FFD500", glasses: GlassesStyle.none),
    ]

    private nonisolated static func preset(_ n: Int, _ name: String, body: BodyType, skin: String,
                               hair: HairStyle, hairColor: String, eyes: String,
                               shirt: String, pants: String,
                               helmet: String, hat: HatStyle, hatColor: String,
                               glasses: GlassesStyle) -> DriverProfile {
        DriverProfile(id: UUID(uuidString: String(format: "DA900000-0000-0000-0000-%012d", n))!,
                      name: name, helmetColorHex: helmet, suitColorHex: shirt,
                      skinToneHex: skin, hair: hair, hairColorHex: hairColor,
                      eyeColorHex: eyes, pantsColorHex: pants, hat: hat,
                      hatColorHex: hatColor, glasses: glasses, bodyType: body)
    }
}
