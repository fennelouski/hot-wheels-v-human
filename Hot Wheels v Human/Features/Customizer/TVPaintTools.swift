import SwiftUI

#if os(tvOS)

struct TVPaintShopView: View {
    @Binding var design: CarDesign
    @Binding var slot: String

    private var color: Binding<String> {
        Binding(get: { design.paintColor(for: slot) },
                set: { design.setPaintColor($0, for: slot) })
    }

    private var parts: [ChipRow<String>.Chip] {
        var chips: [ChipRow<String>.Chip] = [
            .init(value: CarPaintSlot.body, title: "Body", symbol: "car.side.fill"),
            .init(value: CarPaintSlot.wheels, title: "Wheels", symbol: "circle.circle.fill")
        ]
        if CarPanels(name: design.modelName).hasGlass {
            chips.append(.init(value: CarPaintSlot.windows, title: "Windows", symbol: "windshield.front.and.wiper"))
        }
        return chips
    }

    private var finish: Binding<PaintFinish> {
        slot == CarPaintSlot.wheels
            ? Binding(get: { design.wheelFinish ?? .matte }, set: { design.wheelFinish = $0 })
            : $design.paint.finish
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            ChipRow(chips: parts, selection: $slot)
            TVColorPalette(title: "Color", options: PaintShopView.swatches, selection: color)
            if slot == CarPaintSlot.windows {
                WindowTintPicker(design: $design)
            } else {
                ChipRow(chips: [.init(value: PaintFinish.metallic, title: "Metallic", symbol: "sparkles"),
                            .init(value: .glossy, title: "Glossy", symbol: "sun.max.fill"),
                            .init(value: .matte, title: "Matte", symbol: "square.fill"),
                            .init(value: .sparkle, title: "Sparkle", symbol: "sparkle")], selection: finish)
            }
        }
        .onChange(of: design.modelName, initial: true) {
            if slot == CarPaintSlot.windows && !CarPanels(name: design.modelName).hasGlass {
                slot = CarPaintSlot.body
            }
        }
    }
}

struct TVLiveryShopView: View {
    @Binding var livery: LiverySpec?

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 20)], spacing: 20) {
                Button { livery = nil } label: { Label("Plain", systemImage: "circle.slash").frame(minHeight: 84) }
                    .buttonStyle(TVWorkshopButtonStyle(selected: livery == nil))
                ForEach(LiveryPattern.allCases, id: \.self) { pattern in
                    Button {
                        var next = livery ?? LiverySpec(pattern: pattern, colorHex: "#F2F2F7", scale: 1)
                        next.pattern = pattern
                        livery = next
                        SoundBank.shared.play("customize_confirm_pop")
                    } label: {
                        VStack(spacing: 10) {
                            if let image = OverlayComposer.render(livery: LiverySpec(pattern: pattern, colorHex: "#F2F2F7", scale: 1), size: 168) {
                                Image(decorative: image, scale: 1).resizable().frame(width: 110, height: 80)
                            }
                            Text(name(pattern)).font(.system(size: 22, weight: .bold, design: .rounded))
                                .multilineTextAlignment(.center)
                        }
                        .padding(12)
                    }
                    .buttonStyle(TVWorkshopButtonStyle(selected: livery?.pattern == pattern))
                }
            }
            if let current = livery {
                TVColorPalette(title: "Pattern Color", options: PaintShopView.swatches,
                               selection: Binding(get: { livery?.colorHex ?? "#F2F2F7" }, set: { livery?.colorHex = $0 }))
                TVAdjustmentRow(title: "Pattern Size", value: String(format: "%.1f×", current.scale),
                                canDecrease: current.scale > 0.5, canIncrease: current.scale < 2,
                                decrease: { livery?.scale = max(0.5, current.scale - 0.1) },
                                increase: { livery?.scale = min(2, current.scale + 0.1) })
            }
        }
    }

    private func name(_ pattern: LiveryPattern) -> String {
        switch pattern {
        case .racingStripes: "Racing Stripes"
        case .flames: "Flames"
        case .polkaDots: "Polka Dots"
        case .lightningBolt: "Lightning"
        case .checkerboard: "Checkerboard"
        case .starField: "Stars"
        case .zigzag: "Zigzag"
        }
    }
}

