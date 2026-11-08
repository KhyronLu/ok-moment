import AVFoundation
import Combine
import Foundation
import QuartzCore

/// Display factors are relative to the wide camera's 1× field of view, not the
/// virtual capture device's raw videoZoomFactor (whose native view may be ultra-wide).
struct CameraZoomOption: Identifiable, Equatable {
    let id: String
    let title: String
    let displayFactor: CGFloat
    let videoZoomFactor: CGFloat
    let isUltraWide: Bool

    /// The three states share one main-camera button; 2× remains independent.
    var isMainCamera: Bool { ["wide", "wide35", "wide50"].contains(id) }
}

final class CameraController: NSObject, ObservableObject {
    // Stage 1 gate. Keep native-only capture until portrait preview is verified.
    static let usesNativePreview = true
    let session = AVCaptureSession()
    @Published private(set) var isRunning = false
    @Published private(set) var permissionDenied = false
    @Published private(set) var isRotationReady = false
    @Published private(set) var message: String?
    @Published private(set) var availableZoomOptions: [CameraZoomOption] = []
    @Published private(set) var selectedZoomID = "wide"
    @Published private(set) var currentDisplayZoomFactor: CGFloat = 1
    @Published private(set) var isSwitchingZoom = false
    @Published private(set) var zoomError: String?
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
    // These fields, configuration, and photo/zoom exclusion live on sessionQueue.
    private var photoCaptureInFlight = false
    private var zoomDevice: AVCaptureDevice?
    private var zoomObservations: [NSKeyValueObservation] = []
    private var requestedZoomID = "wide" // sessionQueue only; distinct labels can share a raw factor
    private var zoomRampInFlight = false // sessionQueue only; blocks shutters through ramp completion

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
            self.cancelZoomRamp()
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
                self.synchronizeZoomRamp()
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
        guard let device = Self.rearDevice() else {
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
        if !Self.usesNativePreview {
            guard session.canAddOutput(video) else { throw CameraError.unavailable }
            session.addOutput(video)
        }
        guard session.canAddOutput(photoOutput) else { throw CameraError.unavailable }
        session.addOutput(photoOutput)
        // The custom CI/Metal preview applies the coordinator's angle once. Keep
        // camera buffers in native sensor orientation, without per-frame rotation.
        if let videoConnection = video.connection(with: .video) {
            guard videoConnection.isVideoRotationAngleSupported(0) else { throw CameraError.unavailable }
            videoConnection.videoRotationAngle = 0
        }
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
        try configureZoom(device) // device remains locked by configure()
        configured = true
        DispatchQueue.main.async {
            self.rotationDevice = device
            self.rebuildRotationCoordinator()
        }
    }

    // Prefer the virtual device so AVFoundation coordinates physical cameras
    // without tearing down the session, its outputs, or the rotation coordinator.
    private static func rearDevice() -> AVCaptureDevice? {
        for type: AVCaptureDevice.DeviceType in [.builtInDualWideCamera, .builtInTripleCamera, .builtInWideAngleCamera] {
            if let device = AVCaptureDevice.default(type, for: .video, position: .back),
               displayMultiplier(for: device) != nil {
                return device
            }
        }
        return nil
    }

    private static func nativeZoomFactor(for type: AVCaptureDevice.DeviceType,
                                         in device: AVCaptureDevice) -> CGFloat? {
        guard device.isVirtualDevice else { return device.deviceType == type ? 1 : nil }
        guard let index = device.constituentDevices.firstIndex(where: { $0.deviceType == type }) else { return nil }
        if index == 0 { return 1 }
        let factors = device.virtualDeviceSwitchOverVideoZoomFactors
        guard index - 1 < factors.count else { return nil }
        let value = CGFloat(truncating: factors[index - 1])
        return value.isFinite && value >= 1 ? value : nil
    }

