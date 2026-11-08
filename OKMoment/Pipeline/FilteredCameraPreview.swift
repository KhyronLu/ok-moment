import CoreImage
import MetalKit
import SwiftUI

struct FilteredCameraPreview: UIViewRepresentable {
    let frames: FrameStore

    func makeCoordinator() -> Renderer { Renderer(frames: frames) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: ImagePipeline.shared.device)
        view.delegate = context.coordinator
        view.framebufferOnly = false
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 30
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        view.autoResizeDrawable = false
        view.backgroundColor = .black
        view.isOpaque = true
        view.accessibilityLabel = "实时相机预览"
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}

    static func dismantleUIView(_ uiView: MTKView, coordinator: Renderer) {
        uiView.isPaused = true
        uiView.delegate = nil
    }

    final class Renderer: NSObject, MTKViewDelegate {
        private let frames: FrameStore
        private let pipeline = ImagePipeline.shared
        private let commandQueue: MTLCommandQueue?
        private let inFlight = DispatchSemaphore(value: 2)

        init(frames: FrameStore) {
            self.frames = frames
            commandQueue = ImagePipeline.shared.device?.makeCommandQueue()
            super.init()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard view.bounds.width > 0, view.bounds.height > 0,
                  let frame = frames.snapshot(),
                  inFlight.wait(timeout: .now()) == .success else { return }
            // Bound texture work even on high-density iPhones.
            let screenScale = view.window?.screen.scale ?? 2
            let scale = min(screenScale, 1440 / max(view.bounds.width, view.bounds.height))
            let size = CGSize(width: max(1, floor(view.bounds.width * scale)),
                              height: max(1, floor(view.bounds.height * scale)))
            if view.drawableSize != size { view.drawableSize = size }
            guard let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue?.makeCommandBuffer() else {
                inFlight.signal()
                return
            }
            // Process at screen resolution to keep the live pipeline inexpensive.
            var source = CIImage(cvPixelBuffer: frame.pixelBuffer,
                                 options: [.colorSpace: pipeline.colorSpace])
            let downsample = min(1, 1440 / max(source.extent.width, source.extent.height))
            if downsample < 1 {
                source = source.transformed(by: CGAffineTransform(scaleX: downsample, y: downsample))
            }
            let filtered = pipeline.process(source, recipe: frame.recipe, stack: frame.stack)
            let extent = filtered.extent
            let fit = max(size.width / extent.width, size.height / extent.height)
            let translated = filtered.transformed(by: CGAffineTransform(
                translationX: -extent.minX, y: -extent.minY))
                .transformed(by: CGAffineTransform(scaleX: fit, y: fit))
                .transformed(by: CGAffineTransform(
                    translationX: (size.width - extent.width * fit) / 2,
                    y: (size.height - extent.height * fit) / 2))
            pipeline.context.render(translated, to: drawable.texture, commandBuffer: commandBuffer,
                                    bounds: CGRect(origin: .zero, size: size),
                                    colorSpace: pipeline.colorSpace)
            let semaphore = inFlight
            // Retain the CVPixelBuffer until the GPU finishes reading its backing IOSurface.
            commandBuffer.addCompletedHandler { _ in
                withExtendedLifetime(frame.pixelBuffer) { _ = semaphore.signal() }
            }
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}
