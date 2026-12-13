//
//  DriverProfile.swift
//  Hot Wheels v Human
//
//  The little human in the car. Visuals only — no physics.
//

import Foundation

/// Hair is real geometry now, lifted off the roster's own heads
/// (`tools/extract_character_hair.py`). Every character is modelled on the
/// SAME 76-poly skull, so a hairstyle taken off one head drops onto any
/// other — which is what makes this a customization axis instead of a
/// property of which character you picked.
///
/// It used to be four procedural box-and-sphere volumes stacked on top of
/// hair that was already baked into the mesh; two of them didn't visibly
/// render at all.
nonisolated enum HairStyle: String, Codable, CaseIterable, Sendable {
    /// Whatever hair this character was modelled with — the default, and
    /// the reason picking a character still means something.
    case character
    case bob
    case bun
    case buns
    case ponytail
    case swoop
    case longHair
    case crop
    case spike
    case bowl
    case mop
    /// Last: it's the one style that takes hair away, so it sits at the end
    /// of the row rather than second, where it read as a real hairstyle.
    case bald

    /// The extracted mesh in `Resources/Models3D`, or nil when nothing gets
    /// attached (the character wears its own, or nothing at all).
    var modelName: String? {
        switch self {
        case .character, .bald: nil
        case .bob: "hair-female-e"
        case .bun: "hair-female-a"
        case .buns: "hair-female-b"
        case .ponytail: "hair-female-c"
        case .swoop: "hair-female-d"
        case .longHair: "hair-female-f"
        case .crop: "hair-male-a"
        case .spike: "hair-male-d"
        case .bowl: "hair-male-e"
        case .mop: "hair-male-f"
        }
    }

    /// Whose head this cut came off, or nil when no mesh is attached
    /// (`.character` wears the roster model's own hair, `.bald` none) — in
    /// both of those cases the hair already matches whoever you picked.
    /// Prefix, not `contains`: "female" contains "male".
    var isFeminine: Bool? { modelName.map { $0.hasPrefix("hair-female") } }

    /// Unknown raw values (older or newer peers) fall back instead of
    /// failing the whole profile decode. The C-series styles are mapped to
    /// their closest real mesh rather than dropped, so a kid who saved
    /// "pigtails" still opens their racer wearing something like pigtails.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "short": self = .character
        case "long": self = .longHair
        case "extraLong": self = .longHair
        case "pigtails": self = .buns
        case "curly": self = .bun
        default: self = Self(rawValue: raw) ?? .character
        }
    }
}

nonisolated enum HatStyle: String, Codable, CaseIterable, Sendable {
    case none
    case helmet
    case cap
    case crown
    case headphones
    /// Real geometry, not a generated shape: the island the hair extractor
    /// cut off `character-male-c` is a police cap, not hair, so it never
    /// made the HairStyle list. Same free art, worn by anybody.
    case policeCap

    /// The extracted mesh in `Resources/Models3D`, or nil for the styles
    /// DriverDressUp builds out of generated boxes and spheres.
    var modelName: String? { self == .policeCap ? "hair-male-c" : nil }

    /// Unknown raw values (older or newer peers) decode as bare-headed
    /// rather than failing the whole profile.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? .none
    }
}

/// Frames (round / square / sporty) × lenses (clear / dark), all solid color.
nonisolated enum GlassesStyle: String, Codable, CaseIterable, Sendable {
    case none
    case round          // clear round
    case square         // clear square
    case sunglasses     // sporty wraparound shades (pre-C-series raw value)
    case roundShades
    case squareShades

    /// Retired styles ("star") and unknown values decode as shades.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? .roundShades
    }
}

/// The CC0 pack ships ONE rigged human, so all four bodies are that mesh —
/// they differ by silhouette (this non-uniform scale) plus per-profile skin/
/// hair/clothing colour and wardrobe. Genuinely separate meshes would need
/// assets we don't have. The scales are pushed far enough apart to read as
/// four distinct people, not one figure zoomed: adults full-height with the
/// man broad and the woman notably slimmer; kids clearly shorter AND stockier
/// (a child is not a scaled-down adult — bigger head-to-body ratio, which a
/// shorter body under the fixed-scale head approximates).
nonisolated enum BodyType: String, Codable, CaseIterable, Sendable {
    case man
    case woman
    case boy
    case girl

    var scale: SIMD3<Float> {
        switch self {
        case .man: SIMD3(1.06, 1.0, 1.06)   // broad-shouldered, full height
        case .woman: SIMD3(0.82, 0.98, 0.82) // slim, nearly as tall
        case .boy: SIMD3(0.88, 0.74, 0.9)    // short and stocky
        case .girl: SIMD3(0.74, 0.7, 0.74)   // smallest, slight
        }
    }

    var isFemale: Bool { self == .woman || self == .girl }

    /// Which same-sex roster models this body may wear. `male-b` has a full
    /// beard modelled into his face (see tools/extract_character_hair.py),
    /// so he is an adult and nothing else — a bearded boy read as a mistake,
    /// not a joke. Everyone else gets all six.
    var variants: [String] {
        self == .boy ? DriverProfile.characterVariants.filter { $0 != "b" }
                     : DriverProfile.characterVariants
    }

    /// Which of the six same-sex roster models this body wears by default.
    /// Kids get a DIFFERENT mesh from the adults, not just a smaller one —
    /// that was the whole complaint.
    var defaultVariant: String {
        switch self {
        case .man, .woman: "a"
        case .boy, .girl: "d"
        }
    }
}

