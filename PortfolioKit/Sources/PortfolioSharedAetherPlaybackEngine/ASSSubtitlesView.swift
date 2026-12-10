import Metal
import QuartzCore
import SwiftUI
import UIKit

/// An ASS track as libass draws it, over the picture it's laid on: a frame for every refresh of the
/// screen, shown at the very refresh it was drawn for, so karaoke fills and signs move with the picture.
///
/// Each frame is presented through Metal at the time it was drawn for (`Presenter`), as AVFoundation
/// presents the picture's: set as a layer's contents, a frame showed once Core Animation's commit reached
/// the screen, a refresh or two after the picture it went with. libass draws, and Metal presents, off
/// the main thread, and only when what shows changes, so nothing else is drawn again for it.
struct ASSSubtitlesView: UIViewRepresentable {
    let viewModel: SubtitlesViewModel

    func makeUIView(context: Context) -> FrameView {
        FrameView(viewModel: viewModel)
    }

    func updateUIView(_ view: FrameView, context: Context) {
        view.viewModel = viewModel
    }

    static func dismantleUIView(_ view: FrameView, coordinator: ()) {
        view.stopRefreshing()
    }
}

extension ASSSubtitlesView {
    struct Metrics {
        /// How long libass and Metal have, at least, to draw a frame before it shows: frames are drawn for
        /// whole refreshes ahead of the one coming, as many as this takes. One that misses its refresh
        /// shows at the next, a refresh late.
        static let drawingTime: CFTimeInterval = 0.03

        /// How far past the coming refresh, `refresh` apart, frames are drawn for.
        static func lookahead(forRefresh refresh: CFTimeInterval) -> CFTimeInterval {
            guard refresh > 0 else { return drawingTime }
            return (drawingTime / refresh).rounded(.up) * refresh
        }
    }

    /// Asks for libass's frame on every refresh of the screen while it's in a window, for the refresh
    /// `Metrics.lookahead(forRefresh:)` ahead, and has `Presenter` show it then.
    final class FrameView: UIView {
        override class var layerClass: AnyClass {
            CAMetalLayer.self
        }

        var viewModel: SubtitlesViewModel
        private var presenter: Presenter?
        private var displayLink: CADisplayLink?

        init(viewModel: SubtitlesViewModel) {
            self.viewModel = viewModel
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            presenter = (layer as? CAMetalLayer).flatMap(Presenter.init)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let layer = layer as? CAMetalLayer else { return }
            layer.contentsScale = traitCollection.displayScale
            layer.drawableSize = pixelSize
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            stopRefreshing()
            guard window != nil else { return }
            // The link holds the view until it's let go of, here or once the view goes.
            let link = CADisplayLink(target: self, selector: #selector(refresh(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        func stopRefreshing() {
            displayLink?.invalidate()
            displayLink = nil
        }

        private var pixelSize: CGSize {
            let scale = traitCollection.displayScale
            return CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        }

        @objc private func refresh(_ link: CADisplayLink) {
            guard let presenter else { return }
            let showsAt = link.targetTimestamp + Metrics.lookahead(forRefresh: link.targetTimestamp - link.timestamp)
            viewModel.renderASS(forDisplayAt: showsAt, pixelSize: pixelSize) { frame in
                presenter.present(frame, at: showsAt)
            }
        }
    }

    /// Shows libass's frames at the refresh each was drawn for (`MTLCommandBuffer.present(_:atTime:)`): each
    /// of a frame's images drawn on the GPU in its color through its coverage in the frame's atlas, over
    /// those before it, on a clear drawable. It works on whichever thread hands it a frame, libass's, and
    /// builds its pipeline there as the first frame comes. tvOS doesn't say when a drawable showed
    /// (`addPresentedHandler` is iOS and macOS only), so whether frames make their refresh is for the eye,
    /// or a slow-motion recording.
    final class Presenter: @unchecked Sendable {
        private let layer: CAMetalLayer
        private let device: any MTLDevice
        private let commands: any MTLCommandQueue
        /// Built as the first frame comes, on libass's queue, not as the view is made, on the main thread.
        private lazy var pipeline: (any MTLRenderPipelineState)? = Self.pipeline(on: device)

        init?(layer: CAMetalLayer) {
            guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue() else { return nil }
            layer.device = device
            layer.pixelFormat = Self.pixelFormat
            // sRGB, as libass's colors are: left unsaid, an HDR mode may read it otherwise.
            layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            layer.isOpaque = false
            self.layer = layer
            self.device = device
            self.commands = commands
        }

        static let pixelFormat = MTLPixelFormat.bgra8Unorm

