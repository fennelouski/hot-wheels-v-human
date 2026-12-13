//
//  CustomizationGraphicsTests.swift
//  Hot Wheels v HumanTests
//
//  Pure-logic tests for the paint shell (projection, material
//  partition) and the overlay compositor — CUSTOMIZATION-GRAPHICS.md says
//  to unit-test exactly these; the *look* is human-tested.
//

import CoreGraphics
import Foundation
import RealityKit
import SwiftData
import simd
import Testing
import UIKit
@testable import Hot_Wheels_v_Human

struct ShellGeometryTests {
    let toy = PanelProjection(minPoint: [-0.5, -1, 0], maxPoint: [0.5, 1, 0.6],
                              noseAtPositiveY: true)

    @Test func projectionUsesUSDZMeshSpaceAndItsOwnNoseDirection() {
        #expect(toy.uv([0, 1, 0]) == [0, 0])
        #expect(toy.uv([0, -1, 0.6]) == [1, 1])
        #expect(toy.uv([0.5, 0, 0.3]) == [0.5, 0.5])
        let car = PanelProjection(minPoint: toy.minPoint, maxPoint: toy.maxPoint,
                                  noseAtPositiveY: false)
        #expect(car.uv([0, -1, 0]) == [0, 0])
        #expect(abs(car.aspect - 2 / 0.6) < 1e-5)
        #expect(car.deckAspect == 2)
    }

    @Test func artworkMirrorsAcrossDoorsButDeckUsesWidthInsteadOfHeight() {
        let left = SIMD3<Float>(-0.5, 0.3, 0.4), right = SIMD3<Float>(0.5, 0.3, 0.4)
        #expect(toy.uv(left) == toy.uv(right))
        #expect(toy.uv(left, deck: true).y == 0)
        #expect(toy.uv(right, deck: true).y == 1)
    }

    @Test func degenerateBoundsDoNotDivideByZero() {
        let flat = PanelProjection(minPoint: .zero, maxPoint: .zero, noseAtPositiveY: false)
        #expect(flat.uv(.zero) == [0.5, 0.5])
        #expect(flat.uv(.zero, deck: true) == [0.5, 0.5])
    }

    @Test func stampResolvesToTheActualPanelNotAnArbitraryHeightCap() {
        let guide = PanelGuide(aspect: 2, triangles: [[0, 0], [1, 0], [0, 1]])
        #expect(guide.stamp(at: [0.1, 0.8]) == [0.1, 0.8])
        let snapped = guide.stamp(at: [0.8, 0.8])
        #expect(abs(snapped.x + snapped.y - 1) < 0.001)
        #expect(snapped.x > snapped.y)
        #expect(PanelGuide().stamp(at: [1.2, -0.3]) == [0.96, 0.04])
    }

    @Test func fittedStickersClearTiresWithoutMovingSavedArtwork() {
        var guide = PanelGuide(aspect: 2, triangles: [[0,0], [1,0], [0,1], [0,1], [1,0], [1,1]])
        guide.wheels = [.init(center: [0.20, 0.12], radius: 0.32)]
        let sticker = StickerPlacement(symbol: "7.circle.fill", uv: [0.23, 0.30],
                                       scale: 1, rotation: 0, colorHex: "#FFFFFF")
        let fitted = guide.placed(sticker)
        let offset = (fitted.uv - guide.wheels[0].center) * SIMD2<Float>(2, 1)
        #expect(simd_length(offset) > 0.43)
        #expect(sticker.uv == [0.23, 0.30])
    }

