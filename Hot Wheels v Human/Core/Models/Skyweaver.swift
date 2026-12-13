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
        lay(.straight)
        lay(.loop)
        lay(.straight)
        lay(.curveLarge)

        // Two pitched tiles between transitions give a six-level climb. Both lower
        // lanes sit at seams, half a straight from either support stack.
        lay(.hillUp, 4)
        lay(.curveLarge)
        lay(.straight, 6)
        lay(.hillDown, 4)
        lay(.curve90L)

        // Follow the drop through a lit bore. The two warp rings face
        // one another on the same straight, separated by one missing tile.
        lay(.hillDown, 2)
        lay(.straight)
        lay(.hillUp, 2)
        lay(.curve90L)
        lay(.portalIn)
        let approach = TrackBlueprint(trackId: UUID(), lanes: 2, segments: pieces)
        let runout = TrackLayoutSolver.solve(approach).exitPosition.z
        pieces.append(.init(index: pieces.count, type: .portalOut, portalX: 1.8, portalZ: runout))

        // Three clear flats beyond the launch. The second ring turns the
        // other way across the skyline; its 20 cm sidestep puts us at x=-3.2.
        lay(.straight)
        lay(.rampJump)
        lay(.straight, 3)
        lay(.curve90L)
        lay(.straight)
        lay(.loopLeft)
        lay(.straight, 3)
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
        // Group the fair on one side of the race, not scattered through
        // the infield. No scenery interrupts the two crossing sightlines.
        plant(.wheel, x: 6, z: 16)
        plant(.balloon, x: -13, z: 23)
        for x in [3, 6, 9] { plant(.topiary, x: x, z: 13) }
        return ("Skyweaver", TrackBlueprint(
            trackId: UUID(uuidString: "534B5957-4541-4000-8000-000000000001")!,
            lanes: 2, segments: pieces, worldTheme: "candy", scenery: scenery, worldEmpty: true, trackFinish: "skyweaver"))
    }()
}
