import SwiftUI

/// Edits belong to the selected tile until the player explicitly chooses
/// Apply to Whole Track. One undo restores the exact prior set of overrides.
struct RoadStylePanel: View {
    let model: TrackBuilderModel

    #if os(tvOS)
    private let size: CGFloat = 23, hit: CGFloat = 54, gap: CGFloat = 6
    #else
    private let size: CGFloat = 16, hit: CGFloat = 44, gap: CGFloat = 5
    #endif

    private var index: Int { min(model.styleIndex ?? 0, model.types.count-1) }
    private var style: RoadStyle { model.pieceStyle(index) }

    private func edit(_ update: (inout RoadStyle) -> Void) {
        var draft = style
        update(&draft)
        model.paintPiece(index,draft)
    }

    private var name: String {
        switch model.types[index] {
        case .straight: "Straight"
        case .startGate: "Start"
        case .finishGate: "Finish"
        case .curve90L: "Left turn"
        case .curve90R: "Right turn"
        case .curveLarge: "Sweeper"
        case .hillUp: "Hill up"
        case .hillDown: "Hill down"
        case .loop: "Right loop"
        case .loopLeft: "Left loop"
        case .bump: "Bump"
        case .rampJump: "Jump"
        case .portalIn: "Portal in"
        case .portalOut: "Portal out"
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:gap) {
            HStack(spacing:gap) {
                tile("previous",false,{ model.styleIndex = index > 0 ? index-1 : model.types.count-1 }) {
                    Image(systemName:"chevron.left").frame(width:hit)
                }.accessibilityLabel("Previous piece")
                VStack(spacing:1) {
                    Text("\(index+1) · \(name)").fontWeight(.heavy)
                    Text(model.isPainted(index) ? "Custom" : "Track style")
                        .font(.system(size:size * 0.8)).foregroundStyle(.cyan)
                }.frame(maxWidth:.infinity)
                tile("inspect",model.inspectPort,{ model.inspectPort.toggle() }) {
                    Image(systemName:"viewfinder").frame(width:hit)
                }.accessibilityLabel("Inspect joint")
                tile("next",false,{ model.styleIndex = (index+1) % model.types.count }) {
                    Image(systemName:"chevron.right").frame(width:hit)
                }.accessibilityLabel("Next piece")
            }
            colorRow("Road", style.road) { color in edit { $0.road = color! } }
            colorRow("Guards", style.guardrail) { color in edit { $0.guardrail = color! } }
            colorRow("Supports", style.support, kit: true) { color in edit { $0.support = color } }
            heading("Road lines")
            HStack(spacing:gap) {
                ForEach(RoadStyle.Lines.allCases,id:\.self) { item in
                    tile("lines-"+item.rawValue,style.lines == item,{ edit { $0.lines = item } }) {
                        Text(item.rawValue.capitalized).frame(maxWidth:.infinity)
                    }
                }
            }
            heading("Decals")
            HStack(spacing:gap) {
                ForEach(RoadStyle.Decal.allCases,id:\.self) { item in
                    tile("decal-"+item.rawValue,style.decal == item,{ edit { $0.decal = item } }) {
                        Group {
                            switch item {
                            case .auto: Text("Auto")
                            case .off: Text("Off")
                            case .arrows: Image(systemName:"chevron.up.2")
                            case .checks: Image(systemName:"flag.checkered")
                            case .bolt: Image(systemName:"bolt.fill")
                            }
                        }.frame(maxWidth:.infinity)
                    }.accessibilityLabel(item.rawValue.capitalized)
                }
            }
            tile("apply",true,{ model.paintTrack(style) }) {
                Label("Apply to Whole Track",systemImage:"paintroller.fill").frame(maxWidth:.infinity)
            }.padding(.top,gap)
            HStack(spacing:gap) {
                tile("reset",false,{ model.paintPiece(index,nil) }) {
                    Text("Use Track Style").frame(maxWidth:.infinity)
                }.disabled(!model.isPainted(index))
                tile("undo",false,{ model.undoPaint() }) {
                    Label("Undo",systemImage:"arrow.uturn.backward").frame(maxWidth:.infinity)
                }.disabled(!model.canUndoPaint)
            }
        }
        .font(.system(size:size, weight:.bold,design:.rounded))
        .padding(.vertical,8)
    }

    private func heading(_ title: String) -> some View {
        Text(title).foregroundStyle(.white.opacity(0.78)).padding(.top, gap)
    }

    private func colorRow(_ label: String, _ value: RoadStyle.Paint?, kit: Bool = false,
                          choose: @escaping (RoadStyle.Paint?) -> Void) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                heading(label)
                Spacer()
                Text(value?.rawValue.capitalized ?? "Original").foregroundStyle(.white.opacity(0.62))
            }
            HStack(spacing:0) {
                if kit {
                    tile(label+"-original",value == nil,{ choose(nil) }) {
                        Image(systemName:"arrow.counterclockwise").frame(maxWidth:.infinity)
                    }.accessibilityLabel("Original supports")
                }
                ForEach(RoadStyle.Paint.allCases,id:\.self) { p in
                    tile(label+"-"+p.rawValue,false,{ choose(p) }) {
                        Circle().fill(Color(uiColor:p.tint)).frame(height:hit*0.62)
                            .overlay {
                                if p == value {
                                    Image(systemName:"checkmark").foregroundStyle(Color(uiColor:p.contrast.tint))
                                }
                            }
                            .frame(maxWidth:.infinity)
                    }
                    .accessibilityLabel(label+" "+p.rawValue)
                    .accessibilityAddTraits(value == p ? .isSelected : [])
                }
            }
        }
    }

    private func tile<Content: View>(_ id: String, _ selected: Bool, _ action: @escaping ()->Void,
                                     @ViewBuilder label: () -> Content) -> some View {
        Button(action:action) {
            label().frame(minHeight:hit).contentShape(Rectangle())
        }
        .accessibilityIdentifier("style-"+id)
        #if os(tvOS)
        .buttonStyle(TVWorkshopButtonStyle(selected:selected,cornerRadius:10,compact:true))
        #else
        .buttonStyle(.plain)
        .foregroundStyle(selected ? Color.black : Color.white)
        .background(selected ? Color.yellow : Color.white.opacity(0.08), in:RoundedRectangle(cornerRadius:10))
        #endif
    }
}
