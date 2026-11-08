import CoreImage
import MetalKit
import SwiftUI

struct FilteredCameraPreview: UIViewRepresentable {
    let frames: FrameStore
    var isActive = true
    var onPreviewLayer: (CALayer?, UIInterfaceOrientation) -> Void = { _, _ in }

    func makeCoordinator() -> Renderer { Renderer(frames: frames) }

    func makeUIView(context: Context) -> MTKView {
        let view = PreviewView(frame: .zero, device: ImagePipeline.shared.device)
        view.layerDidAttach = onPreviewLayer
        view.delegate = context.coordinator
        view.framebufferOnly = false
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 30
        view.enableSetNeedsDisplay = false
        view.isPaused = !isActive
        view.autoResizeDrawable = false
        view.backgroundColor = .black
        view.isOpaque = true
        view.accessibilityLabel = "实时相机预览"
        #if DEBUG
        if context.coordinator.compareCGPreview {
            let reference = UIImageView(frame: view.bounds)
            reference.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            reference.contentMode = .scaleAspectFill
            reference.clipsToBounds = true
            view.addSubview(reference)
            context.coordinator.referencePreview = reference
        }
        #endif
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        uiView.isPaused = !isActive
    }

    static func dismantleUIView(_ uiView: MTKView, coordinator: Renderer) {
        uiView.isPaused = true
        uiView.delegate = nil
        (uiView as? PreviewView)?.layerDidAttach?(nil, .unknown)
        (uiView as? PreviewView)?.layerDidAttach = nil
    }

    /// makeUIView runs before attachment. RotationCoordinator needs the actual
    /// display layer inside a window, including after inner/outer screen changes.
    private final class PreviewView: MTKView {
        var layerDidAttach: ((CALayer?, UIInterfaceOrientation) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            reportAttachment()
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            reportAttachment()
        }
        private func reportAttachment() {
            guard let window, let scene = window.windowScene else {
                layerDidAttach?(nil, .unknown)
                return
            }
            var ancestor: CALayer? = layer
            while let current = ancestor, current !== window.layer { ancestor = current.superlayer }
            guard ancestor === window.layer else {
                layerDidAttach?(nil, .unknown)
                return
            }
            layerDidAttach?(layer, scene.effectiveGeometry.interfaceOrientation)
        }
    }

    final class Renderer: NSObject, MTKViewDelegate {
        private let frames: FrameStore
        private let pipeline = ImagePipeline.shared
        private let commandQueue: MTLCommandQueue?
        private let inFlight = DispatchSemaphore(value: 2)
        #if DEBUG
        let compareCGPreview = ProcessInfo.processInfo.arguments.contains("--compare-cg-preview")
        weak var referencePreview: UIImageView?
        private var lastDiagnosticGeometry: String?
        #endif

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
            // ColorStyle inputs retain camera matrix/transfer attachments, then
            // CI converts to the existing encoded-sRGB working space.
            let options: [CIImageOption: Any] = ColorStyleLUTCache.handles(frame.recipe.lutName)
                ? [:] : [.colorSpace: pipeline.colorSpace]
            var source = CIImage(cvPixelBuffer: frame.pixelBuffer, options: options)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
                let interface = view.window?.windowScene?.effectiveGeometry.interfaceOrientation.rawValue ?? 0
                let geometry = "renderAngle=\(frame.previewRotationAngle) raw=\(source.extent) interface=\(interface) bounds=\(view.bounds) transform=\(view.layer.transform)"
                if geometry != lastDiagnosticGeometry {
                    lastDiagnosticGeometry = geometry
                    print("OK_ORIENTATION \(geometry)")
                    fflush(stdout)
                }
            }
            #endif
            source = pipeline.orientedPreviewSource(source, angle: frame.previewRotationAngle)
            let downsample = min(1, 1440 / max(source.extent.width, source.extent.height))
            if downsample < 1 {
                source = source.transformed(by: CGAffineTransform(scaleX: downsample, y: downsample))
            }
            let filtered = pipeline.process(source, recipe: frame.recipe, stack: frame.stack)
            #if DEBUG
            if compareCGPreview {
                if let cgImage = pipeline.context.createCGImage(filtered, from: filtered.extent) {
                    referencePreview?.image = UIImage(cgImage: cgImage)
                }
                inFlight.signal()
                return
            }
            #endif
            do {
                try pipeline.renderPreview(filtered, to: drawable.texture, commandBuffer: commandBuffer)
            } catch {
                // A failed encode must release its slot; the next camera frame can retry.
                inFlight.signal()
                return
            }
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
