// swiftc -O "Hot Wheels v Human/Core/TrackKit/Midway.swift" tools/render_midway.swift -o /tmp/render-midway
// /tmp/render-midway "Hot Wheels v Human/Resources/Thumbs"
//
// Render from the game meshes, not stock glyphs. Orthographic projection,
// per-triangle directional light and a depth buffer handle the moving parts
// nested inside each ride without requiring a running simulator.
import Foundation
import CoreGraphics
import ImageIO
import simd

@main
enum RenderMidway {
    typealias V = Midway.V
    static let size = 512

    static func flatten(_ part: Midway.Part, parent: V = .zero) -> [Midway.Face] {
        let p = parent + part.pivot
        return part.faces.map { Midway.Face(a: $0.a+p, b: $0.b+p, c: $0.c+p, color: $0.color) }
            + part.children.flatMap { flatten($0, parent: p) }
    }

    static func main() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        for piece in Midway.allCases {
            let faces = flatten(piece.geometry)
            let camera = simd_normalize(V(0.41, piece == .deck ? 1.2 : 0.43, 1))
            let right = simd_normalize(simd_cross(V(0,1,0), camera))
            let down = simd_cross(right, camera)
            func project(_ v: V) -> V { V(dot(v,right), dot(v,down), dot(v,camera)) }
            let vertices = faces.flatMap { [project($0.a), project($0.b), project($0.c)] }
            let lo = vertices.reduce(V(repeating: Float.infinity), simd_min)
            let hi = vertices.reduce(V(repeating: -Float.infinity), simd_max)
            let scale = Float(size) * 0.91 / max(hi.x-lo.x, hi.y-lo.y)
            func screen(_ v: V) -> V {
                (project(v) - (lo+hi)*0.5) * scale + V(Float(size)/2,Float(size)/2,0)
            }
            var pixels = [UInt8](repeating: 0, count: size*size*4)
            var depth = [Float](repeating: -Float.infinity, count: size*size)
            let key = simd_normalize(V(-0.4,0.8,0.5))
            for f in faces {
                let a = screen(f.a), b = screen(f.b), c = screen(f.c)
                let n = simd_normalize(cross(f.b-f.a, f.c-f.a))
                let area = cross(b-a, c-a).z
                guard area < -0.0001 else { continue }
                let shade = f.color == .lamp ? 1 : 0.64 + 0.46 * max(0, dot(key,n))
                let rgb = [16, 8, 0].map { UInt8(clamping: Int(Float((f.color.rgb >> $0) & 255) * shade)) }
                for y in Int(min(a.y,b.y,c.y))...Int(max(a.y,b.y,c.y)) {
                    for x in Int(min(a.x,b.x,c.x))...Int(max(a.x,b.x,c.x)) {
                        let v = V(Float(x)+0.5,Float(y)+0.5,0) - a
                        let u = cross(v,c-a).z / area, w = cross(b-a,v).z / area
                        guard u >= 0, w >= 0, u+w <= 1 else { continue }
                        let z = a.z + u*(b.z-a.z) + w*(c.z-a.z)
                        let i = y*size + x
                        guard z > depth[i] else { continue }
                        depth[i] = z
                        for k in 0..<3 { pixels[4*i+k] = rgb[k] }
                        pixels[4*i+3] = 255
                    }
                }
            }
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let info = CGImageAlphaInfo.premultipliedLast.rawValue
            let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                                bytesPerRow: size*4, space: cs, bitmapInfo: .init(rawValue: info),
                                provider: CGDataProvider(data: Data(pixels) as CFData)!,
                                decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
            let ctx = CGContext(data: nil, width: 192, height: 192, bitsPerComponent: 8,
                                bytesPerRow: 0, space: cs, bitmapInfo: info)!
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: 192, height: 192))
            let dest = output.appendingPathComponent("thumb-\(piece.rawValue).png")
            let writer = CGImageDestinationCreateWithURL(dest as CFURL, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(writer, ctx.makeImage()!, nil)
            precondition(CGImageDestinationFinalize(writer))
        }
    }
}
