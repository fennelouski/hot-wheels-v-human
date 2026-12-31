import SwiftUI
import SwiftData

#if os(tvOS)
/// The TV workshop keeps the car in view while remote focus moves through
/// the tool shelf. Freehand artwork stays on the car but is authored on iPad.
struct TVCustomizerView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @HWReduceMotion private var reduceMotion
    @Bindable var model: CustomizerModel
    var isPlayerTwo = false
    @FocusState private var nameFocused: Bool
    @State private var tab: CustomizerView.Tab = .body
    @State private var orbit = TurntableOrbit()
    @State private var stickerOrbit = TurntableOrbit()
    @State private var stickerPreview: [StickerPlacement]?
    @State private var paintSlot = CarPaintSlot.body
    @State private var guide = PanelGuide()
    @State private var saved = false
    @State private var saveFailed = false
    @State private var testing = false
    @State private var practiceBlueprint: TrackBlueprint?

    /// The preview copy never enters undo, Save, Test Drive or the other player's car.
    private var displayedDesign: CarDesign {
        var copy = model.design
        if tab == .stickers, let stickerPreview { copy.stickers = stickerPreview }
        return copy
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(alignment: .top, spacing: 30) {
                showcase.frame(width: (proxy.size.width - 30) * 0.51)
                inspector.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 22)
        .background(studioBackdrop.ignoresSafeArea())
        .foregroundStyle(.white)
        .onChange(of: model.design) { old, _ in
            saved = false
            model.designChanged(from: old)
        }
        .racePreview(isPresented: $testing, designs: [appModel.stampedRaceDesign(car: model.design)],
                     blueprint: practiceBlueprint ?? Self.practiceCourse, config: MatchConfig(mode: .test))
        .alert("Couldn't Save Car", isPresented: $saveFailed) {
            Button("OK", role: .cancel) { }
        } message: { Text(model.lastSaveError ?? "Please try Save again.") }
    }

    private var testDriveCourse: TrackBlueprint {
        if let selected = appModel.selectedBlueprint, BlueprintValidator.validate(selected).isValid {
            return selected
        }
        return Self.practiceCourse
    }

    // A clean profile has no selected track yet. Use the quickest validated
    // built-in course rather than entering the race shell with a draft.
    private static let practiceCourse: TrackBlueprint = {
        let courses = TrackBlueprint.starters.map(\.blueprint)
            .sorted { $0.segments.count < $1.segments.count }
        return courses.first { BlueprintValidator.validate($0).isValid } ?? .demo
    }()

    private let mint = Color(red: 0.43, green: 0.91, blue: 0.81)
    private let studio = Color(red: 0.045, green: 0.085, blue: 0.09)
    private let panel = Color(red: 0.075, green: 0.14, blue: 0.15)

    private var showcase: some View {
        VStack(spacing: 14) {
            VStack(spacing: 0) {
                HStack(alignment: .center) {
                    TextField("Car name", text: $model.design.name)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled(true)
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .focused($nameFocused)
                        .foregroundStyle(nameFocused ? Color.black : .white)
                        .accessibilityIdentifier("tv-car-name")
                    Image(systemName: "pencil")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(mint)
                        .accessibilityHidden(true)
                }
                .padding([.horizontal, .top], 24)

                CarTurntableView(design: displayedDesign,
                                 remoteOrbit: tab == .stickers ? stickerOrbit : orbit,
                                 ambientSpinRate: reduceMotion ? 0 : 0.24, showroomFraming: true,
                                 stickerSide: tab == .stickers, onGuide: { guide = $0 })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        ZStack {
                            RadialGradient(colors: [mint.opacity(0.20), .clear], center: .center,
                                           startRadius: 8, endRadius: 350)
                            Ellipse().fill(mint.opacity(0.10)).frame(width: 345, height: 32)
                                .blur(radius: 24)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                                .padding(.bottom, 42)
                        }
                        .accessibilityHidden(true)
                    }
                TVPreviewOrbitControls(orbit: tab == .stickers ? $stickerOrbit : $orbit, studio: true)
                    .padding([.horizontal, .bottom], 18)
            }
            .frame(maxHeight: .infinity)
            .background(panel, in: RoundedRectangle(cornerRadius: 24))
            .overlay {
                RoundedRectangle(cornerRadius: 24).strokeBorder(mint.opacity(0.15), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            HStack(spacing: 12) {
                Button { model.undo() } label: {
                    actionLabel("Undo", icon: "arrow.uturn.backward")
                }
                .disabled(model.undoStack.isEmpty)
                Button {
                    practiceBlueprint = testDriveCourse
                    testing = true
                } label: {
                    actionLabel("Test Drive", icon: "play.fill")
                }
                .accessibilityIdentifier("tv-car-test-drive")
                Button(action: save) {
                    actionLabel(saved ? "Saved!" : "Save Car",
                                icon: saved ? "checkmark" : "tray.and.arrow.down.fill")
                        .foregroundStyle(studio)
                        .background(mint, in: RoundedRectangle(cornerRadius: 12).inset(by: 4))
                }
                .accessibilityIdentifier("tv-save-car")
            }
            .font(.system(size: 25, weight: .heavy, design: .rounded))
            .buttonStyle(CarStudioButtonStyle())
            .focusSection()
        }
        .focusSection()
    }

    private func actionLabel(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 66)
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(CustomizerView.Tab.allCases, id: \.self) { tool in
                    Button { tab = tool } label: {
                        Label {
                            Text(tool.rawValue).font(.system(size: 23, weight: .heavy, design: .rounded))
                                .lineLimit(1)
                        } icon: {
                            Image(systemName: tool.symbolName).font(.system(size: 20, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 62)
                    }
                    .buttonStyle(CarStudioButtonStyle(selected: tool == tab))
                    .accessibilityIdentifier("tv-car-tab-\(tool.rawValue.lowercased())")
                    .accessibilityAddTraits(tool == tab ? .isSelected : [])
                }
            }
            .focusSection()
            VStack(alignment: .leading, spacing: 0) {
                Text(tab.rawValue)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                Rectangle().fill(mint.opacity(0.17)).frame(height: 1).accessibilityHidden(true)
                ScrollView {
                    tools
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                }
                .focusSection()
            }
            .background(panel.opacity(0.68), in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private var studioBackdrop: some View {
        ZStack {
            studio
            RadialGradient(colors: [panel, studio], center: .topLeading, startRadius: 70, endRadius: 1250)
            Canvas { context, size in
                for index in 0..<3 {
                    let offset = CGFloat(index * 22)
                    var line = Path()
                    line.move(to: CGPoint(x: -40, y: size.height * 0.81 + offset))
                    line.addCurve(to: CGPoint(x: size.width + 40, y: size.height * 0.35 + offset),
                                  control1: CGPoint(x: size.width * 0.57, y: size.height * 1.11 + offset),
                                  control2: CGPoint(x: size.width * 0.50, y: size.height * 0.10 + offset))
                    context.stroke(line, with: .color(mint.opacity(index == 1 ? 0.11 : 0.06)), lineWidth: 1)
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var bodyShop: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            ForEach(CarDesign.bodyShop, id: \.model) { body in
                let selected = model.design.modelOverride == body.model
                Button {
                    model.design.modelOverride = body.model
                    SoundBank.shared.play("car_select_vroom")
                } label: {
                    VStack(spacing: 10) {
                        Image(systemName: body.symbol).font(.system(size: 34, weight: .semibold))
                            .accessibilityHidden(true)
                        Text(body.name)
                            .font(.system(size: 23, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 103)
                }
                .buttonStyle(CarStudioButtonStyle(selected: selected))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var tools: some View {
        switch tab {
        case .body: bodyShop
        case .chassis: ChassisPicker(selection: $model.design.chassis)
        case .tires: TirePicker(selection: $model.design.tires)
        case .paint: TVPaintShopView(design: $model.design, slot: $paintSlot)
        case .livery: TVLiveryShopView(livery: $model.design.livery)
        case .stickers:
            TVStickerEditor(stickers: $model.design.stickers, preview: $stickerPreview,
                            guide: guide, initialColor: TVStickerEditor.initialColor(for: model.design))
        case .driver:
            VStack(alignment: .leading, spacing: 24) {
                Text(appModel.raceDriver.name)
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                NavigationLink {
                    CharacterSelectView()
                } label: {
                    Label("Choose My Racer", systemImage: "person.2.fill")
                }
                NavigationLink {
                    CharacterEditorView(driver: appModel.raceDriver)
                } label: {
                    Label("Edit My Racer", systemImage: "pencil")
                }
            }
            .font(.system(size: 28, weight: .heavy, design: .rounded))
            .buttonStyle(TVWorkshopButtonStyle())
        }
    }

    private func save() {
        guard model.save(into: modelContext) else { saveFailed = true; return }
        if isPlayerTwo { appModel.playerTwoDesign = model.design }
        else { appModel.selectedDesign = model.design }
        saved = true
        SoundBank.shared.play("confirm_sparkle")
    }
}

struct CarStudioButtonStyle: ButtonStyle {
    var selected = false
    func makeBody(configuration: Configuration) -> some View {
        Surface(label: configuration.label, selected: selected, pressed: configuration.isPressed)
    }

    private struct Surface<Label: View>: View {
        let label: Label
        let selected: Bool
        let pressed: Bool
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled
        private let mint = Color(red: 0.43, green: 0.91, blue: 0.81)
        private let amber = Color(red: 1, green: 0.82, blue: 0.45)

        var body: some View {
            label
                .foregroundStyle(selected ? amber : .white)
                .background(selected ? amber.opacity(0.12) : mint.opacity(focused ? 0.13 : 0.06),
                            in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(focused ? mint : (selected ? amber.opacity(0.35) : .clear),
                                      lineWidth: focused ? 2.5 : 1)
                        .allowsHitTesting(false)
                }
                .opacity(!enabled ? 0.46 : (pressed ? 0.82 : 1))
        }
    }
}

struct TVPreviewOrbitControls: View {
    @Binding var orbit: TurntableOrbit
    var studio = false
    @FocusState private var cameraFocus: String?

    var body: some View {
        if studio {
            HStack(spacing: 8) {
                Text(cameraFocus.map { LocalizedStringKey($0) } ?? "Camera")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 136, alignment: .leading)
                    .accessibilityHidden(true)
                cameraButton("Look Left", symbol: "rotate.left") { orbit.drag(CGSize(width: -30, height: 0), ended: true) }
                cameraButton("Look Right", symbol: "rotate.right") { orbit.drag(CGSize(width: 30, height: 0), ended: true) }
                cameraButton("Look Above", symbol: "arrow.up") { orbit.drag(CGSize(width: 0, height: 25), ended: true) }
                cameraButton("Look Below", symbol: "arrow.down") { orbit.drag(CGSize(width: 0, height: -25), ended: true) }
                cameraButton("Zoom Out", symbol: "minus.magnifyingglass") { orbit.pinch(0.8, ended: true) }
                cameraButton("Zoom In", symbol: "plus.magnifyingglass") { orbit.pinch(1.25, ended: true) }
                cameraButton("Reset View", symbol: "arrow.counterclockwise") { orbit = TurntableOrbit() }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .buttonStyle(CarStudioButtonStyle())
            .focusSection()
        } else { standardControls }
    }

    private var standardControls: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                cameraButton("Look Left", symbol: "rotate.left") { orbit.drag(CGSize(width: -30, height: 0), ended: true) }
                cameraButton("Look Right", symbol: "rotate.right") { orbit.drag(CGSize(width: 30, height: 0), ended: true) }
                cameraButton("Look Above", symbol: "arrow.up") { orbit.drag(CGSize(width: 0, height: 25), ended: true) }
                cameraButton("Look Below", symbol: "arrow.down") { orbit.drag(CGSize(width: 0, height: -25), ended: true) }
            }
            HStack(spacing: 14) {
                cameraButton("Zoom Out", symbol: "minus.magnifyingglass") { orbit.pinch(0.8, ended: true) }
                cameraButton("Zoom In", symbol: "plus.magnifyingglass") { orbit.pinch(1.25, ended: true) }
                cameraButton("Reset View", symbol: "arrow.counterclockwise") { orbit = TurntableOrbit() }
            }
        }
        .buttonStyle(TVWorkshopButtonStyle())
        .focusSection()
    }

    private func cameraButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: studio ? 23 : 26, weight: .bold))
                .frame(minWidth: 60, minHeight: 60)
        }
        .accessibilityLabel(Text(LocalizedStringKey(title)))
        .focused($cameraFocus, equals: title)
    }
}

/// Numeric tools use selectable buttons rather than unsupported TV sliders.
struct TVAdjustmentRow: View {
    let title: String
    let value: String
    var canDecrease = true
    var canIncrease = true
    let decrease: () -> Void
    let increase: () -> Void

    var body: some View {
        HStack(spacing: 18) {
            Text(title).font(.system(size: 24, weight: .bold, design: .rounded))
            Spacer(minLength: 10)
            Button(action: decrease) { Image(systemName: "minus").frame(width: 60, height: 60) }
                .disabled(!canDecrease).accessibilityLabel("Decrease \(title)")
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                .frame(minWidth: 88)
                .accessibilityLabel("\(title), \(value)")
            Button(action: increase) { Image(systemName: "plus").frame(width: 60, height: 60) }
                .disabled(!canIncrease).accessibilityLabel("Increase \(title)")
        }
        .buttonStyle(TVWorkshopButtonStyle())
    }
}

struct TVColorPalette: View {
    let title: String
    let options: [String]
    @Binding var selection: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(size: 26, weight: .heavy, design: .rounded))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 16)], spacing: 16) {
                ForEach(options, id: \.self) { option in
                    Button {
                        selection = option
                        SoundBank.shared.play("paint_spray")
                    } label: {
                        Circle().fill(Color(hex: option))
                            .frame(width: 58, height: 58)
                            .overlay {
                                if selection == option {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 25, weight: .black))
                                        .foregroundStyle(.black)
                                        .background(.white.opacity(0.8), in: Circle())
                                }
                            }
                            .padding(8)
                    }
                    .buttonStyle(TVWorkshopButtonStyle(cornerRadius: 40))
                    .accessibilityLabel("\(title), \(TVWorkshopColorNames.name(for: option))")
                    .accessibilityAddTraits(selection == option ? .isSelected : [])
                }
            }
        }
    }
}

nonisolated enum TVWorkshopColorNames {
    static func name(for hex: String) -> String {
        switch hex.uppercased() {
        case "#FF3B30": "Red"
        case "#FF6600", "#FF9500": "Orange"
        case "#FFD500": "Yellow"
        case "#34C759": "Green"
        case "#00C7BE": "Teal"
        case "#2266FF": "Blue"
        case "#5856D6": "Indigo"
        case "#AF52DE", "#8E44AD": "Purple"
        case "#FF2D92": "Pink"
        case "#8E5B3A": "Brown"
        case "#F2F2F7": "White"
        case "#1C1C1E": "Black"
        case "#FFDBB4": "Light Peach"
        case "#F1C27D": "Peach"
        case "#E0AC69": "Tan"
        case "#C68642": "Warm Brown"
        case "#8D5524": "Deep Brown"
        case "#4A2C13", "#3B2716": "Dark Brown"
        case "#7C5823": "Brown"
        case "#B0793C": "Light Brown"
        case "#E7C87B": "Blond"
        case "#D62718": "Auburn"
        case "#8E8E93": "Gray"
        case "#5AC8FA": "Light Blue"
        default: "Color \(hex)"
        }
    }
}
#endif
