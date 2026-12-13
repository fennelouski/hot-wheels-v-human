import CoreGraphics
import Foundation

/// Only the editor opts into a grid. This is a rendering choice, never a
/// saved-world property: "Race it!" must use the real surface immediately.
nonisolated enum GroundPresentation: Sendable {
    case building, playing

    // A check spans one deck width. The artwork tile repeats only every
    // ten straights and is painted across all four borders to avoid seams.
    static let check: Float = 0.4
    var tileMetres: Float { self == .building ? Self.check * 2 : 8 }

    func uv(x: Float, z: Float) -> SIMD2<Float> {
        SIMD2(x, z) / tileMetres
    }

    /// Sculpted terrain already has hand-painted water, banks and relief.
    /// Tint rather than replace that art, in the SAME world frame as the
    /// ordinary mat. Called before the relief texture's edge fade.
    func overlay(on context: CGContext, bounds: CGRect) {
        guard self == .building else { return }
        let step = CGFloat(Self.check)
        let x0 = Int(floor(bounds.minX / step)), x1 = Int(ceil(bounds.maxX / step))
        let z0 = Int(floor(bounds.minY / step)), z1 = Int(ceil(bounds.maxY / step))
        context.saveGState()
        context.setShouldAntialias(false)
        for parity in 0...1 {
            context.setFillColor(CGColor(gray: parity == 0 ? 0 : 1, alpha: parity == 0 ? 0.105 : 0.085))
            for z in z0..<z1 {
                let first = x0 + ((x0 + z + parity) & 1)
                for x in stride(from: first, to: x1, by: 2) {
                    context.fill(CGRect(x: CGFloat(x) * step, y: CGFloat(z) * step, width: step, height: step))
                }
            }
        }
        context.restoreGState()
    }
}

/// Seamless, seeded surface paint for ordinary, unsculpted worlds. Designed
/// for the chase camera: broad organic patches at a distance, a second scale
/// of little leaves, grains or sugar sprinkles when the camera gets close.
nonisolated struct GroundPaint: Sendable {
    let theme: String
    let light: CGColor
    let dark: CGColor

    private struct Brush {
        var seed: UInt64
        mutating func unit() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(seed >> 40) / 16_777_216
        }
    }

    func image() -> CGImage? {
        let size = 512
        guard let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let side = CGFloat(size)
        var brush = Brush(seed: theme.utf8.reduce(19) { ($0 &* 131) &+ UInt64($1) })
        let field = CGRect(x: 0, y: 0, width: side, height: side)
        c.setFillColor(dark)
        c.fill(field)
        c.setFillColor(light)
        c.setAlpha(0.56)
        c.fill(field)

        // Stamp a crossing mark again on the opposite side, including
        // corner crossings. No edge fade, and no visible rectangular tiles.
        func stamp(_ path: CGPath, x: CGFloat, y: CGFloat, radius: CGFloat) {
            let xShift = x < radius ? side : x > side - radius ? -side : 0
            let yShift = y < radius ? side : y > side - radius ? -side : 0
            for j in 0...(yShift == 0 ? 0 : 1) {
                for i in 0...(xShift == 0 ? 0 : 1) {
                    c.saveGState()
                    c.translateBy(x: x + CGFloat(i) * xShift, y: y + CGFloat(j) * yShift)
                    c.addPath(path)
                    c.fillPath()
                    c.restoreGState()
                }
            }
        }

        for k in 0..<210 {
            let r = k < 36 ? 48 + brush.unit() * 65 : 6 + brush.unit() * 22
            let phase = brush.unit() * 6.28
            let path = CGMutablePath()
            for i in 0..<32 {
                let a = CGFloat(i) * .pi / 16
                let q = r * (0.78 + 0.13 * sin(3 * a + phase) + 0.09 * cos(5 * a - phase))
                let point = CGPoint(x: q * cos(a), y: q * sin(a) * 0.65)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            c.setAlpha(k < 36 ? 0.58 : 0.34)
            c.setFillColor(k.isMultiple(of: 2) ? light : dark)
            stamp(path, x: brush.unit() * side, y: brush.unit() * side, radius: r + 1)
        }

        let shade = CGColor(gray: 0.04, alpha: 1)
        let sun = CGColor(gray: 1, alpha: 1)
        for i in 0..<2050 {
            let mark = CGMutablePath()
            let x = brush.unit() * side, y = brush.unit() * side
            let r = 0.72 + brush.unit() * 1.3
            let bright = i.isMultiple(of: 2)
            c.setAlpha(i < 190 ? 0.13 : 0.075)
            c.setFillColor(bright ? sun : shade)
            if i < 190 {
                switch theme {
                case "candy", "snacks":
                    let a = brush.unit() * .pi
                    let turn = CGAffineTransform(rotationAngle: a)
                    mark.addRoundedRect(in: CGRect(x: -r * 2.4, y: -r * 0.7, width: r * 4.8, height: r * 1.4),
                                        cornerWidth: r * 0.7, cornerHeight: r * 0.7, transform: turn)
                case "winter", "sunset", "canyon", "pirate":
                    mark.addEllipse(in: CGRect(x: -4*r, y: -r/2, width: 8*r, height: r))
                    mark.addEllipse(in: CGRect(x: 0, y: 1.15*r, width: 2.5*r, height: 0.7*r))
                case "city", "construction":
                    mark.move(to: CGPoint(x: -1.4*r, y: -r))
                    mark.addLine(to: CGPoint(x: r, y: -1.4*r))
                    mark.addLine(to: CGPoint(x: 2*r, y: 0))
                    mark.addLine(to: CGPoint(x: -0.6*r, y: r))
                default:
                    // A tapered, two-leaf tuft, not a repeated grass sprite.
                    mark.move(to: .zero)
                    mark.addQuadCurve(to: CGPoint(x: -2*r, y: 3*r), control: CGPoint(x: -1.8*r, y: r))
                    mark.addQuadCurve(to: CGPoint(x: 0, y: r), control: CGPoint(x: -0.4*r, y: 2.5*r))
                    mark.addQuadCurve(to: CGPoint(x: 2.4*r, y: 3.5*r), control: CGPoint(x: 0.5*r, y: 3*r))
                    mark.closeSubpath()
                }
            } else {
                mark.addEllipse(in: CGRect(x: -r/2, y: 0, width: r, height: r * 0.75))
            }
            stamp(mark, x: x, y: y, radius: 4*r + 1)
        }
        return c.makeImage()
    }
}
