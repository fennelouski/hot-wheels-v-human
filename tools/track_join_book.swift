// Present the output of render_track_joins.swift as a searchable, printable
// book. No synthetic geometry or app screenshots are drawn by this program.
import AppKit
import PDFKit

struct Row: Codable {
    let first, second, file: String
    let rise, yaw: Int
    let note: String
}

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let matrix = try JSONDecoder().decode([Row].self, from: Data(contentsOf: dir.appendingPathComponent("matrix.json")))
let valid = matrix.filter { !$0.file.isEmpty }
let keys = matrix.filter { $0.first == matrix[0].first }.map(\.second)
var box = CGRect(x:0,y:0,width:1240,height:1550)
let url = dir.appendingPathComponent("Track-connections.pdf")
let ctx = CGContext(url as CFURL, mediaBox:&box, nil)!
let ink = NSColor(srgbRed:0.07, green:0.14, blue:0.24, alpha:1)
let muted = NSColor(srgbRed:0.28, green:0.36, blue:0.46, alpha:1)
let blue = NSColor(srgbRed:0.05, green:0.33, blue:0.75, alpha:1)
let orange = NSColor(srgbRed:0.75, green:0.23, blue:0.01, alpha:1)
let ice = NSColor(srgbRed:0.93, green:0.95, blue:0.97, alpha:1)
var page = 0
func label(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ weight:NSFont.Weight = .regular,_ color:NSColor = ink) {
    let font = NSFont.systemFont(ofSize:size, weight:weight)
    (s as NSString).draw(at:NSPoint(x:x,y:y), withAttributes:[.font:font,.foregroundColor:color])
}
func image(_ name:String,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat) {
    NSImage(contentsOf:dir.appendingPathComponent(name+".png"))!.draw(
        in:NSRect(x:x,y:y,width:w,height:w*0.625),from:.zero,operation:.sourceOver,
        fraction:1,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.high.rawValue])
}
func sheet(_ title:String, _ subtitle:String,_ body:() -> Void) {
    page += 1
    ctx.beginPDFPage(nil)
    ctx.saveGState()
    ctx.translateBy(x:0,y:box.height)
    ctx.scaleBy(x:1,y:-1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:true)
    NSColor.white.setFill(); box.fill()
    label("TRACK LAB     /     CONNECTION GUIDE",52,41,18,.heavy,blue)
    label(String(format:"%02d",page),1140,36,22,.bold)
    label(title,50,75,48,.heavy)
    label(subtitle,52,142,23,.medium,muted)
    body()
    label("HOT WHEELS V HUMAN     /     Native SceneKit inspection renders • production meshes, diagnostic colors",52,1488,18,.medium,muted)
    NSGraphicsContext.restoreGraphicsState()
    ctx.restoreGState()
    ctx.endPDFPage()
}

sheet("Left loop or right loop?","A 20 cm shift from the driver’s seat. Both exits stay parallel to the incoming straight.") {
    label("LEFT LOOP     /     +20 cm",54,218,27,.bold,muted)
    label("RIGHT LOOP     /     −20 cm",634,218,27,.bold,blue)
    for (i,key) in ["iso","side","top"].enumerated() {
        let y = CGFloat(i)*366+268
        image("left-"+key,52,y,556)
        image("right-"+key,632,y,556)
    }
    label("The deck is 40 cm wide all the way around. Each loop rises 1.08 m and advances 1.6 m.",52,1380,23,.semibold)
    label("At the base, the two 40 cm beds sit 58 cm apart center to center, leaving 18 cm between their edges.",52,1418,21,.regular,muted)
}

sheet("Which pieces connect?","Read a row into a column. Numbers point to pages. Each hill shape is resolved from its neighbors.") {
    let cell:CGFloat = 47
    let left:CGFloat = 221
    for (i,key) in keys.enumerated() {
        let d = CGFloat(i)*cell
        label(key,44,273+d,18,.semibold,orange)
        label(String(format:"%02d",i+1),left+11+d,221,19,.bold,blue)
        label(String(format:"%02d",i+1),180,273+d,18,.semibold,muted)
    }
    var index = 0
    for (i,entry) in matrix.enumerated() {
        let x = left + CGFloat(i%keys.count)*cell
        let y = 260 + CGFloat(i/keys.count)*cell
        let enabled = !entry.file.isEmpty
        (enabled ? ice : .white).setFill()
        NSRect(x:x,y:y,width:cell-3,height:cell-3).fill()
        let code = entry.note.contains("Hill") ? "H" : entry.note.contains("portal") ? "P" : "G"
        label(enabled ? String(format:"%02d",index/12+4) : code,x+12,y+12,19,.semibold,enabled ? blue : muted)
        if enabled { index += 1 }
    }
    label("\(valid.count) joins   /   \(matrix.count-valid.count) unavailable combinations   /   \(keys.count) forms from 14 pieces",52,1246,28,.bold)
    label("H   The hill would change shape. Extend a matching run to create its entry, middle and exit.",52,1306,22)
    label("P   Portal in must be immediately followed by portal out. The editor places them together.",52,1354,22)
    label("G   A start can only open the course. A finish can only close it.",52,1402,22)
}

