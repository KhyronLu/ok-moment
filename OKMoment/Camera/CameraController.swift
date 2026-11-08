import AVFoundation
import Combine
import Foundation
import QuartzCore

final class CameraController: NSObject, ObservableObject {
    let session = AVCaptureSession()
    @Published private(set) var isRunning = false
    @Published private(set) var permissionDenied = false
    @Published private(set) var isRotationReady = false
    @Published private(set) var message: String?
    var onFrame: ((CVPixelBuffer) -> Void)?
    @MainActor var onPreviewRotation: ((CGFloat) -> Void)?
    @MainActor private var rotationDevice: AVCaptureDevice?
    @MainActor private weak var previewLayer: CALayer?
    @MainActor private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    @MainActor private var rotationObservations: [NSKeyValueObservation] = []
    @MainActor private var latestAngles: (preview: CGFloat, capture: CGFloat)?
    private let sessionQueue = DispatchQueue(label: "com.okmoment.camera.session")
    private let videoQueue = DispatchQueue(label: "com.okmoment.camera.frames", qos: .userInteractive)
    private let photoOutput = AVCapturePhotoOutput()
    private var configured = false
    private var wantsRunning = false
    private var rotationReadyForCapture = false // sessionQueue only
    private var photoHandler: ((Result<Data, Error>) -> Void)?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted),
            name: AVCaptureSession.wasInterruptedNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(interruptionEnded),
            name: AVCaptureSession.interruptionEndedNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(runtimeError(_:)),
            name: AVCaptureSession.runtimeErrorNotification, object: session)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func start() {
        sessionQueue.async { self.wantsRunning = true }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted { self?.configureAndStart() } else { self?.denyPermission() }
            }
        default: denyPermission()
        }
    }

    func stop() {
        sessionQueue.async {
            self.wantsRunning = false
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.isRunning = false }
        }
    }

    private func denyPermission() {
        DispatchQueue.main.async {
            self.permissionDenied = true
            self.message = "允许相机权限后，才能实时取景和拍照。照片与参数只保存在本机。"
        }
    }

    private func configureAndStart() {
        sessionQueue.async {
            guard self.wantsRunning else { return }
            do {
                if !self.configured { try self.configure() }
                if !self.session.isRunning { self.session.startRunning() }
                DispatchQueue.main.async {
                    self.isRunning = self.session.isRunning
                    self.permissionDenied = false
                    self.message = nil
                    self.refreshRotationAngles()
                }
            } catch { self.report(error.localizedDescription) }
        }
    }

    private func configure() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        // Retry-safe if device configuration was interrupted or failed midway.
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CameraError.unavailable
        }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError.unavailable }
        session.addInput(input)
        let video = AVCaptureVideoDataOutput()
        video.alwaysDiscardsLateVideoFrames = true
        video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:
            kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        video.setSampleBufferDelegate(self, queue: videoQueue)
        guard session.canAddOutput(video), session.canAddOutput(photoOutput) else {
            throw CameraError.unavailable
        }
        session.addOutput(video)
        session.addOutput(photoOutput)
        // The custom CI/Metal preview applies the coordinator's angle once. Keep
        // camera buffers in native sensor orientation, without per-frame rotation.
        guard let videoConnection = video.connection(with: .video),
              videoConnection.isVideoRotationAngleSupported(0) else { throw CameraError.unavailable }
        videoConnection.videoRotationAngle = 0
        for connection in [video.connection(with: .video), photoOutput.connection(with: .video)] {
            if let connection, connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = false
            }
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
            for (label, output) in [("video", video as AVCaptureOutput), ("photo", photoOutput as AVCaptureOutput)] {
                if let connection = output.connection(with: .video) {
                    print("OK_ORIENTATION \(label) angle=\(connection.videoRotationAngle) mirror=\(connection.isVideoMirrored)")
                }
            }
        }
        #endif
        photoOutput.maxPhotoQualityPrioritization = .balanced
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        if device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }) {
            device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        }
        configured = true
        DispatchQueue.main.async {
            self.rotationDevice = device
            self.rebuildRotationCoordinator()
        }
    }

    /// Called only after the MTKView has joined a window. Repeated calls for the
    /// same layer refresh geometry-dependent angles after layout/fold transitions.
    @MainActor func setPreviewLayer(_ layer: CALayer?) {
        if previewLayer === layer {
            if rotationCoordinator == nil { rebuildRotationCoordinator() }
            else { refreshRotationAngles() }
            return
        }
        previewLayer = layer
        rebuildRotationCoordinator()
    }

    @MainActor private func rebuildRotationCoordinator() {
        rotationObservations.forEach { $0.invalidate() }
        rotationObservations.removeAll()
        rotationCoordinator = nil
        latestAngles = nil
        guard let device = rotationDevice, let layer = previewLayer,
              layer.superlayer != nil else {
            refreshRotationAngles()
            return
        }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        rotationCoordinator = coordinator
        refreshRotationAngles()
        let preview = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: .new) { [weak self, weak coordinator] _, _ in
            // AVFoundation explicitly delivers these observations on the main queue.
            MainActor.assumeIsolated {
                guard let self, self.rotationCoordinator === coordinator else { return }
                self.refreshRotationAngles()
            }
        }
        let capture = coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: .new) { [weak self, weak coordinator] _, _ in
            MainActor.assumeIsolated {
                guard let self, self.rotationCoordinator === coordinator else { return }
                self.refreshRotationAngles()
            }
        }
        rotationObservations = [preview, capture]
    }

    @MainActor private func refreshRotationAngles() {
        guard let coordinator = rotationCoordinator, let layer = previewLayer,
              layer.superlayer != nil, coordinator.previewLayer === layer else {
            latestAngles = nil
            setRotationReady(false)
            return
        }
        let previewAngle = coordinator.videoRotationAngleForHorizonLevelPreview
        let captureAngle = coordinator.videoRotationAngleForHorizonLevelCapture
        guard previewAngle.isFinite, captureAngle.isFinite else {
            latestAngles = nil
            setRotationReady(false)
            return
        }
        let angles = (preview: ImagePipeline.normalizedRightAngle(previewAngle),
                      capture: ImagePipeline.normalizedRightAngle(captureAngle))
        let changed = latestAngles?.preview != angles.preview || latestAngles?.capture != angles.capture
        latestAngles = angles
        setRotationReady(true)
        // Publish even when unchanged: a newly attached FrameStore callback needs
        // the current angle before its first frame, without another device rotation.
        onPreviewRotation?(angles.preview)
        #if DEBUG
        if changed, ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
            print("OK_ORIENTATION layerBound=true preview=\(angles.preview) capture=\(angles.capture) bounds=\(layer.bounds)")
            fflush(stdout)
        }
        #endif
    }

    @MainActor private func setRotationReady(_ ready: Bool) {
        // Layout refreshes may repeat the same state. Publishing it again would
        // trigger another SwiftUI layout and potentially a feedback loop.
        guard isRotationReady != ready else { return }
        isRotationReady = ready
        sessionQueue.async { self.rotationReadyForCapture = ready }
        #if DEBUG
        if !ready, ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
            print("OK_ORIENTATION layerBound=false rotationReady=false")
            fflush(stdout)
        }
        #endif
    }

    /// Freeze both values together on the main actor before making the capture stack.
    /// A nil/unattached preview layer is not interpreted as a valid zero-degree angle.
    @MainActor func captureAngles() throws -> (preview: CGFloat, capture: CGFloat) {
        refreshRotationAngles()
        guard isRotationReady, let latestAngles else { throw CameraError.notReady }
        return latestAngles
    }

    func capture(rotationAngle: CGFloat, completion: @escaping (Result<Data, Error>) -> Void) {
        sessionQueue.async {
            guard self.session.isRunning, self.photoHandler == nil, self.rotationReadyForCapture,
                  rotationAngle.isFinite, let connection = self.photoOutput.connection(with: .video),
                  connection.isVideoRotationAngleSupported(rotationAngle) else {
                DispatchQueue.main.async { completion(.failure(CameraError.notReady)) }
                return
            }
            // This is the angle frozen at the shutter, not a later KVO value.
            connection.videoRotationAngle = rotationAngle
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
                print("OK_ORIENTATION shutterPhotoAngle=\(connection.videoRotationAngle)")
                fflush(stdout)
            }
            #endif
            self.photoHandler = completion
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            settings.flashMode = .off
            settings.photoQualityPrioritization = .balanced
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    @objc private func interrupted() {
        DispatchQueue.main.async {
            self.isRunning = false
            self.message = "相机暂时被占用，返回后将自动恢复。"
        }
    }
    @objc private func interruptionEnded() { configureAndStart() }
    @objc private func runtimeError(_ note: Notification) {
        if let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError,
           error.code == .mediaServicesWereReset { configureAndStart() }
        else { report("相机暂时不可用，请重试。") }
    }
    private func report(_ text: String) {
        DispatchQueue.main.async { self.isRunning = false; self.message = text }
    }
}

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        onFrame?(buffer)
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let result: Result<Data, Error>
        if let error { result = .failure(error) }
        else if let data = photo.fileDataRepresentation() { result = .success(data) }
        else { result = .failure(CameraError.invalidPhoto) }
        finishCapture(result)
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error { finishCapture(.failure(error)) }
    }
    private func finishCapture(_ result: Result<Data, Error>) {
        sessionQueue.async {
            let handler = self.photoHandler
            self.photoHandler = nil
            DispatchQueue.main.async { handler?(result) }
        }
    }
}

enum CameraError: LocalizedError {
    case unavailable, notReady, invalidPhoto
    var errorDescription: String? {
        switch self {
        case .unavailable: return "没有可用的后置相机。请在 iPhone 真机上拍摄。"
        case .notReady: return "相机尚未就绪，请稍后重试。"
        case .invalidPhoto: return "未能读取照片，请重拍。"
        }
    }
}
