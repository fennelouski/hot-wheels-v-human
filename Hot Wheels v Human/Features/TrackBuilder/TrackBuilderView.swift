//
//  TrackBuilderView.swift
//  Hot Wheels v Human
//
//  3D builder: live orbit/zoom scene up top with an overhead mini-map
//  (tap to grow it), piece palette below, toolbar of big friendly
//  buttons. No free placement — pieces attach to the open exit with
//  derived orientation, so a kid can't build a broken track.
//

import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct TrackBuilderView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    @State private var model = TrackBuilderModel()
    @State private var savedBlueprint: TrackBlueprint?
    @State private var previewing = false
    @State private var mapExpanded = false
    @State private var showingWorlds = false
    @State private var saveFailed = false
    @State private var decorationStatus: String?
    @Query(sort: \TrackBlueprintRecord.name) private var savedRecords: [TrackBlueprintRecord]

    var body: some View {
        #if os(tvOS)
        TVTrackBuilderView()
        #else
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                Label("Track Builder", systemImage: "wrench.and.screwdriver.fill")
                    .font(.system(size: 36, weight: .heavy, design: .rounded))
                worldChip
                Button {
                    if model.styleIndex != nil { model.styleIndex = nil }
                    else {
                        showingWorlds = false
                        model.decorating = false
                        model.movingIndex = nil
                        model.placingModel = nil
                        model.styleIndex = 0
                    }
                } label: {
                    Label(model.styleIndex == nil ? "Style" : "Done",systemImage:"paintpalette.fill")
                        .font(.system(size:19,weight:.bold,design:.rounded))
                        .frame(minHeight:44)
                }
                .disabled(model.placingPortalIndex != nil)
                .accessibilityIdentifier("roadStyle")
                Spacer()
                Text("\(model.types.count) \(model.types.count == 1 ? "piece" : "pieces")")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                HStack(spacing: 2) {
                    ForEach(0..<min(model.difficulty, 5), id: \.self) { _ in
                        Image(systemName: "flame.fill").foregroundStyle(.orange)
                    }
                }
                .font(.system(size: 20))
            }
            .padding(.horizontal, 20)

            HStack(spacing:0) {
            TrackBuilder3DView(model: model, browsingWorlds: showingWorlds, previewing: previewing)
                .frame(maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay(alignment: .topTrailing) { if !model.inspectPort { miniMap } }
                .overlay(alignment: .bottom) {
                    // World strip beats the preset row — it only shows
                    // while the kid is actively picking a world.
                    if showingWorlds {
                        worldRow
                    } else if model.types == [.startGate], !model.decorating {
                        // Fresh canvas → offer the starter tracks.
                        presetRow
                    }
                }
                .overlay(alignment: .topLeading) {
                    if model.decorating, let finish = model.pickedFinish {
                        HStack(spacing: 12) {
                            Button { model.repaintPickedScenery() } label: {
                                Label("Paint", systemImage: "paintpalette.fill")
                                    .frame(minHeight: 60)
                            }
                            .accessibilityIdentifier("midwayPaint")
                            .accessibilityValue(finish.rawValue.capitalized)
                            Button { model.rotatePickedScenery() } label: {
                                Label("Turn", systemImage: "rotate.right")
                                    .frame(minHeight: 60)
                            }
                            Button { model.movingIndex = nil } label: {
                                Label("Done", systemImage: "checkmark")
                                    .frame(minHeight: 60)
                            }
                        }
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .buttonStyle(.bordered).tint(.yellow)
                        .padding(8)
                        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 20))
                        .padding(10)
                    } else if model.decorating && model.movingIndex == nil && model.placingModel == nil {
                        HStack(spacing: 10) {
                            Button {
                                let previous = model.lastAutoDecorationID
                                model.autoDecorate()
                                decorationStatus = previous != model.lastAutoDecorationID ? "World dressed" : "No open spots"
                            } label: {
                                Label("Auto Decorate", systemImage: "wand.and.stars")
                                    .frame(minHeight: 60)
                            }
                            .accessibilityIdentifier("trackAutoDecorate")
                            if model.canUndoAutoDecoration {
                                Button {
                                    if model.undoAutoDecoration() { decorationStatus = nil }
                                } label: {
                                    Label("Undo set", systemImage: "arrow.uturn.backward")
                                        .frame(minHeight: 60)
                                }
                                .accessibilityIdentifier("trackUndoAutoDecorate")
                            }
                            if let decorationStatus {
                                Text(decorationStatus).font(.system(.subheadline, design: .rounded))
                                    .accessibilityIdentifier("trackDecorationStatus")
                            }
                        }
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .buttonStyle(.bordered)
                        .tint(.yellow)
                        .padding(8)
                        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 20))
                        .padding(10)
                    } else if model.decorating {
                        Text(model.movingIndex != nil ? "Tap where it should go — tap it again to spin it!"
                             : model.placingModel != nil ? "Tap the ground to place it!"
                             : "Pick a decoration below — or tap one you placed to move it!")
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(10)
                    }
                }
                .padding(.horizontal, 16)
                if model.styleIndex != nil {
                    ScrollView { RoadStylePanel(model:model) }
                        .frame(width:360)
                        .padding(.horizontal,12)
                        .background(.white.opacity(0.04), in:RoundedRectangle(cornerRadius:20))
                        .padding(.trailing,16)
                }
            }

            if model.styleIndex != nil {
                EmptyView()
            } else if model.decorating {
                DecorPaletteView(model: model)
            } else {
                PiecePaletteView(model: model)
            }

            HStack(spacing: 14) {
                // Build ↔ Decorate. In decorate mode the palette turns into
                // the decoration box (every world's props) and Undo removes
                // the last placed decoration.
                Button {
                    model.decorating.toggle()
                    decorationStatus = nil
                    if !model.decorating {
                        model.placingModel = nil
                        model.movingIndex = nil
                    }
                    SoundBank.shared.play("confirm_sparkle")
                } label: {
                    Label(model.decorating ? "Build" : "Decorate",
                          systemImage: model.decorating
                              ? "wrench.and.screwdriver.fill" : "paintbrush.fill")
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 14)
                        .frame(height: 60)
                }
                .buttonStyle(.bordered)
                .tint(model.decorating ? .orange : nil)
                .accessibilityIdentifier("decorateToggle")
                .disabled(model.styleIndex != nil)
                toolButton("Undo", systemImage: "arrow.uturn.backward") {
                    if model.styleIndex != nil { model.undoPaint() }
                    else if model.decorating {
                        if !model.undoAutoDecoration() { model.removeLastScenery() }
                        decorationStatus = nil
                    } else { model.removeLast() }
                }
                toolButton("Clear", systemImage: "trash") { model.clear(); decorationStatus = nil }
                toolButton("Shuffle", systemImage: "dice.fill") {
                    model.shuffle()
                    savedBlueprint = nil
                }
                Spacer()
                // Drive the track you're looking at — no save, no backing
                // out. Peeking mid-build is the whole point, so this races
                // `model.blueprint`, not whatever was last saved.
                TryItButton(title: "Race it!") {
                    previewing = true
                }
                .disabled(!model.isRaceable)
                SaveItButton(saved: savedBlueprint == model.blueprint) {
                    let name = "Track \(Int.random(in: 100...999))"
                    if model.save(named: name, into: modelContext, appModel: appModel) {
                        savedBlueprint = model.blueprint
                    } else {
                        saveFailed = true
                    }
                }
                .disabled(!model.isRaceable)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
        .background(Color(red: 0.09, green: 0.10, blue: 0.16))
        .foregroundStyle(.white)
        .alert("Couldn't save this track", isPresented: $saveFailed) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Your track is still here. Try saving again.")
        }
        .racePreview(isPresented: $previewing,
                     designs: [appModel.stampedRaceDesign()],
                     blueprint: model.blueprint)
        #endif
    }

    /// Shows the current world; tapping opens/closes the world strip over
    /// the 3D scene, where each pick rebuilds the world live.
    private var worldChip: some View {
        let theme = model.worldTheme.flatMap { name in
            ArenaEnvironment.themes.first { $0.name == name }
        }
        return Button {
            withAnimation(.snappy) { showingWorlds.toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: theme?.symbol ?? "sparkles")
                    .font(.system(size: 24, weight: .bold))
                // "Pick a World!" until one is picked — "Surprise" said
                // nothing about what the button does and nobody tapped it.
                VStack(alignment: .leading, spacing: 1) {
                    Text(theme?.displayName ?? "Pick a World!")
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                    if let name = model.activeCourseName {
                        Text(name).font(.system(size: 15, weight: .semibold, design: .rounded))
                    }
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 60)
            .background(.white.opacity(showingWorlds ? 0.28 : 0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("World: \(theme?.displayName ?? "Surprise me")")
        .accessibilityIdentifier("worldChip")
    }

    /// One button per world; the picked one glows. Stays open so a kid can
    /// tap through every world and watch the scene change behind it.
    private var worldRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if model.offersWorldTracks {
                    Button {
                        model.startBlankWorld()
                        showingWorlds = false
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: "plus.square.dashed").font(.title)
                            Text("Blank Track").font(.headline)
                        }
                        .frame(width: 128, height: 88)
                        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("world-blank")
                }
                emptyWorldCard
                worldCard(name: nil, label: "Surprise", symbol: "sparkles")
                ForEach(ArenaEnvironment.themes, id: \.name) { theme in
                    worldCard(name: theme.name, label: theme.displayName,
                              symbol: theme.symbol)
                }
            }
            .padding(.horizontal, 16)
        }
        .accessibilityIdentifier("worldPicker")
        .padding(.bottom, 16)
    }

    /// Empty World: keep the picked world's sky and ground, none of the
    /// auto-placed stuff — he builds everything himself.
    private var emptyWorldCard: some View {
        Button {
            model.toggleWorldEmpty()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "square.dashed")
                    .font(.system(size: 30, weight: .bold))
                    .frame(height: 36)
                Text("Empty")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
            }
            .frame(width: 108).frame(minHeight: 84)
            .background(model.worldEmpty ? .orange.opacity(0.45) : .black.opacity(0.45),
                        in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("emptyWorldCard")
    }

    private func worldCard(name: String?, label: String, symbol: String) -> some View {
        let course = model.offersWorldTracks ? name.flatMap { WorldCourses.starter(for: $0) } : nil
        let picked = model.worldTheme == name && (name != nil || !model.offersWorldTracks)
        return Button {
            model.selectWorld(name)
            savedBlueprint = nil
        } label: {
            VStack(spacing: 4) {
                if let course {
                    TrackCanvasView(layout: TrackLayoutSolver.solve(course.blueprint), isThumbnail: true)
                        .frame(width: 136, height: 42)
                } else {
                    Image(systemName: symbol).font(.title).frame(height: 36)
                }
                Text(label).font(.system(size: 16, weight: .heavy, design: .rounded))
                if let course { Text(course.name).font(.subheadline).foregroundStyle(.secondary) }
            }
            .frame(width: course == nil ? 108 : 158).frame(minHeight: 92)
            .background(picked ? Color(red: 0.36, green: 0.22, blue: 0.02) : .black.opacity(0.68),
                        in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .overlay { if picked { RoundedRectangle(cornerRadius: 14).stroke(.yellow, lineWidth: 2) } }
        .accessibilityIdentifier("world-\(name ?? "auto")")
    }

    /// Overhead schematic in the corner of the 3D scene. A Button, not a
    /// tap gesture, so it also works when the TV compiles this file: tap
    /// zooms the map between corner-size and reading-size.
    private var miniMap: some View {
        Button {
            withAnimation(.snappy) { mapExpanded.toggle() }
        } label: {
            TrackCanvasView(layout: model.layout, isThumbnail: !mapExpanded)
                .frame(width: mapExpanded ? 420 : 180, height: mapExpanded ? 260 : 96)
                .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .padding(10)
        .accessibilityLabel("Track map")
        .accessibilityIdentifier("miniMap")
    }

    /// Starter tracks (and the kid's own saved ones) to jump off from
    /// instead of a blank canvas. Saved tracks first — theirs beats ours.
    private var presetRow: some View {
        VStack(spacing: 8) {
            Text("...or start from one of these!")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.yellow)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(savedRecords) { record in
                        if let blueprint = record.blueprint {
                            trackChip(name: record.name, blueprint: blueprint, saved: true)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        modelContext.delete(record)
                                        try? modelContext.save()
                                        SoundBank.shared.play("piece_delete_pop")
                                    } label: {
                                        Label("Scrap it", systemImage: "trash")
                                    }
                                }
                        }
                    }
                    ForEach(TrackBlueprint.starters, id: \.blueprint.trackId) { preset in
                        trackChip(name: preset.name, blueprint: preset.blueprint, saved: false)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.bottom, 16)
    }

    private func trackChip(name: String, blueprint: TrackBlueprint, saved: Bool) -> some View {
        Button {
            model.load(preset: blueprint)
            savedBlueprint = nil
        } label: {
            VStack(spacing: 4) {
                TrackCanvasView(layout: TrackLayoutSolver.solve(blueprint), isThumbnail: true)
                    .frame(width: 150, height: 64)
                HStack(spacing: 5) {
                    if saved {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.yellow)
                    }
                    Text(name)
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 8)
            .frame(width: 176).frame(minHeight: 108)
            .background(.yellow.opacity(saved ? 0.22 : 0.15),
                        in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("\(saved ? "saved" : "starter")-\(blueprint.trackId.uuidString)")
    }

    private func toolButton(_ label: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // Icon-only: spelled out, these three plus the two race buttons
            // overflow an iPad in portrait and every label wraps into an
            // unreadable stack. Undo/trash/dice are the icons kids already
            // know, and Label still hands the words to VoiceOver.
            Label(label, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.system(size: 28, weight: .bold))
                .frame(width: 64, height: 60)
        }
        .buttonStyle(.bordered)
    }
}

/// The decoration box: every world's props, hand-placeable. A world
/// filter row on top, the props of that world below — tap a prop, then
/// tap the ground in the 3D scene to drop it there.
struct DecorPaletteView: View {
    let model: TrackBuilderModel

    @State private var worldIndex = 0

    /// Thumbnail from the bundle's loose PNGs (Resources/Thumbs, rendered by
    /// tools — see Graphics/README). Shares `bundleImage` with the home
    /// screen's tile art, which loads the same way from the same folder.
    static func thumb(_ prop: String) -> Image { bundleImage("thumb-\(prop)") }

    /// (label, symbol, unique props) per world, from the theme lists —
    /// one source of truth for what exists.
    static let groups: [(String, String, [String])] = [
        ("Streets", "road.lanes",
         ["street-straight", "street-cross", "street-bend", "street-tee",
          "street-end", "street-barrier-a", "street-barrier-b",
          "street-square", "city-path-long", "city-path-short"]),
        ("Midway", "sparkles", Midway.allCases.map(\.rawValue)),
        ("People", "figure.walk",
         ["person-a", "person-b", "person-c", "person-d"]),
        ("Cars", "car.fill",
         ["taxi", "police", "ambulance", "firetruck", "garbage-truck",
          "delivery", "van", "sedan", "suv-luxury", "hatchback-sports",
          "tractor", "sedan-sports", "suv", "truck",
          "race-car-red", "race-car-green"]),
        ("Planets", "globe.americas.fill", SpaceStuff.models),
    ] + ArenaEnvironment.themes.map { theme in
        var seen = Set<String>()
        let unique = theme.props.filter { seen.insert($0).inserted }
        return (theme.displayName, theme.symbol, unique)
    }

    var body: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(Self.groups.enumerated()), id: \.offset) { index, group in
                        Button {
                            worldIndex = index
                        } label: {
                            Label(group.0, systemImage: group.1)
                                .font(.system(size: 16, weight: .heavy, design: .rounded))
                                .padding(.horizontal, 12)
                                .frame(height: 44)
                                .background(worldIndex == index
                                                ? .yellow.opacity(0.35) : .white.opacity(0.10),
                                            in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Self.groups[worldIndex].2, id: \.self) { prop in
                        let picked = model.placingModel == prop
                        Button {
                            model.movingIndex = nil
                            model.placingModel = picked ? nil : prop
                            SoundBank.shared.play("confirm_sparkle")
                        } label: {
                            Self.thumb(prop)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 64, height: 64)
                                .padding(8)
                                .background(picked ? .yellow.opacity(0.35) : .white.opacity(0.10),
                                            in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Midway(rawValue: prop)?.title ?? prop)
                        .accessibilityIdentifier(prop)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

/// Palette of appendable pieces; impossible appends gray out live.
struct PiecePaletteView: View {
    let model: TrackBuilderModel

    private static let cards: [(PieceType, String)] = [
        (.straight, "Straight"),
        (.curve90L, "Left"),
        (.curve90R, "Right"),
        (.curveLarge, "Sweeper"),
        (.loopLeft, "Left Loop"), (.loop, "Right Loop"),
        (.bump, "Bump"),
        (.hillUp, "Hill Up"),
        (.hillDown, "Hill Down"),
        (.rampJump, "Jump"),
        (.finishGate, "Finish"),
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                // Ghost mode: sticky, so a whole invisible stretch is one
                // tap here then normal piece taps. Leading the row because
                // it's a thing you set BEFORE you place.
                Button {
                    model.placingGhost.toggle()
                    SoundBank.shared.play("confirm_sparkle")
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "circle.dashed")
                            .font(.system(size: 34, weight: .bold))
                            .frame(height: 40)
                        Text("Ghost")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                    }
                    .frame(width: 96, height: 86)
                    .background(model.placingGhost
                                    ? .yellow.opacity(0.35) : .white.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ghostToggle")

                ForEach(Self.cards, id: \.0) { type, name in
                    let allowed = model.canAppend(type)
                    Button {
                        model.append(type)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: type.symbolName ?? "questionmark")
                                .font(.system(size: 34, weight: .bold))
                                .frame(height: 40)
                            Text(name)
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                        }
                        .frame(width: type.isLoop ? 118 : 96, height: 86)
                        .background(.white.opacity(allowed ? 0.12 : 0.04),
                                    in: RoundedRectangle(cornerRadius: 14))
                        .opacity(allowed ? 1 : 0.35)
                    }
                    .buttonStyle(.plain)
                    .disabled(!allowed)
                }

                // Portal adds a PAIR: the entry ring snaps on, then the
                // next tap on the ground places the exit ring.
                Button {
                    model.appendPortal()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "circle.circle")
                            .font(.system(size: 34, weight: .bold))
                            .frame(height: 40)
                        Text(model.placingPortalIndex != nil
                             ? "Tap ground!" : "Portal")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                    }
                    .frame(width: 96, height: 86)
                    .background(.white.opacity(model.canAppendPortal ? 0.12 : 0.04),
                                in: RoundedRectangle(cornerRadius: 14))
                    .opacity(model.canAppendPortal ? 1 : 0.35)
                }
                .buttonStyle(.plain)
                .disabled(!model.canAppendPortal || model.placingPortalIndex != nil)
            }
            .padding(.horizontal, 16)
        }
    }
}

#Preview {
    TrackBuilderView()
        .environment(AppModel())
        .modelContainer(for: [TrackBlueprintRecord.self], inMemory: true)
}
