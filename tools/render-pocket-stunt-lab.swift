import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let navy = NSColor(srgbRed: 0.06, green: 0.14, blue: 0.18, alpha: 1)
let teal = NSColor(srgbRed: 0.13, green: 0.32, blue: 0.35, alpha: 1)
let mint = NSColor(srgbRed: 0.44, green: 0.90, blue: 0.80, alpha: 1)
let citrus = NSColor(srgbRed: 1, green: 0.83, blue: 0.44, alpha: 1)
func rgb(_ color: NSColor) -> CGColor { color.cgColor }
func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func fill(_ ctx: CGContext, _ color: NSColor, _ rect: CGRect) { ctx.setFillColor(rgb(color)); ctx.fill(rect) }
func backdrop(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [rgb(navy),rgb(teal)] as CFArray, locations: [0,1])!
    ctx.drawLinearGradient(g, start: point(0,0), end: point(w,h), options: [])
    ctx.setStrokeColor(rgb(mint.withAlphaComponent(0.12)))
    ctx.setLineWidth(h * 0.002)
    for t in stride(from: -h, to: w, by: h * 0.085) {
        ctx.move(to: point(t,0)); ctx.addLine(to: point(t+h,h)); ctx.strokePath()
    }
}
func symbol(_ ctx: CGContext, at x: CGFloat, _ y: CGFloat, size: CGFloat) {
    ctx.saveGState(); defer { ctx.restoreGState() }
    ctx.translateBy(x:x,y:y); ctx.scaleBy(x:size/600,y:size/600)
    let p = CGMutablePath()
    p.move(to:point(94,174)); p.addLine(to:point(204,174))
    p.addCurve(to:point(440,330),control1:point(332,174),control2:point(440,239))
    p.addCurve(to:point(322,456),control1:point(440,411),control2:point(395,456))
    p.addCurve(to:point(205,347),control1:point(247,456),control2:point(205,410))
    p.addCurve(to:point(392,223),control1:point(205,260),control2:point(274,223))
    p.addLine(to:point(504,223))
    ctx.setLineCap(.round)
    for (color,width) in [(navy,90.0),(mint,67.0),(navy.withAlphaComponent(0.35),4.0)] {
        ctx.setStrokeColor(rgb(color)); ctx.setLineWidth(width); ctx.addPath(p); ctx.strokePath()
    }
    ctx.saveGState(); ctx.translateBy(x:155,y:178); ctx.rotate(by:0.25)
    fill(ctx, navy, CGRect(x:-52,y:-35,width:104,height:70))
    fill(ctx, citrus, CGRect(x:-44,y:-27,width:88,height:54))
    fill(ctx, navy, CGRect(x:-12,y:-17,width:28,height:34))
    ctx.restoreGState()
    let star = CGMutablePath(); star.move(to:point(502,416))
    for (x,y) in [(514,385),(545,373),(514,361),(502,330),(490,361),(459,373),(490,385)] { star.addLine(to:point(CGFloat(x),CGFloat(y))) }
    star.closeSubpath(); ctx.setFillColor(rgb(citrus)); ctx.addPath(star); ctx.fillPath()
}
func drawLine(_ s:String, _ size:CGFloat, _ color:NSColor, _ x:CGFloat, _ y:CGFloat) {
    (s as NSString).draw(at:point(x,y),withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:.heavy),.foregroundColor:color])
}
let repo = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let assets = repo.appendingPathComponent("Hot Wheels v Human/Assets.xcassets")
let files = FileManager.default.enumerator(at:assets,includingPropertiesForKeys:[.isRegularFileKey])!.compactMap {$0 as? URL}.filter {$0.path.contains("/AppIcon.") && $0.pathExtension == "png"}
var changed=0
for url in files {
    let name=url.lastPathComponent
    let old=CGImageSourceCreateWithURL(url as CFURL,nil)!
    let props=CGImageSourceCopyPropertiesAtIndex(old,0,nil)! as NSDictionary
    let width=(props[kCGImagePropertyPixelWidth] as! NSNumber).intValue, height=(props[kCGImagePropertyPixelHeight] as! NSNumber).intValue
    let front=name.hasPrefix("icon-tv"), shelf=name.hasPrefix("topshelf")
    let ctx=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo:(front ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast).rawValue)!
    let w=CGFloat(width), h=CGFloat(height)
    if !front { backdrop(ctx,w,h) }
    if shelf {
        symbol(ctx,at:w*0.63,h*0.015,size:h*0.95)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:false)
        drawLine("POCKET",h*0.14,mint,w*0.09,h*0.53)
        drawLine("STUNT LAB",h*0.16,.white,w*0.09,h*0.34)
        drawLine("BUILD TRACKS. RACE CARS.",h*0.044,citrus,w*0.095,h*0.235)
        NSGraphicsContext.restoreGraphicsState()
    } else if front || name.hasPrefix("icon-ios") {
        let size=h*0.95
        symbol(ctx,at:(w-size)/2,h*0.02,size:size)
    }
    let dest=CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(dest,ctx.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dest))
    print("\(name) \(width)x\(height) \(front ? "alpha" : "opaque")")
    changed += 1
}
precondition(changed == 11)
