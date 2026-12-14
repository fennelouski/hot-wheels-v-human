//
//  CustomizerView.swift
//  Hot Wheels v Human
//
//  Tabbed car builder with live 3D turntable. The preview is built by the
//  same paint code that races — what you see is what races.
//

import SwiftUI
import SwiftData
import RealityKit
#if canImport(PencilKit) && !os(tvOS) && !os(macOS)
import PencilKit
#endif

struct CustomizerView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    /// 2P split: the top half saves into playerTwoDesign.
    var isPlayerTwo = false

    /// nil = a fresh build. Pass a saved design (the garage's "Edit It") to
    /// edit in place — Save writes back over that car, not to a sibling.
    init(design: CarDesign? = nil, isPlayerTwo: Bool = false) {
        self.isPlayerTwo = isPlayerTwo
        let model = CustomizerModel(design: design)
        _model = State(initialValue: model)
        #if canImport(PencilKit) && !os(tvOS) && !os(macOS)
        // Restore before PKCanvasView is created. An empty canvas's delayed
        // delegate callback must not replace a reopened car's saved strokes.
        var session = CarDrawingSession()
        session.restore(png: model.design.drawingPNG,
                        editableStrokes: model.design.drawingStrokes,
                        referenceSize: model.design.drawingCanvasSize)
        _pencilSession = State(initialValue: session)
        #endif
    }

    @State private var model: CustomizerModel
    @State private var tab: Tab = {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--demo-driver") { return .driver }
        #if !os(tvOS)
        if args.contains("--demo-design") { return .draw }
        #endif
        return .body
    }()
    @State private var saved = false
    @State private var saveFailed = false
    @State private var testing = false
    @State private var paintSlot = CarPaintSlot.body
    @State private var armedSticker: String? = nil
    @State private var stickerColor = "#F2F2F7"
    /// Mid-gesture sticker state shown on the turntable; committed to the
    /// design (one undo entry) when the gesture ends.
    @State private var draftStickers: [StickerPlacement]? = nil
    /// Selected body's length/height, reported by the turntable once its
    /// mesh loads; the drawing pad matches its canvas to it.
    @State private var padGuide = PanelGuide()
    #if canImport(PencilKit) && !os(tvOS) && !os(macOS)
    /// Both drawing layers outlive switching away from the Draw tab.
    @State private var pencilSession = CarDrawingSession()
    #endif

    enum Tab: String, CaseIterable {
        case body = "Body"
        case chassis = "Chassis"
        case tires = "Tires"
        case paint = "Paint"
        case livery = "Livery"
        case stickers = "Stickers"
        #if !os(tvOS)
        case draw = "Draw"
        #endif
        case driver = "Driver"

        var symbolName: String {
            switch self {
            case .body: "car.2.fill"
            case .chassis: "car.side.fill"
            case .tires: "circle.circle"
            case .paint: "paintbrush.fill"
            case .livery: "flame.fill"
            case .stickers: "star.circle.fill"
            #if !os(tvOS)
            case .draw: "pencil.tip"
            #endif
            case .driver: "person.fill"
            }
        }
    }

    var body: some View {
        #if os(tvOS)
        TVCustomizerView(model: model, isPlayerTwo: isPlayerTwo)
        #else
        iPadBody
        #endif
    }

    private var iPadBody: some View {
        VStack(spacing: 12) {
            TextField("Car name", text: $model.design.name)
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)

            CarTurntableView(
                design: displayDesign,
                onPartTapped: { slot in
                    paintSlot = slot
                    tab = .paint
                    SoundBank.shared.play("ui_tap")
                },
                // Sticker editing only claims the gestures on its own tab.
                // Leaving them claimed everywhere meant a drag on the Paint
                // tab silently dragged your last sticker, and left no gesture
                // free for looking around the car.
                onSurfaceTapped: stickerMode ? armedSticker.map { symbol in
                    { uv in
                        var stickers = model.design.stickers ?? []
                        stickers.append(StickerPlacement(
                            symbol: symbol, uv: uv,
                            scale: 1, rotation: 0, colorHex: stickerColor))
                        model.design.stickers = stickers
                        SoundBank.shared.play("customize_confirm_pop")
                    }
                } : nil,
                onSurfaceDragged: stickerMode ? { uv, ended in
                    editNewestSticker(ended: ended) { $0.uv = uv }
                } : nil,
                onPinch: stickerMode ? { magnification, ended in
                    editNewestSticker(ended: ended) {
                        $0.scale = max(0.3, min(committedNewestSticker?.scale ?? 1, 4) * magnification)
                    }
                } : nil,
                onRotate: stickerMode ? { radians, ended in
                    editNewestSticker(ended: ended) {
                        $0.rotation = (committedNewestSticker?.rotation ?? 0) + radians
                    }
                } : nil,
                onGuide: { padGuide = $0 }
            )
            .frame(minHeight: 220)
            .overlay(alignment: .topLeading) {
                Button {
                    undoDesign()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.leading, 16)
            }

            ChipRow(chips: Tab.allCases.map {
                .init(value: $0, title: $0.rawValue, symbol: $0.symbolName)
            }, selection: $tab)
            .padding(.horizontal)

            Group {
                switch tab {
                case .body: BodyPicker(selection: $model.design.modelOverride)
                case .chassis: ChassisPicker(selection: $model.design.chassis)
                case .tires: TirePicker(selection: $model.design.tires)
                case .paint: PaintShopView(design: $model.design, slot: $paintSlot)
                case .livery: LiveryShopView(livery: $model.design.livery)
                case .stickers: StickerShopView(armed: $armedSticker, colorHex: $stickerColor)
                #if !os(tvOS)
                case .draw:
                    #if canImport(PencilKit) && !os(tvOS) && !os(macOS)
                    DrawingPadView(drawingPNG: $model.design.drawingPNG,
                                   drawingStrokes: $model.design.drawingStrokes,
                                   drawingCanvasSize: $model.design.drawingCanvasSize,
                                   session: $pencilSession,
                                   stickers: $model.design.stickers,
                                   guide: padGuide)
                    #else
                    Text("Drawing needs the iPad")
                    #endif
                #endif
                case .driver:
                    // Character creation moved to its own experience
                    // (Features/Profiles) — this tab shows who's riding.
                    VStack(spacing: 14) {
                        HStack(spacing: 16) {
                            DriverPreviewView(driver: appModel.raceDriver)
                                .frame(width: 90, height: 90)
                                .clipShape(Circle())
                            Text(appModel.raceDriver.name)
                                .font(.system(size: 32, weight: .heavy, design: .rounded))
                        }
                        NavigationLink {
                            CharacterEditorView(driver: appModel.raceDriver)
                        } label: {
                            Label("Edit My Racer", systemImage: "pencil")
                                .font(.system(size: 26, weight: .heavy, design: .rounded))
                                .padding(.horizontal, 24)
                                .frame(height: 64)
                        }
                        .buttonStyle(.bordered)
                        .tint(.yellow)
                    }
                }
            }
            // No height cap on the tab shelf: tabs aren't the same height
            // (Paint's swatch grid is twice Chassis'), and .frame(maxHeight:)
            // does NOT clip — it just made the taller ones draw straight
            // through the buttons below. Uncapped, the shelf takes what it
            // needs and the turntable above (flexible down to 220) gives up
            // the difference.

            AdaptiveWorkshopActions {
                // Race the car on the turntable — unsaved paint and all —
                // around whichever track is queued up next.
                TryItButton(title: "Test Drive!") {
                    testing = true
                }
                SaveItButton(saved: saved) {
                    guard model.save(into: modelContext) else { saveFailed = true; return }
                    if isPlayerTwo {
                        appModel.playerTwoDesign = model.design
                    } else {
                        appModel.selectedDesign = model.design
                    }
                    saved = true
                    SoundBank.shared.play("confirm_sparkle")
                }
            }
            .onChange(of: model.design) { old, _ in
                saved = false
                model.designChanged(from: old)
            }
        }
        .padding(.vertical)
        .background(Color(red: 0.09, green: 0.10, blue: 0.16))
        .foregroundStyle(.white)
        .racePreview(isPresented: $testing,
                     designs: [appModel.stampedRaceDesign(car: model.design)])
        .alert("Couldn't Save Car", isPresented: $saveFailed) {
            Button("OK", role: .cancel) { }
        } message: { Text(model.lastSaveError ?? "Please try Save again.") }
    }

    private func undoDesign() {
        let old = model.design
        model.undo()
        #if canImport(PencilKit) && !os(tvOS) && !os(macOS)
        if old.drawingPNG != model.design.drawingPNG || old.drawingStrokes != model.design.drawingStrokes {
            pencilSession.restore(png: model.design.drawingPNG,
                                  editableStrokes: model.design.drawingStrokes,
                                  referenceSize: model.design.drawingCanvasSize)
        }
        #endif
    }

    /// Whose gestures these are: the sticker tools' on the Stickers tab,
    /// the camera's everywhere else.
    private var stickerMode: Bool { tab == .stickers }

    /// The design the turntable shows: mid-gesture sticker drafts override
    /// the saved list so previews track the finger without flooding undo.
    private var displayDesign: CarDesign {
        var design = model.design
        if let draftStickers { design.stickers = draftStickers }
        return design
    }

    private var committedNewestSticker: StickerPlacement? {
        model.design.stickers?.last
    }

    /// Apply `change` to the newest sticker: live via the draft, committed
    /// into the design (single undo entry + sound) when the gesture ends.
    private func editNewestSticker(ended: Bool,
                                   _ change: (inout StickerPlacement) -> Void) {
        var stickers = draftStickers ?? model.design.stickers ?? []
        guard !stickers.isEmpty else { return }
        change(&stickers[stickers.count - 1])
        if ended {
            model.design.stickers = stickers
            draftStickers = nil
            SoundBank.shared.play("ui_tap")
        } else {
            draftStickers = stickers
        }
    }
}

