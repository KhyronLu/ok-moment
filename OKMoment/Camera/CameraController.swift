import AVFoundation
import Combine
import Foundation

final class CameraController: NSObject, ObservableObject {
    let session = AVCaptureSession()
    @Published private(set) var isRunning = false
    @Published private(set) var permissionDenied = false
    @Published private(set) var message: String?
    var onFrame: ((CVPixelBuffer) -> Void)?
    private let sessionQueue = DispatchQueue(label: "com.okmoment.camera.session")
    private let videoQueue = DispatchQueue(label: "com.okmoment.camera.frames", qos: .userInteractive)
    private let photoOutput = AVCapturePhotoOutput()
    private var configured = false
    private var wantsRunning = false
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
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
            if #available(iOS 27.0, *) {
                let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
                print("OK_ORIENTATION portraitRecommended=\(coordinator.videoRotationAngleRelative(toDeviceOrientation: .portrait))")
            }
            for (label, output) in [("video", video as AVCaptureOutput), ("photo", photoOutput as AVCaptureOutput)] {
                if let connection = output.connection(with: .video) {
                    print("OK_ORIENTATION \(label) beforeAngle=\(connection.videoRotationAngle) mirror=\(connection.isVideoMirrored) autoMirror=\(connection.automaticallyAdjustsVideoMirroring)")
                }
            }
            fflush(stdout)
        }
        #endif
        for connection in [video.connection(with: .video), photoOutput.connection(with: .video)] {
            if let connection, connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }
        photoOutput.maxPhotoQualityPrioritization = .balanced
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        if device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }) {
            device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        }
        configured = true
    }

    func capture(completion: @escaping (Result<Data, Error>) -> Void) {
        sessionQueue.async {
            guard self.session.isRunning, self.photoHandler == nil else {
                DispatchQueue.main.async { completion(.failure(CameraError.notReady)) }
                return
            }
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
