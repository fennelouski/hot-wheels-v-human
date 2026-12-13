import Foundation
import RealityKit
@preconcurrency import Metal
import CoreImage
import ImageIO
import UniformTypeIdentifiers

#if (os(iOS) || os(tvOS)) && targetEnvironment(simulator)
import SwiftUI

/// On iPad and TV simulators the Metal pass completes while the hosted
/// RealityView can present seconds-old buffers behind a live HUD. Hand
/// completed frames to Core Animation directly. Never queue a backlog;
/// a busy display simply takes the next available frame. Device rendering
/// stays entirely in RealityKit. This is independent of the share request.
nonisolated final class SimulatorArenaPresenter: @unchecked Sendable {
    @MainActor weak var view: UIView?
    private let lock = NSLock()
    private var next: TimeInterval = 0
    private var busy = false
    private let context = CIContext(options: [.cacheIntermediates: false])

    func acquire() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock(); defer { lock.unlock() }
        guard !busy && now >= next else { return false }
        busy = true
        next = now + 1.0/30
        return true
    }
    func release() { lock.lock(); busy = false; lock.unlock() }
    func show(_ texture: any MTLTexture) {
        // RealityKit's SDR scene stores linear RGB; a color-managed layer
        // performs the final transfer to the display, as Metal normally does.
        guard let input = CIImage(mtlTexture: texture, options: [.colorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!]),
              let image = context.createCGImage(input.oriented(.downMirrored), from: input.extent) else {
            release()
            return
        }
        DispatchQueue.main.async { [self] in
            view?.layer.contents = image
            release()
        }
    }
}

#if os(iOS)
/// Core Animation's simulated Metal display can stop returning drawables
/// to RealityKit during a long drive. Vary the backing size by one pixel
/// inside the fixed display so the simulator recycles its drawable pool.
struct SimulatorArenaBuffer: ViewModifier {
    @Environment(\.displayScale) private var scale
    @State private var refresh = false

    func body(content: Content) -> some View {
        content.padding(.trailing, refresh ? 1 / scale : 0)
            .task {
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                    refresh.toggle()
                }
            }
    }
}
#endif

struct SimulatorArenaDisplay: UIViewRepresentable {
    let presenter: SimulatorArenaPresenter
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        presenter.view = view
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) { presenter.view = uiView }
}
#endif

/// A one-shot request, consumed by RealityKit's render callback. It reads the
/// actual finished scene, without UIKit window screenshots or fake car art.
nonisolated final class ArenaFrameCapture: @unchecked Sendable {
    typealias Completion = @Sendable (Data?) -> Void
    private let lock = NSLock()
    private var pending: Completion?
    #if (os(iOS) || os(tvOS)) && targetEnvironment(simulator)
    let presenter = SimulatorArenaPresenter()
    #endif

    func request(_ completion: @escaping Completion) {
        lock.lock(); defer { lock.unlock() }; pending = completion
    }
    func cancel() { lock.lock(); defer { lock.unlock() }; pending = nil }
    func takeRequest() -> Completion? {
        lock.lock(); defer { lock.unlock() }
        defer { pending = nil }; return pending
    }

    static func jpeg(from texture: any MTLTexture) -> Data? {
        let context = CIContext(options: [.cacheIntermediates: false])
        guard let image = CIImage(mtlTexture: texture, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!]) else { return nil }
        // RealityKit's Metal frame has a top-left texture origin. Core Image
        // interprets that memory with a bottom-left origin; normalize the whole
        // genuine frame before encoding, without changing the displayed scene.
        let upright = image.transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1,
            tx: 0, ty: image.extent.minY + image.extent.maxY))
        let scale = min(1, 1600 / max(upright.extent.width, upright.extent.height))
        let scaled = upright.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination), bytes.length <= RaceSharePayload.maximumImageBytes else { return nil }
        return bytes as Data
    }
}

/// Identity post-processing: source pixels are passed to the display unchanged;
/// only a pending user/result request copies one frame into CPU-readable memory.
#if !os(visionOS)
nonisolated struct ArenaSnapshotEffect: PostProcessEffect, @unchecked Sendable {
    let capture: ArenaFrameCapture
    private var imageContext: CIContext?
    init(capture: ArenaFrameCapture) { self.capture = capture }

    mutating func prepare(for device: any MTLDevice) {
        imageContext = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
    }

    mutating func postProcess(context: borrowing PostProcessEffectContext<any MTLCommandBuffer>) {
        let source = context.sourceColorTexture
        let target = context.targetColorTexture
        let completion = capture.takeRequest()
        if source.pixelFormat == target.pixelFormat, source.width == target.width, source.height == target.height,
           let blit = context.commandBuffer.makeBlitCommandEncoder() {
            blit.copy(from: source, to: target)
            blit.endEncoding()
        } else if let image = CIImage(mtlTexture: source, options: nil) {
            let renderer = imageContext ?? CIContext(mtlDevice: context.device)
            renderer.render(image, to: target, commandBuffer: context.commandBuffer,
                            bounds: image.extent, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        } else {
            completion?(nil)
            return
        }
        #if (os(iOS) || os(tvOS)) && targetEnvironment(simulator)
        let display = capture.presenter.acquire() ? capture.presenter : nil
        guard completion != nil || display != nil else { return }
        #else
        guard completion != nil else { return }
        #endif
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: target.pixelFormat,
            width: target.width, height: target.height, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = [.shaderRead, .shaderWrite]
        guard let copy = context.device.makeTexture(descriptor: descriptor),
              let blit = context.commandBuffer.makeBlitCommandEncoder() else {
            #if (os(iOS) || os(tvOS)) && targetEnvironment(simulator)
            display?.release()
            #endif
            completion?(nil)
            return
        }
        blit.copy(from: target, to: copy)
        blit.endEncoding()
        context.commandBuffer.addCompletedHandler { buffer in
            guard buffer.status == .completed else {
                #if (os(iOS) || os(tvOS)) && targetEnvironment(simulator)
                display?.release()
                #endif
                completion?(nil)
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                #if (os(iOS) || os(tvOS)) && targetEnvironment(simulator)
                display?.show(copy)
                #endif
                completion?(ArenaFrameCapture.jpeg(from: copy))
            }
        }
    }
}
#endif
