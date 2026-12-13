//
//  TrackCanvasView.swift
//  Hot Wheels v Human
//
//  Top-down schematic of the solved track: piece footprints, the lane
//  centerline, start/finish flags. Auto-fits the whole layout — no pan
//  or zoom for little hands to get lost in.
//

import SwiftUI
import simd

struct TrackCanvasView: View {
    let layout: TrackLayout
    /// Thumbnail mode (preset/saved-track chips): no badges, thin centerline.
    var isThumbnail = false

    var body: some View {
        Canvas { context, size in
            let rects = layout.pieces.map(\.worldFootprint)
            guard !rects.isEmpty else { return }

            // World bounds → fit transform (world z = screen up; thumbnails
            // lie sideways so a mostly-straight track fills the wide chip).
            let minX = rects.map(\.minX).min()! - 0.2
            let maxX = rects.map(\.maxX).max()! + 0.2
            let minZ = rects.map(\.minZ).min()! - 0.2
            let maxZ = rects.map(\.maxZ).max()! + 0.2
            let spanX = CGFloat(maxX - minX), spanZ = CGFloat(maxZ - minZ)
            let scale = isThumbnail
                ? min(size.width / spanZ, size.height / spanX)
                : min(size.width / spanX, size.height / spanZ)
            func point(_ x: Float, _ z: Float) -> CGPoint {
                if isThumbnail {
                    // z runs left→right, x runs down (90° turn of the map).
                    return CGPoint(x: CGFloat(z - minZ) * scale
                                       + (size.width - spanZ * scale) / 2,
                                   y: CGFloat(x - minX) * scale
                                       + (size.height - spanX * scale) / 2)
                }
                return CGPoint(x: size.width - (CGFloat(x - minX) * scale
                                   + (size.width - spanX * scale) / 2),
                               y: size.height - (CGFloat(z - minZ) * scale
                                   + (size.height - spanZ * scale) / 2))
            }

            // Follow the actual racing line instead of filling rectangular
            // footprints. A portal is two rings, never a road across the gap.
            // Paint lower decks first, with a dark cutout under each bridge.
            let center = layout.lanes.center
            let starts = layout.lanes.pieceStartIndices
            let width = min(isThumbnail ? 9 : 22, max(2, 0.39 * scale))
            guard starts.count == layout.pieces.count else { return }
            let order = layout.pieces.indices.sorted {
                let a = layout.pieces[$0].entryLevel, b = layout.pieces[$1].entryLevel
                return a == b ? $0 < $1 : a < b
            }
            for i in order {
                let piece = layout.pieces[i]
                let type = piece.definition.type
                let from = type == .portalOut ? starts[i] : max(0, starts[i] - 1)
                let to = i+1 < starts.count ? starts[i+1]-1 : center.count-1
                guard from < to else { continue }
                var road = Path()
                road.move(to: point(center[from].x, center[from].z))
                for p in center[(from+1)...to] { road.addLine(to: point(p.x, p.z)) }
                if piece.entryLevel > 0 {
                    context.stroke(road, with: .color(.black.opacity(0.85)),
                                   style: StrokeStyle(lineWidth: width + 3, lineJoin: .round))
                }
                let paint = color(type)
                context.stroke(road, with: .color(paint), style: StrokeStyle(
                    lineWidth: width, lineJoin: .round, dash: piece.isGhost ? [3, 3] : []))
                let v = center[(from + to) / 2]
                let mid = point(v.x, v.z)
                if type == .portalIn || type == .portalOut {
                    let p = center[type == .portalIn ? to : from]
                    let at = point(p.x, p.z)
                    let r = width * 0.72
                    let ring = Path(ellipseIn: CGRect(x: at.x-r, y: at.y-r, width: r*2, height: r*2))
                    context.fill(ring, with: .color(.indigo))
                    context.stroke(ring, with: .color(.cyan), lineWidth: 1.5)
                }
                if !isThumbnail, scale >= 22, let badge = type.symbolName, type != .straight {
                    context.draw(Text("\(Image(systemName: badge))")
                        .font(.system(size: min(18, scale * 0.46), weight: .bold))
                        .foregroundStyle(type == .finishGate ? .black : .white), at: mid)
                } else if type == .straight && !piece.isGhost && width >= 3.5 {
                    let direction = rotated([0, 0, 1], by: piece.entryYaw)
                    let ahead = point(v.x + direction.x, v.z + direction.z)
                    var arrow = context
                    arrow.translateBy(x: mid.x, y: mid.y)
                    arrow.rotate(by: .radians(atan2(ahead.y-mid.y, ahead.x-mid.x)))
                    let r = width * 0.30
                    var chevron = Path()
                    chevron.move(to: CGPoint(x: -r, y: -r))
                    chevron.addLine(to: CGPoint(x: r * 0.5, y: 0))
                    chevron.addLine(to: CGPoint(x: -r, y: r))
                    arrow.stroke(chevron, with: .color(.white), lineWidth: max(1, width * 0.14))
                }
            }
        }
        .padding(isThumbnail ? 2 : 8)
    }

    private func color(_ type: PieceType) -> Color {
        switch type {
        case .startGate: .green.opacity(0.75)
        case .finishGate: .white.opacity(0.75)
        case .loop, .loopLeft: .red.opacity(0.7)
        case .bump, .rampJump: .purple.opacity(0.65)
        case .hillUp, .hillDown: .yellow
        case .portalIn, .portalOut: .indigo
        default: .orange
        }
    }

}

/// SF Symbols for palette cards + canvas badges (CLAUDE.md: no emoji iconography).
extension PieceType {
    var symbolName: String? {
        switch self {
        case .straight: "arrow.up"
        case .curve90L: "arrow.turn.up.left"
        case .curve90R: "arrow.turn.up.right"
        case .curveLarge: "arrow.up.right"
        case .startGate: "flag.fill"
        case .finishGate: "flag.checkered"
        case .loop: "arrow.clockwise.circle"
        case .loopLeft: "arrow.counterclockwise.circle"
        case .bump: "arrow.up.arrow.down"
        case .rampJump: "airplane.departure"
        case .hillUp: "chevron.up"
        case .hillDown: "chevron.down"
        case .portalIn: "circle.circle"
        case .portalOut: "circle.circle.fill"
        }
    }
}
