//
//  CarDesign.swift
//  Hot Wheels v Human
//
//  A kid's car build. Physics numbers live in RaceTuning — these enums
//  only *select* a row there, so tuning never touches saved designs.
//

import Foundation

nonisolated enum ChassisClass: String, Codable, CaseIterable, Sendable {
    case heavyMuscle
    case balancedFormula
    case superlightDrift

    var mass: Float { RaceTuning.chassisMass[self]! }
    var dragCoefficient: Float { RaceTuning.chassisDrag[self]! }
    var modelName: String { RaceTuning.chassisModelName[self]! }
}

nonisolated enum TireType: String, Codable, CaseIterable, Sendable {
    case standard
    case slickRacing
    case grippyOffroad

    var staticFriction: Float { RaceTuning.tireStaticFriction[self]! }
    var dynamicFriction: Float { RaceTuning.tireDynamicFriction[self]! }
    var restitution: Float { RaceTuning.tireRestitution[self]! }
}

nonisolated enum PaintFinish: String, Codable, CaseIterable, Sendable {
    case metallic
    case glossy
    case matte
    case sparkle   // metallic + high-frequency normal noise (glitter paint)
}

/// Paint slot names for `CarDesign.partColors`. The Kenney chassis models
/// are one shared material but distinct meshes: wheels are "wheel_*", the
/// body mesh carries the model's name ("body", "vehicle_racer", …).
/// Unrecognized parts paint as body so new models never come out untinted.
nonisolated enum CarPaintSlot {
    static let body = "body"
    static let wheels = "wheels"
    static let windows = "windows"

    static func slot(forPartName name: String) -> String {
        name == windows ? windows : (name.hasPrefix("wheel") ? wheels : body)
    }
}

/// Smoked toy glazing: tint controls lightness, not the color of the paint.
nonisolated enum WindowTint: String, Codable, CaseIterable, Sendable {
    case light, medium, dark

    var transmission: CGFloat {
        switch self {
        case .light: 0.94
        case .medium: 0.61
        case .dark: 0.28
        }
    }
}

nonisolated struct PaintSpec: Codable, Equatable, Sendable {
    var colorHex: String      // "#RRGGBB"
    var finish: PaintFinish
}

nonisolated enum LiveryPattern: String, Codable, CaseIterable, Sendable {
    case racingStripes
    case flames
    case polkaDots
    case lightningBolt
    case checkerboard
    case starField
    case zigzag
}

nonisolated struct LiverySpec: Codable, Equatable, Sendable {
    var pattern: LiveryPattern
    var colorHex: String      // "#RRGGBB"
    var scale: Float          // 0.5…2, pattern-relative size
}

/// One stamped sticker on the painted panels. `symbol` is an SF Symbol name,
/// or a custom-drawn id like "skull" (OverlayComposer special-cases those).
nonisolated struct StickerPlacement: Codable, Equatable, Sendable {
    var symbol: String
    var uv: SIMD2<Float>      // shell UV, (0,0) = nose bottom
    var scale: Float          // 1 = default size
    var rotation: Float       // radians, counterclockwise
    var colorHex: String
}

nonisolated struct CarDesign: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var chassis: ChassisClass
    var tires: TireType
    var paint: PaintSpec
    /// Custom designs and AI rivals can use a specific body instead of the chassis
    /// default. Optional so old saved designs keep decoding.
    var modelOverride: String? = nil
    /// Per-part color overrides, `CarPaintSlot` name → "#RRGGBB". Missing
    /// slot falls back to `paint.colorHex`. Optional → old designs decode.
    var partColors: [String: String]? = nil
    /// Wheel finish, independent of the body's `paint.finish`. nil = the old
    /// hardcoded matte rubber, so old designs decode unchanged. (Sparkle on
    /// wheels reads as chrome — the glitter grain only renders on the body
    /// shell.)
    var wheelFinish: PaintFinish? = nil
    /// Absent on older saves/peers. The hue is independent in partColors.
    var windowTint: WindowTint? = nil

    func paintColor(for slot: String) -> String {
        partColors?[slot] ?? (slot == CarPaintSlot.windows ? "#00C7BE" : paint.colorHex)
    }

    mutating func setPaintColor(_ hex: String, for slot: String) {
        if slot == CarPaintSlot.body {
            paint.colorHex = hex
            partColors?[slot] = nil
        } else {
            if partColors == nil { partColors = [:] }
            partColors?[slot] = hex
        }
    }

    /// Livery pattern rendered onto the painted panels. Optional → old designs decode.
    var livery: LiverySpec? = nil
    /// Stickers stamped on the painted panels. Optional → old designs decode.
    var stickers: [StickerPlacement]? = nil
    /// Freehand drawing, PNG ≤ 200 KB (downscaled until it fits), rendered
    /// between livery and stickers. Optional → old designs decode.
    var drawingPNG: Data? = nil
    /// The PencilKit strokes behind drawingPNG (`PKDrawing` data), kept so
    /// a reopened design stays stroke-editable. Skipped when over 200 KB —
    /// the PNG still renders. Optional → old designs decode.
    var drawingStrokes: Data? = nil
    /// Reference point size for the PencilKit drawing, not the raster.
    /// Older designs omitted it and open at their original point coordinates.
    var drawingCanvasSize: CGSize? = nil
    // Face paint (`faceDrawingPNG`, here and on DriverProfile) was removed:
    // the pad lived in the editor's Face tab but the drawing only ever
    // surfaced in a 48 pt PiP badge, so it read as a dead control. Dropping
    // the property is wire-safe both ways — old JSON carrying the key still
    // decodes (unknown keys are ignored) and old peers decode its absence.
    /// The character riding in this car. Stamped in by AppModel at race time
    /// so the driver travels the wire inside the design — no new message
    /// cases. Optional → old designs/peers decode.
    var driver: DriverProfile? = nil

    /// The USDZ this car renders as: the picked body, else the chassis
    /// class's default. Preview and race both read THIS — reading
    /// `chassis.modelName` directly is how the turntable used to show a
    /// different car than the one that raced.
    var modelName: String { modelOverride ?? chassis.modelName }
}
