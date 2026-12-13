//
//  TirePicker.swift
//  Hot Wheels v Human
//

import SwiftUI

struct TirePicker: View {
    @Binding var selection: TireType

    var body: some View {
        HStack(spacing: 16) {
            ForEach(TireType.allCases, id: \.self) { tire in
                Button {
                    selection = tire
                    SoundBank.shared.play("tire_bounce")
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: symbol(tire)).font(.system(size: 38, weight: .bold))
                        Text(label(tire))
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                        // Friction is the honest spread (slick < standard <
                        // grippy): speed factor + loop friction bleed both
                        // follow it, so one table drives both bars.
                        StatBar(name: "Speed", value: 1.25 - normalized(tire.staticFriction,
                                                                        among: RaceTuning.tireStaticFriction),
                                               selected: selection == tire)
                        StatBar(name: "Grip", value: normalized(tire.staticFriction,
                                                                among: RaceTuning.tireStaticFriction),
                                              selected: selection == tire)
                    }
                    .padding(16)
                    .frame(width: 190)
                    #if !os(tvOS)
                    .background(selection == tire ? .yellow.opacity(0.25) : .white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18)
                        .stroke(selection == tire ? .yellow : .clear, lineWidth: 3))
                    #endif
                }
                #if os(tvOS)
                .buttonStyle(TVWorkshopButtonStyle(selected: selection == tire))
                .accessibilityIdentifier("tv-tire-\(tire.rawValue)")
                .accessibilityAddTraits(selection == tire ? .isSelected : [])
                #else
                .buttonStyle(.plain)
                #endif
            }
        }
    }

    private func symbol(_ t: TireType) -> String {
        switch t {
        case .standard: "circle.circle"
        case .slickRacing: "wind"
        case .grippyOffroad: "circle.hexagongrid.fill"
        }
    }

    private func label(_ t: TireType) -> String {
        switch t {
        case .standard: "Standard"
        case .slickRacing: "Slicks"
        case .grippyOffroad: "Grippy"
        }
    }
}