/// Live rebuildable turntable preview of the current design.
struct CarTurntableView: View {
    let design: CarDesign
    /// Optional remote-owned camera state. Touch previews keep their local orbit.
    var remoteOrbit: TurntableOrbit? = nil
    var ambientSpinRate: Float = 1
    var showroomFraming = false
    #if os(tvOS)
    var stickerSide = false
    /// Keep the workshop's underlying spin separate from the sticker inspection pose.
    private struct ParkedSpin: Component { let rotation: simd_quatf }
    #endif
    /// Tap a door, wheel or window on the turntable for paint-slot
    /// selection. nil = preview is not tappable.
    var onPartTapped: ((String) -> Void)? = nil
    /// Set when a sticker is armed: tap → panel UV of the hit. Wins over
    /// onPartTapped while set.
    var onSurfaceTapped: ((SIMD2<Float>) -> Void)? = nil
    /// Drag across the car → panel UV stream (`ended` on release).
    var onSurfaceDragged: ((SIMD2<Float>, _ ended: Bool) -> Void)? = nil
    /// Pinch / two-finger rotate (relative to gesture start, `ended` on release).
    var onPinch: ((Float, _ ended: Bool) -> Void)? = nil
    var onRotate: ((Float, _ ended: Bool) -> Void)? = nil
    /// Fires when a chassis loads with its body length/height ratio — the
    /// drawing pad matches its canvas to it.
    var onGuide: ((PanelGuide) -> Void)? = nil

