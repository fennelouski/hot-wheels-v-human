//
//  PaintShopView.swift
//  Hot Wheels v Human
//
//  Kid-proof 12-swatch palette + part chips + finish picker. Applies live
//  to the turntable preview (tap a door, wheel or window there to switch part).
//

import SwiftUI

struct PaintShopView: View {
    @Binding var design: CarDesign
    /// Which part the swatches paint (`CarPaintSlot` name).
    @Binding var slot: String

    static let swatches = [
        "#FF3B30", "#FF6600", "#FFD500", "#34C759", "#00C7BE", "#2266FF",
        "#5856D6", "#AF52DE", "#FF2D92", "#8E5B3A", "#F2F2F7", "#1C1C1E",
    ]

    private var slotHex: String { design.paintColor(for: slot) }

    /// The finish the picker edits: the wheels carry their own, the body
    /// uses `paint.finish`. nil wheel finish shows as matte (the old default).
    private var finishBinding: Binding<PaintFinish> {
        slot == CarPaintSlot.wheels
            ? Binding(get: { design.wheelFinish ?? .matte },
                      set: { design.wheelFinish = $0 })
            : $design.paint.finish
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 14) {
                partChip("Body", symbol: "car.side.fill", name: CarPaintSlot.body)
                partChip("Wheels", symbol: "circle.circle.fill", name: CarPaintSlot.wheels)
                if CarPanels(name: design.modelName).hasGlass {
                    partChip("Windows", symbol: "windshield.front.and.wiper", name: CarPaintSlot.windows)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(72)), count: 6), spacing: 14) {
                ForEach(Self.swatches, id: \.self) { hex in
                    Button {
                        design.setPaintColor(hex, for: slot)
                        SoundBank.shared.play("paint_spray")
                    } label: {
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 62, height: 62)
                            .overlay(Circle().stroke(
                                slotHex == hex ? .yellow : .white.opacity(0.25),
                                lineWidth: slotHex == hex ? 5 : 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.swatchName(hex))
                    .accessibilityAddTraits(slotHex == hex ? .isSelected : [])
                }
            }
            if slot == CarPaintSlot.windows {
                WindowTintPicker(design: $design)
            } else {
                ChipRow(chips: [
                    .init(value: PaintFinish.metallic, title: "Metallic", symbol: "sparkles"),
                    .init(value: .glossy, title: "Glossy", symbol: "sun.max.fill"),
                    .init(value: .matte, title: "Matte", symbol: "square.fill"),
                    .init(value: .sparkle, title: "Sparkle", symbol: "sparkle"),
                ], selection: finishBinding)
            }
        }
        .onChange(of: design.modelName, initial: true) {
            if slot == CarPaintSlot.windows && !CarPanels(name: design.modelName).hasGlass {
                slot = CarPaintSlot.body
            }
        }
    }

    private func partChip(_ title: String, symbol: String, name: String) -> some View {
        Button {
            slot = name
            SoundBank.shared.play("ui_tap")
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .padding(.horizontal, 22)
                .frame(minHeight: 60)
                .background(slot == name ? Color.yellow.opacity(0.25) : .white.opacity(0.08),
                            in: Capsule())
                .overlay(Capsule().stroke(slot == name ? .yellow : .white.opacity(0.2),
                                          lineWidth: slot == name ? 3 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(title)
        .accessibilityAddTraits(slot == name ? .isSelected : [])
    }

    private static func swatchName(_ hex: String) -> String {
        switch hex {
        case "#FF3B30": "Red"
        case "#FF6600": "Orange"
        case "#FFD500": "Yellow"
        case "#34C759": "Green"
        case "#00C7BE": "Teal"
        case "#2266FF": "Blue"
        case "#5856D6": "Indigo"
        case "#AF52DE": "Purple"
        case "#FF2D92": "Pink"
        case "#8E5B3A": "Brown"
        case "#F2F2F7": "White"
        default: "Black"
        }
    }
}

extension Color {
    init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&value)
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

/// Matched controls on both platforms. Window color and shade are independent
/// of wheel chrome, body color and finish, and live in the normal undo stack.
struct WindowTintPicker: View {
    @Binding var design: CarDesign

    var body: some View {
        ChipRow(chips: [
            .init(value: WindowTint.light, title: "Light", symbol: "sun.max"),
            .init(value: .medium, title: "Medium", symbol: "circle.lefthalf.filled"),
            .init(value: .dark, title: "Dark", symbol: "moon.fill")
        ], selection: Binding(get: { design.windowTint ?? .medium },
                              set: { design.windowTint = $0 }),
           identifierPrefix: "window-tint")
    }
}

struct PanelStencil: View {
    let guide: PanelGuide

    var body: some View {
        Canvas { context, size in
            var shape = Path()
            for (i, uv) in guide.triangles.enumerated() {
                let p = CGPoint(x: CGFloat(uv.x) * size.width, y: (1 - CGFloat(uv.y)) * size.height)
                if i.isMultiple(of: 3) { shape.move(to: p) }
                else { shape.addLine(to: p) }
                if i % 3 == 2 { shape.closeSubpath() }
            }
            context.fill(shape, with: .color(.white.opacity(0.20)))
            for wheel in guide.wheels {
                let r = CGFloat(wheel.radius) * size.height
                let x = CGFloat(wheel.center.x) * size.width
                let y = (1 - CGFloat(wheel.center.y)) * size.height
                let tire = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                context.fill(tire, with: .color(.black.opacity(0.55)))
                context.stroke(tire, with: .color(.white.opacity(0.24)), lineWidth: 2)
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