struct TVStickerEditor: View {
    @Binding var stickers: [StickerPlacement]?
    @Binding var preview: [StickerPlacement]?
    let guide: PanelGuide
    let initialColor: String
    @FocusState private var focusedSymbol: String?
    @State private var adding = false
    @State private var selectedIndex = 0
    @State private var pickedColor: String?
    private var newColor: String { pickedColor ?? initialColor }

    /// The standard white flame pattern otherwise hides a first white decal.
    /// Only suggest an ink; never recolor an existing placement.
    static func initialColor(for design: CarDesign) -> String {
        let panel = design.livery?.colorHex ?? design.paint.colorHex
        let rgb = Color(hex: panel).resolve(in: EnvironmentValues())
        let brightness = 0.2126 * rgb.red + 0.7152 * rgb.green + 0.0722 * rgb.blue
        return brightness > 0.6 ? "#1C1C1E" : "#F2F2F7"
    }

    private var count: Int { stickers?.count ?? 0 }
    private var current: StickerPlacement? {
        guard !adding, let stickers, stickers.indices.contains(selectedIndex) else { return nil }
        return stickers[selectedIndex]
    }

    /// Both focus and Select use this same placement. Browsing never edits the car.
    private func applying(_ symbol: String) -> [StickerPlacement] {
        var list = stickers ?? []
        if current != nil {
            list[selectedIndex].symbol = symbol
        } else {
            // Put another decal beside the last one, rather than stamping over it.
            let positions: [Float] = [0.5, 0.35, 0.65, 0.2, 0.8]
            let x = positions.first { u in !list.contains { abs($0.uv.x - u) < 0.1 } } ?? 0.5
            list.append(StickerPlacement(symbol: symbol, uv: guide.stamp(at: [x, 0.5]),
                                         scale: 1, rotation: 0, colorHex: newColor))
        }
        return list
    }