    @MainActor @Test func everyBundledBodySeparatesTrimAndPreservesPhysicalBounds() async throws {
        let names = ChassisClass.allCases.map(\.modelName) + CarDesign.bodyShop.map(\.model)
        for name in names {
            var design = ModelTests.car
            design.modelOverride = name
            let visual = try await AssetStore.shared.entity(named: name)
            let before = visual.visualBounds(relativeTo: visual)
            await CarFactory.applyCustomization(to: visual, design: design)
            let body = try #require(PaintShell.bodyEntity(of: visual), "Missing body: \(name)")
            let layout = try #require(body.components[PanelLayout.self], "No layout: \(name)")
            #expect(layout.surfaces.contains(.side), "\(name)")
            #expect(layout.surfaces.contains(.reverseSide), "\(name)")
            #expect(layout.surfaces.contains(.deck), "\(name)")
            #expect(layout.surfaces.contains(.original), "\(name)")
            #expect(layout.surfaces.contains(.glass) == CarPanels(name: name).hasGlass, "\(name)")
            #expect(!layout.guide.triangles.isEmpty, "\(name)")
            #expect(layout.guide.aspect > 1, "\(name)")
            let wheels = visual.descendantsAndSelf().filter { $0.name.hasPrefix("wheel") && $0.components.has(ModelComponent.self) }
            #expect(wheels.count >= 4, "\(name)")
            for wheel in wheels {
                let roles = try #require(wheel.components[PanelLayout.self]?.surfaces, "\(name)")
                #expect(Set(roles) == [.rim, .original], "\(name)")
            }
            let after = visual.visualBounds(relativeTo: visual)
            #expect(simd_distance(before.max, after.max) < 0.00001, "\(name)")
            #expect(simd_distance(before.min, after.min) < 0.00001, "\(name)")
        }
    }

    @MainActor @Test func horizontalArtworkAxisFollowsTheAxlesOnEveryPaintedPanel() async throws {
        for name in ChassisClass.allCases.map(\.modelName) + CarDesign.bodyShop.map(\.model) {
            var design = ModelTests.car
            design.modelOverride = name
            let visual = try await AssetStore.shared.entity(named: name)
            await CarFactory.applyCustomization(to: visual, design: design)
            let body = try #require(PaintShell.bodyEntity(of: visual))
            let layout = try #require(body.components[PanelLayout.self])
            let mesh = try #require(body.components[ModelComponent.self]?.mesh)
            // Wheel labels give an independent nose/tail reference, even
            // where the USDZ parent swaps axes or the kit faces backwards.
            let wheels = visual.descendantsAndSelf().filter { $0.components.has(ModelComponent.self) }
            func axle(_ suffix: String) throws -> SIMD3<Float> {
                let wheel = try #require(wheels.first { $0.name == suffix }, "\(name) needs \(suffix)")
                return wheel.visualBounds(relativeTo: body).center
            }
            let toyKit = name.hasPrefix("vehicle-")
            let front = try (axle(toyKit ? "wheel_fl" : "wheel_front_left")
                           + axle(toyKit ? "wheel_fr" : "wheel_front_right")) / 2
            let rear = try (axle(toyKit ? "wheel_bl" : "wheel_back_left")
                          + axle(toyKit ? "wheel_br" : "wheel_back_right")) / 2
            // The tractor and dragster have taller rear tires.
            let up = simd_normalize(body.convert(direction: [0, 1, 0], from: visual))
            let axis = simd_normalize(rear - front - simd_dot(rear - front, up) * up)
            let projection = layout.projection
            for part in mesh.contents.models.flatMap({ $0.parts }) {
                let role = layout.surfaces[part.materialIndex]
                guard [.side, .reverseSide, .deck].contains(role) else { continue }
                let uv = try #require(part.textureCoordinates?.elements)
                let points = part.positions.elements
                // Test the actual remapped mesh, not just the UV helper.
                let maxError = zip(points, uv).reduce(Float(0)) { error, vertex in
                    let offset = simd_dot(vertex.0 - front, axis) / projection.span.y
                    return max(error, abs(vertex.1.x - projection.uv(front).x - offset))
                }
                #expect(maxError < 0.001, "\(name) \(role) must run nose-to-tail")
            }
            if ["vehicle-racer", "sedan", "kart-oobi"].contains(name) {
                let fitted = [Float(0.35), 0.65].map { u in
                    layout.guide.placed(StickerPlacement(symbol: "7.circle.fill", uv: [u, 0.43],
                                                         scale: 1.05, rotation: 0, colorHex: "#FFFFFF")).uv
                }
                #expect(fitted[0].x < fitted[1].x, "\(name) swaps the front and rear marks")
                #expect(fitted[0].x < 0.5 && fitted[1].x > 0.5, "\(name) hides a mark")
            }
        }
    }