    @State private var spin: EventSubscription?
    @State private var refs = OrbitRefs()

    var body: some View {
        // Apple TV uses the workshop's explicit remote camera controls.
        // iPad keeps its direct drag / pinch interactions.
        #if os(tvOS)
        realityView
        #else
        GeometryReader { geo in
            realityView
                .gesture(SpatialTapGesture().onEnded { value in
                    guard let uv = raycastUV(at: value.location, viewSize: geo.size) else { return }
                    if let onSurfaceTapped {
                        onSurfaceTapped(uv.0)
                    } else if let onPartTapped {
                        onPartTapped(uv.1)
                    }
                })
                .simultaneousGesture(DragGesture(minimumDistance: 8)
                    .onChanged { dragged($0, in: geo.size, ended: false) }
                    .onEnded { dragged($0, in: geo.size, ended: true) })
                .simultaneousGesture(MagnifyGesture()
                    .onChanged { pinched($0.magnification, ended: false) }
                    .onEnded { pinched($0.magnification, ended: true) })
                .simultaneousGesture(RotateGesture()
                    .onChanged { onRotate?(Float($0.rotation.radians), false) }
                    .onEnded { onRotate?(Float($0.rotation.radians), true) })
        }
        #endif
    }

    #if !os(tvOS)
    /// The sticker tools own drag and pinch while they're out (the Stickers
    /// tab). Everywhere else the same two gestures steer the camera, so
    /// "look at the other side of my car" works on every tab but that one.
    private func dragged(_ value: DragGesture.Value, in size: CGSize, ended: Bool) {
        if let onSurfaceDragged {
            guard let uv = raycastUV(at: value.location, viewSize: size) else { return }
            onSurfaceDragged(uv.0, ended)
        } else {
            refs.orbit.drag(value.translation, ended: ended)
        }
    }

    private func pinched(_ magnification: CGFloat, ended: Bool) {
        if let onPinch {
            onPinch(Float(magnification), ended)
        } else {
            refs.orbit.pinch(magnification, ended: ended)
        }
    }
    #endif

    /// Screen point → (panel UV, paint slot) via the actual posed triangles.
    private func raycastUV(at point: CGPoint, viewSize: CGSize) -> (SIMD2<Float>, String)? {
        guard let camera = refs.camera, let car = refs.model,
              viewSize.width > 0, viewSize.height > 0 else { return nil }
        let direction = CameraRay.direction(
            point: point, viewSize: viewSize,
            fovDegrees: camera.camera.fieldOfViewInDegrees,
            cameraTransform: camera.transformMatrix(relativeTo: nil))
        let origin = camera.position(relativeTo: nil)
        return PaintShell.pick(in: car, origin: origin, direction: direction)
    }