    private static func displayMultiplier(for device: AVCaptureDevice) -> CGFloat? {
        if #available(iOS 18.0, *) {
            let multiplier = device.displayVideoZoomFactorMultiplier
            if multiplier.isFinite, multiplier > 0 { return multiplier }
        }
        // iOS 17: switch-over factors correspond, in order, to each next
        // constituent's full field of view. Never assume ultra-wide means 0.5×.
        guard let wide = nativeZoomFactor(for: .builtInWideAngleCamera, in: device) else { return nil }
        return 1 / wide
    }

    /// Pure mapping for UI/tests. 2× is allowed to be digital; it is not advertised
    /// as an optical lens. Only the real ultra-wide constituent creates that option.
    static func zoomOptions(displayMultiplier: CGFloat, ultraWideVideoZoomFactor: CGFloat?,
                            minimum: CGFloat, maximum: CGFloat,
                            wideNominalFocalLength: CGFloat? = nil,
                            wideVideoZoomFactor: CGFloat? = nil) -> [CameraZoomOption] {
        guard displayMultiplier.isFinite, displayMultiplier > 0,
              minimum.isFinite, maximum.isFinite, minimum >= 1, maximum >= minimum else { return [] }
        var options: [CameraZoomOption] = []
        func append(id: String, factor: CGFloat, raw: CGFloat, ultraWide: Bool, title: String? = nil) {
            guard factor.isFinite, factor > 0, raw.isFinite, raw >= minimum, raw <= maximum else { return }
            options.append(CameraZoomOption(id: id, title: title ?? String(format: "%.2g×", Double(factor)), displayFactor: factor,
                                            videoZoomFactor: raw, isUltraWide: ultraWide))
        }
        if let raw = ultraWideVideoZoomFactor, raw.isFinite,
           raw * displayMultiplier < 1 {
            append(id: "ultraWide", factor: raw * displayMultiplier, raw: raw, ultraWide: true)
        }
        append(id: "wide", factor: 1, raw: 1 / displayMultiplier, ultraWide: false)
        // Nominal focal length belongs to the physical wide lens. Virtual-device
        // nominal is 0, and its raw 1× can be ultra-wide. Never hard-code 24/26mm.
        let wideRaw = wideVideoZoomFactor ?? 1 / displayMultiplier
        if options.contains(where: { $0.id == "wide" }),
           let nominal = wideNominalFocalLength, nominal.isFinite, nominal > 0,
           wideRaw.isFinite, wideRaw >= minimum, wideRaw <= maximum {
            for focal: CGFloat in [35, 50] where focal > nominal {
                let raw = wideRaw * focal / nominal
                append(id: "wide\(Int(focal))", factor: raw * displayMultiplier, raw: raw,
                       ultraWide: false, title: "\(Int(focal))mm")
            }
        }
        append(id: "two", factor: 2, raw: 2 / displayMultiplier, ultraWide: false)
        return options
    }

    /// Missing/invalid nominal metadata on iOS 17–25 yields only honest × labels.
    private static func wideNominalFocalLength(for device: AVCaptureDevice) -> CGFloat? {
        guard #available(iOS 26.0, *) else { return nil }
        let wide = device.isVirtualDevice
            ? device.constituentDevices.first(where: { $0.deviceType == .builtInWideAngleCamera })
            : (device.deviceType == .builtInWideAngleCamera ? device : nil)
        guard let wide else { return nil }
        let value = CGFloat(wide.nominalFocalLengthIn35mmFilm)
        return value.isFinite && value > 0 ? value : nil
    }

    static func nextMainCameraZoomOption(in options: [CameraZoomOption], selectedID: String) -> CameraZoomOption? {
        let cycle = options.filter(\.isMainCamera)
        guard !cycle.isEmpty else { return nil }
        guard let current = cycle.firstIndex(where: { $0.id == selectedID }) else { return cycle.first }
        return cycle[(current + 1) % cycle.count]
    }

    /// AVFoundation scales zoom by 2^(rate * seconds) and smooths acceleration.
    /// Aim for roughly 0.25s of constant-rate travel, bounded for tiny/large jumps.
    /// These are our interaction settings, not Apple's private Camera timings.
    static func zoomRampRate(from current: CGFloat, to target: CGFloat) -> Float? {
        guard current.isFinite, target.isFinite, current >= 1, target >= 1 else { return nil }
        let distance = abs(log2(Double(target)) - log2(Double(current)))
        guard distance > 0.000001 else { return nil } // Same raw factor can have two labels.
        return Float(min(4, max(0.5, distance / 0.25)))
    }

    @MainActor var mainCameraZoomOptions: [CameraZoomOption] {
        availableZoomOptions.filter(\.isMainCamera)
    }

    @MainActor func nextMainCameraZoomOption() -> CameraZoomOption? {
        Self.nextMainCameraZoomOption(in: availableZoomOptions, selectedID: selectedZoomID)
    }

    private static func zoomOptions(for device: AVCaptureDevice) -> [CameraZoomOption] {
        guard let multiplier = displayMultiplier(for: device) else { return [] }
        return zoomOptions(displayMultiplier: multiplier,
            ultraWideVideoZoomFactor: nativeZoomFactor(for: .builtInUltraWideCamera, in: device),
            minimum: device.minAvailableVideoZoomFactor,
            maximum: min(device.maxAvailableVideoZoomFactor, device.activeFormat.videoMaxZoomFactor),
            wideNominalFocalLength: wideNominalFocalLength(for: device),
            wideVideoZoomFactor: nativeZoomFactor(for: .builtInWideAngleCamera, in: device))
    }

    private func configureZoom(_ device: AVCaptureDevice) throws {
        guard let wide = Self.zoomOptions(for: device).first(where: { $0.id == "wide" }) else {
            throw CameraError.unavailable
        }
        device.videoZoomFactor = wide.videoZoomFactor
        requestedZoomID = wide.id
        zoomDevice = device
        zoomObservations.forEach { $0.invalidate() }
        zoomObservations = [
            device.observe(\.minAvailableVideoZoomFactor, options: .new) { [weak self] _, _ in
                self?.refreshZoomOptions()
            },
            device.observe(\.maxAvailableVideoZoomFactor, options: .new) { [weak self] _, _ in
                self?.refreshZoomOptions()
            },
            device.observe(\.isRampingVideoZoom, options: .new) { [weak self] _, _ in
                self?.refreshZoomOptions()
            },
            device.observe(\.videoZoomFactor, options: .new) { [weak self] _, _ in
                self?.refreshZoomOptions()
            }
        ]
        if #available(iOS 18.0, *) {
            zoomObservations.append(device.observe(\.displayVideoZoomFactorMultiplier, options: .new) { [weak self] _, _ in
                self?.refreshZoomOptions()
            })
        }
        publishZoomState(device)
    }

    private func refreshZoomOptions() {
        sessionQueue.async { [weak self] in
            self?.synchronizeZoomRamp()
        }
    }

    /// KVO callbacks may arrive off-queue or after cancellation. Read current
    /// device/session state here rather than applying an obsolete observed value.
    private func synchronizeZoomRamp() {
        guard let device = zoomDevice else { return }
        zoomRampInFlight = wantsRunning && session.isRunning && !session.isInterrupted && device.isRampingVideoZoom
        publishZoomState(device)
    }

    /// Called on sessionQueue before stopping or recovering an interrupted session.
    /// Cancellation eases out; it need not reach the requested target. Paused
    /// capture must not leave the UI waiting for frames that cannot arrive.
    private func cancelZoomRamp() {
        guard let device = zoomDevice else { return }
        do {
            try device.lockForConfiguration()
            device.cancelVideoZoomRamp()
            device.unlockForConfiguration()
        } catch {
            DispatchQueue.main.async { self.zoomError = "停止变焦失败：\(error.localizedDescription)" }
        }
        zoomRampInFlight = false
        publishZoomState(device)
    }

    private func publishZoomState(_ device: AVCaptureDevice) {
        let options = Self.zoomOptions(for: device)
        let raw = device.videoZoomFactor
        let multiplier = Self.displayMultiplier(for: device) ?? 1
        let display = raw * multiplier
        let matching = options.filter { abs($0.videoZoomFactor - raw) < 0.001 }
        let switching = zoomRampInFlight
        // Highlight the destination immediately while keeping the numerical
        // display tied to actual hardware. A cancelled mid-ramp value is no preset.
        let selected = switching && options.contains(where: { $0.id == requestedZoomID })
            ? requestedZoomID
            : matching.first(where: { $0.id == requestedZoomID })?.id ?? matching.first?.id ?? ""
        DispatchQueue.main.async {
            self.availableZoomOptions = options
            self.selectedZoomID = selected
            self.currentDisplayZoomFactor = display
            self.isSwitchingZoom = switching
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
            let labels = options.map { "\($0.id):\($0.displayFactor)x(raw=\($0.videoZoomFactor))" }.joined(separator: ",")
            print("OK_ZOOM device=\(device.deviceType.rawValue) raw=\(raw) display=\(display) multiplier=\(multiplier) wideNominalMM=\(Self.wideNominalFocalLength(for: device) ?? 0) options=[\(labels)]")
            fflush(stdout)
        }
        #endif
    }

    @MainActor func clearZoomError() { zoomError = nil }

    @MainActor func selectZoom(_ option: CameraZoomOption) {
        guard isRunning, !isSwitchingZoom, availableZoomOptions.contains(option),
              selectedZoomID != option.id else { return }
        isSwitchingZoom = true
        zoomError = nil
        sessionQueue.async {
            guard self.wantsRunning, self.session.isRunning, !self.session.isInterrupted,
                  !self.photoCaptureInFlight, !self.zoomRampInFlight,
                  let device = self.zoomDevice, !device.isRampingVideoZoom else {
                self.synchronizeZoomRamp()
                if self.zoomDevice == nil { DispatchQueue.main.async { self.isSwitchingZoom = false } }
                return
            }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                // Recompute after acquiring the lock: available bounds and the
                // display multiplier can change after the UI rendered its options.
                guard let current = Self.zoomOptions(for: device).first(where: { $0.id == option.id }) else {
                    throw CameraError.zoomUnavailable
                }
                self.requestedZoomID = current.id
                if let rate = Self.zoomRampRate(from: device.videoZoomFactor, to: current.videoZoomFactor) {
                    self.zoomRampInFlight = true
                    device.ramp(toVideoZoomFactor: current.videoZoomFactor, withRate: rate)
                    // An already-completed/no-op ramp need not await another KVO.
                    self.zoomRampInFlight = device.isRampingVideoZoom
                }
                self.publishZoomState(device)
            } catch {
                self.synchronizeZoomRamp()
                DispatchQueue.main.async { self.zoomError = "倍率切换失败：\(error.localizedDescription)" }
            }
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
        let horizonPreviewAngle = coordinator.videoRotationAngleForHorizonLevelPreview
        let previewAngle = horizonPreviewAngle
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
            guard self.session.isRunning, self.photoHandler == nil, !self.photoCaptureInFlight,
                  !self.zoomRampInFlight, self.zoomDevice?.isRampingVideoZoom != true, self.rotationReadyForCapture,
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
            self.photoCaptureInFlight = true
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            settings.flashMode = .off
            settings.photoQualityPrioritization = .balanced
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    @objc private func interrupted() {
        sessionQueue.async { self.cancelZoomRamp() }
        DispatchQueue.main.async {
            self.isRunning = false
            self.message = "相机暂时被占用，返回后将自动恢复。"
        }
    }
    @objc private func interruptionEnded() { configureAndStart() }
    @objc private func runtimeError(_ note: Notification) {
        sessionQueue.async { self.cancelZoomRamp() }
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
        sessionQueue.async {
            // Release exclusion and finish any error atomically, so a new shutter
            // cannot install its handler between this capture's two final actions.
            self.photoCaptureInFlight = false
            if let error {
                let handler = self.photoHandler
                self.photoHandler = nil
                DispatchQueue.main.async { handler?(.failure(error)) }
            }
        }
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
    case unavailable, notReady, invalidPhoto, zoomUnavailable
    var errorDescription: String? {
        switch self {
        case .unavailable: return "没有可用的后置相机。请在 iPhone 真机上拍摄。"
        case .notReady: return "相机尚未就绪，请稍后重试。"
        case .invalidPhoto: return "未能读取照片，请重拍。"
        case .zoomUnavailable: return "当前拍摄配置不支持这个倍率。"
        }
    }
}
