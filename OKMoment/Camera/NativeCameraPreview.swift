import AVFoundation
import SwiftUI

// Debug reference follows Apple's AVCam: system preview layer and its own
// RotationCoordinator, without CI/Metal transforms or filters.
struct NativeCameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let isRunning: Bool
    let frontPreviewMirrored: Bool
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        private var device: AVCaptureDevice?
        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var observations: [NSKeyValueObservation] = []
        private var lastLog = ""
        private var running = false
        private var frontPreviewMirrored = false

        func connect(_ session: AVCaptureSession, isRunning: Bool, frontPreviewMirrored: Bool) {
            self.frontPreviewMirrored = frontPreviewMirrored
            guard isRunning else {
                running = false
                resetRotation()
                return
            }
            let wasRunning = running
            running = true
            // Attach only after configuration has committed and startRunning has
            // completed. Do not bind to a partially configured session/layer.
            if previewLayer.session !== session { previewLayer.session = session }
            let next = (session.inputs.first as? AVCaptureDeviceInput)?.device
            if device !== next || !wasRunning { device = next; resetRotation() }
            refresh()
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            resetRotation()
            refresh()
        }
        override func layoutSubviews() { super.layoutSubviews(); refresh() }
        func disconnect() { running = false; resetRotation(); previewLayer.session = nil; device = nil }
        private func resetRotation() {
            observations.forEach { $0.invalidate() }
            observations = []
            rotation = nil
        }
        private func refresh() {
            guard running, let window, let device, let connection = previewLayer.connection else {
                #if DEBUG
                let status = "waiting window=\(window != nil) device=\(device != nil) connection=\(previewLayer.connection != nil)"
                if status != lastLog { lastLog = status; print("OK_NATIVE \(status)"); fflush(stdout) }
                #endif
                return
            }
            // A non-nil superlayer alone isn't enough; the complete chain must
            // reach the window that is currently displaying this view.
            var ancestor: CALayer? = previewLayer
            while let current = ancestor, current !== window.layer { ancestor = current.superlayer }
            guard ancestor === window.layer else { resetRotation(); return }
            if rotation == nil {
                let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
                rotation = coordinator
                observations = [
                    coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: .new) { [weak self] _, _ in
                        MainActor.assumeIsolated { self?.refresh() }
                    },
                    coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: .new) { [weak self] _, _ in
                        MainActor.assumeIsolated { self?.refresh() }
                    }
                ]
            }
            guard let rotation else { return }
            let angle = rotation.videoRotationAngleForHorizonLevelPreview
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = device.position == .front && frontPreviewMirrored
            }
            #if DEBUG
            let status = "preview=\(angle) applied=\(connection.videoRotationAngle) capture=\(rotation.videoRotationAngleForHorizonLevelCapture) running=\(running) attached=true bounds=\(bounds)"
            if status != lastLog { lastLog = status; print("OK_NATIVE \(status)"); fflush(stdout) }
            #endif
        }
    }
    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.connect(session, isRunning: isRunning, frontPreviewMirrored: frontPreviewMirrored)
        return view
    }
    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.connect(session, isRunning: isRunning, frontPreviewMirrored: frontPreviewMirrored)
    }
    static func dismantleUIView(_ uiView: PreviewView, coordinator: ()) { uiView.disconnect() }
}
