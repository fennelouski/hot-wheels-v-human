import Foundation

extension TrackBlueprint {
    /// Showcase courses lead the editable and draftable library. The seven
    /// numbered races keep their original IDs, order and progression.
    static let starters = [skyweaver, midwayDash] + presets + WorldCourses.starters

    static let midwayDash: (name: String, blueprint: TrackBlueprint) = {
        // Open horseshoe, 3.2 m wide. The skyline sits on the far side
        // of the promenade as seen by both default builder cameras.
        let track: [PieceType] = [
            .startGate, .straight, .bump, .straight, .curve90R,
            .straight, .straight, .straight, .curve90R,
            .straight, .bump, .straight, .finishGate
        ]
        var scenery: [SceneryItem] = []
        func place(_ item: Midway, _ x: Int, _ z: Int, turn: Int = 0) {
            scenery.append(SceneryItem(model: item.rawValue, x: Float(x) * 0.35,
                                       z: Float(z) * 0.35, yaw: Float(turn) * .pi / 2))
        }
        place(.wheel, -6, 8)
        place(.tower, -8, 6)
        place(.carousel, -2, 8)
        place(.balloon, -10, 9)
        place(.treats, -6, 4)
        place(.tickets, -2, 4)
        place(.gate, -4, 2)
        for x in -7 ... -1 { place(.deck, x, 6) }
        for z in 1...5 { place(.deck, -4, z) }
        for x in [-7, -1] {
            place(.lamps, x, 5)
            for z in 1...3 { place(.fence, x, z, turn: 1) }
        }
        // A second, lower layer frames the rides from the chase camera.
        for x in stride(from: -8, through: 0, by: 2) {
            place(.pennants, x, 12)
        }
        for x in [-11, 2] {
            for z in [1, 4, 7, 10] { place(.topiary, x, z) }
        }
        for x in [-10, -6, -2, 1] {
            scenery.append(SceneryItem(model: "park-tree-palm", x: Float(x)*0.35, z: 4.9, yaw: 0))
        }
        scenery.append(SceneryItem(model: "person-a", x: -1.05, z: 2.10, yaw: 0))
        scenery.append(SceneryItem(model: "person-b", x: -1.40, z: 1.05, yaw: 0))
        let blueprint = TrackBlueprint(
            trackId: UUID(uuidString: "4D494457-4159-4000-8000-000000000001")!,
            lanes: 2, segments: track.enumerated().map { SegmentSpec(index: $0.offset, type: $0.element) },
            worldTheme: "sunset", scenery: scenery, worldEmpty: true)
        return ("Midway Dash", blueprint)
    }()
}
