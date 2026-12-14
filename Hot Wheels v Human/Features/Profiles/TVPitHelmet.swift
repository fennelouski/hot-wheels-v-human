#if os(tvOS)
import SwiftUI

/// A lightweight helmet badge, not a RealityView per profile. Match the
/// driver's own palette, leave the visor down on drivers not yet created.
struct PitHelmet: View {
    let driver: DriverProfile?
    let accent: Color

    var body: some View {
        Canvas { ctx, size in
            let scale = min(size.width, size.height) / 160
            ctx.translateBy(x: (size.width - 160 * scale) / 2, y: (size.height - 160 * scale) / 2)
            ctx.scaleBy(x: scale, y: scale)
            let ink = Color(hex: "#08142E")
            let shell = driver.map { Color(hex: $0.helmetColorHex) } ?? accent
            let suit = driver.map { Color(hex: $0.suitColorHex) } ?? accent
            func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h))
            }
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
                Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
            }
            func fill(_ path: Path, _ color: Color, outlined: Bool = false) {
                ctx.fill(path, with: .color(color))
                if outlined { ctx.stroke(path, with: .color(ink), lineWidth: 5) }
            }
            func poly(_ points: [CGPoint], _ color: Color) {
                var path = Path()
                path.addLines(points)
                path.closeSubpath()
                fill(path, color)
            }
            // Shoulder yoke, two embroidered suit cuffs, shadow under chin.
            fill(box(22, 103, 116, 45, 22), suit, outlined: true)
            fill(box(28, 124, 104, 21, 11), ink.opacity(0.25))
            fill(box(38, 123, 10, 22, 3), .white.opacity(0.85))
            fill(box(112, 123, 10, 22, 3), .white.opacity(0.85))
            fill(box(53, 119, 54, 29, 13), ink)
            fill(box(72, 129, 16, 17, 4), accent)
            // Shell with twin racing stripes, ear caps, and a shaded edge.
            fill(box(15, 12, 130, 120, 54), shell, outlined: true)
            fill(oval(38, 21, 80, 42), .white.opacity(0.22))
            poly([.init(x: 61, y: 15), .init(x: 76, y: 15), .init(x: 71, y: 58),
                  .init(x: 53, y: 58)], .white.opacity(0.92))
            poly([.init(x: 83, y: 15), .init(x: 97, y: 15), .init(x: 104, y: 58),
                  .init(x: 87, y: 58)], .white.opacity(0.92))
            fill(box(8, 62, 18, 41, 7), accent, outlined: true)
            fill(box(134, 62, 18, 41, 7), accent, outlined: true)
            fill(box(17, 70, 126, 62, 30), ink.opacity(0.19))
            fill(box(19, 48, 122, 67, 28), ink)
            if let driver {
                fill(box(27, 55, 106, 53, 23), Color(hex: driver.skinToneHex))
                fill(box(31, 55, 98, 17, 9), ink.opacity(0.12))
                for x: CGFloat in [57, 103] {
                    fill(oval(x - 10, 67, 20, 24), .white)
                    fill(oval(x - 7, 69, 17, 21), ink)
                    if let eye = driver.eyeColorHex {
                        fill(oval(x - 5, 75, 12, 13), Color(hex: eye))
                    }
                    fill(oval(x - 2, 74, 9, 12), ink)
                    fill(oval(x + 1, 72, 5, 5), .white)
                }
                var smile = Path()
                smile.move(to: CGPoint(x: 70, y: 92))
                smile.addQuadCurve(to: CGPoint(x: 90, y: 92), control: CGPoint(x: 80, y: 105))
                ctx.stroke(smile, with: .color(ink), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            } else {
                fill(box(28, 55, 104, 50, 21), Color(hex: "#284474"))
                poly([.init(x: 66, y: 55), .init(x: 88, y: 55),
                      .init(x: 54, y: 105), .init(x: 42, y: 98)], .cyan.opacity(0.5))
            }
            fill(box(58, 118, 44, 7, 3), ink)
        }
        .accessibilityHidden(true)
    }
}
#endif
