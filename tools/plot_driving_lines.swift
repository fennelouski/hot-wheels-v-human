// swift tools/plot_driving_lines.swift /path/to/Driving-lines.json /output
// The input is the actual 120Hz rail trace from DrivingLineTests, not
// synthetic curves or an animation of the game.
import AppKit
import PDFKit

struct Trace: Codable {
    let type: String
    let speed: Float
    let seed: UInt64
    let points: [[Float]]
}

let raw = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let entries = try JSONDecoder().decode([Trace].self, from: raw)
let dir = URL(fileURLWithPath:CommandLine.arguments[2])
let url = dir.appendingPathComponent("Skyweaver-driving-lines.pdf")
var box = CGRect(x:0,y:0,width:1180,height:1480)
let ctx = CGContext(url as CFURL, mediaBox:&box,nil)!
func color(_ hex:Int) -> NSColor {
    NSColor(srgbRed:CGFloat(hex >> 16)/255,green:CGFloat((hex >> 8) & 255)/255,blue:CGFloat(hex & 255)/255,alpha:1)
}
let ink = color(0x112940), grey = color(0x52677a), ice = color(0xeaf1f6)
let tones = [color(0x007771),color(0x3958CC),color(0xb33d10)]
let speeds:[Float] = [1,1.8,2.8]
let names = ["startGate":"Start","finishGate":"Finish","straight":"Straight",
             "curve90L":"Left 90°","curve90R":"Right 90°","curveLarge":"Sweeper",
             "hillUp":"Climb","hillDown":"Drop","bump":"Bump","loop":"Right loop",
             "loopLeft":"Left loop","rampJump":"Jump","portalIn":"Portal in","portalOut":"Portal out"]
func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ weight:NSFont.Weight = .medium,
           _ color:NSColor = ink) {
    (text as NSString).draw(at:NSPoint(x:x,y:y),withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color])
}
func page(_ tag:String,_ title:String,_ caption:String,_ draw:()->Void) {
    ctx.beginPDFPage(nil);ctx.saveGState();ctx.translateBy(x:0,y:box.height);ctx.scaleBy(x:1,y:-1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx, flipped:true)
    NSColor.white.setFill();box.fill()
    label("SKYWEAVER    /    DRIVING LINES",52,44,19,.heavy,tones[1])
    label(tag,1070,44,20,.bold)
    label(title,49,86,53,.heavy)
    label(caption,52,163,25,.regular,grey)
    draw()
    label("TRACK LAB     /     120 Hz production rail simulation     •     Left lane     •     Steering + slip, in millimeters",52,1408,20,.medium,grey)
    NSGraphicsContext.restoreGraphicsState();ctx.restoreGState();ctx.endPDFPage()
}
func chart(_ type:String,_ rect:CGRect,_ all:Bool) {
    let mid = rect.midY
    ice.setFill(); NSBezierPath(roundedRect:rect,xRadius:14,yRadius:14).fill()
    let base = NSBezierPath()
    base.move(to:NSPoint(x:rect.minX+10,y:mid));base.line(to:NSPoint(x:rect.maxX-10,y:mid))
    base.lineWidth = 1.8;color(0xa0b3c8).setStroke();base.stroke()
    for trace in entries where trace.type == type && (all ? trace.speed != 1.8 : trace.seed == 0) {
        let path = NSBezierPath()
        for (j,p) in trace.points.enumerated() {
            let pos = NSPoint(x:rect.minX+10+CGFloat(p[0])*(rect.width-20),y:mid-CGFloat(p[1])*rect.height/34)
            if j == 0 { path.move(to:pos) } else { path.line(to:pos) }
        }
        if trace.seed != 0 { path.setLineDash([8,6],count:2,phase:0) }
        path.lineWidth = all ? 3.5 : 5;path.lineCapStyle = .round
        tones[speeds.firstIndex(of:trace.speed)!].setStroke();path.stroke()
    }
}
func legend(_ two:Bool) {
    for (i,speed) in speeds.enumerated() where !two || i != 1 {
        let x:CGFloat = two ? (i == 0 ? 52:316) : 52 + CGFloat(i)*335
        label(String(format:"━━  %.1f m/s",speed),x,228,25,.bold,tones[i])
    }
    if two { label("solid: seed 0     dashed: alternate seed",623,230,23,.medium,grey) }
}
page("01","One driver, three entry speeds","Read left to right along the piece. Height shows lateral movement, not elevation.") {
    legend(false)
    for (i,info) in [("curve90L","Left turn","Slow cars cut in sooner. Faster cars take a shallower line."),
                     ("loopLeft","Left loop","The offset follows the deck, even when the car is upside down."),
                     ("rampJump","Jump","The car lines up before lift-off, then holds its lane in the air.")].enumerated() {
        let y:CGFloat = 302 + CGFloat(i)*357
        label(info.1,52,y,33,.bold)
        label(info.2,52,y+47,24,.regular,grey)
        chart(info.0,CGRect(x:145,y:y+98,width:980,height:201),false)
        label("+15 mm",50,y+100,20,.semibold,grey)
        label("0",105,y+183,20,.semibold,grey)
        label("−15 mm",50,y+268,20,.semibold,grey)
    }
}
page("02","Different runs at the same speed","Each plot shows two viable runs per speed. Vertical range: ±17 mm. Horizontal: entry to exit.") {
    legend(true)
    var order: [String] = []
    for entry in entries where !order.contains(entry.type) { order.append(entry.type) }
    for (i,type) in order.enumerated() {
        let x:CGFloat = 52 + CGFloat(i%2)*547
        let y:CGFloat = 288 + CGFloat(i/2)*157
        label(names[type]!,x,y,24,.bold)
        chart(type,CGRect(x:x,y:y+37,width:525,height:107),true)
    }
}
ctx.closePDF()
let doc = PDFDocument(url:url)!
for i in 0..<doc.pageCount {
    let shot = doc.page(at:i)!.thumbnail(of: CGSize(width:1416,height:1776),for:.mediaBox)
    let rep = NSBitmapImageRep(data:shot.tiffRepresentation!)!
    try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("Skyweaver-lines-\(i+1).png"))
}
