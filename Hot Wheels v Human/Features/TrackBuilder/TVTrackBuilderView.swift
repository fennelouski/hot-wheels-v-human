#if os(tvOS)
import SwiftUI
import SwiftData

/// The TV uses the same builder model and 3D world as iPad. An inspector
/// replaces hit testing, dragging and pinch with remote-native controls.
struct TVTrackBuilderView: View {
    private enum Section: String, CaseIterable, Identifiable {
        case pieces = "Pieces", decorations = "Decorate", worlds = "Worlds"
        case style = "Style", camera = "Camera", library = "Library"
        var id: Self { self }
        var symbol: String {
            switch self {
            case .pieces: "wrench.and.screwdriver.fill"
            case .decorations: "paintbrush.fill"
            case .worlds: "globe.americas.fill"
            case .style: "paintpalette.fill"
            case .camera: "viewfinder"
            case .library: "books.vertical.fill"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \TrackBlueprintRecord.name) private var savedRecords: [TrackBlueprintRecord]
    @State private var model = TrackBuilderModel()
    @State private var controls = TVTrackControls()
    @State private var section = Section.pieces
    @State private var decorGroup = "Streets"
    @State private var trackName = ""
    @State private var draft = TVTrackDraft()
    @State private var confirmingExit = false
    @State private var message: String?
    @State private var error: String?
    @State private var previewing = false
    @State private var mapExpanded = false
    @State private var movingCursor = false
    @State private var clearing = false
    @State private var deletingRecord: TrackBlueprintRecord?
    @FocusState private var cursorFocused: Bool
    @FocusState private var focusedSection: Section?

    private let columns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]
    private let pieces: [(PieceType, String)] = [
        (.straight, "Straight"), (.curve90L, "Left"), (.curve90R, "Right"),
        (.curveLarge, "Sweeper"), (.loopLeft, "Left Loop"), (.loop, "Right Loop"), (.bump, "Bump"),
        (.hillUp, "Hill Up"), (.hillDown, "Hill Down"), (.rampJump, "Jump"),
        (.finishGate, "Finish")
    ]

    var body: some View {
        VStack(spacing: 20) {
            // In placement mode, arrows move the target instead of navigating
            // to the surrounding tools. Select or Back restores those tools.
            header
                .disabled(movingCursor)
            GeometryReader { geometry in
                HStack(spacing: 24) {
                    scene
                        .disabled(movingCursor)
                        .frame(width: max(0, (geometry.size.width - 24) * 0.60))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            if movingCursor {
                                cursorControl
                            } else if model.placingPortalIndex != nil {
                                portalInspector
                            } else {
                                inspector
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .focusSection()
                }
            }
            footer
                .disabled(movingCursor)
        }
        .padding(24)
        .background(Color(red: 0.09, green: 0.10, blue: 0.16).ignoresSafeArea())
        .foregroundStyle(.white)
        .defaultFocus($focusedSection, .pieces)
        .onAppear { draft.beginIfNeeded(model) }
        .onExitCommand(perform: goBack)
        .alert("Leave without saving?", isPresented: $confirmingExit) {
            Button("Keep building", role: .cancel) { }
            Button("Leave", role: .destructive) { dismiss() }
        }
        .onChange(of: model.styleIndex) { _, index in
            if let index { controls.selectedPiece = index }
        }
        .onChange(of: model.types.count) { _, count in
            if let index = controls.selectedPiece, index >= count { controls.selectedPiece = nil }
        }
        .alert("Clear this track?", isPresented: $clearing) {
            Button("Keep building", role: .cancel) { }
            Button("Clear", role: .destructive, action: clearTrack)
        } message: {
            Text(model.types.count >= TrackEditorLibrary.minimumRecoveryPieces
                ? "This build will be saved in your library first."
                : "Saved tracks stay in your library.")
        }
        .alert("Couldn't save", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "Try again.") }
        .alert("Remove saved track?", isPresented: Binding(
            get: { deletingRecord != nil }, set: { if !$0 { deletingRecord = nil } })) {
            Button("Keep it", role: .cancel) { deletingRecord = nil }
            Button("Remove", role: .destructive, action: deleteSavedTrack)
        } message: { Text(deletingRecord?.name ?? "") }
        .racePreview(isPresented: $previewing,
                     designs: [appModel.stampedRaceDesign()], blueprint: model.blueprint)
    }