    private var candidate: [StickerPlacement]? {
        guard let focusedSymbol, focusedSymbol != current?.symbol else { return nil }
        return applying(focusedSymbol)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 24) {
                // Preserve the focus target even after removing the last placement.
                Button(role: current == nil ? nil : .destructive) {
                    if current != nil { remove() } else { adding = false }
                } label: {
                    Label(current == nil ? "No Sticker" : "Remove Sticker",
                          systemImage: current == nil ? "circle.slash" : "trash.fill")
                }
                .accessibilityIdentifier(current == nil ? "tv-no-sticker" : "tv-remove-sticker")
                if count > 0 {
                    Button {
                        adding = true
                        focusedSymbol = OverlayComposer.stickerSheet.first
                    } label: { Label("New", systemImage: "plus") }
                    .buttonStyle(TVWorkshopButtonStyle(selected: adding))
                    .accessibilityIdentifier("tv-new-sticker")
                    .accessibilityLabel("New Sticker")
                }
                Spacer(minLength: 0)
                if let focusedSymbol, focusedSymbol != current?.symbol {
                    Text("Preview: \(stickerName(focusedSymbol))")
                        .foregroundStyle(.mint)
                        .accessibilityIdentifier("tv-sticker-preview")
                }
            }
            .font(.system(size: 23, weight: .bold, design: .rounded))
            .buttonStyle(TVWorkshopButtonStyle())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 18)], spacing: 18) {
                ForEach(OverlayComposer.stickerSheet, id: \.self) { symbol in
                    let selected = current?.symbol == symbol
                    Button { place(symbol) } label: {
                        stickerImage(symbol).frame(width: 60, height: 60)
                            .padding(.vertical, 8)
                            .overlay(alignment: .topTrailing) {
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 18, weight: .bold))
                                }
                            }
                    }
                    .buttonStyle(TVWorkshopButtonStyle(selected: selected))
                    .focused($focusedSymbol, equals: symbol)
                    .accessibilityIdentifier("tv-sticker-\(symbol)")
                    .accessibilityLabel(stickerName(symbol))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityHint(current == nil ? "Place sticker" : "Replace selected sticker")
                }
            }
            if let current {
                TVAdjustmentRow(title: "Sticker", value: "\(selectedIndex + 1) / \(count)",
                                canDecrease: selectedIndex > 0, canIncrease: selectedIndex + 1 < count,
                                decrease: { selectedIndex -= 1 }, increase: { selectedIndex += 1 })
                TVAdjustmentRow(title: "Position Across", value: "\(Int(current.uv.x * 100))%",
                                canDecrease: current.uv.x > 0.04, canIncrease: current.uv.x < 0.96,
                                decrease: { edit { $0.uv = ShellGeometry.clampStickerUV($0.uv - SIMD2(0.025, 0)) } },
                                increase: { edit { $0.uv = ShellGeometry.clampStickerUV($0.uv + SIMD2(0.025, 0)) } })
                TVAdjustmentRow(title: "Position Up", value: "\(Int(current.uv.y * 100))%",
                                canDecrease: current.uv.y > 0.04, canIncrease: current.uv.y < 0.96,
                                decrease: { edit { $0.uv = ShellGeometry.clampStickerUV($0.uv - SIMD2(0, 0.025)) } },
                                increase: { edit { $0.uv = ShellGeometry.clampStickerUV($0.uv + SIMD2(0, 0.025)) } })
                TVAdjustmentRow(title: "Sticker Size", value: String(format: "%.1f×", current.scale),
                                canDecrease: current.scale > 0.3, canIncrease: current.scale < 4,
                                decrease: { edit { $0.scale = max(0.3, $0.scale - 0.1) } },
                                increase: { edit { $0.scale = min(4, $0.scale + 0.1) } })
                TVAdjustmentRow(title: "Rotation", value: "\(Int(current.rotation * 180 / .pi))°",
                                decrease: { edit { $0.rotation -= .pi / 12 } },
                                increase: { edit { $0.rotation += .pi / 12 } })
            }
            TVColorPalette(title: "Sticker Color", options: PaintShopView.swatches,
                           selection: Binding(get: { current?.colorHex ?? newColor }, set: { value in
                               pickedColor = value
                               edit { $0.colorHex = value }
                           }))
        }
        .onChange(of: candidate, initial: true) { _, next in preview = next }
        .onDisappear { preview = nil }
        .onChange(of: count) { _, newCount in
            adding = false
            selectedIndex = max(0, min(selectedIndex, newCount - 1))
        }
    }

    private func edit(_ change: (inout StickerPlacement) -> Void) {
        guard !adding, var list = stickers, list.indices.contains(selectedIndex) else { return }
        change(&list[selectedIndex])
        stickers = list
        SoundBank.shared.play("ui_tap")
    }

    private func place(_ symbol: String) {
        guard current?.symbol != symbol else { return }
        let list = applying(symbol)
        if current == nil { selectedIndex = list.count - 1 }
        adding = false
        stickers = list
        SoundBank.shared.play("customize_confirm_pop")
    }

    private func remove() {
        guard !adding, var list = stickers, list.indices.contains(selectedIndex) else { return }
        list.remove(at: selectedIndex)
        stickers = list.isEmpty ? nil : list
        selectedIndex = max(0, min(selectedIndex, list.count - 1))
        SoundBank.shared.play("piece_delete_pop")
    }

    @ViewBuilder private func stickerImage(_ symbol: String) -> some View {
        if symbol == "skull", let image = StickerShopView.skullImage {
            Image(decorative: image, scale: 1).resizable().scaledToFit()
        } else { Image(systemName: symbol).font(.system(size: 38, weight: .bold)) }
    }

    private func stickerName(_ symbol: String) -> String {
        switch symbol {
        case "star.fill": "Star"
        case "heart.fill": "Heart"
        case "bolt.fill": "Lightning Bolt"
        case "flame.fill": "Flame"
        case "eyes": "Eyes"
        case "mouth.fill": "Mouth"
        case "pawprint.fill": "Paw Print"
        case "rainbow": "Rainbow"
        case "skull": "Skull"
        default: "Number \(symbol.prefix(1))"
        }
    }
}

#endif
