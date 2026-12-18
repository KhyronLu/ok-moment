#if canImport(UIKit)
import CoreImage
import MetalKit
import SwiftUI

/// Secondary lightweight MTKView that reads the shared FrameStore and renders the
/// same live film recipe onto iPhone Duo's outer cover screen via iOS 27.1+
/// `CameraCaptureAccessory`. Never registers a RotationCoordinator or alters
/// the primary preview's DEC-014 connection orientation path.
struct OuterDisplayPreviewView: UIViewRepresentable {
    let frames: FrameStore
    var isActive: Bool
    var mirrored: Bool = true

    func makeCoordinator() -> Renderer { Renderer(frames: frames) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: ImagePipeline.shared.device)
        view.delegate = context.coordinator
        context.coordinator.setActive(isActive)
        view.framebufferOnly = false
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 24
        view.enableSetNeedsDisplay = false
        view.isPaused = !isActive
        view.autoResizeDrawable = false
        view.backgroundColor = .black
        view.isOpaque = true
        view.transform = mirrored ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.setActive(isActive)
        uiView.isPaused = !isActive
        let desired = mirrored ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        if uiView.transform != desired { uiView.transform = desired }
    }

    static func dismantleUIView(_ uiView: MTKView, coordinator: Renderer) {
        coordinator.setActive(false)
        uiView.isPaused = true
        uiView.delegate = nil
    }

    final class Renderer: NSObject, MTKViewDelegate {
        private let frames: FrameStore
        private let consumerID = UUID()
        func setActive(_ value: Bool) { frames.setAccessory(consumerID, active: value) }
        deinit { setActive(false) }
        private let pipeline = ImagePipeline.shared
        private let commandQueue: MTLCommandQueue?
        private let inFlight = DispatchSemaphore(value: 1)

        init(frames: FrameStore) {
            self.frames = frames
            commandQueue = ImagePipeline.shared.device?.makeCommandQueue()
            super.init()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard view.bounds.width > 0, view.bounds.height > 0,
                  let frame = frames.accessoryFrame(),
                  inFlight.wait(timeout: .now()) == .success else { return }
            if view.preferredFramesPerSecond != frame.quality.coverFPS {
                view.preferredFramesPerSecond = frame.quality.coverFPS
            }
            let screenScale = view.window?.screen.scale ?? 2
            let scale = min(screenScale, frame.quality.coverDimension / max(view.bounds.width, view.bounds.height))
            let size = CGSize(width: max(1, floor(view.bounds.width * scale)),
                              height: max(1, floor(view.bounds.height * scale)))
            if view.drawableSize != size { view.drawableSize = size }
            guard let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue?.makeCommandBuffer() else {
                inFlight.signal()
                return
            }
            // Only completed GPU work is shared. No second camera conversion or film pass.
            let filtered = frame.output.image
            do {
                try pipeline.renderPreview(filtered, to: drawable.texture, commandBuffer: commandBuffer)
            } catch {
                inFlight.signal()
                return
            }
            let semaphore = inFlight
            commandBuffer.addCompletedHandler { _ in
                withExtendedLifetime(frame.output) { _ = semaphore.signal() }
            }
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}

/// Content shown on iPhone Duo's outer screen when dual-screen preview is enabled.
/// Shows the mirrored live filtered feed, active film stock badge, and countdown timer.
struct DuoOuterCaptureView: View {
    let frames: FrameStore
    let poseDirector: PoseDirectorMonitor
    let isActive: Bool
    let isDemo: Bool
    let demoImage: UIImage?
    let recipeShortCode: String
    let recipeSwatch: Color
    let countdownRemaining: Int?
    let shutterFlash: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if isDemo, let demoImage {
                Image(uiImage: demoImage)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(x: -1, y: 1)
                    .ignoresSafeArea()
            } else {
                OuterDisplayPreviewView(frames: frames, isActive: isActive, mirrored: true)
                    .ignoresSafeArea()
            }

            if shutterFlash {
                Color.black.opacity(0.85).ignoresSafeArea()
            }

            DuoOuterPoseDirectorOverlay(monitor: poseDirector)

            if let remaining = countdownRemaining {
                Text("\(remaining)")
                    .font(.system(size: 88, weight: .light, design: .serif).monospacedDigit())
                    .foregroundStyle(CameraPalette.accent)
                    .frame(width: 140, height: 140)
                    .background(.black.opacity(0.55), in: Circle())
                    .overlay(Circle().stroke(CameraPalette.accent.opacity(0.7), lineWidth: 1.5))
            }

            VStack {
                HStack(spacing: 6) {
                    Circle().fill(recipeSwatch).frame(width: 6, height: 6)
                    Text("OK MOMENT · \(recipeShortCode)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.92))
                }
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(.black.opacity(0.5), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.5))
                .padding(.top, 18)
                Spacer()
            }
        }
        .preferredColorScheme(.dark)
    }
}

extension View {
    /// Attaches iOS 27.1+ native `CameraCaptureAccessory` when available (iPhone Duo outer screen).
    /// On iOS 17–27.0 or single-screen iPhones, this cleanly no-ops with zero overhead.
    @ViewBuilder
    func duoOuterCameraPreview(
        isEnabled: Binding<Bool>,
        isAvailable: Binding<Bool>,
        frames: FrameStore,
        poseDirector: PoseDirectorMonitor,
        isActive: Bool,
        isDemo: Bool,
        demoImage: UIImage?,
        recipeShortCode: String,
        recipeSwatch: Color,
        countdownRemaining: Int?,
        shutterFlash: Bool
    ) -> some View {
        if #available(iOS 27.1, *) {
            self.sceneAccessory {
                CameraCaptureAccessory(isEnabled: isEnabled) {
                    DuoOuterCaptureView(
                        frames: frames,
                        poseDirector: poseDirector,
                        isActive: isActive && isEnabled.wrappedValue,
                        isDemo: isDemo,
                        demoImage: demoImage,
                        recipeShortCode: recipeShortCode,
                        recipeSwatch: recipeSwatch,
                        countdownRemaining: countdownRemaining,
                        shutterFlash: shutterFlash
                    )
                }
                .onAvailabilityChange { available in
                    isAvailable.wrappedValue = available
                    if !available && isEnabled.wrappedValue {
                        isEnabled.wrappedValue = false
                    }
                }
            }
        } else {
            self
        }
    }
}
#endif
