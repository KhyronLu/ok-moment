import AVFoundation
import CoreImage
import MetalKit
import SwiftUI

struct FilteredCameraPreview: UIViewRepresentable {
    let frames: FrameStore
    let session: AVCaptureSession
    let isRunning: Bool
    var isActive = true
    var onConnectionAngle: (UUID, CGFloat?) -> Void
    var onPreviewFrame: (UInt64) -> Void = { _ in }

    func makeCoordinator() -> Renderer { Renderer(frames: frames, onPreviewFrame: onPreviewFrame) }

    func makeUIView(context: Context) -> MTKView {
        let view = PreviewView(frame: .zero, device: ImagePipeline.shared.device)
        view.connect(session, isRunning: isRunning, onAngle: onConnectionAngle)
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
        (uiView as? PreviewView)?.connect(session, isRunning: isRunning, onAngle: onConnectionAngle)
    }

    static func dismantleUIView(_ uiView: MTKView, coordinator: Renderer) {
        uiView.isPaused = true
        uiView.delegate = nil
        (uiView as? PreviewView)?.disconnect()
    }

    /// Match the successful native reference's lifetime: session running first,
    /// actual layer attached to its window second, then the system coordinator.
    /// Its angle goes only to capture connections, never to the image renderer.
    private final class PreviewView: MTKView {
        private var session: AVCaptureSession?
        private var running = false
        private let sourceID = UUID()
        private var onAngle: ((UUID, CGFloat?) -> Void)?
        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var observation: NSKeyValueObservation?
        private var lastAngle: CGFloat?
        private var refreshScheduled = false