    private var realityView: some View {
        RealityView { content in
            content.camera = .virtual
            let turntable = Entity()
            turntable.name = "turntable"
            // All cars now face +Z. Start nose-on to the -Z workshop camera.
            turntable.orientation = showroomFraming
                ? simd_quatf(angle: .pi * 0.73, axis: [0, 1, 0])
                : simd_quatf(ix: 0, iy: 1, iz: 0, r: 0)
            content.add(turntable)

            let camera = PerspectiveCamera()
            // Bring the details forward on the workshop's shallow preview,
            // leaving the Garage and thumbnail cameras unchanged.
            if showroomFraming { camera.camera.fieldOfViewInDegrees = 41 }
            else if onGuide != nil { camera.camera.fieldOfViewInDegrees = 42 }
            refs.frame(camera, target: .zero, from: [0, 0.14, -0.32])
            content.add(camera)
            let light = DirectionalLight()
            light.light.intensity = 5000
            light.look(at: .zero, from: [1, 2, -2], relativeTo: nil)
            content.add(light)

            await Self.rebuild(turntable, design: design, refs: refs,
                               onGuide: onGuide)
            let ambientSpinRate = ambientSpinRate
            spin = content.subscribe(to: SceneEvents.Update.self) { event in
                #if os(tvOS)
                if turntable.components[ParkedSpin.self] != nil { return refs.apply() }
                #endif
                guard GameEffectsPolicy.shared.motionEnabled else { return refs.apply() }
                // Once it's been grabbed the kid is driving: the car freezes
                // where they caught it and the camera does the moving.
                guard !refs.orbit.grabbed else { return refs.apply() }
                turntable.transform.rotation *= simd_quatf(
                    angle: Float(event.deltaTime) * ambientSpinRate, axis: [0, 1, 0])
            }
        } update: { content in
            if let remoteOrbit { refs.orbit = remoteOrbit }
            guard let turntable = content.entities.first(where: { $0.name == "turntable" }) else { return }
            #if os(tvOS)
            if stickerSide {
                if turntable.components[ParkedSpin.self] == nil {
                    turntable.components.set(ParkedSpin(rotation: turntable.orientation))
                    turntable.orientation = simd_quatf(angle: .pi / 2, axis: [0, 1, 0])
                    if let camera = refs.camera { refs.frame(camera, target: .zero, from: [0, 0.04, -0.335]) }
                }
            } else if let spin = turntable.components[ParkedSpin.self] {
                turntable.orientation = spin.rotation
                turntable.components.remove(ParkedSpin.self)
                if let camera = refs.camera { refs.frame(camera, target: .zero, from: [0, 0.14, -0.32]) }
            }
            #endif
            Task { @MainActor in
                await Self.rebuild(turntable, design: design, refs: refs,
                                   onGuide: onGuide)
            }
        }
    }

    @MainActor
    private static func rebuild(_ turntable: Entity, design: CarDesign,
                                refs: OrbitRefs,
                                onGuide: ((PanelGuide) -> Void)? = nil) async {
        let parts = (design.partColors ?? [:]).sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }.joined(separator: ",")
        let livery = design.livery.map {
            "\($0.pattern.rawValue)/\($0.colorHex)/\($0.scale)"
        } ?? "none"
        let stickers = (design.stickers ?? []).map {
            "\($0.symbol)@\($0.uv.x),\($0.uv.y)x\($0.scale)r\($0.rotation)#\($0.colorHex)"
        }.joined(separator: ";")
        let signature = "\(design.modelName)|\(design.paint.colorHex)|\(design.paint.finish.rawValue)|\(design.wheelFinish?.rawValue ?? "matte")|\(design.windowTint?.rawValue ?? "medium")|\(parts)|\(livery)|\(stickers)|\(design.drawingPNG?.hashValue ?? 0)"
        guard turntable.components[PreviewSignature.self]?.value != signature else { return }
        turntable.components.set(PreviewSignature(value: signature))

        // Same chassis already on the turntable → refresh in place (the
        // overlay swap is cheap; a full reload flickers).
        if let car = refs.model, car.parent === turntable,
           car.name == design.modelName {
            await CarFactory.applyCustomization(to: car, design: design)
            return
        }

        guard let car = try? await CarFactory.makeVisual(design: design, assets: .shared) else { return }
        car.name = design.modelName
        guard turntable.components[PreviewSignature.self]?.value == signature else { return }
        let bounds = car.visualBounds(relativeTo: nil)
        car.position = -bounds.center
        turntable.children.forEach { $0.removeFromParent() }
        turntable.addChild(car)
        refs.model = car
        if let guide = PaintShell.bodyEntity(of: car)?.components[PanelLayout.self]?.guide {
            onGuide?(guide)
        }
    }
}

/// Skips redundant preview rebuilds (update: fires on every SwiftUI tick).
struct PreviewSignature: Component {
    let value: String
}

#Preview {
    CustomizerView()
        .environment(AppModel())
        .modelContainer(for: [CarDesignRecord.self, DriverProfileRecord.self], inMemory: true)
}
