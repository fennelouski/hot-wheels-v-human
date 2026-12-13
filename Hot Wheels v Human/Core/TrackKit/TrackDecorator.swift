import Foundation
import simd

/// Compose a few trackside scenes from the workshop's own toy sets.
/// The route alone determines the seats. Filter hand-placed items *after*
/// planning, never deal a new set of seats around the previous batch.
@MainActor
enum TrackDecorator {
    private struct Kit {
        let landmarks: [String]
        let accents: [String]

        init(_ a: String, _ b: String, _ c: String, _ d: String, _ e: String) {
            landmarks = [a, b]
            accents = [c, d, e]
        }
    }

    // The two silhouettes alternate along the course. Each comes with a
    // pair of shorter companions, staggered closer to the viewer.
    private static let kits: [String: Kit] = [
        "candy": .init("food-cupcake", "food-donut", "winter-cane-red", "food-popsicle", "winter-cane-green"),
        "day": .init("park-tree-palm", "park-tree-oak", "park-flower-red", "park-flower-yellow", "item-coin-gold"),
        "sunset": .init("park-tree-palm", "canyon-mesa", "canyon-cactus-short", "canyon-cactus-tall", "park-stump"),
        "space": .init("space-planet-rings", "space-dish", "space-astronaut-a", "space-moon", "space-crystals-a"),
        "city": .init("city-skyscraper-c", "city-shop-b", "city-planter", "city-streetlight", "city-tree-small"),
        "town": .init("city-house-a", "city-house-f", "city-fence", "city-tree-small", "city-planter"),
        "park": .init("park-tree-oak", "park-tree-detailed", "park-stump", "park-mushroom-red", "park-flower-yellow"),
        "speedway": .init("race-grandstand-covered", "race-pits-office", "race-flag-checkers", "race-lightpost", "race-pylon"),
        "castle": .init("castle-tower", "castle-fountain", "castle-flag", "castle-lantern", "castle-hedge"),
        "winter": .init("winter-tree-decorated-snow", "winter-snowman-hat", "winter-present-a", "winter-lantern", "winter-sled"),
        "pirate": .init("pirate-tower-small", "pirate-palm-b", "pirate-chest", "pirate-barrel", "pirate-flag"),
        "spooky": .init("spooky-crypt", "spooky-pine", "spooky-lantern", "spooky-ghost", "spooky-pumpkin"),
        "golf": .init("golf-windmill", "golf-castle", "golf-flag-red", "golf-ball-blue", "golf-diamond"),
        "snacks": .init("food-burger", "food-sundae", "food-fries", "food-soda", "food-waffle"),
        "construction": .init("build-dumpster", "build-lightpost", "build-cone", "build-sign-stop", "build-barrier"),
        "camp": .init("camp-tent-open", "camp-tent-closed", "camp-fire-stones", "camp-bush", "camp-rock"),
        "canyon": .init("canyon-cliff", "canyon-mesa", "canyon-cactus-tall", "canyon-cactus-short", "park-stump")
    ]

    static let models = Set(kits.values.flatMap { $0.landmarks + $0.accents })

    /// Conservatively enclose the rotated base, including animated turns.
    /// The default also protects unknown handmade pieces and large rides.
    static func radius(_ name: String) -> Float {
        if name.hasPrefix("race-grandstand") || name.hasPrefix("race-pits") ||
            name.hasPrefix("canyon-cliff") || name == "canyon-mesa" { return 0.94 }
        if name == "space-planet-rings" || name == "castle-fountain" { return 0.55 }
        if models.contains(name) { return 0.38 }
        if name.hasPrefix("street-") { return 0.51 }
        return 1
    }

    private static func clear(_ point: SIMD2<Float>, of rect: FootprintRect, radius: Float) -> Bool {
        let dx = max(0, rect.minX - point.x, point.x - rect.maxX)
        let dz = max(0, rect.minZ - point.y, point.y - rect.maxZ)
        let margin = radius + 0.24
        return dx * dx + dz * dz >= margin * margin
    }

    private static func separate(_ item: SceneryItem, from others: [SceneryItem]) -> Bool {
        let margin = radius(item.model) + 0.08
        return others.allSatisfy { other in
            let separation = margin + radius(other.model)
            let delta = SIMD2(item.x - other.x, item.z - other.z)
            return simd_length_squared(delta) >= separation * separation
        }
    }

    static func additions(for track: TrackBlueprint) -> [SceneryItem] {
        let original = track.scenery ?? []
        let room = RaceTuning.maxSceneryItems - original.count
        guard room > 0, !track.segments.isEmpty, track.segments.count <= RaceTuning.maxTrackPieces else { return [] }
        let theme = ArenaEnvironment.theme(named: track.worldTheme, for: track.trackId)
        guard let kit = kits[theme.name] else { return [] }
        let pieces = TrackLayoutSolver.solve(track).pieces
        let spans = pieces.map(\.worldFootprint)
        let edge = ArenaEnvironment.groundSize * 0.5 - 0.5
        let scenes = min(12, 2 + pieces.count / 7)
        var plan: [SceneryItem] = []

        // Sample by piece, not distance across a portal gap. Walk around the
        // *outside* of each local footprint, alternating sides. Leave the
        // open connector, both lanes, ghosts and all elevated spans clear.
        for scene in 0..<scenes {
            let index = min(pieces.count - 1, (scene * 2 + 1) * pieces.count / (scenes * 2))
            let piece = pieces[index], rect = spans[index]
            let axis = rotated([1, 0, 0], by: piece.entryYaw)
            let normal = SIMD2(axis.x, axis.z) * (scene.isMultiple(of: 2) ? 1 : -1)
            let tangent = SIMD2(-normal.y, normal.x)
            let center = SIMD2(rect.minX + rect.maxX, rect.minZ + rect.maxZ) / 2
            let width = abs(normal.x) * (rect.maxX - rect.minX) + abs(normal.y) * (rect.maxZ - rect.minZ)
            let hero = kit.landmarks[scene % kit.landmarks.count]
            let footprint = radius(hero)
            let side = max(0.76, footprint + 0.42)
            let candidates: [(String, Float, Float)] = [
                (hero, footprint + 0.75, 0),
                (kit.accents[scene % 3], 0.69, -side),
                (kit.accents[(scene + 1) % 3], 0.82, side)
            ]
            // If a switchback occupies this side, try the other side or a
            // deeper tier. Only consider previously planned positions here.
            for tier: Float in [1, -1, 1.85, -1.85] {
                let outward = normal * (tier > 0 ? 1 : -1)
                var group: [SceneryItem] = []
                for (model, depth, offset) in candidates {
                    let point = center + outward * (width / 2 + depth + abs(tier) - 1) + tangent * offset
                    let r = radius(model)
                    guard max(abs(point.x), abs(point.y)) + r < edge,
                          spans.allSatisfy({ clear(point, of: $0, radius: r) }) else { continue }
                    let item = SceneryItem(model: model, x: point.x, z: point.y,
                                           yaw: atan2(-outward.x, -outward.y))
                    guard separate(item, from: plan), separate(item, from: group) else { continue }
                    group.append(item)
                }
                if group.isEmpty { continue }
                plan += group
                break
            }
        }
        return Array(plan.filter { separate($0, from: original) }.prefix(room))
    }
}