        func connect(_ session: AVCaptureSession, isRunning: Bool, onAngle: @escaping (UUID, CGFloat?) -> Void) {
            if self.session !== session || running != isRunning { resetRotation() }
            self.session = session
            running = isRunning
            self.onAngle = onAngle
            scheduleRefresh()
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            resetRotation()
            scheduleRefresh()
        }
        override func layoutSubviews() { super.layoutSubviews(); scheduleRefresh() }
        func disconnect() {
            running = false
            session = nil
            resetRotation()
            scheduleRefresh()
        }
        private func resetRotation() {
            observation?.invalidate()
            observation = nil
            rotation = nil
        }
        private func scheduleRefresh() {
            guard !refreshScheduled else { return }
            refreshScheduled = true
            // Avoid publishing ObservableObject changes from updateUIView/layout.
            DispatchQueue.main.async { [self] in
                refreshScheduled = false
                refresh()
            }
        }
        private func publish(_ angle: CGFloat?) {
            lastAngle = angle
            // The capture session may have restarted at the same angle. The
            // controller deduplicates applied requests, not this display view.
            onAngle?(sourceID, angle)
        }
        private func refresh() {
            guard running, let window,
                  let device = (session?.inputs.first as? AVCaptureDeviceInput)?.device else {
                resetRotation(); publish(nil); return
            }
            var ancestor: CALayer? = layer
            while let current = ancestor, current !== window.layer { ancestor = current.superlayer }
            guard ancestor === window.layer else { resetRotation(); publish(nil); return }
            if rotation == nil {
                let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
                rotation = coordinator
                observation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: .new) { [weak self] _, _ in
                    DispatchQueue.main.async { self?.scheduleRefresh() }
                }
            }
            guard let angle = rotation?.videoRotationAngleForHorizonLevelPreview, angle.isFinite else {
                publish(nil); return
            }
            #if DEBUG
            if angle != lastAngle, ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
                print("OK_DISPLAY system=\(angle) attached=true bounds=\(bounds)")
                fflush(stdout)
            }
            #endif
            publish(angle)
        }
    }

    final class Renderer: NSObject, MTKViewDelegate {
        private let frames: FrameStore
        private let pipeline = ImagePipeline.shared
        private let commandQueue: MTLCommandQueue?
        private let inFlight = DispatchSemaphore(value: 2)
        private let sharedPool = PreviewTexturePool()
        private let onPreviewFrame: (UInt64) -> Void
        #if DEBUG
        let compareCGPreview = ProcessInfo.processInfo.arguments.contains("--compare-cg-preview")
        weak var referencePreview: UIImageView?
        private var lastDiagnosticGeometry: String?
        #endif

        init(frames: FrameStore, onPreviewFrame: @escaping (UInt64) -> Void) {
            self.frames = frames
            self.onPreviewFrame = onPreviewFrame
            commandQueue = ImagePipeline.shared.device?.makeCommandQueue()
            super.init()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard view.bounds.width > 0, view.bounds.height > 0,
                  let frame = frames.snapshot(),
                  inFlight.wait(timeout: .now()) == .success else { return }
            // Bound texture work even on high-density iPhones.
            if view.preferredFramesPerSecond != frame.quality.mainFPS {
                view.preferredFramesPerSecond = frame.quality.mainFPS
            }
            let screenScale = view.window?.screen.scale ?? 2
            let scale = min(screenScale, frame.quality.mainDimension / max(view.bounds.width, view.bounds.height))
            let size = CGSize(width: max(1, floor(view.bounds.width * scale)),
                              height: max(1, floor(view.bounds.height * scale)))
            if view.drawableSize != size { view.drawableSize = size }
            guard let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue?.makeCommandBuffer() else {
                inFlight.signal()
                return
            }
            // Process at screen resolution to keep the live pipeline inexpensive.
            // ColorStyle and original inputs retain camera matrix/transfer attachments, then
            // CI converts to the existing encoded-sRGB working space.
            let options: [CIImageOption: Any] = (frame.recipe.isOriginal || ColorStyleLUTCache.handles(frame.recipe.lutName))
                ? [:] : [.colorSpace: pipeline.colorSpace]
            var source = CIImage(cvPixelBuffer: frame.pixelBuffer, options: options)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
                let geometry = "uprightBuffer=\(source.extent) bounds=\(view.bounds)"
                if geometry != lastDiagnosticGeometry {
                    lastDiagnosticGeometry = geometry
                    print("OK_ORIENTATION \(geometry)")
                    fflush(stdout)
                }
            }
            #endif
            let downsample = min(1, frame.quality.mainDimension / max(source.extent.width, source.extent.height))
            if downsample < 1 {
                source = source.transformed(by: CGAffineTransform(scaleX: downsample, y: downsample))
            }
            // Transition only across an observed physical lens change. Analysis, AI
            // and photo capture keep reading the original frame.
            let transition = frames.transition(for: frame)
            if let transition {
                let prior = CIImage(cvPixelBuffer: transition.buffer, options: options)
                let fitted = pipeline.imageFittedForPreview(prior, size: source.extent.size)
                source = fitted.applyingFilter("CIDissolveTransition", parameters: [
                    kCIInputTargetImageKey: source, kCIInputTimeKey: transition.progress
                ]).cropped(to: source.extent)
            }
            let filtered = pipeline.process(source, recipe: frame.recipe,
                                            stack: frame.quality.displayStack(frame.stack))
            #if DEBUG
            if compareCGPreview {
                if let cgImage = pipeline.context.createCGImage(filtered, from: filtered.extent) {
                    referencePreview?.image = UIImage(cgImage: cgImage)
                }
                inFlight.signal()
                return
            }
            #endif
            let intermediate: PreviewTexturePool.Lease?
            if frame.sharing {
                intermediate = try? sharedPool.encode(filtered, pipeline: pipeline, command: commandBuffer)
            } else {
                sharedPool.reset()
                intermediate = nil
            }
            do {
                try pipeline.renderPreview(intermediate?.image ?? filtered, to: drawable.texture, commandBuffer: commandBuffer)
            } catch {
                // A failed encode must release its slot; the next camera frame can retry.
                inFlight.signal()
                return
            }
            let semaphore = inFlight
            // Retain the CVPixelBuffer until the GPU finishes reading its backing IOSurface.
            let onPreviewFrame = onPreviewFrame
            let store = frames
            commandBuffer.addCompletedHandler { command in
                defer { withExtendedLifetime(transition) { _ = semaphore.signal() } }
                guard command.status == .completed else { return }
                if let intermediate { store.publish(intermediate, for: frame) }
                onPreviewFrame(frame.frameID)
            }
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}