    @MainActor @Test func pickSelectsGlassOnTheSamePosedMeshAsTheDoors() async throws {
        var design = ModelTests.car
        design.modelOverride = "sedan"
        let visual = try await AssetStore.shared.entity(named: design.modelName)
        await CarFactory.applyCustomization(to: visual, design: design)
        visual.orientation = simd_quatf(angle: 0.85, axis: [0, 1, 0])
        visual.position = [-0.3, 0.2, 0.05]
        let body = try #require(PaintShell.bodyEntity(of: visual))
        let layout = try #require(body.components[PanelLayout.self])
        let model = try #require(body.components[ModelComponent.self])
        let mesh = try #require(model.mesh.contents.models.first)
        for (surface, expected) in [(CarPanels.Surface.glass, CarPaintSlot.windows),
                                    (.side, CarPaintSlot.body)] {
            let part = try #require(mesh.parts.first { layout.surfaces[$0.materialIndex] == surface })
            let indices = try #require(part.triangleIndices?.elements)
            let points = part.positions.elements
            let corners = indices.prefix(3).map { body.convert(position: points[Int($0)], to: nil) }
            let center = (corners[0] + corners[1] + corners[2]) / 3
            let normal = simd_normalize(simd_cross(corners[1] - corners[0], corners[2] - corners[0]))
            let hit = PaintShell.pick(in: visual, origin: center + normal * 0.0001, direction: -normal)
            #expect(hit?.1 == expected)
        }
    }

    @MainActor @Test func legacyAndTintedCarsPersistWithoutChangingOtherChannels() throws {
        let json = """
        { "id":"6BE2A5D4-6A00-4C4A-8B49-586E6E355A93", "name":"Classic",
          "chassis":"balancedFormula", "tires":"standard",
          "paint":{"colorHex":"#FF6600","finish":"glossy"}, "partColors":{"wheels":"#FFD500"},
          "stickers":[{"symbol":"7.circle.fill","uv":[0.5,0.45],"scale":1,"rotation":0,"colorHex":"#FFFFFF"}],
          "drawingPNG":"YWJj", "drawingStrokes":"YWJj" }
        """
        let old = try JSONDecoder().decode(CarDesign.self, from: Data(json.utf8))
        #expect(old.windowTint == nil)
        let editor = CustomizerModel(design: old)
        let db = try ModelContainer(for: CarDesignRecord.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        #expect(editor.save(into: db.mainContext))
        editor.design.setPaintColor("#2266FF", for: CarPaintSlot.windows)
        editor.design.windowTint = .dark
        #expect(editor.save(into: db.mainContext))
        let loaded = try #require(db.mainContext.carRecord(old.id)?.design)
        #expect(loaded == editor.design)
        #expect(loaded.paint == old.paint)
        #expect(loaded.paintColor(for: CarPaintSlot.wheels) == "#FFD500")
        #expect(loaded.stickers == old.stickers)
        #expect(loaded.drawingPNG == old.drawingPNG)
        #expect(loaded.drawingStrokes == old.drawingStrokes)
        #expect(loaded.windowTint == .dark)
        #expect(loaded.paintColor(for: CarPaintSlot.windows) == "#2266FF")
        let packet = GameMessage.carDesign(loaded, ownerID: nil)
        #expect(try GameMessage.decoded(from: packet.encoded()) == packet)
        editor.designChanged(from: old)
        editor.undo()
        #expect(editor.design == old)
    }

    @MainActor @Test func raceUsesSameGlassAndArtworkAndDoesNotPaintPrototype() async throws {
        var design = CarDesign.presets[3]
        design.modelOverride = "sedan"
        design.setPaintColor("#FF3B30", for: CarPaintSlot.windows)
        design.windowTint = .dark
        let race = try await CarFactory.makeCar(design: design, playerID: UUID(),
                                               lane: [.zero, [0, 0, 1]], lives: 1)
        let body = try #require(PaintShell.bodyEntity(of: race))
        let layout = try #require(body.components[PanelLayout.self])
        let model = try #require(body.components[ModelComponent.self])
        for surface in [CarPanels.Surface.side, .reverseSide, .deck, .glass] {
            let index = try #require(layout.surfaces.firstIndex(of: surface))
            let material = try #require(model.materials[index] as? PhysicallyBasedMaterial)
            #expect((material.baseColor.texture == nil) == (surface == .glass))
            if surface == .glass {
                var r: CGFloat = 0, g: CGFloat = 0
                #expect(material.baseColor.tint.getRed(&r, green: &g, blue: nil, alpha: nil))
                #expect(abs(r - WindowTint.dark.transmission) < 0.01)
                #expect(r > g * 3)
            }
        }
        let fresh = try await AssetStore.shared.entity(named: design.modelName)
        #expect(PaintShell.bodyEntity(of: fresh)?.components[PanelLayout.self] == nil)
    }
}

struct OverlayComposerTests {

