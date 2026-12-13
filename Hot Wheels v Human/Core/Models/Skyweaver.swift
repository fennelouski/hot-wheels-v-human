import Foundation

extension TrackBlueprint {
    /// A folded sprint: race under the bridge at the start, across its top
    /// after the first loop, then under its other end on the home stretch.
    /// Nothing is baked into the scene. Every part can be picked up or undone.
    static let skyweaver: (name: String, blueprint: TrackBlueprint) = {
        var pieces: [SegmentSpec] = []
        func lay(_ tile: PieceType, _ count: Int = 1, ghost: Bool = false) {
            for _ in 0..<count {
                pieces.append(.init(index: pieces.count, type: tile, isGhost: ghost ? true : nil))
            }
        }

        // Northbound at x = 0. Leave the crossing flat, then a small hop.
        lay(.startGate)
        lay(.straight, 4)
        lay(.bump)
        lay(.straight, 2)
        lay(.curveLarge)
        lay(.straight, 2)
        lay(.loop)
        lay(.straight, 2)
        lay(.curveLarge)

        // The middle of a three-piece climb gains two levels. Both lower
        // lanes sit at seams, half a straight from either support stack.
        lay(.hillUp, 3)
        lay(.curveLarge)
        lay(.straight, 6)
        lay(.hillDown, 3)
        lay(.curve90R)

        // Dive through a lit bore and reappear at the far end of the park.
        lay(.hillDown, 2)
        lay(.straight)
        lay(.hillUp, 2)
        lay(.curve90R)
        lay(.portalIn)
        pieces.append(.init(index: pieces.count, type: .portalOut, portalX: 3.0, portalZ: 0.8))
        lay(.curve90R)
        lay(.straight, 2)
        lay(.curve90L)

        // Three clear flats beyond the launch. The second ring turns the
        // other way across the skyline; its 20 cm sidestep puts us at x=-3.2.
        lay(.straight)
        lay(.rampJump)
        lay(.straight, 3)
        lay(.curve90L)
        lay(.straight, 2)
        lay(.loop)
        lay(.straight, 4)
        lay(.curve90L)
        lay(.straight, ghost: true)
        lay(.curve90R)
        lay(.curve90L)
        lay(.finishGate)

        var scenery: [SceneryItem] = []
        func plant(_ item: Midway, x: Int, z: Int, turn: Int = 0) {
            scenery.append(.init(model: item.rawValue, x: Float(x) * 0.35,
                                 z: Float(z) * 0.35, yaw: Float(turn) * .pi / 2))
        }
        // Keep the inside open for reading the weave. Matching lamps mark
        // both sides of the warp; the flags frame the jump's runout.
        for z in [21, 24] { plant(.lamps, x: 7, z: z) }
        for z in [1, 4] { plant(.lamps, x: 8, z: z) }
        for x in [-6, -3, 0, 3] { plant(.pennants, x: x, z: -6) }
        for z in [2, 5, 8, 11, 14, 17] { plant(.topiary, x: -16, z: z) }
        for z in [11, 14, 17, 20] { plant(.topiary, x: 13, z: z) }
        plant(.wheel, x: 5, z: 17)
        plant(.carousel, x: -5, z: 3)
        plant(.balloon, x: -13, z: 23)
        return ("Skyweaver", TrackBlueprint(
            trackId: UUID(uuidString: "534B5957-4541-4000-8000-000000000001")!,
            lanes: 2, segments: pieces, worldTheme: "sunset", scenery: scenery, worldEmpty: true))
    }()
}
