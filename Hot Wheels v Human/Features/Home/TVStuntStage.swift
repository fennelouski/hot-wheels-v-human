#if os(tvOS)
import SwiftUI

/// Original "Night Circuit" scenery. Background only: no focus, hit-testing,
/// reading order, safe-area or screen geometry ownership. Each recipe has a
/// finished still and uses the same track markings on different materials.
struct TVStuntStage: View {
    enum Recipe: Equatable {
        case garage, selection, track, driver, nearby, finish(won: Bool, lane: Int)

        var base: Color {
            switch self {
            case .garage: Color(red: 0.025, green: 0.075, blue: 0.073)
            case .selection: Color(red: 0.028, green: 0.048, blue: 0.10)
            case .track: Color(red: 0.024, green: 0.074, blue: 0.093)
            case .driver: Color(red: 0.064, green: 0.045, blue: 0.095)
            case .nearby: Color(red: 0.030, green: 0.062, blue: 0.082)
            case .finish: Color(red: 0.028, green: 0.037, blue: 0.069)
            }
        }

        var light: Color {
            switch self {
            case .garage: return Color(red: 0.44, green: 0.94, blue: 0.75)
            case .selection: return Color(red: 0.35, green: 0.64, blue: 1)
            case .track, .nearby: return Color(red: 0.29, green: 0.90, blue: 0.96)
            case .driver: return Color(red: 0.72, green: 0.66, blue: 1)
            case .finish(let won, let lane):
                if !won { return Color(red: 0.49, green: 0.79, blue: 1) }
                switch lane % 4 {
                case 1: return Color(red: 0.45, green: 1, blue: 0.82)
                case 2: return Color(red: 0.73, green: 0.73, blue: 1)
                case 3: return Color(red: 1, green: 0.61, blue: 0.48)
                default: return Color(red: 1, green: 0.85, blue: 0.46)
                }
            }
        }

        var isFinish: Bool {
            if case .finish = self { true } else { false }
        }
    }

    enum TypeRamp {
        static let title = Font.system(size: 50, weight: .black, design: .rounded)
        static let plate = Font.system(size: 20, weight: .heavy, design: .monospaced)
        static let readout = Font.system(size: 24, weight: .heavy, design: .rounded)
    }