    private var header: some View {
        HStack(spacing: 16) {
            Button(action: leaveEditor) {
                Image(systemName: "xmark").frame(width: 64, height: 64)
            }
            .buttonStyle(TVWorkshopButtonStyle())
            .accessibilityLabel("Close editor")
            .accessibilityIdentifier("tvTrackClose")
            Text("Track Builder")
                .accessibilityIdentifier("tvTrackBuilder")
                .font(.system(size: 32, weight: .heavy, design: .rounded))
            Text("\(model.types.count) \(model.types.count == 1 ? "piece" : "pieces")")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(.yellow)
            Spacer(minLength: 12)
            ForEach(Section.allCases) { item in
                Button { selectSection(item) } label: {
                    Label(item.rawValue, systemImage: item.symbol)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .padding(.horizontal, 6).frame(minHeight: 64)
                }
                .buttonStyle(TVWorkshopButtonStyle(selected: section == item))
                .focused($focusedSection, equals: item)
                .accessibilityAddTraits(section == item ? .isSelected : [])
                .accessibilityIdentifier("tvTrackSection-\(item.rawValue)")
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.84)
        .focusSection()
    }

    private var scene: some View {
        TrackBuilder3DView(model: model, remote: controls, previewing: previewing)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(alignment: .topTrailing) {
                Button { mapExpanded.toggle() } label: {
                    VStack(spacing: 8) {
                        TrackCanvasView(layout: model.layout, isThumbnail: !mapExpanded)
                            .frame(width: mapExpanded ? 400 : 200, height: mapExpanded ? 260 : 100)
                        Label(mapExpanded ? "Shrink map" : "Enlarge map", systemImage: "map.fill")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                    }
                    .padding(12)
                }
                .buttonStyle(TVWorkshopButtonStyle())
                .padding(16)
                .accessibilityIdentifier("tvTrackMap")
            }
            .overlay(alignment: .bottomLeading) {
                if let message = message ?? (draft.isSaved(model, name: trackName) ? "Saved \(trackName)" : nil) {
                    Text(message)
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .padding(16)
                        .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 14))
                        .padding(16)
                        .accessibilityIdentifier("tvTrackStatus")
                }
            }
    }

    @ViewBuilder private var inspector: some View {
        switch section {
        case .pieces: pieceInspector
        case .decorations: decorationInspector
        case .worlds: worldInspector
        case .style: RoadStylePanel(model:model)
        case .camera: cameraInspector
        case .library: libraryInspector
        }
    }