        /// Shows `frame`, or nothing, at `hostTime` (`CACurrentMediaTime`'s clock).
        func present(_ frame: ASSRenderer.Frame?, at hostTime: CFTimeInterval) {
            guard let drawable = layer.nextDrawable(), let buffer = commands.makeCommandBuffer() else { return }
            encode(frame, into: drawable.texture, with: buffer)
            buffer.present(drawable, atTime: hostTime)
            buffer.commit()
        }

        /// Clears `target` and draws `frame` into it, as `buffer` runs.
        func encode(_ frame: ASSRenderer.Frame?, into target: any MTLTexture, with buffer: any MTLCommandBuffer) {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
            defer { encoder.endEncoding() }
            guard let frame, !frame.images.isEmpty, let pipeline, let atlas = atlas(of: frame, for: buffer),
                  let images = images(of: frame) else {
                return
            }
            var viewport = SIMD2(Float(target.width), Float(target.height))
            var atlasWidth = UInt32(frame.atlas.width)
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(images, offset: 0, index: 0)
            encoder.setVertexBytes(&viewport, length: MemoryLayout.size(ofValue: viewport), index: 1)
            encoder.setFragmentBuffer(atlas, offset: 0, index: 0)
            encoder.setFragmentBytes(&atlasWidth, length: MemoryLayout.size(ofValue: atlasWidth), index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: frame.images.count)
        }

        /// The frame's atlas as a buffer, read where it is, which `buffer` keeps until it has run; copied if
        /// Metal can't read it there. A buffer, not a texture: the simulator makes textures only of private
        /// buffers.
        private func atlas(of frame: ASSRenderer.Frame, for buffer: any MTLCommandBuffer) -> (any MTLBuffer)? {
            let atlas = frame.atlas
            if let memory = device.makeBuffer(bytesNoCopy: atlas.bytes, length: atlas.length, options: .storageModeShared, deallocator: nil) {
                buffer.addCompletedHandler { _ in withExtendedLifetime(atlas) {} }
                return memory
            }
            return device.makeBuffer(bytes: atlas.bytes, length: atlas.length, options: .storageModeShared)
        }

        /// Each of the frame's images as the vertex shader reads it (`Image` in `shaders`).
        private func images(of frame: ASSRenderer.Frame) -> (any MTLBuffer)? {
            let images = frame.images.map { image in
                ShaderImage(
                    origin: SIMD2(Float(image.x), Float(image.y)),
                    size: SIMD2(Float(image.width), Float(image.height)),
                    atlasOrigin: SIMD2(Float(image.atlasX), Float(image.atlasY)),
                    color: image.color
                )
            }
            return images.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        }

        /// An image as the shaders take it, laid out as Metal lays out their `Image`.
        struct ShaderImage {
            var origin: SIMD2<Float>
            var size: SIMD2<Float>
            var atlasOrigin: SIMD2<Float>
            var color: SIMD4<Float>
        }

        /// Each image a quad, one instance each, its coverage read byte for byte from the atlas (it's drawn
        /// at its own size, so nothing is filtered), premultiplied by its color, and laid over what's drawn
        /// before it.
        static let shaders = """
            #include <metal_stdlib>
            using namespace metal;

            struct Image {
                float2 origin;
                float2 size;
                float2 atlasOrigin;
                float4 color;
            };

            struct Fragment {
                float4 position [[position]];
                float2 atlas;
                float4 color;
            };

            vertex Fragment assImageVertex(uint corner [[vertex_id]], uint instance [[instance_id]],
                                           constant Image *images [[buffer(0)]],
                                           constant float2 &viewport [[buffer(1)]]) {
                Image image = images[instance];
                float2 offset = float2(corner & 1, corner >> 1) * image.size;
                float2 pixel = image.origin + offset;
                Fragment out;
                out.position = float4(pixel.x / viewport.x * 2 - 1, 1 - pixel.y / viewport.y * 2, 0, 1);
                out.atlas = image.atlasOrigin + offset;
                out.color = image.color;
                return out;
            }

            fragment float4 assImageFragment(Fragment in [[stage_in]], device const uchar *atlas [[buffer(0)]],
                                             constant uint &atlasWidth [[buffer(1)]]) {
                uint2 texel = uint2(in.atlas);
                float coverage = float(atlas[texel.y * atlasWidth + texel.x]) / 255.0 * in.color.a;
                return float4(in.color.rgb * coverage, coverage);
            }
            """

        /// The pipeline drawing images, blending premultiplied color over what's there; nil if Metal
        /// couldn't build it, when nothing's drawn.
        static func pipeline(on device: any MTLDevice) -> (any MTLRenderPipelineState)? {
            guard let library = try? device.makeLibrary(source: shaders, options: nil),
                  let vertex = library.makeFunction(name: "assImageVertex"),
                  let fragment = library.makeFunction(name: "assImageFragment") else {
                return nil
            }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = pixelFormat
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
    }
}