    private func alpha(at u: CGFloat, _ v: CGFloat, in image: CGImage) -> UInt8 {
        let x = min(image.width - 1, Int(u * CGFloat(image.width)))
        let y = min(image.height - 1, Int((1 - v) * CGFloat(image.height)))  // CG rows are top-down
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8,
                            bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y),
                                   width: image.width, height: image.height))
        return pixel[3]
    }

    @Test func nothingToDrawRendersNil() {
        #expect(OverlayComposer.render(livery: nil) == nil)
    }

    @Test func everyPatternDrawsSomething() throws {
        for pattern in LiveryPattern.allCases {
            let spec = LiverySpec(pattern: pattern, colorHex: "#FF3B30", scale: 1)
            let image = try #require(OverlayComposer.render(livery: spec, size: 128),
                                     "pattern \(pattern) rendered nil")
            var covered = 0
            for u in stride(from: 0.05, to: 1.0, by: 0.05) {
                for v in stride(from: 0.05, to: 1.0, by: 0.05)
                where alpha(at: u, v, in: image) > 32 { covered += 1 }
            }
            #expect(covered > 5, "pattern \(pattern) drew almost nothing")
            #expect(covered < 340, "pattern \(pattern) floods the whole car")
        }
    }

    @Test func checkerboardAlternates() throws {
        let spec = LiverySpec(pattern: .checkerboard, colorHex: "#1C1C1E", scale: 1)
        let image = try #require(OverlayComposer.render(livery: spec, size: 256))
        // cell = 0.11: (0.055, 0.055) is inside a filled cell, (0.165, 0.055) empty.
        #expect(alpha(at: 0.055, 0.055, in: image) > 128)
        #expect(alpha(at: 0.165, 0.055, in: image) < 16)
    }

    @Test func deckStripesStraddleCenterAndPatternCellsStaySquareOnALongBody() throws {
        let stripe = LiverySpec(pattern: .racingStripes, colorHex: "#FFFFFF", scale: 1)
        let roof = try #require(OverlayComposer.render(livery: stripe, bodyAspect: 3, size: 256))
        #expect(alpha(at: 0.5, 0.45, in: roof) > 150)
        #expect(alpha(at: 0.5, 0.50, in: roof) == 0)
        #expect(alpha(at: 0.5, 0.55, in: roof) > 150)
        let checks = LiverySpec(pattern: .checkerboard, colorHex: "#FFFFFF", scale: 1)
        let side = try #require(OverlayComposer.render(livery: checks, bodyAspect: 3, size: 256))
        #expect(alpha(at: 0.018, 0.055, in: side) > 150)
        #expect(alpha(at: 0.055, 0.055, in: side) == 0)
    }

    @Test func stickersDrawIntoOverlay() throws {
        // A big star at a known UV: alpha appears there, not far away.
        let sticker = StickerPlacement(symbol: "star.fill", uv: [0.5, 0.5],
                                       scale: 1.5, rotation: 0, colorHex: "#FFD500")
        let image = try #require(OverlayComposer.render(livery: nil, stickers: [sticker],
                                                        size: 256))
        #expect(alpha(at: 0.5, 0.5, in: image) > 64)
        #expect(alpha(at: 0.06, 0.06, in: image) < 16)
    }

    @Test func skullStickerDrawsWithoutUIKit() throws {
        let sticker = StickerPlacement(symbol: "skull", uv: [0.5, 0.5],
                                       scale: 2, rotation: 0, colorHex: "#F2F2F7")
        let image = try #require(OverlayComposer.render(livery: nil, stickers: [sticker],
                                                        size: 256))
        // Head is solid at center-top; the punched-out eye is transparent.
        #expect(alpha(at: 0.5, 0.62, in: image) > 128)
    }

    @Test func stickerPlacementRoundTrips() throws {
        var design = ModelTests.car
        design.stickers = [StickerPlacement(symbol: "pawprint.fill", uv: [0.25, 0.75],
                                            scale: 0.5, rotation: 1.2, colorHex: "#1C1C1E")]
        let decoded = try JSONDecoder().decode(
            CarDesign.self, from: JSONEncoder().encode(design))
        #expect(decoded == design)
    }

    @Test func cameraRayCenterLooksAlongForward() {
        // Identity camera transform → center of view rays straight down -z.
        let dir = CameraRay.direction(point: CGPoint(x: 200, y: 150),
                                      viewSize: CGSize(width: 400, height: 300),
                                      fovDegrees: 60, cameraTransform: matrix_identity_float4x4)
        #expect(abs(dir.x) < 1e-5 && abs(dir.y) < 1e-5 && abs(dir.z + 1) < 1e-5)
    }

    @Test func cameraRayCornersDiverge() {
        let size = CGSize(width: 400, height: 300)
        let topLeft = CameraRay.direction(point: .zero, viewSize: size, fovDegrees: 60,
                                          cameraTransform: matrix_identity_float4x4)
        // Top-left of screen → ray leans left (-x) and up (+y).
        #expect(topLeft.x < 0 && topLeft.y > 0 && topLeft.z < 0)
    }

    @Test func drawingPreservesTopAndBottomOnTheCar() throws {
        let size = 64
        let ctx = try #require(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 40, width: 30, height: 24))
        let png = try #require(UIImage(cgImage: ctx.makeImage()!).pngData())
        let image = try #require(OverlayComposer.render(livery: nil, drawing: png, size: 128))
        #expect(alpha(at: 0.2, 0.8, in: image) > 200)
        #expect(alpha(at: 0.2, 0.2, in: image) == 0)
    }

    @Test func drawingRendersIntoArtwork() throws {
        // A solid red PNG as the "drawing": it must show up in the overlay.
        let size = 32
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        let png = try #require(UIImage(cgImage: ctx.makeImage()!).pngData())

        let image = try #require(OverlayComposer.render(livery: nil, drawing: png, size: 128))
        #expect(alpha(at: 0.5, 0.5, in: image) > 200)
    }

    @Test func pngCapDownscalesUntilItFits() throws {
        // Random noise defeats PNG compression → forces downscaling.
        let size = 1400
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let noisy = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false,
                            intent: .defaultIntent)!
        let data = try #require(OverlayComposer.encodePNGCapped(noisy))
        #expect(data.count <= 200_000)
    }

    @Test func drawingPNGRoundTripsInCarDesign() throws {
        var design = ModelTests.car
        design.drawingPNG = Data([1, 2, 3, 4])
        design.drawingStrokes = Data([5, 6, 7])
        let decoded = try JSONDecoder().decode(
            CarDesign.self, from: JSONEncoder().encode(design))
        #expect(decoded == design)
    }

    @Test func liveryRoundTripsInCarDesign() throws {
        var design = ModelTests.car
        design.livery = LiverySpec(pattern: .flames, colorHex: "#FF3B30", scale: 1.5)
        let decoded = try JSONDecoder().decode(
            CarDesign.self, from: JSONEncoder().encode(design))
        #expect(decoded == design)
    }
}

