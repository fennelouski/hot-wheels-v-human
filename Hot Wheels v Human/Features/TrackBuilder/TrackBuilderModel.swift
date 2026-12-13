//
//  TrackBuilderModel.swift
//  Hot Wheels v Human
//
//  The ONLY mutations are append/removeLast — pieces always attach to the
//  open exit, so invalid tracks are unrepresentable, not error-messaged.
//

import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class TrackBuilderModel {

    private var trackID = UUID()

    #if os(tvOS)
    /// A saved starter adopts a private identity without reloading the
    /// canvas, dropping a selection, or clearing placement and paint undo.
    func adoptSavedIdentity(_ saved: TrackBlueprint) {
        trackID = saved.trackId
        worldTheme = saved.worldTheme
    }
    #endif

    private var trackFinish: String?

    private struct PaintState: Equatable {
        var road: RoadStyle?
        var overrides: [Int: RoadStyle] = [:]
    }

    private var paint = PaintState()
    private var paintUndo: [PaintState] = []
    var inspectPort = false
    var styleIndex: Int? {
        didSet { if styleIndex == nil { inspectPort = false } }
    }
    var canUndoPaint: Bool { !paintUndo.isEmpty }
    var roadStyle: RoadStyle { paint.road ?? RoadStyle() }
    func pieceStyle(_ index: Int) -> RoadStyle { paint.overrides[index] ?? roadStyle }
    func isPainted(_ index: Int) -> Bool { paint.overrides[index] != nil }

    private func applyPaint(_ next: PaintState) {
        guard next != paint else { return }
        paintUndo.append(paint)
        if paintUndo.count > 32 { paintUndo.removeFirst() }
        paint = next
    }

    func paintTrack(_ style: RoadStyle) {
        applyPaint(PaintState(road: style == RoadStyle() ? nil : style))
    }

    func paintPiece(_ index: Int, _ style: RoadStyle?) {
        guard types.indices.contains(index) else { return }
        var next = paint
        next.overrides[index] = style == roadStyle ? nil : style
        applyPaint(next)
    }

    func undoPaint() {
        guard let previous = paintUndo.popLast() else { return }
        paint = previous
    }

    private func resetPaint(_ bp: TrackBlueprint? = nil) {
        paint = PaintState(road: bp?.roadStyle)
        if let bp {
            for (index, part) in bp.segments.enumerated() { paint.overrides[index] = part.roadOverride }
        }
        paintUndo.removeAll()
        styleIndex = nil
    }
    private var legacyRings: Set<Int> = []
    private(set) var types: [PieceType] = [.startGate]
    /// Portal exit spots, keyed by SEGMENT INDEX of the portalOut piece.
    /// Indices are stable because mutations are append/removeLast only.
    private(set) var portalExits: [Int: SIMD2<Float>] = [:]
    /// The portal exit awaiting placement — the next ground tap puts it
    /// there (then normal tapping resumes).
    private(set) var placingPortalIndex: Int?
    /// Segment indices built as ghost pieces. Stable for the same reason
    /// `portalExits` is: mutations are append/removeLast only.
    private(set) var ghostIndices: Set<Int> = []
    /// Ghost mode: pieces placed while this is on come out invisible.
    /// Sticky, so a kid can lay a whole ghost stretch without re-tapping.
    var placingGhost = false
    /// Picked world (ArenaEnvironment theme name); nil = surprise me.
    private(set) var worldTheme: String?
    /// Hand-placed decorations — any prop from any world.
    private(set) var scenery: [SceneryItem] = []
    private var sceneryIDs: [UUID] = []
    private struct DecorationBatch {
        let id: UUID
        let replacedFlatTerrain: Bool
        let ids: [UUID]
        let items: [SceneryItem]
    }
    private var decorationBatches: [DecorationBatch] = []

    struct DecorationChoice: Identifiable {
        let id: UUID
        let index: Int
        let item: SceneryItem
    }
    var decorationChoices: [DecorationChoice] {
        zip(sceneryIDs, scenery.enumerated()).map { id, indexed in
            DecorationChoice(id: id, index: indexed.offset, item: indexed.element)
        }
    }
    /// The decoration the kid is currently placing (palette selection);
    /// taps on the ground drop one of these.
    var placingModel: String?
    /// A placed decoration picked up for moving (tap it → tap the ground).
    var movingIndex: Int?
    /// Decorate mode: palette shows the decoration box, drag pans the
    /// world instead of orbiting. Lives here (not view state) so the 3D
    /// view can switch its gestures on it.
    var decorating = false
    /// Empty world — theme look only, the kid places everything.
    private(set) var worldEmpty = false
    private(set) var terrainDressed = false

    var blueprint: TrackBlueprint {
        var bp = makeBlueprint(types)
        bp.trackFinish = trackFinish
        bp.roadStyle = paint.road
        bp.worldTheme = worldTheme
        bp.scenery = scenery.isEmpty ? nil : scenery
        bp.worldEmpty = worldEmpty ? true : nil
        bp.terrainDressed = terrainDressed ? true : nil
        return bp
    }

    var layout: TrackLayout { TrackLayoutSolver.solve(blueprint) }

    /// Ready to race: validator-approved as-is (finish gate or circuit).
    var isRaceable: Bool { BlueprintValidator.validate(blueprint).isValid }
    var hasFinish: Bool { types.last == .finishGate }

    /// Spice count — loops/bumps/ramps make a track harder.
    var difficulty: Int {
        types.filter { [.loop, .loopLeft, .bump, .rampJump].contains($0) }.count
    }

    /// Would appending this piece keep the track buildable?
    func canAppend(_ type: PieceType) -> Bool {
        guard !hasFinish, types.count < RaceTuning.maxTrackPieces else { return false }
        guard type != .startGate else { return false }
        // Portals only arrive as a pair, through appendPortal().
        guard type != .portalIn, type != .portalOut else { return false }
        let candidate = makeBlueprint(types + [type])
        // Finish gate must produce a fully valid track; anything else only
        // needs to keep the structure sound (ending comes later).
        return BlueprintValidator.validate(candidate, requireEnding: type == .finishGate).isValid
    }

    func append(_ type: PieceType) {
        guard canAppend(type) else {
            SoundBank.shared.play("nope_wobble")
            return
        }
        types.append(type)
        if placingGhost { ghostIndices.insert(types.count - 1) }
        SoundBank.shared.play("track_snap_connect")
    }

    /// Tap a piece already on the track to flip it solid ↔ ghost. Placing
    /// in ghost mode is for a run of them; this is for changing your mind
    /// about one, which is most of what building actually is.
    func toggleGhost(at index: Int) {
        guard types.indices.contains(index) else { return }
        if ghostIndices.remove(index) == nil { ghostIndices.insert(index) }
        SoundBank.shared.play("confirm_sparkle")
    }

    func removeLast() {
        guard types.count > 1 else { return }
        // Portals leave as the pair they arrived as — a lone ring is
        // nothing (and the validator would brick every further append).
        if types.last == .portalOut {
            portalExits.removeValue(forKey: types.count - 1)
            ghostIndices.remove(types.count - 1)
            placingPortalIndex = nil
            types.removeLast()
        }
        ghostIndices.remove(types.count - 1)
        legacyRings.remove(types.count - 1)
        types.removeLast()
        // Don't resurrect a removed tile's color on a later append.
        let count = types.count
        paint.overrides = paint.overrides.filter { $0.key < count }
        for i in paintUndo.indices {
            let keep = paintUndo[i].overrides.filter { $0.key < count }
            paintUndo[i].overrides = keep
        }
        if let styleIndex { self.styleIndex = min(styleIndex, count - 1) }
        SoundBank.shared.play("piece_delete_pop")
    }

    func clear() {
        resetPaint()
        trackID = UUID()
        trackFinish = nil
        legacyRings.removeAll()
        types = [.startGate]
        scenery = []
        sceneryIDs = []
        decorationBatches = []
        terrainDressed = false
        placingModel = nil
        movingIndex = nil
        portalExits = [:]
        ghostIndices = []
        placingPortalIndex = nil
    }

    /// "Start from one of these" — replace the build with a preset track.
    func load(preset: TrackBlueprint) {
        resetPaint(preset)
        trackID = preset.trackId
        trackFinish = preset.trackFinish
        legacyRings = Set(preset.segments.filter { $0.type == .loop && $0.wideLoop != true }.map(\.index))
        types = preset.segments.map(\.type)
        portalExits = Dictionary(uniqueKeysWithValues:
            preset.segments.compactMap { segment in
                guard let x = segment.portalX, let z = segment.portalZ else { return nil }
                return (segment.index, SIMD2(x, z))
            })
        ghostIndices = Set(preset.segments.filter { $0.isGhost == true }.map(\.index))
        placingPortalIndex = nil
        worldTheme = preset.worldTheme
        scenery = preset.scenery ?? []
        sceneryIDs = scenery.map { _ in UUID() }
        decorationBatches = []
        worldEmpty = preset.worldEmpty ?? false
        terrainDressed = preset.terrainDressed == true
        placingModel = nil
        movingIndex = nil
        SoundBank.shared.play("confirm_sparkle")
    }

    // MARK: Portals

    /// Any piece of the track below the ground? (The 3D view fades the
    /// terrain so digging feels fluid — never a fight with the dirt.)
    var isDigging: Bool {
        layout.pieces.contains(where: TunnelPlan.isUnderground)
    }

    var canAppendPortal: Bool {
        defaultPortalExit != nil
    }

    /// Keep the familiar nearby exit when it fits, then try the other side.
    /// A clear corner beyond the current footprint remains available when
    /// a bend points the nearby defaults back through an earlier segment.
    private var defaultPortalExit: SIMD2<Float>? {
        guard !hasFinish, placingPortalIndex == nil,
              types.count + 2 <= RaceTuning.maxTrackPieces else { return nil }
        let exit = layout.exitPosition
        let side = rotated([1.6, 0, 0], by: layout.exitYaw)
        let farX = (layout.pieces.map(\.worldFootprint.maxX).max() ?? exit.x) + 3
        let farZ = (layout.pieces.map(\.worldFootprint.maxZ).max() ?? exit.z) + 3
        for position in [SIMD2(exit.x + side.x, exit.z + side.z),
                         SIMD2(exit.x - side.x, exit.z - side.z),
                         SIMD2(farX, farZ)] {
            var candidate = makeBlueprint(types + [.portalIn, .portalOut])
            candidate.segments[candidate.segments.count - 1].portalX = position.x
            candidate.segments[candidate.segments.count - 1].portalZ = position.y
            if BlueprintValidator.validate(candidate, requireEnding: false).isValid { return position }
        }
        return nil
    }

    /// Add a portal PAIR: the entry ring on the open exit, the exit ring
    /// at a default spot beside the track — then the next ground tap
    /// moves it wherever the kid wants.
    func appendPortal() {
        guard let position = defaultPortalExit else {
            SoundBank.shared.play("nope_wobble")
            return
        }
        types.append(.portalIn)
        types.append(.portalOut)
        if placingGhost {
            ghostIndices.formUnion([types.count - 2, types.count - 1])
        }
        portalExits[types.count - 1] = position
        placingPortalIndex = types.count - 1
        SoundBank.shared.play("track_snap_connect")
    }

    /// Set the pending portal exit down where the kid tapped — rejected
    /// (with the nope sound) if the track would land on top of itself.
    @discardableResult
    func placePortalExit(atX x: Float, z: Float) -> Bool {
        guard x.isFinite, z.isFinite, let index = placingPortalIndex else { return false }
        let previous = portalExits[index]
        portalExits[index] = SIMD2(x, z)
        let check = BlueprintValidator.validate(blueprint, requireEnding: false)
        guard check.isValid else {
            portalExits[index] = previous
            SoundBank.shared.play("nope_wobble")
            return false
        }
        placingPortalIndex = nil
        SoundBank.shared.play("track_snap_connect")
        return true
    }

    /// Remote-native equivalent of picking an exit ring in the scene.
    func pickPortalExit(at index: Int) {
        guard types.indices.contains(index), types[index] == .portalOut else { return }
        placingPortalIndex = index
    }

    func cancelPortalPlacement() { placingPortalIndex = nil }

    /// Tiles tile: street pieces snap to the FULL 0.7 m traffic grid
    /// (so hand-laid roads join the street graph placed cars drive),
    /// paths to a half-tile grid; both place un-rotated so pieces butt
    /// cleanly. People place un-rotated so their patrol axis is
    /// predictable. Everything else lands on a random quarter turn —
    /// tidy but not stamped.
    private static func isTile(_ model: String) -> Bool {
        model.hasPrefix("street-") || model.hasPrefix("city-path") || Midway(rawValue: model) != nil
    }

    private static func snapped(_ value: Float, model: String) -> Float {
        if let grid = Midway(rawValue: model)?.grid { return (value / grid).rounded() * grid }
        if model.hasPrefix("street-") { return (value / 0.7).rounded() * 0.7 }
        if model.hasPrefix("city-path") { return (value / 0.35).rounded() * 0.35 }
        return value
    }

    /// These remain ordinary editable items. Never undo over a moved,
    /// repainted or newly placed object, even if it looks like a generated one.
    var lastAutoDecorationID: UUID? { decorationBatches.last?.id }

    var canUndoAutoDecoration: Bool {
        guard let batch = decorationBatches.last else { return false }
        return sceneryIDs.suffix(batch.ids.count).elementsEqual(batch.ids)
            && scenery.suffix(batch.items.count).elementsEqual(batch.items)
    }

    @discardableResult
    func autoDecorate() -> Int {
        guard placingPortalIndex == nil, movingIndex == nil else { return 0 }
        let draft = blueprint
        let additions = TrackDecorator.additions(for: draft)
        let theme = ArenaEnvironment.theme(named: draft.worldTheme, for: draft.trackId).name
        let sculpt = !terrainDressed && !RaceTuning.groundlessThemes.contains(theme)
        guard sculpt || !additions.isEmpty else { return 0 }
        let ids = additions.map { _ in UUID() }
        decorationBatches.append(DecorationBatch(id: UUID(), replacedFlatTerrain: sculpt, ids: ids, items: additions))
        if sculpt { terrainDressed = true }
        if decorationBatches.count > 32 { decorationBatches.removeFirst() }
        scenery += additions
        sceneryIDs += ids
        placingModel = nil
        SoundBank.shared.play("confirm_sparkle")
        return additions.count
    }

    @discardableResult
    func undoAutoDecoration() -> Bool {
        guard canUndoAutoDecoration, let batch = decorationBatches.popLast() else { return false }
        scenery.removeLast(batch.items.count)
        sceneryIDs.removeLast(batch.ids.count)
        if batch.replacedFlatTerrain { terrainDressed = false }
        movingIndex = nil
        SoundBank.shared.play("piece_delete_pop")
        return true
    }

    /// Drop the selected decoration where the kid tapped.
    func placeScenery(atX x: Float, z: Float) {
        guard let model = placingModel,
              scenery.count < RaceTuning.maxSceneryItems else {
            SoundBank.shared.play("nope_wobble")
            return
        }
        let yaw: Float = Self.isTile(model) || SceneryPlacer.isPerson(model)
            ? 0 : [0, .pi / 2, .pi, 3 * .pi / 2].randomElement() ?? 0
        scenery.append(SceneryItem(model: model,
                                   x: Self.snapped(x, model: model),
                                   z: Self.snapped(z, model: model), yaw: yaw))
        sceneryIDs.append(UUID())
        SoundBank.shared.play("track_snap_connect")
    }

    /// Set the picked-up decoration down where the kid tapped.
    func moveScenery(atX x: Float, z: Float) {
        guard let index = movingIndex, scenery.indices.contains(index) else {
            movingIndex = nil
            return
        }
        scenery[index].x = Self.snapped(x, model: scenery[index].model)
        scenery[index].z = Self.snapped(z, model: scenery[index].model)
        movingIndex = nil
        SoundBank.shared.play("track_snap_connect")
    }

    /// Tap the picked-up item again: spin it a quarter turn (stays held).
    func rotatePickedScenery() {
        guard let index = movingIndex, scenery.indices.contains(index) else { return }
        scenery[index].yaw += .pi / 2
        SoundBank.shared.play("track_snap_connect")
    }

    var pickedFinish: Midway.Finish? {
        guard let index = movingIndex, scenery.indices.contains(index),
              Midway(rawValue: scenery[index].model) != nil else { return nil }
        return scenery[index].finish.flatMap(Midway.Finish.init) ?? .carnival
    }

    func repaintPickedScenery() {
        guard let index = movingIndex, let next = pickedFinish?.next else { return }
        scenery[index].finish = next == .carnival ? nil : next.rawValue
        SoundBank.shared.play("confirm_sparkle")
    }

    /// The TV's selected-item inspector can remove any decoration, not
    /// only the most recently placed one. Picking another remains explicit.
    func removePickedScenery() {
        guard let index = movingIndex, scenery.indices.contains(index) else { return }
        scenery.remove(at: index)
        sceneryIDs.remove(at: index)
        movingIndex = nil
        SoundBank.shared.play("piece_delete_pop")
    }

    func removeLastScenery() {
        movingIndex = nil
        if !scenery.isEmpty {
            scenery.removeLast()
            sceneryIDs.removeLast()
            SoundBank.shared.play("piece_delete_pop")
        }
    }

    /// Only a blank canvas or an untouched factory starter can be switched
    /// to a different course. Saving a copy forks its ID, even without edits.
    var offersWorldTracks: Bool {
        guard !worldEmpty, placingModel == nil, movingIndex == nil, !canUndoPaint else { return false }
        if types == [.startGate], scenery.isEmpty, paint == PaintState(), trackFinish == nil { return true }
        guard let worldTheme, let item = WorldCourses.starter(for: worldTheme),
              item.blueprint.trackId == trackID else { return false }
        return blueprint == item.blueprint
    }

    var activeCourseName: String? {
        guard offersWorldTracks, let worldTheme, let item = WorldCourses.starter(for: worldTheme),
              item.blueprint.trackId == trackID else { return nil }
        return item.name
    }

    func startBlankWorld() {
        guard offersWorldTracks else { return }
        clear()
        worldEmpty = true
    }

    /// Surprise uses the same four options as the legacy hashed scenery.
    func selectWorld(_ name: String?) {
        if offersWorldTracks {
            let options = RaceTuning.hashedThemeNames.filter { $0 != worldTheme }
            if let selection = name ?? options.randomElement(),
               let starter = WorldCourses.starter(for: selection) {
                load(preset: starter.blueprint)
                return
            }
        }
        guard worldTheme != name else { return }
        worldTheme = name
        SoundBank.shared.play("confirm_sparkle")
    }

    /// Empty world toggle — keep the sky and ground, clear the stuff.
    func toggleWorldEmpty() {
        worldEmpty.toggle()
        SoundBank.shared.play("confirm_sparkle")
    }

    func shuffle() {
        resetPaint()
        legacyRings.removeAll()
        trackFinish = nil
        portalExits = [:]
        ghostIndices = []
        placingPortalIndex = nil
        movingIndex = nil
        placingModel = nil
        let generated = RandomTrackGenerator.generate(pieceCount: Int.random(in: 8...14))
        trackID = generated.trackId
        types = generated.segments.map(\.type)
        SoundBank.shared.play("shuffle_dice")
    }

    @discardableResult
    func save(named name: String, into context: ModelContext, appModel: AppModel) -> Bool {
        // Save keeps the previous version available in the library. A
        // new record identity avoids overwriting a preset or loaded track.
        var bp = blueprint
        if bp.terrainDressed == true {
            bp.worldTheme = RaceTuning.resolvedThemeName(bp.worldTheme, for: bp.trackId)
        }
        bp.trackId = UUID()
        do {
            let record = try TrackBlueprintRecord(name: name, blueprint: bp)
            context.insert(record)
            do {
                try context.save()
            } catch {
                context.delete(record)
                return false
            }
        } catch {
            return false
        }
        trackID = bp.trackId
        worldTheme = bp.worldTheme
        appModel.selectedBlueprint = bp
        SoundBank.shared.play("track_save_stamp")
        return true
    }

    private func makeBlueprint(_ types: [PieceType]) -> TrackBlueprint {
        TrackBlueprint(trackId: trackID, lanes: 2,
                       segments: types.enumerated().map { index, type in
                           var tile = SegmentSpec(index: index, type: type,
                                       portalX: portalExits[index]?.x,
                                       portalZ: portalExits[index]?.y,
                                       isGhost: ghostIndices.contains(index) ? true : nil)
                           tile.roadOverride = paint.overrides[index]
                           if legacyRings.contains(index) { tile.wideLoop = nil }
                           return tile
                       })
    }
}
