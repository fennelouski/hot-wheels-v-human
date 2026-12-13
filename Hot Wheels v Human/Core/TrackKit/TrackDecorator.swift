import Foundation
import simd

/// Dress the whole course in passes: establish sights along its length,
/// frame them with scenery behind the track, then add smaller roadside details.
/// The seats are deterministic even when the track is saved and reopened.
@MainActor
enum TrackDecorator {
    private struct Kit {
        let landmarks: [String]
        let accents: [String]
        let backdrop: String

        init(_ a: String, _ b: String, _ c: String, _ d: String, _ e: String, _ backdrop: String) {
            landmarks = [a, b]
            accents = [c, d, e]
            self.backdrop = backdrop
        }
    }

    // Themes reuse editable workshop assets so the player can make the world their own.
    private static let kits: [String: Kit] = [
        "candy": .init("food-cupcake", "food-donut", "winter-cane-red", "food-popsicle", "winter-cane-green", "food-cake"),
        "day": .init("park-tree-palm", "park-tree-oak", "park-flower-red", "park-flower-yellow", "item-coin-gold", "park-tree-detailed"),
        "sunset": .init("park-tree-palm", "canyon-mesa", "canyon-cactus-short", "canyon-cactus-tall", "park-stump", "canyon-cliff"),
        "space": .init("space-planet-rings", "space-dish", "space-astronaut-a", "space-moon", "space-crystals-a", "space-meteor-detailed"),
        "city": .init("city-skyscraper-c", "city-shop-b", "city-planter", "city-streetlight", "city-tree-small", "city-skyscraper-e"),
        "town": .init("city-house-a", "city-house-f", "city-fence", "city-tree-small", "city-planter", "city-house-c"),
        "park": .init("park-tree-oak", "park-tree-detailed", "park-stump", "park-mushroom-red", "park-flower-yellow", "park-tree-default"),
        "speedway": .init("race-grandstand-covered", "race-pits-office", "race-flag-checkers", "race-lightpost", "race-pylon", "race-banner-tower-red"),
        "castle": .init("castle-tower", "castle-fountain", "castle-flag", "castle-lantern", "castle-hedge", "castle-siege-tower"),
        "winter": .init("winter-tree-decorated-snow", "winter-snowman-hat", "winter-present-a", "winter-lantern", "winter-sled", "winter-train-loco"),
        "pirate": .init("pirate-tower-small", "pirate-palm-b", "pirate-chest", "pirate-barrel", "pirate-flag", "pirate-ship-wreck"),
        "spooky": .init("spooky-crypt", "spooky-pine", "spooky-lantern", "spooky-ghost", "spooky-pumpkin", "spooky-crypt-a"),
        "golf": .init("golf-windmill", "golf-castle", "golf-flag-red", "golf-ball-blue", "golf-diamond", "golf-gate"),
        "snacks": .init("food-burger", "food-sundae", "food-fries", "food-soda", "food-waffle", "food-pizza"),
        "construction": .init("build-dumpster", "build-lightpost", "build-cone", "build-sign-stop", "build-barrier", "build-fence"),
        "camp": .init("camp-tent-open", "camp-tent-closed", "camp-fire-stones", "camp-bush", "camp-rock", "camp-canoe"),
        "canyon": .init("canyon-cliff", "canyon-mesa", "canyon-cactus-tall", "canyon-cactus-short", "park-stump", "canyon-rock-a")
    ]

    private static let backdropModels = Set(kits.values.map(\.backdrop))
    static let models = Set(kits.values.flatMap { $0.landmarks + $0.accents }).union(backdropModels)

    /// Conservatively enclose the rotated base, including animated turns.
    /// The default also protects unknown handmade pieces and large rides.
    static func radius(_ name: String) -> Float {
        if name.hasPrefix("race-grandstand") || name.hasPrefix("race-pits") { return 1.10 }
        if name.hasPrefix("canyon-cliff") || name == "canyon-mesa" { return 0.94 }
        if backdropModels.contains(name) { return 1.10 }
        if name == "space-planet-rings" { return 0.71 }
        if name.hasPrefix("space-") || name.hasPrefix("race-") || name == "castle-fountain" { return 0.55 }
        if models.contains(name) { return 0.38 }
        if name.hasPrefix("street-") { return 0.51 }
        return 1
    }

    static func radius(of item: SceneryItem) -> Float {
        radius(item.model) * item.visualScale
    }