/// Drag-to-orbit / pinch-to-zoom on the car turntable and the character
/// preview. Pure math, so the invariants that make it feel right — the
/// untouched shot is unchanged, the model never flips, distance is only
/// ever scaled — are checked here rather than by spinning cars by hand.
struct TurntableOrbitTests {

    let target = SIMD3<Float>(0, 0.5, 0)
    let home = SIMD3<Float>(0, 0.62, 1.55)

    @Test func untouchedOrbitReproducesTheViewsOwnFraming() {
        let orbit = TurntableOrbit()
        #expect(!orbit.grabbed)
        let position = orbit.cameraPosition(target: target, home: home)
        #expect(distance(position, home) < 1e-4)
    }

    @Test func draggingOrbitsAtAConstantDistance() {
        var orbit = TurntableOrbit()
        orbit.drag(CGSize(width: 120, height: 40), ended: true)
        #expect(orbit.grabbed)
        let moved = orbit.cameraPosition(target: target, home: home)
        #expect(abs(distance(moved, target) - distance(home, target)) < 1e-4)
        #expect(distance(moved, home) > 0.05)
    }

    /// Cumulative translation, so re-sending the same drag must not
    /// compound — that was the drift that makes a turntable feel greasy.
    @Test func aDragIsAnchoredToWhereTheFingerLanded() {
        var once = TurntableOrbit()
        once.drag(CGSize(width: 80, height: 0), ended: false)
        var twice = TurntableOrbit()
        twice.drag(CGSize(width: 40, height: 0), ended: false)
        twice.drag(CGSize(width: 80, height: 0), ended: false)
        #expect(distance(once.cameraPosition(target: target, home: home),
                         twice.cameraPosition(target: target, home: home)) < 1e-4)
    }

    /// Past the pole `look(at:from:)` loses its up vector and the model
    /// flips upside down, so no amount of dragging may get there.
    @Test func pitchNeverReachesThePole() {
        for drag in [CGSize(width: 0, height: 5000), CGSize(width: 0, height: -5000)] {
            var orbit = TurntableOrbit()
            orbit.drag(drag, ended: true)
            let position = orbit.cameraPosition(target: target, home: home)
            let d = distance(position, target)
            let elevation = asin((position.y - target.y) / d)
            #expect(abs(elevation) <= TurntableOrbit.pitchLimit + 1e-4)
            // Still off-axis, so the up vector is still well defined.
            #expect(hypot(position.x - target.x, position.z - target.z) > 0.01)
        }
    }

    @Test func pinchingOutMovesTheCameraCloserAndStaysInRange() {
        var orbit = TurntableOrbit()
        orbit.pinch(2, ended: true)
        let close = orbit.cameraPosition(target: target, home: home)
        #expect(distance(close, target) < distance(home, target))

        var far = TurntableOrbit()
        far.pinch(0.5, ended: true)
        #expect(distance(far.cameraPosition(target: target, home: home), target)
                > distance(home, target))

        for magnification in [CGFloat(0.001), 0.1, 10, 1000] {
            var orbit = TurntableOrbit()
            orbit.pinch(magnification, ended: true)
            let ratio = distance(orbit.cameraPosition(target: target, home: home), target)
                / distance(home, target)
            #expect(ratio >= TurntableOrbit.zoomRange.lowerBound - 1e-3)
            #expect(ratio <= TurntableOrbit.zoomRange.upperBound + 1e-3)
        }
    }
}