    private var pieceInspector: some View {
        VStack(alignment: .leading, spacing: 24) {
            if model.hasFinish {
                // A grid of disabled add controls leaves a TV-height gap the
                // remote cannot reliably cross between the list and toolbar.
                action("Remove finish", symbol: "arrow.uturn.backward", id: "tvTrackRemoveFinish") {
                    draft.removeRoad(model)
                    controls.selectedPiece = model.types.count - 1
                    message = nil
                }
            } else {
                title("Snap on a piece")
                Button {
                    model.placingGhost.toggle()
                } label: {
                    Label(model.placingGhost ? "Ghost pieces: On" : "Ghost pieces: Off",
                          systemImage: model.placingGhost ? "checkmark.circle.fill" : "circle.dashed")
                        .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                }
                .buttonStyle(TVWorkshopButtonStyle(selected: model.placingGhost))
                .accessibilityIdentifier("tvTrackGhostMode")
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(pieces, id: \.0) { type, name in
                        action(name, symbol: type.symbolName ?? "arrow.up", id: "tvTrackAppend-\(type.rawValue)") {
                            draft.append(type, to: model)
                            controls.selectedPiece = model.types.count - 1
                            message = nil
                        }
                        .disabled(!model.canAppend(type))
                    }
                    action("Portal", symbol: "circle.circle", id: "tvTrackAppendPortal", action: appendPortal)
                        .disabled(!model.canAppendPortal)
                }
            }
            title("Pieces on your track")
            ForEach(model.blueprint.segments, id: \.index) { segment in
                Button { controls.selectedPiece = segment.index } label: {
                    HStack(spacing: 12) {
                        Image(systemName: segment.type.symbolName ?? "arrow.up")
                        Text("\(segment.index + 1). \(pieceName(segment.type))")
                        Spacer()
                        if segment.isGhost == true { Image(systemName: "circle.dashed") }
                        if controls.selectedPiece == segment.index { Image(systemName: "checkmark") }
                    }
                    .padding(.horizontal, 16).frame(minHeight: 64)
                }
                .buttonStyle(TVWorkshopButtonStyle(selected: controls.selectedPiece == segment.index))
                .accessibilityIdentifier("tvTrackPiece-\(segment.index)")
            }
            if let index = controls.selectedPiece, model.types.indices.contains(index) {
                action(model.ghostIndices.contains(index) ? "Make solid" : "Make ghost",
                       symbol: "circle.dashed", id: "tvTrackSelectedGhost") {
                    model.toggleGhost(at: index)
                }
                if model.types[index] == .portalOut {
                    action("Move portal exit", symbol: "move.3d", id: "tvTrackMovePortal") {
                        model.pickPortalExit(at: index)
                        setCursorToPendingPortal()
                    }
                }
            }
        }
    }

    private var decorationInspector: some View {
        VStack(alignment: .leading, spacing: 24) {
            if model.placingModel != nil || model.movingIndex != nil {
                title(selectedDecorationName)
                if let prop = selectedDecorationModel {
                    DecorPaletteView.thumb(prop).resizable().scaledToFit()
                        .frame(maxWidth: .infinity).frame(height: 120)
                        .accessibilityHidden(true)
                }
                placementControls
                if model.movingIndex != nil {
                    action("Rotate quarter turn", symbol: "rotate.right", id: "tvTrackRotateDecoration") {
                        model.rotatePickedScenery()
                    }
                    if let finish = model.pickedFinish {
                        action("Paint: \(finish.rawValue.capitalized)", symbol: "paintpalette.fill", id: "tvTrackPaint") {
                            model.repaintPickedScenery()
                        }
                    }
                    action("Remove selected", symbol: "trash", id: "tvTrackRemoveDecoration") {
                        if let index = model.movingIndex { draft.removeDecoration(model, index: index) }
                        message = "Decoration removed"
                    }
                }
            } else {
                HStack(spacing: 16) {
                    action("Auto Decorate", symbol: "wand.and.stars", id: "tvTrackAutoDecorate") {
                        let previous = model.lastAutoDecorationID
                        let count = draft.autoDecorate(model)
                        switch count {
                        case 0: message = previous == model.lastAutoDecorationID ? "No open spots" : "Terrain sculpted"
                        case 1: message = "Added 1 decoration"
                        default: message = "Added \(count) decorations"
                        }
                    }
                    if model.canUndoAutoDecoration {
                        action("Undo set", symbol: "arrow.uturn.backward", id: "tvTrackUndoAutoDecorate") {
                            draft.undoBatch(model)
                            message = nil
                        }
                    }
                }
                title("Decoration box")
                ScrollView(.horizontal) {
                    HStack(spacing: 16) {
                        ForEach(DecorPaletteView.groups, id: \.0) { group in
                            Button { decorGroup = group.0 } label: {
                                Label(group.0, systemImage: group.1)
                                    .padding(.horizontal, 16).frame(minHeight: 64)
                            }
                            .buttonStyle(TVWorkshopButtonStyle(selected: decorGroup == group.0))
                        }
                    }
                    .padding(4)
                }
                .focusSection()
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(selectedDecorationModels, id: \.self) { prop in
                        Button { selectDecoration(prop) } label: {
                            VStack(spacing: 8) {
                                DecorPaletteView.thumb(prop).resizable().scaledToFit().frame(height: 88)
                                Text(decorationName(prop))
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(12).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TVWorkshopButtonStyle())
                        .accessibilityIdentifier("tvTrackDecoration-\(prop)")
                    }
                }
                title("Placed decorations")
                if model.scenery.isEmpty {
                    Text("Choose one above, then place it at the yellow target.")
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                }
                ForEach(model.decorationChoices) { choice in
                    Button { pickDecoration(choice.index) } label: {
                        HStack(spacing: 12) {
                            DecorPaletteView.thumb(choice.item.model).resizable().scaledToFit().frame(width: 60, height: 60)
                            Text("\(choice.index + 1). \(decorationName(choice.item.model))")
                        }
                        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                    }
                    .buttonStyle(TVWorkshopButtonStyle())
                    .accessibilityIdentifier("tvTrackPlacedDecoration-\(choice.index)")
                }
                action("Undo decoration", symbol: "arrow.uturn.backward", id: "tvTrackUndoDecoration") {
                    draft.removeDecoration(model, index: model.scenery.count - 1)
                }
                .disabled(model.scenery.isEmpty)
            }
        }
    }

    private var selectedDecorationModel: String? {
        if let index = model.movingIndex, model.scenery.indices.contains(index) {
            return model.scenery[index].model
        }
        return model.placingModel
    }

    private var selectedDecorationName: String {
        selectedDecorationModel.map(decorationName) ?? "Decoration"
    }

    private var selectedDecorationModels: [String] {
        DecorPaletteView.groups.first(where: { $0.0 == decorGroup })?.2 ?? []
    }

    private func pickWorld(_ name: String?) {
        model.selectWorld(name)
        if let course = model.activeCourseName {
            draft.begin(model, name: course)
            controls.selectedPiece = nil
            controls.resetCamera()
            movingCursor = false
            trackName = course
            message = "Loaded \(course)"
        }
    }

    private var worldInspector: some View {
        VStack(alignment: .leading, spacing: 24) {
            title(model.offersWorldTracks ? "Play a world" : "Change scenery")
            if model.offersWorldTracks {
                action("Blank Track", symbol: "plus.square.dashed", id: "tvTrackBlankWorld") {
                    model.startBlankWorld()
                    controls.selectedPiece = nil
                    controls.resetCamera()
                    draft.begin(model)
                    trackName = ""
                    message = nil
                }
            }
            Button { model.toggleWorldEmpty() } label: {
                Label(model.worldEmpty ? "Empty world: On" : "Empty world: Off",
                      systemImage: model.worldEmpty ? "checkmark.square.fill" : "square.dashed")
                    .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            }
            .buttonStyle(TVWorkshopButtonStyle(selected: model.worldEmpty))
            .accessibilityIdentifier("tvTrackEmptyWorld")
            Button { pickWorld(nil) } label: {
                Label("Surprise", systemImage: "sparkles")
                    .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            }
                .buttonStyle(TVWorkshopButtonStyle(selected: model.worldTheme == nil && !model.offersWorldTracks))
                .accessibilityIdentifier("tvTrackWorld-auto")
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(ArenaEnvironment.themes, id: \.name) { theme in
                    Button { pickWorld(theme.name) } label: {
                        VStack(spacing: 4) {
                            Label(theme.displayName, systemImage: theme.symbol)
                            if model.offersWorldTracks, let course = WorldCourses.starter(for: theme.name) {
                                Text(course.name).font(.system(size: 22, weight: .medium))
                            }
                        }
                        .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 80)
                    }
                    .buttonStyle(TVWorkshopButtonStyle(selected: model.worldTheme == theme.name))
                    .accessibilityIdentifier("tvTrackWorld-\(theme.name)")
                }
            }
        }
    }

    private var cameraInspector: some View {
        VStack(alignment: .leading, spacing: 24) {
            title("Look around")
            LazyVGrid(columns: columns, spacing: 16) {
                action("Orbit left", symbol: "rotate.left", id: "tvTrackOrbitLeft", action: controls.orbitLeft)
                action("Orbit right", symbol: "rotate.right", id: "tvTrackOrbitRight", action: controls.orbitRight)
                action("Look higher", symbol: "arrow.up", id: "tvTrackTiltUp", action: controls.tiltUp)
                action("Look lower", symbol: "arrow.down", id: "tvTrackTiltDown", action: controls.tiltDown)
                action("Zoom in", symbol: "plus.magnifyingglass", id: "tvTrackZoomIn", action: controls.zoomIn)
                action("Zoom out", symbol: "minus.magnifyingglass", id: "tvTrackZoomOut", action: controls.zoomOut)
                action("Pan left", symbol: "arrow.left", id: "tvTrackPanLeft") { controls.panCamera(.left) }
                action("Pan right", symbol: "arrow.right", id: "tvTrackPanRight") { controls.panCamera(.right) }
                action("Pan forward", symbol: "arrow.up", id: "tvTrackPanForward") { controls.panCamera(.forward) }
                action("Pan back", symbol: "arrow.down", id: "tvTrackPanBackward") { controls.panCamera(.backward) }
            }
            action("Fit track", symbol: "arrow.up.left.and.arrow.down.right", id: "tvTrackResetCamera", action: controls.resetCamera)
            action("Show target", symbol: "scope", id: "tvTrackShowTarget") {
                controls.aimAtCursor(layout: model.layout)
            }
        }
    }

    private var libraryInspector: some View {
        VStack(alignment: .leading, spacing: 24) {
            title("Your library")
            TextField("Track name", text: $trackName)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled(true)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .accessibilityIdentifier("tvTrackName")
            action("Save", symbol: "bookmark.fill", id: "tvTrackLibrarySave", action: saveTrack)
                .disabled(!model.isRaceable || model.placingPortalIndex != nil)
            if savedRecords.isEmpty {
                Text("Race a track or choose Save to keep it here.")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
            }
            ForEach(savedRecords) { record in
                if let blueprint = record.editableTrack {
                    Button { loadTrack(blueprint, name: record.name, fromLibrary: true) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(record.name).font(.system(size: 25, weight: .bold, design: .rounded))
                                .fixedSize(horizontal: false, vertical: true)
                            TrackCanvasView(layout: TrackLayoutSolver.solve(blueprint), isThumbnail: true)
                                .frame(height: 100)
                            if record.blueprint == nil {
                                Label("Continue building", systemImage: "wrench.and.screwdriver")
                            } else {
                                Label("Load track", systemImage: "arrow.down.doc")
                            }
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(TVWorkshopButtonStyle())
                    .accessibilityIdentifier("tvTrackLoad-\(record.id.uuidString)")
                    action("Remove \(record.name)", symbol: "trash", id: "tvTrackDelete-\(record.id.uuidString)") {
                        deletingRecord = record
                    }
                }
            }
            title("Starter tracks")
            ForEach(TrackBlueprint.starters, id: \.blueprint.trackId) { preset in
                Button { loadTrack(preset.blueprint, name: preset.name) } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(preset.name).font(.system(size: 25, weight: .bold, design: .rounded))
                        TrackCanvasView(layout: TrackLayoutSolver.solve(preset.blueprint), isThumbnail: true)
                            .frame(height: 100)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(TVWorkshopButtonStyle())
                .accessibilityIdentifier("tvTrackPreset-\(preset.blueprint.trackId.uuidString)")
            }
        }
    }

    private var portalInspector: some View {
        VStack(alignment: .leading, spacing: 24) {
            title("Place portal exit")
            placementControls
            action("Keep current exit", symbol: "checkmark", id: "tvTrackCancelPortal") {
                model.cancelPortalPlacement()
                movingCursor = false
                message = nil
            }
        }
    }

    private var placementControls: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(model.movingIndex != nil ? "Move selected decoration" : "Yellow target")
                .font(.system(size: 28, weight: .bold, design: .rounded))
            action("Move with remote", symbol: "dpad", id: "tvTrackMoveCursor") {
                movingCursor = true
            }
            action("Place here", symbol: "plus.circle.fill", id: "tvTrackPlace", action: placeAtCursor)
            LazyVGrid(columns: columns, spacing: 16) {
                action("Left", symbol: "arrow.left", id: "tvTrackCursorLeft") { nudge(.left) }
                action("Right", symbol: "arrow.right", id: "tvTrackCursorRight") { nudge(.right) }
                action("Forward", symbol: "arrow.up", id: "tvTrackCursorForward") { nudge(.forward) }
                action("Back", symbol: "arrow.down", id: "tvTrackCursorBackward") { nudge(.backward) }
            }
            Button { controls.fineStep.toggle() } label: {
                Label(controls.fineStep ? "Small steps" : "Large steps",
                      systemImage: controls.fineStep ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            }
            .buttonStyle(TVWorkshopButtonStyle(selected: controls.fineStep))
            .accessibilityIdentifier("tvTrackCursorStep")
            if model.movingIndex != nil || model.placingModel != nil {
                action(model.movingIndex != nil ? "Done" : "Back to box",
                       symbol: "checkmark", id: "tvTrackCancelDecoration") {
                    model.placingModel = nil
                    model.movingIndex = nil
                    movingCursor = false
                }
            }
        }
    }

    private var cursorControl: some View {
        VStack(alignment: .leading, spacing: 24) {
            title("Move the yellow target")
            Text("Swipe to move. Select to place. Back to stop.")
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            Button(action: placeAtCursor) {
                Label("Place here", systemImage: "scope")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .frame(maxWidth: .infinity, minHeight: 100)
            }
            .buttonStyle(TVWorkshopButtonStyle(selected: true))
            .focused($cursorFocused)
            .onMoveCommand { direction in
                switch direction {
                case .left: nudge(.left)
                case .right: nudge(.right)
                case .up: nudge(.forward)
                case .down: nudge(.backward)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("tvTrackRemoteCursor")
        }
        .defaultFocus($cursorFocused, true)
    }

    private var footer: some View {
        HStack(spacing: 20) {
            action("Undo", symbol: "arrow.uturn.backward", id: "tvTrackUndo") {
                if section == .style { model.undoPaint(); return }
                message = nil
                if draft.lastIsBatch(model) { draft.undoBatch(model); return }
                draft.removeRoad(model)
                controls.selectedPiece = model.types.count - 1
                movingCursor = false
            }
            .disabled(section == .style ? !model.canUndoPaint : model.types.count <= 1 && !draft.lastIsBatch(model))
            action("Clear", symbol: "trash", id: "tvTrackClear") { clearing = true }
            action("Shuffle", symbol: "dice.fill", id: "tvTrackShuffle") {
                model.shuffle()
                draft.begin(model)
                trackName = ""
                if section == .style { model.styleIndex = 0 }
                controls.selectedPiece = nil
                controls.resetCamera()
                movingCursor = false
                message = "New track ready"
            }
            Spacer(minLength: 12)
            if draft.isSaved(model, name: trackName) {
                Label("Saved", systemImage: "checkmark.circle.fill").foregroundStyle(.yellow)
            }
            action("Save", symbol: "bookmark.fill", id: "tvTrackSave", action: saveTrack)
                .disabled(!model.isRaceable || model.placingPortalIndex != nil)
            Button {
                if saveCurrentTrack(forPreview: true) { previewing = true }
            } label: {
                Label("Race it!", systemImage: "flag.checkered")
                    .padding(.horizontal, 20).frame(minHeight: 64)
            }
                .buttonStyle(TVWorkshopButtonStyle(selected: true))
                .disabled(!model.isRaceable || model.placingPortalIndex != nil)
                .accessibilityIdentifier("tvTrackRace")
        }
        .font(.system(size: 25, weight: .heavy, design: .rounded))
        .focusSection()
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: 32, weight: .heavy, design: .rounded))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func action(_ text: String, symbol: String, id: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: symbol)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        }
        .buttonStyle(TVWorkshopButtonStyle())
        .accessibilityIdentifier(id)
    }

    private func leaveEditor() {
        if draft.hasChanges(model, name: trackName) {
            confirmingExit = true
        } else {
            dismiss()
        }
    }

    private func goBack() {
        // Nested tasks always get first refusal. In particular, closing a
        // test drive must never consume the finish gate that started it.
        guard !previewing, !confirmingExit, !clearing, deletingRecord == nil, error == nil else { return }
        if movingCursor {
            movingCursor = false
        } else if model.placingPortalIndex != nil {
            model.cancelPortalPlacement()
            message = nil
        } else if model.placingModel != nil || model.movingIndex != nil {
            model.placingModel = nil
            model.movingIndex = nil
            message = nil
        } else if mapExpanded {
            mapExpanded = false
        } else if draft.undoAddition(model) {
            message = nil
        } else {
            leaveEditor()
        }
    }

    private func selectSection(_ next: Section) {
        if section == .style { controls.selectedPiece = model.styleIndex }
        section = next
        model.styleIndex = next == .style ? (controls.selectedPiece ?? 0) : nil
        movingCursor = false
        model.decorating = next == .decorations
        if !model.decorating {
            model.placingModel = nil
            model.movingIndex = nil
        }
    }

    private func appendPortal() {
        draft.append(.portalIn, to: model)
        controls.selectedPiece = model.types.count - 1
        setCursorToPendingPortal()
        message = "Place the exit at the yellow target"
    }

    private func setCursorToPendingPortal() {
        if let index = model.placingPortalIndex, let point = model.portalExits[index] {
            controls.positionCursor(at: point, layout: model.layout)
        }
    }

    private func selectDecoration(_ prop: String) {
        model.movingIndex = nil
        model.placingModel = prop
        let exit = model.layout.exitPosition
        controls.positionCursor(at: SIMD2(exit.x + 1, exit.z), layout: model.layout)
        message = "\(decorationName(prop)): place at the yellow target"
    }

    private func pickDecoration(_ index: Int) {
        guard model.scenery.indices.contains(index) else { return }
        model.placingModel = nil
        model.movingIndex = index
        let item = model.scenery[index]
        controls.positionCursor(at: SIMD2(item.x, item.z), layout: model.layout)
        message = "Selected \(decorationName(item.model))"
    }

    private func nudge(_ direction: TVTrackControls.Direction) {
        controls.nudge(direction, layout: model.layout)
    }

    private func placeAtCursor() {
        let point = controls.cursor
        if model.placingPortalIndex != nil {
            guard model.placePortalExit(atX: point.x, z: point.y) else {
                message = "That exit overlaps the track. Move the target and try again."
                return
            }
            message = "Portal exit placed"
        } else if model.movingIndex != nil {
            model.moveScenery(atX: point.x, z: point.y)
            message = "Decoration moved"
        } else if model.placingModel != nil {
            guard model.scenery.count < RaceTuning.maxSceneryItems else {
                message = "Decoration box full. Remove one to make room."
                return
            }
            draft.placeDecoration(model, at: point)
            model.placingModel = nil
            model.movingIndex = model.scenery.count - 1
            message = "Decoration placed"
        }
        movingCursor = false
    }

    private func loadTrack(_ blueprint: TrackBlueprint, name: String, fromLibrary: Bool = false) {
        model.load(preset: blueprint)
        controls.selectedPiece = nil
        controls.resetCamera()
        movingCursor = false
        draft.begin(model, name: name, source: fromLibrary ? blueprint : nil)
        trackName = name
        message = "Loaded \(name)"
    }

    private func saveTrack() {
        _ = saveCurrentTrack(forPreview: false)
    }

    private func saveCurrentTrack(forPreview: Bool) -> Bool {
        guard draft.save(model, named: trackName, into: modelContext,
                         appModel: appModel, forPreview: forPreview) else {
            error = "Your track is still here. Try saving again."
            return false
        }
        trackName = draft.savedName
        message = nil
        return true
    }

    private func clearTrack() {
        guard draft.clear(model, named: trackName, into: modelContext, appModel: appModel) else {
            error = "Your track wasn’t cleared. Try saving again."
            return
        }
        if section == .style { model.styleIndex = 0 }
        controls.selectedPiece = nil
        controls.resetCamera()
        movingCursor = false
        trackName = ""
        message = nil
    }

    private func deleteSavedTrack() {
        guard let record = deletingRecord else { return }
        // An unsuccessful deletion must restore the library entry. The
        // current on-screen draft is independent of this saved record.
        let id = record.id
        modelContext.delete(record)
        do {
            try modelContext.save()
            draft.forgetDeletedTrack(id, in: model)
        } catch {
            modelContext.rollback()
            self.error = "The saved track couldn't be removed. Try again."
        }
        deletingRecord = nil
    }

    private func pieceName(_ type: PieceType) -> String {
        switch type {
        case .startGate: "Start"
        case .portalIn: "Portal entry"
        case .portalOut: "Portal exit"
        default: pieces.first(where: { $0.0 == type })?.1 ?? type.rawValue
        }
    }

    private func decorationName(_ model: String) -> String {
        Midway(rawValue: model)?.title ?? model.replacingOccurrences(of: "-", with: " ").capitalized
    }
}
#endif