/// Poses baked at conversion — one USDZ each (Blender's USD exporter can't
/// carry glTF's named clips, see Graphics/README).
nonisolated enum DriverPose: String, Sendable {
    case idle       // editors, previews, the reaction bust
    case drive      // sat in the car, hands out on the wheel
}

nonisolated struct DriverProfile: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var helmetColorHex: String
    var suitColorHex: String    // shirt stripe on the rig's palette texture
    var skinToneHex: String
    var hair: HairStyle
    // Character-creation fields (C-series). All optional → old records decode.
    var hairColorHex: String? = nil
    /// Eyes AND eyebrows — they share one stripe on the rig's palette texture.
    var eyeColorHex: String? = nil
    var pantsColorHex: String? = nil
    var hat: HatStyle? = nil
    var hatColorHex: String? = nil
    var glasses: GlassesStyle? = nil
    /// nil = man (profiles predate body types).
    var bodyType: BodyType? = nil
    /// Which of the six roster models of this body's sex ("a"…"f").
    /// nil = the body type's default. Additive optional, so old records and
    /// older peers still decode.
    var characterVariant: String? = nil
}

extension DriverProfile {
    /// The roster person this profile is, clamped the way every reader needs
    /// it — `character-female-d` and so on, without a pose or bald suffix.
    /// Clamped here rather than at the picker so a saved profile, an old
    /// peer's message, or a body-type switch can't put a body in a variant it
    /// isn't allowed (today: the bearded man as a boy).
    nonisolated var rosterName: String {
        let body = bodyType ?? .man
        var variant = characterVariant ?? body.defaultVariant
        if !body.variants.contains(variant) { variant = body.defaultVariant }
        return "character-\(body.isFemale ? "female" : "male")-\(variant)"
    }

    /// The hair cut off THIS character's own head, when there's one to wear.
    /// `tools/extract_character_hair.py` produced eleven of these; the two
    /// gaps are deliberate. `male-b`'s only island is a beard, which sits
    /// below the cranium and stays on the bald cut. `male-c`'s is a police
    /// cap — it's `HatStyle.policeCap`, and handing it to the Hair swatch
    /// would repaint his hat when a kid asks for blonde.
    var ownHairModelName: String? {
        let roster = rosterName
        guard roster != "character-male-b", roster != "character-male-c" else { return nil }
        return roster.replacingOccurrences(of: "character-", with: "hair-")
    }

    /// The hair mesh pinned to the head as a prop, or nil when the head keeps
    /// the hair it was modelled with.
    ///
    /// A picked style always attaches. `.character` — the default — attaches
    /// only once a kid has actually chosen a colour: then their OWN hair is
    /// lifted onto the bald cut of the same character so it can be tinted,
    /// which is the only way to recolour hair independently of eyes. Kenney
    /// paints hair and eyes to the same flat texel on more than half the
    /// roster, so the shared colormap can't separate them; the geometry can.
    /// Until a colour is picked nothing swaps and nobody looks different.
    var hairPropModelName: String? {
        if let picked = hair.modelName { return picked }
        guard hair == .character, hairColorHex != nil else { return nil }
        return ownHairModelName
    }

    /// Whether the Hair colour swatch can do anything here. `.bald` has no
    /// hair to paint, and two roster people have no hair mesh to swap in.
    var canRecolorHair: Bool {
        hair != .bald && (hair.modelName != nil || ownHairModelName != nil)
    }

    /// The six roster meshes Kenney Mini Characters ship per sex. With the
    /// sex coming from `bodyType`, these are the twelve people in the game.
    /// One list: the editor's picker, the bundle check, and the pose check
    /// all read it, so a seventh character can never be half-added.
    // nonisolated: read from BodyType.variants, which is nonisolated like
    // every other wire-format Core type (default-MainActor isolation).
    nonisolated static let characterVariants = ["a", "b", "c", "d", "e", "f"]

    /// The roster model this profile wears, for a given pose — e.g.
    /// `character-female-d-drive`. Twelve distinct meshes (Kenney Mini
    /// Characters) replace the single Quaternius rig that every body type
    /// used to share at different scales.
    func modelName(pose: DriverPose) -> String {
        // Wearing hair as a prop swaps in the bald cut of the same character,
        // so the prop replaces the baked hair instead of stacking on top of
        // it. Same skeleton, same poses, 144-ish fewer polys. `.bald` takes
        // the bald cut with no prop at all — that's how you get a bare head.
        let scalp = (hair == .bald || hairPropModelName != nil) ? "-bald" : ""
        return "\(rosterName)\(scalp)-\(pose.rawValue)"
    }

    /// Kid-sized racer names for the dice button (profile picker + editors).
    static func randomName() -> String {
        ["Max", "Zip", "Dot", "Rex", "Sky", "Pip",
         "Ace", "Juno", "Bolt", "Nova"].randomElement()!
    }
}
