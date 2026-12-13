import Foundation

/// Every named workshop world has its own editable route. Preserve the
/// assigned UUIDs across rearrangements; edited copies get their own IDs.
nonisolated enum WorldCourses {
    typealias Starter = (name: String, blueprint: TrackBlueprint)
    static let finish = "world-tour"

    private enum Move {
        case run(Int), left, right, sweep, climb(Int), drop(Int)
        case leftLoop, rightLoop, bump, jump, ghost, warp
    }

    private static func prop(_ model: String, _ x: Float, _ z: Float, turn: Int = 0) -> SceneryItem {
        SceneryItem(model: model, x: x, z: z, yaw: Float(turn) * .pi / 2)
    }

    private static func race(_ id: String, _ theme: String, _ title: String,
                             _ paint: RoadStyle.Paint, _ lines: RoadStyle.Lines,
                             _ route: [Move], _ landmarks: [SceneryItem]) -> Starter {
        var plan = TrackBlueprint(trackId: UUID(uuidString: "574F524C-444B-4000-8000-0000000000\(id)")!,
                                  lanes: 2, segments: [], worldTheme: theme, scenery: landmarks,
                                  trackFinish: finish,
                                  roadStyle: RoadStyle(road: paint, guardrail: paint, lines: lines))
        func lay(_ piece: PieceType, _ count: Int = 1, ghost: Bool = false) {
            for _ in 0..<count {
                plan.segments.append(.init(index: plan.segments.count, type: piece, isGhost: ghost ? true : nil))
            }
        }
        lay(.startGate)
        for move in route {
            switch move {
            case .run(let n): lay(.straight, n)
            case .left: lay(.curve90L)
            case .right: lay(.curve90R)
            case .sweep: lay(.curveLarge)
            case .climb(let n): lay(.hillUp, n)
            case .drop(let n): lay(.hillDown, n)
            case .leftLoop: lay(.loopLeft)
            case .rightLoop: lay(.loop)
            case .bump: lay(.bump)
            case .jump: lay(.rampJump)
            case .ghost: lay(.straight, ghost: true)
            case .warp:
                lay(.portalIn)
                let entry = TrackLayoutSolver.solve(plan)
                let exit = entry.exitPosition + rotated([0, 0, 0.8], by: entry.exitYaw)
                plan.segments.append(.init(index: plan.segments.count, type: .portalOut,
                                           portalX: exit.x, portalZ: exit.z))
            }
        }
        lay(.finishGate)
        return (title, plan)
    }

    static func starter(for theme: String) -> Starter? {
        starters.first { $0.blueprint.worldTheme == theme }
    }

    static let starters: [Starter] = [
        race("01", "candy", "Sugar Twist", .cherry, .edges,
             [.run(2), .leftLoop, .run(1), .sweep, .run(2), .sweep, .run(1), .rightLoop, .run(1),
              .left, .run(1), .left, .run(3), .right, .run(2)],
             [prop("food-cupcake", -1.4, 3.8), prop("food-donut", -1.4, 2.7),
              prop("winter-cane-red", -0.7, 1.4), prop("winter-cane-green", -2.3, 1.4),
              prop("food-popsicle", -5.1, 3.3)]),
        race("02", "day", "Sunbeam Sprint", .orange, .center,
             [.run(2), .bump, .run(2), .right, .run(2), .left, .run(1), .left, .run(5), .left,
              .run(1), .jump, .run(3), .left, .run(1)],
             [prop("park-tree-palm", 1.2, 5.9), prop("park-tree-palm", 0.8, 4.2),
              prop("park-tree-palm", 1.6, 3.1), prop("item-cone", -0.8, 4.4),
              prop("item-box", -1.5, 4.4)]),
        race("03", "sunset", "Afterglow", .violet, .twin,
             [.run(4), .left, .run(1), .right, .run(1), .climb(3), .sweep, .run(2), .sweep,
              .run(1), .drop(3), .left, .run(1), .rightLoop, .run(2)],
             [prop("park-tree-palm", -0.6, 7.5), prop("park-tree-palm", 0.5, 7.1),
              prop("canyon-mesa", -0.3, 5.9), prop("park-tree-palm", -2.8, 5.8),
              prop("park-tree-palm", -5.2, 5.8)]),
        race("04", "space", "Binary Orbit", .mint, .off,
             [.run(1), .rightLoop, .run(1), .sweep, .run(2), .sweep, .run(1), .warp, .run(1),
              .leftLoop, .run(1), .sweep, .run(2), .climb(2), .sweep, .run(1), .drop(2), .run(1)],
             [prop("space-planet-rings", -1.8, 2.7), prop("space-moon", -1.8, -1.7),
              prop("space-dish", -2.5, 0.2), prop("space-astronaut-a", -1.4, 0.6),
              prop("space-crystals-a", -0.5, -1.1)]),
        race("05", "city", "Skyline Express", .ocean, .edges,
             [.run(5), .sweep, .run(2), .sweep, .climb(3), .sweep, .run(5), .drop(3), .run(1),
              .left, .run(1), .left, .run(2), .right, .run(2)],
             [prop("city-skyscraper-c", -2, 4.3), prop("city-shop-a", -1, 3.5),
              prop("city-streetlight", -2, 2.6), prop("city-planter", -1.1, 2.5),
              prop("city-shop-a", 4.2, 0.9)]),
        race("06", "town", "School Run", .ocean, .twin,
             [.run(2), .left, .run(2), .right, .run(2), .right, .run(1), .bump, .run(2), .left,
              .run(1), .right, .run(1), .right, .run(4), .left, .run(2)],
             [prop("city-house-a", 1.6, 4), prop("city-house-c", 0.4, 4),
              prop("city-house-f", -0.8, 4), prop("city-house-j", -2, 4),
              prop("city-tree-small", -2.4, 5.8), prop("city-fence", 0.8, 3.5)]),
        race("07", "park", "Clover Chase", .mint, .center,
             [.run(2), .sweep, .sweep, .run(1), .left, .left, .run(1), .sweep, .sweep, .run(2),
              .left, .left, .run(2), .bump, .run(2)],
             [prop("park-tree-oak", -0.8, 1.9), prop("park-tree-default", -3.2, 2.3),
              prop("park-stump", -0.8, 1.3), prop("park-flower-red", -3.2, 1.4),
              prop("park-mushroom-red", -2, 3.9), prop("park-mushroom-red", -2.6, 4.2)]),
        race("08", "speedway", "Pit Lane Rush", .cherry, .edges,
             [.run(4), .sweep, .run(2), .jump, .run(3), .sweep, .run(3), .sweep, .run(3), .right,
              .run(1), .left, .run(1)],
             [prop("race-grandstand", -5, 2.4), prop("race-grandstand-covered", -5, 3.1, turn: 2),
              prop("race-car-red", -4.1, 2.7), prop("race-pylon", -1.7, 3.5),
              prop("race-banner-tower-green", -0.8, 3.6), prop("race-flag-checkers", -2.4, 3.6)]),
        race("09", "castle", "Drawbridge", .orange, .center,
             [.run(4), .left, .run(2), .climb(3), .left, .run(1), .sweep, .run(2), .drop(3),
              .run(1), .right, .run(1), .right, .run(3)],
             [prop("castle-tower", 5.5, 3.6), prop("castle-tower", 6.6, 3.6),
              prop("castle-flag", 6, 3.7), prop("castle-fountain", 2.8, 2.4),
              prop("castle-hedge", 2, 2.4), prop("castle-hedge", 3.6, 2.4)]),
        race("10", "winter", "Snowdrift", .ocean, .edges,
             [.run(2), .climb(3), .run(1), .sweep, .run(2), .sweep, .drop(3), .run(3), .left,
              .run(1), .left, .run(1), .bump, .run(2), .right, .run(1)],
             [prop("winter-tree-decorated-snow", -1.4, 4.8), prop("winter-snowman-hat", -1.8, 3.3),
              prop("winter-sled", -1.3, 2.3), prop("winter-present-a", -2.1, 4.2),
              prop("winter-reindeer", -1.7, 1.1)]),
        race("11", "pirate", "Treasure Hook", .ocean, .off,
             [.run(2), .jump, .run(3), .sweep, .run(4), .sweep, .run(4), .sweep, .run(1), .right,
              .run(1), .leftLoop, .run(1)],
             [prop("pirate-ship-small", -1.3, 3.4), prop("pirate-palm-a", -1.2, 5.3),
              prop("pirate-chest", -3.8, 5), prop("pirate-flag", -3.8, 4.2),
              prop("pirate-barrel", -3.8, 3.4)]),
        race("12", "spooky", "Phantom Passage", .violet, .twin,
             [.run(2), .drop(2), .run(2), .climb(2), .sweep, .run(1), .warp, .run(1), .sweep,
              .run(1), .ghost, .run(1), .sweep, .run(1), .rightLoop, .run(1)],
             [prop("spooky-crypt", -3.5, 6), prop("spooky-ghost", -1.6, 6.3),
              prop("spooky-pine", -4.6, 5.3), prop("spooky-pine", -4.6, 6.3),
              prop("spooky-pumpkin", -2.5, 5.3)]),
        race("13", "golf", "Windmill Bend", .orange, .center,
             [.run(1), .left, .right, .run(2), .right, .left, .run(1), .bump, .run(2), .sweep,
              .run(1), .sweep, .run(2), .left, .right, .run(2), .left, .run(1)],
             [prop("golf-windmill", -1.2, 7.2), prop("golf-ball-red", -1.6, 5.4),
              prop("golf-flag-red", -2.3, 4.5), prop("golf-diamond", -1.1, 4.2),
              prop("golf-ball-blue", -0.5, 3.4), prop("golf-flag-blue", -0.5, 2.4)]),
        race("14", "snacks", "Double Scoop", .cherry, .edges,
             [.run(1), .rightLoop, .run(1), .left, .run(1), .left, .run(1), .leftLoop, .run(2),
              .right, .run(2), .right, .run(2), .bump, .run(2), .left, .run(2)],
             [prop("food-sundae", 2.5, 3.8), prop("food-donut-chocolate", 2.4, 2.7),
              prop("food-burger", 2.4, 1.6), prop("food-fries", 2.4, 0.5),
              prop("food-soda", 5.3, 3.3)]),
        race("15", "construction", "Hard Hat Heights", .lemon, .twin,
             [.run(2), .climb(3), .run(1), .right, .run(1), .climb(2), .run(1), .right, .run(1),
              .drop(2), .run(1), .sweep, .run(5), .drop(3), .right, .run(1)],
             [prop("build-dumpster", -2.7, 4.4), prop("build-barrier", -2.8, 3.1),
              prop("build-sign-stop", -1.2, 4.4), prop("build-cone", -1.3, 3.2),
              prop("build-cone", -1.7, 2.7), prop("build-lightpost", -1.9, 4.4)]),
        race("16", "camp", "Firefly Trail", .lemon, .center,
             [.run(2), .bump, .run(2), .sweep, .run(1), .sweep, .run(1), .left, .run(1), .left,
              .run(3), .sweep, .run(1), .sweep, .run(2), .right, .run(1)],
             [prop("camp-tent-open", -1.2, 4.5), prop("camp-fire-stones", -1.2, 3.5),
              prop("camp-tent-closed", -1.2, 2.3, turn: 2), prop("camp-canoe", -5.1, 5.6),
              prop("park-tree-detailed", -5.6, 6), prop("camp-bush", -4.7, 6)]),
        race("17", "canyon", "Mesa Plunge", .violet, .edges,
             [.run(5), .sweep, .run(3), .sweep, .climb(4), .sweep, .run(6), .drop(4), .run(1),
              .left, .run(2), .jump, .run(3)],
             [prop("canyon-mesa", -2, 3.6), prop("canyon-cactus-short", -0.9, 4.5),
              prop("canyon-cactus-tall", -2.9, 2.4), prop("canyon-rock-a", -1.6, 2.2),
              prop("canyon-rock-c", -0.8, 2.2), prop("canyon-cliff", 3, -1.6)]),
    ]
}