    private static func clear(_ point: SIMD2<Float>, of rect: FootprintRect, radius: Float) -> Bool {
        let dx = max(0, rect.minX - point.x, point.x - rect.maxX)
        let dz = max(0, rect.minZ - point.y, point.y - rect.maxZ)
        let margin = radius + 0.24
        return dx * dx + dz * dz >= margin * margin
    }

    private static func separate(_ item: SceneryItem, from others: [SceneryItem]) -> Bool {
        let margin = radius(of: item) + 0.08
        return others.allSatisfy { other in
            let separation = margin + radius(of: other)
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
        let districtCount = min(pieces.count, min(16, 3 + pieces.count / 5))
        // Sample real pieces, never free space between portal endpoints.
        // Explicit end seats make the start and finish feel intentional.
        let districts: [Int] = (0..<districtCount).map { ordinal in
            districtCount == 1 ? 0 : ordinal * (pieces.count - 1) / (districtCount - 1)
        }
        var plan: [SceneryItem] = []

        func place(_ model: String, at index: Int, side: Float, setback: Float, offset: Float, scale: Float = 1) {
            let axis = rotated([1, 0, 0], by: pieces[index].entryYaw)
            let normal = SIMD2(axis.x, axis.z) * side
            let tangent = SIMD2(-normal.y, normal.x)
            let rect = spans[index]
            let center = SIMD2(rect.minX + rect.maxX, rect.minZ + rect.maxZ) / 2
            let halfWidth = (abs(normal.x) * (rect.maxX - rect.minX)
                           + abs(normal.y) * (rect.maxZ - rect.minZ)) / 2
            let r = radius(model) * scale
            // Tight loops and crossings can occupy an entire side. Try the
            // other verge before moving the scene farther into the landscape.
            let seatOptions: [(Float, Float)] = [(0, 1), (0, -1), (0.9, 1), (0.9, -1),
                                                 (2.2, 1), (2.2, -1), (3.6, 1), (3.6, -1)]
            for (extra, flip) in seatOptions {
                let outward = normal * flip
                let point = center + outward * (halfWidth + r + setback + extra) + tangent * offset
                guard max(abs(point.x), abs(point.y)) + r < edge,
                      spans.allSatisfy({ clear(point, of: $0, radius: r) }) else { continue }
                let item = SceneryItem(model: model, x: point.x, z: point.y,
                                       yaw: atan2(-outward.x, -outward.y),
                                       sceneScale: scale == 1 ? nil : scale)
                guard separate(item, from: plan) else { continue }
                let matchingSeat = original.contains { $0.x == item.x && $0.z == item.z && $0.model == item.model }
                guard matchingSeat || separate(item, from: original) else { continue }
                plan.append(item)
                return
            }
        }

        // Run each depth band across the full route before starting the next.
        // An already decorated course with only a few open slots gets landmarks
        // spread along the route rather than all available props at its start.
        for layer in 0..<6 {
            for (ordinal, index) in districts.enumerated() {
                guard plan.count < RaceTuning.maxSceneryItems else { break }
                let side: Float = ordinal.isMultiple(of: 2) ? 1 : -1
                switch layer {
                case 0:
                    let isGatewayOrVista = ordinal == 0 || ordinal == districts.count - 1 || ordinal % 4 == 2
                    place(kit.landmarks[ordinal % 2], at: index, side: side, setback: 0.75,
                          offset: isGatewayOrVista ? 0.3 : 0, scale: isGatewayOrVista ? 2.25 : 1.35)
                case 1:
                    guard districtCount >= 3 else { continue }
                    place(kit.backdrop, at: index, side: -side, setback: 2.3,
                          offset: ordinal.isMultiple(of: 2) ? 0.65 : -0.65,
                          scale: ordinal % 4 == 1 ? 2.65 : 1.55)
                case 2:
                    place(kit.accents[ordinal % 3], at: index, side: side, setback: 0.35, offset: -1.15)
                case 3:
                    place(kit.accents[(ordinal + 1) % 3], at: index, side: -side, setback: 0.45, offset: 1.25)
                case 4:
                    guard districtCount >= 3 else { continue }
                    place(kit.landmarks[(ordinal + 1) % 2], at: index, side: side, setback: 2.65, offset: 1.45, scale: 1.4)
                default:
                    // Link the landmark clusters with accents beyond their
                    // shoulders. Tight districts still keep empty breathing room.
                    guard districtCount >= 3 else { continue }
                    place(kit.accents[(ordinal + 2) % 3], at: index, side: -side, setback: 1.35,
                          offset: -2.0, scale: 1.15)
                }
            }
        }
        return Array(plan.filter { separate($0, from: original) }.prefix(room))
    }
}
