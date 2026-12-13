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
    let guide: PanelGuide
    @State private var armed = OverlayComposer.stickerSheet[0]
    @State private var newColor = "#F2F2F7"
    @State private var selectedIndex = 0

    private var count: Int { stickers?.count ?? 0 }
    private var current: StickerPlacement? {
        guard let stickers, stickers.indices.contains(selectedIndex) else { return nil }
        return stickers[selectedIndex]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 18)], spacing: 18) {
                ForEach(OverlayComposer.stickerSheet, id: \.self) { symbol in
                    Button { armed = symbol } label: {
                        stickerImage(symbol).frame(width: 62, height: 62).padding(10)
                    }
                    .buttonStyle(TVWorkshopButtonStyle(selected: armed == symbol))
                    .accessibilityLabel(stickerName(symbol))
                }
            }
            Button(action: add) { Label("Add Sticker", systemImage: "plus.circle.fill") }
                .font(.system(size: 28, weight: .heavy, design: .rounded))
                .buttonStyle(TVWorkshopButtonStyle())
                .accessibilityIdentifier("tv-add-sticker")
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
                Button(role: .destructive, action: remove) { Label("Remove Sticker", systemImage: "trash.fill") }
                    .buttonStyle(TVWorkshopButtonStyle())
                    .accessibilityIdentifier("tv-remove-sticker")
            }
            TVColorPalette(title: "Sticker Color", options: PaintShopView.swatches,
                           selection: Binding(get: { current?.colorHex ?? newColor }, set: { value in
                               newColor = value
                               edit { $0.colorHex = value }
                           }))
        }
        .onChange(of: count) { _, newCount in selectedIndex = max(0, min(selectedIndex, newCount - 1)) }
    }

    private func edit(_ change: (inout StickerPlacement) -> Void) {
        guard var list = stickers, list.indices.contains(selectedIndex) else { return }
        change(&list[selectedIndex])
        stickers = list
        SoundBank.shared.play("ui_tap")
    }

    private func add() {
        var list = stickers ?? []
        list.append(StickerPlacement(symbol: armed, uv: guide.stamp(at: [0.5, 0.5]), scale: 1, rotation: 0, colorHex: newColor))
        stickers = list
        selectedIndex = list.count - 1
        SoundBank.shared.play("customize_confirm_pop")
    }

    private func remove() {
        guard var list = stickers, list.indices.contains(selectedIndex) else { return }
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