sheet("Reading a connection","Each tile shows one exit meeting the next entry, not a guarantee about the rest of a course.") {
    image("join-"+String(matrix.firstIndex{$0.first=="Portal in" && $0.second=="Portal out"}!+1),52,212,556)
    image("offset",632,212,556)
    label("Inline portal pair",52,572,26,.bold)
    label("Moved exit • same heading and height",632,572,26,.bold)
    let tips = [
        ("Orientation", "Rotate both pieces together by 0°, 90°, 180° or 270°. Add the tile’s turn to that heading.", "Positive angles turn left; negative angles turn right. Small corners and loops come in both hands."),
        ("Elevation", "Add the tile’s rise to the starting level. A level is 20 cm; negative levels run underground.", "Long hills use shaped shoulders and pitched centers. An uphill followed by downhill makes a crest."),
        ("Crossings", "Decks cannot share a footprint on one level. For a bridge, leave room for the car and supports.", "Skyweaver uses six levels (1.2 m) of separation. A loop needs room above it for the full ring."),
        ("Jumps and warps", "A jump connects at bed height. Give the car a straight runout to land before a corner.", "Only portal exits can move independently. A separated pair skips the gap instead of launching."),
        ("Scope", "The following pages show every current ordered port pair, with equal rotations and heights grouped.", "Ghost pieces use the same ports. Old saves retain the original compact loop, not a new builder choice.")
    ]
    for (i,row) in tips.enumerated() {
        let y = CGFloat(i)*159+660
        label(row.0,52,y,28,.bold,blue)
        label(row.1,52,y+49,22)
        label(row.2,52,y+84,22,.regular,muted)
    }
}

for i in stride(from:0,to:valid.count,by:12) {
    let end = min(i+12,valid.count)
    autoreleasepool {
        sheet("Connections  \(i+1)–\(end)","First piece → next piece. Turn and rise are for the pair together. All decks use the same finish.") {
            for j in i..<end {
                let item = valid[j]
                let x = 52+CGFloat((j-i)%3)*384, y = 207+CGFloat((j-i)/3)*315
                image(item.file,x,y,365)
                label("\(item.first) → \(item.second)",x,y+234,21,.bold)
                let turn = item.yaw > 0 ? "+\(item.yaw)" : "\(item.yaw)"
                let rise = item.rise > 0 ? "+\(item.rise)" : "\(item.rise)"
                label(String(format:"%03d    /    ",j+1)+"turn \(turn)°     rise \(rise) levels",x,y+265,18,.medium,muted)
            }
        }
    }
}
if FileManager.default.fileExists(atPath: URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("base/hillUp-0-iso.png").path) {
    for direction in ["hillUp", "hillDown"] {
        sheet(direction == "hillUp" ? "Climbing the hill" : "Descending the hill", "Identical camera at each joint. The new shoulders are tangent to both the flat and the slope.") {
            label("BEFORE",207,214,24,.bold,muted)
            label("AFTER",716,214,24,.bold,blue)
            for (n,title) in ["Flat to entry", "Onto slope", "Off slope", "Back to flat"].enumerated() {
                let y = CGFloat(n)*300+258
                label(title,47,y+118,20,.semibold)
                let name = direction+"-"+String(n)+"-iso"
                image("base/"+name,205,y,462)
                image(name,714,y,462)
            }
        }
    }
}
ctx.closePDF()
let doc = PDFDocument(url:url)!
precondition(doc.pageCount == page)
for i in [0,1,2,3,7,17,page-2,page-1] where i < page {
    let shot = doc.page(at:i)!.thumbnail(of: CGSize(width:1488,height:1860),for:.mediaBox)
    let rep = NSBitmapImageRep(data:shot.tiffRepresentation!)!
    let file = i == 0 ? "Loop-directions" : "proof-\(i+1)"
    try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(file+".png"))
}