    let recipe: Recipe

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorSchemeContrast) private var contrast
    @HWReduceMotion private var reducedMotion
    @State private var began = ProcessInfo.processInfo.systemUptime
    @State private var finishSettled = false

    private var runs: Bool {
        !reducedMotion && scenePhase == .active && !(recipe.isFinish && finishSettled)
    }

    var body: some View {
        ZStack {
            Canvas(opaque: true) { c, size in
                let scale = CGAffineTransform(scaleX: size.width / 960, y: size.height / 540)
                var art = c
                art.concatenate(scale)
                scenery(in: &art)
            }
            if runs {
                TimelineView(.animation(minimumInterval: recipe.isFinish ? 1.0 / 24 : 1.0 / 8)) { _ in
                    Canvas { c, size in
                        var art = c
                        art.scaleBy(x: size.width / 960, y: size.height / 540)
                        lighting(in: &art, age: ProcessInfo.processInfo.systemUptime - began)
                    }
                }
            }
        }
        .task(id: recipe) {
            began = ProcessInfo.processInfo.systemUptime
            finishSettled = false
            guard recipe.isFinish else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            finishSettled = true
        }
        .onChange(of: reducedMotion) { _, reduced in
            if reduced && recipe.isFinish { finishSettled = true }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func scenery(in art: inout GraphicsContext) {
        let bounds = Path(CGRect(x: 0, y: 0, width: 960, height: 540))
        let gain = contrast == .increased ? 0.55 : 1.0
        art.fill(bounds, with: .color(recipe.base))
        art.fill(bounds, with: .radialGradient(
            .init(colors: [recipe.light.opacity(0.28 * gain), .clear]),
            center: CGPoint(x: recipe.isFinish ? 790 : 640, y: 40), startRadius: 0, endRadius: 610))
        let asphalt = Path { p in
            p.move(to: CGPoint(x: 0, y: 370))
            p.addCurve(to: CGPoint(x: 960, y: 267),
                       control1: CGPoint(x: 296, y: 528), control2: CGPoint(x: 614, y: 118))
            p.addLine(to: CGPoint(x: 960, y: 540))
            p.addLine(to: CGPoint(x: 0, y: 540))
            p.closeSubpath()
        }
        art.fill(asphalt, with: .linearGradient(.init(colors: [.white.opacity(0.035), .black.opacity(0.56)]),
                                               startPoint: CGPoint(x: 0, y: 235), endPoint: CGPoint(x: 0, y: 530)))
        for band in 0..<3 {
            let offset = Double(band) * 17
            let line = Path { p in
                p.move(to: CGPoint(x: -60, y: 390 + offset))
                p.addCurve(to: CGPoint(x: 1010, y: 230 + offset),
                           control1: CGPoint(x: 360, y: 600 + offset), control2: CGPoint(x: 636, y: 100 + offset))
            }
            let paint = band == 1 ? Color(red: 1, green: 0.76, blue: 0.38) : recipe.light
            art.stroke(line, with: .color(paint.opacity((band == 1 ? 0.20 : 0.28) * gain)),
                       style: StrokeStyle(lineWidth: band == 0 ? 3 : 1.5, dash: band == 1 ? [18, 20] : []))
        }
        var tooling = Path()
        for row in 0..<11 {
            for col in 0..<22 where (col + row * 3) % 4 == 0 {
                tooling.addEllipse(in: CGRect(x: 42 + col * 43, y: 27 + row * 45, width: 3, height: 3))
            }
        }
        art.fill(tooling, with: .color(recipe.light.opacity(0.19 * gain)))
        checkerStrip(in: &art, gain: gain)
        placeMarkings(in: &art, gain: gain)
    }

    private func placeMarkings(in art: inout GraphicsContext, gain: Double) {
        let strokes = Path { path in
            switch recipe {
            case .garage:
                // Bay tape and wheel stops, mostly out by the rails.
                for x in [38.0, 177, 780, 920] {
                    path.move(to: CGPoint(x: x, y: 515))
                    path.addLine(to: CGPoint(x: x * 0.73 + 132, y: 422))
                }
                for y in [465.0, 487, 514] {
                    path.move(to: CGPoint(x: 727, y: y))
                    path.addLine(to: CGPoint(x: 913, y: y))
                }
            case .track, .selection:
                // Survey marks on the circuit drawing.
                for x in stride(from: 42, to: 960, by: 76) {
                    path.move(to: CGPoint(x: x, y: 514))
                    path.addLine(to: CGPoint(x: x, y: 526))
                    path.move(to: CGPoint(x: x - 6, y: 520))
                    path.addLine(to: CGPoint(x: x + 6, y: 520))
                }
            case .driver, .nearby:
                // Portrait lamps on the driver shelf, radio rings in Nearby.
                let center = recipe == .driver ? CGPoint(x: 890, y: 458) : CGPoint(x: 480, y: 260)
                for ring in [84.0, 128, 176, 236] {
                    path.addEllipse(in: CGRect(x: center.x - ring, y: center.y - ring,
                                              width: 2 * ring, height: 2 * ring))
                }
            case .finish:
                // Striped decal on the delivery edge, separate from rank and timing.
                for x in stride(from: 677, to: 960, by: 34) {
                    path.move(to: CGPoint(x: x, y: 518))
                    path.addLine(to: CGPoint(x: x + 17, y: 498))
                    path.addLine(to: CGPoint(x: x + 34, y: 498))
                }
            }
        }
        art.stroke(strokes, with: .color(recipe.light.opacity(0.18 * gain)), lineWidth: 2)
    }

    private func checkerStrip(in art: inout GraphicsContext, gain: Double) {
        let origin = recipe.isFinish ? CGPoint(x: 690, y: 34) : CGPoint(x: 795, y: 28)
        let cell = recipe.isFinish ? 25.0 : 12.0
        var checkers = Path()
        for row in 0..<3 {
            for col in 0..<9 where (row + col).isMultiple(of: 2) {
                checkers.addRect(CGRect(x: origin.x + Double(col) * cell - Double(row) * cell * 0.33,
                                        y: origin.y + Double(row) * cell, width: cell, height: cell))
            }
        }
        art.fill(checkers, with: .color(recipe.light.opacity((recipe.isFinish ? 0.24 : 0.14) * gain)))
    }

    private func lighting(in art: inout GraphicsContext, age: Double) {
        let gain = contrast == .increased ? 0.45 : 1.0
        if recipe.isFinish {
            // An opening sweep and bounded tapered track sparks, not a
            // permanent particle system over the moving race replay.
            let carry = max(0, 1 - age / 3)
            let progress = min(max(age / 1.55, 0), 1)
            let sweep = progress * progress * (3 - 2 * progress)
            let beamX = 1020 - sweep * 610
            let cone = Path { p in
                p.move(to: CGPoint(x: beamX, y: -14))
                p.addLine(to: CGPoint(x: beamX + 85, y: -14))
                p.addLine(to: CGPoint(x: beamX - 270, y: 560))
                p.addLine(to: CGPoint(x: beamX - 415, y: 560))
                p.closeSubpath()
            }
            art.fill(cone, with: .linearGradient(.init(colors: [
                recipe.light.opacity(sin(progress * .pi) * 0.42 * gain), .clear
            ]), startPoint: CGPoint(x: beamX, y: 0), endPoint: CGPoint(x: beamX - 290, y: 540)))
            for n in 0..<25 {
                let seed = Double((n * 53 + 17) % 101) / 101
                let span = Double((n * 29 + 21) % 97) / 97
                let x = 530 + seed * 430 - age * (45 + span * 150)
                let y = 25 + span * 470 + age * (18 + seed * 35)
                let dash = Path { p in
                    p.move(to: CGPoint(x: x, y: y))
                    p.addLine(to: CGPoint(x: x + 12 + seed * 45, y: y - 6))
                }
                art.stroke(dash, with: .color(recipe.light.opacity(carry * (0.12 + seed * 0.22) * gain)),
                           style: StrokeStyle(lineWidth: 2 + span * 4, lineCap: .round))
            }
        } else {
            // Soft, slow garage lamp that leaves all labels still.
            let center: CGPoint
            switch recipe {
            case .garage: center = CGPoint(x: 455 + 130 * sin(age * 0.14), y: 96)
            case .track, .selection: center = CGPoint(x: 625 + 155 * sin(age * 0.19), y: 112)
            case .driver: center = CGPoint(x: 830, y: 190 + 85 * sin(age * 0.15))
            case .nearby: center = CGPoint(x: 480, y: 248 + 60 * sin(age * 0.12))
            case .finish: center = .zero
            }
            art.fill(Path(CGRect(x: 0, y: 0, width: 960, height: 540)), with: .radialGradient(
                .init(colors: [recipe.light.opacity(0.13 * gain), .clear]), center: center,
                startRadius: 10, endRadius: 290))
        }
    }
}
#endif
