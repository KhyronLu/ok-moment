import AVFoundation
import Combine
import Foundation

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
    // Native PreviewLayer is a debug reference only. Production uses already-
    // upright buffers; CI/Metal must never apply another camera rotation.
    static var usesNativePreview: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--native-preview")
        #else
        return false
        #endif
    }
    let session = AVCaptureSession()
    @Published private(set) var isRunning = false
    @Published private(set) var isOrientationReady = false
    @Published private(set) var permissionDenied = false
    @Published private(set) var message: String?
    @Published private(set) var position: AVCaptureDevice.Position = .back
    @Published private(set) var isSwitchingCamera = false
    @Published private(set) var cameraSwitchError: String?
    var canSwitchCamera: Bool { Self.frontDevice != nil }
    @Published private(set) var availableZoomOptions: [CameraZoomOption] = []
    @Published private(set) var selectedZoomID = "wide"
    @Published private(set) var currentDisplayZoomFactor: CGFloat = 1
    @Published private(set) var isSwitchingZoom = false
    @Published private(set) var zoomError: String?
    @Published private(set) var exposureBias: Float = 0
    @Published private(set) var exposureBiasRange: ClosedRange<Float> = 0...0
    @Published private(set) var supportsExposureBias = false
    @Published private(set) var supportsFocus = false
    @Published private(set) var supportsMetering = false
    @Published private(set) var focusExposureError: String?
    var onFrame: ((CVPixelBuffer) -> Void)?
    var onFramesInvalidated: (() -> Void)?
    private let sessionQueue = DispatchQueue(label: "com.okmoment.camera.session")
    private let videoQueue = DispatchQueue(label: "com.okmoment.camera.frames", qos: .userInteractive)
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private var connectionAngle: CGFloat? // sessionQueue only; no angle enters CI/Metal
    @MainActor private var requestedAngle: CGFloat?
    @MainActor private var orientationRevision = 0
    @MainActor private var previewSourceID: UUID?
    private var activeFrameRevision: Int? // videoQueue only
    private var receivedFrame = false // videoQueue only
    #if DEBUG
    private var lastFrameDiagnostic = 0.0 // videoQueue only
    #endif
    private var configured = false
    private var sessionPosition: AVCaptureDevice.Position = .back // sessionQueue only
    private var mirrorsFrontPreview = true // sessionQueue only
    private var wantsRunning = false
    private var sessionFailure: String? // sessionQueue; retained until a successful retry
    private var photoHandler: ((Result<Data, Error>) -> Void)?
    private var processedPhoto: Result<Data, Error>? // sessionQueue, delivered after capture finishes
    // These fields, configuration, and photo/zoom exclusion live on sessionQueue.
    private var photoCaptureInFlight = false
    private var captureDimensions: CMVideoDimensions?
    private var zoomDevice: AVCaptureDevice?
    private var zoomObservations: [NSKeyValueObservation] = []
    private var requestedZoomID = "wide" // sessionQueue only; distinct labels can share a raw factor
    private var zoomRampInFlight = false // sessionQueue only; blocks shutters through ramp completion
    private var focusExposureObservations: [NSKeyValueObservation] = []

    override init() {
        super.init()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--start-front"), Self.frontDevice != nil {
            sessionPosition = .front
            position = .front
        }
        #endif
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
            name: AVCaptureSession.wasInterruptedNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(sessionDidStart),
            name: AVCaptureSession.didStartRunningNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(sessionDidStop),
            name: AVCaptureSession.didStopRunningNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(interruptionEnded),
            name: AVCaptureSession.interruptionEndedNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(runtimeError(_:)),
            name: AVCaptureSession.runtimeErrorNotification, object: session)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func start() {
        sessionQueue.async {
            self.wantsRunning = true
            self.logSessionEvent("start-request")
        }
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
            self.connectionAngle = nil
            self.invalidateFrames()
            self.cancelZoomRamp()
            if self.session.isRunning { self.session.stopRunning() }
            self.synchronizeSessionState(event: "stop-request")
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
                guard !self.session.isInterrupted else {
                    self.synchronizeSessionState(event: "start-deferred-interrupted")
                    return
                }
                let didStart = !self.session.isRunning
                if didStart {
                    self.connectionAngle = nil
                    self.session.startRunning()
                }
                self.synchronizeZoomRamp()
                // Resume reads actual device state; never replay a touch/drag
                // queued while capture was paused or invent a persisted EV.
                if let device = self.zoomDevice { self.publishFocusExposureState(device) }
                // startRunning reports failure through a notification, not throw.
                // Never erase that failure merely because this method returned.
                if !self.session.isRunning && !self.session.isInterrupted && self.sessionFailure == nil {
                    self.sessionFailure = "相机启动失败，请点重试恢复取景。"
                }
                self.synchronizeSessionState(event: "start-returned", clearFailureIfRunning: true,
                                             resetConnection: didStart)
            } catch {
                self.sessionFailure = error.localizedDescription
                self.synchronizeSessionState(event: "configuration-failed")
            }
        }
    }

    /// Called only on sessionQueue. Notification callbacks use the current state,
    /// so a delayed stop event cannot mark an already restarted session stopped.
    private func synchronizeSessionState(event: String, clearFailureIfRunning: Bool = false,
                                         resetConnection: Bool = false) {
        let actualRunning = session.isRunning
        let interrupted = session.isInterrupted
        if clearFailureIfRunning && actualRunning && !interrupted { sessionFailure = nil }
        let running = wantsRunning && actualRunning && !interrupted && sessionFailure == nil
        let status: String?
        if !wantsRunning { status = nil } // Normal tab/background stop is not an error.
        else if interrupted { status = "相机暂时被占用，结束占用后将恢复取景。" }
        else if let sessionFailure { status = sessionFailure }
        else if !actualRunning { status = "相机会话已停止，请点重试恢复取景。" }
        else { status = nil }
        if !running {
            connectionAngle = nil
            invalidateFrames()
        }
        logSessionEvent(event)
        DispatchQueue.main.async {
            if resetConnection || !running || !self.isRunning { self.setConnectionAngle(nil) }
            self.isRunning = running
            if running { self.permissionDenied = false }
            self.message = status
        }
    }

    private func logSessionEvent(_ event: String) {
        #if DEBUG
        let angle = connectionAngle.map { String(describing: $0) } ?? "nil"
        print("OK_SESSION event=\(event) wants=\(wantsRunning) running=\(session.isRunning) interrupted=\(session.isInterrupted) configured=\(configured) angle=\(angle) failure=\(sessionFailure != nil)")
        fflush(stdout)
        #endif
    }

    private func configure() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        // Retry-safe if device configuration was interrupted or failed midway.
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        guard let device = sessionPosition == .front ? Self.frontDevice : Self.rearDevice() else {
            throw CameraError.unavailable
        }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError.unavailable }
        session.addInput(input)
        #if DEBUG
        // Isolate the system preview from photo/video outputs and zoom settings.
        if Self.usesNativePreview && ProcessInfo.processInfo.arguments.contains("--camera-minimal") {
            configured = true
            return
        }
        #endif
        let video = videoOutput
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
        // Do not assume a sensor mounting angle. The attached display layer
        // supplies the system angle after the session is running.
        connectionAngle = nil
        configureMirroring(for: device.position)
        photoOutput.maxPhotoQualityPrioritization = .balanced
        try configureDevice(device)
        configured = true
    }

    private func configureMirroring(for position: AVCaptureDevice.Position) {
        configurePreviewMirroring(for: position)
        if let photo = photoOutput.connection(with: .video), photo.isVideoMirroringSupported {
            photo.automaticallyAdjustsVideoMirroring = false
            photo.isVideoMirrored = false
        }
    }

    private func configurePreviewMirroring(for position: AVCaptureDevice.Position) {
        guard let video = videoOutput.connection(with: .video), video.isVideoMirroringSupported else { return }
        video.automaticallyAdjustsVideoMirroring = false
        video.isVideoMirrored = position == .front && mirrorsFrontPreview
    }

    func setFrontPreviewMirrored(_ enabled: Bool) {
        sessionQueue.async {
            guard self.mirrorsFrontPreview != enabled else { return }
            self.mirrorsFrontPreview = enabled
            guard self.sessionPosition == .front else { return }
            self.configurePreviewMirroring(for: .front)
            // Discard the previous direction and its cached beauty geometry.
            self.videoQueue.async { self.onFramesInvalidated?() }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
                print("OK_CONNECTION frontPreviewMirrored=\(self.videoOutput.connection(with: .video)?.isVideoMirrored == true)")
                fflush(stdout)
            }
            #endif
        }
    }

    private func configureDevice(_ device: AVCaptureDevice) throws {
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        func supports(_ fps: Double, _ format: AVCaptureDevice.Format) -> Bool {
            format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= fps && $0.maxFrameRate >= fps }
        }
        func photoAreas(_ format: AVCaptureDevice.Format) -> [Int] {
            format.supportedMaxPhotoDimensions.map { Int($0.width)*Int($0.height) }
        }
        let original = device.activeFormat
        let baselineArea = photoAreas(original).filter { $0 >= 8_000_000 }.min() ?? photoAreas(original).min() ?? 0
        if !Self.usesNativePreview, !supports(60, original) {
            let originalVideo = CMVideoFormatDescriptionGetDimensions(original.formatDescription)
            let originalRatio = Double(originalVideo.width) / Double(originalVideo.height)
            // Keep the photo output and its existing resolution. 16:9 video-only
            // formats would change framing and can reduce the original photo size.
            let eligible = device.formats.filter { format in
                let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
                return supports(60, format) && size.width >= 1_024 && photoAreas(format).contains(baselineArea) &&
                    abs(Double(size.width)/Double(size.height)-originalRatio) < 0.025
            }
            if let best = eligible.min(by: {
                if $0.isHighPhotoQualitySupported != $1.isHighPhotoQualitySupported { return $0.isHighPhotoQualitySupported }
                return CMVideoFormatDescriptionGetDimensions($0.formatDescription).width <
                    CMVideoFormatDescriptionGetDimensions($1.formatDescription).width
            }) { device.activeFormat = best }
        }
        if #available(iOS 18.0, *), device.isAutoVideoFrameRateEnabled { device.isAutoVideoFrameRateEnabled = false }
        let fps: Int32 = !Self.usesNativePreview && supports(60, device.activeFormat) ? 60 : 30
        if supports(Double(fps), device.activeFormat) {
            device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: fps)
            device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: fps)
        }
        captureDimensions = device.activeFormat.supportedMaxPhotoDimensions.first {
            Int($0.width)*Int($0.height) == baselineArea
        }
        if let dimensions = captureDimensions { photoOutput.maxPhotoDimensions = dimensions }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--viewfinder-diagnostics") {
            let size = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
            print("OK_RATE position=\(device.position.rawValue) target=\(fps) video=\(size.width)x\(size.height) photoPixels=\(photoAreas(device.activeFormat))")
            fflush(stdout)
        }
        #endif
        try configureZoom(device)
        configureFocusExposure(device)
    }

    @MainActor func switchCamera() {
        guard canSwitchCamera, isRunning, !isSwitchingCamera, !isSwitchingZoom,
              isOrientationReady || Self.usesNativePreview else { return }
        isSwitchingCamera = true
        cameraSwitchError = nil
        focusExposureError = nil
        zoomError = nil
        setConnectionAngle(nil)
        sessionQueue.async { self.switchCameraOnSessionQueue() }
    }

    private func switchCameraOnSessionQueue() {
        defer {
            let position = sessionPosition
            DispatchQueue.main.async {
                self.position = position
                self.isSwitchingCamera = false
            }
        }
        guard wantsRunning, session.isRunning, !session.isInterrupted, !photoCaptureInFlight,
              !zoomRampInFlight, let previous = session.inputs.first as? AVCaptureDeviceInput else { return }
        let next: AVCaptureDevice.Position = sessionPosition == .back ? .front : .back
        do {
            guard let device = next == .front ? Self.frontDevice : Self.rearDevice() else {
                throw CameraError.unavailable
            }
            let input = try AVCaptureDeviceInput(device: device)
            try replaceInput(previous, with: input)
            sessionPosition = next
            logSessionEvent(next == .front ? "switched-front" : "switched-rear")
        } catch {
            DispatchQueue.main.async { self.cameraSwitchError = "切换镜头失败，请重试。" }
            if !configured {
                sessionFailure = CameraError.unavailable.localizedDescription
                synchronizeSessionState(event: "switch-restore-failed")
            }
        }
    }

    private func replaceInput(_ previous: AVCaptureDeviceInput, with input: AVCaptureDeviceInput) throws {
        invalidateFrames()
        session.beginConfiguration()
        defer {
            session.commitConfiguration()
            if let active = session.inputs.first as? AVCaptureDeviceInput {
                configureMirroring(for: active.device.position)
            }
        }
        session.removeInput(previous)
        do {
            guard session.canAddInput(input) else { throw CameraError.unavailable }
            session.addInput(input)
            if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
            try configureDevice(input.device)
        } catch {
            if session.inputs.contains(where: { $0 === input }) { session.removeInput(input) }
            if session.canAddInput(previous) {
                session.addInput(previous)
                do { try configureDevice(previous.device) }
                catch { configured = false }
            } else { configured = false }
            throw error
        }
    }

    /// One direction boundary: the system angle rotates video pixels at their
    /// connection. Photo EXIF receives that same angle at the shutter. No angle
    /// is sent to FrameStore or used by the CI/Metal renderer.
    @MainActor func setConnectionAngle(from source: UUID, angle: CGFloat?, position: AVCaptureDevice.Position) {
        guard !isSwitchingCamera, self.position == position else { return }
        if angle == nil {
            // A dismantled old view must not revoke the replacement view.
            guard previewSourceID == source else { return }
            previewSourceID = nil
        } else if previewSourceID != source {
            previewSourceID = source
            requestedAngle = nil
        }
        setConnectionAngle(angle)
    }

    private func invalidateFrames() {
        videoQueue.async {
            self.activeFrameRevision = nil
            self.receivedFrame = false
            self.onFramesInvalidated?()
        }
    }

    @MainActor private func setConnectionAngle(_ angle: CGFloat?) {
        let angle = angle.flatMap { $0.isFinite ? $0 : nil }
        guard requestedAngle != angle else { return }
        requestedAngle = angle
        orientationRevision += 1
        let revision = orientationRevision
        if isOrientationReady { isOrientationReady = false }
        invalidateFrames()
        sessionQueue.async {
            self.connectionAngle = nil
            guard self.wantsRunning, self.session.isRunning, let angle,
                  let video = self.videoOutput.connection(with: .video),
                  let photo = self.photoOutput.connection(with: .video),
                  video.isVideoRotationAngleSupported(angle),
                  photo.isVideoRotationAngleSupported(angle) else { return }
            video.videoRotationAngle = angle
            // Keep an in-flight photo's connection unchanged. capture() always
            // freezes the latest video angle before requesting the next photo.
            if !self.photoCaptureInFlight { photo.videoRotationAngle = angle }
            self.connectionAngle = angle
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
                print("OK_CONNECTION system=\(angle) video=\(video.videoRotationAngle) photo=\(photo.videoRotationAngle) mirror=\(video.isVideoMirrored)")
                fflush(stdout)
            }
            #endif
            // Drain previously queued frame callbacks before accepting the next
            // generation. Cached old-direction images cannot unlock the preview.
            self.videoQueue.async {
                self.onFramesInvalidated?()
                self.activeFrameRevision = revision
                self.receivedFrame = false
            }
        }
    }

    // Prefer the virtual device so AVFoundation coordinates physical cameras
    // without tearing down the session or its outputs.
    private static func rearDevice() -> AVCaptureDevice? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--camera-physical-wide") {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        }
        #endif
        for type: AVCaptureDevice.DeviceType in [.builtInDualWideCamera, .builtInTripleCamera, .builtInWideAngleCamera] {
            if let device = AVCaptureDevice.default(type, for: .video, position: .back),
               displayMultiplier(for: device) != nil {
                return device
            }
        }
        return nil
    }
    private static let frontDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        ?? AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front)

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
        guard device.position == .back, let multiplier = displayMultiplier(for: device) else { return [] }
        return zoomOptions(displayMultiplier: multiplier,
            ultraWideVideoZoomFactor: nativeZoomFactor(for: .builtInUltraWideCamera, in: device),
            minimum: device.minAvailableVideoZoomFactor,
            maximum: min(device.maxAvailableVideoZoomFactor, device.activeFormat.videoMaxZoomFactor),
            wideNominalFocalLength: wideNominalFocalLength(for: device),
            wideVideoZoomFactor: nativeZoomFactor(for: .builtInWideAngleCamera, in: device))
    }

    private func configureZoom(_ device: AVCaptureDevice) throws {
        if device.position == .back {
            guard let wide = Self.zoomOptions(for: device).first(where: { $0.id == "wide" }) else {
                throw CameraError.unavailable
            }
            device.videoZoomFactor = wide.videoZoomFactor
            requestedZoomID = wide.id
        }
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

    // Focus and exposure writes share sessionQueue with capture and zoom. An
    // autofocus scan may continue naturally; shutters need not wait for a scan.
    private var canAdjustFocusExposure: Bool {
        wantsRunning && session.isRunning && !session.isInterrupted && !Self.usesNativePreview
            && !photoCaptureInFlight && !zoomRampInFlight && zoomDevice?.isRampingVideoZoom != true
            && connectionAngle != nil
    }

    private static func focusMode(for device: AVCaptureDevice) -> AVCaptureDevice.FocusMode? {
        guard device.isFocusPointOfInterestSupported else { return nil }
        if device.isFocusModeSupported(.autoFocus) { return .autoFocus }
        if device.isFocusModeSupported(.continuousAutoFocus) { return .continuousAutoFocus }
        return nil
    }

    private static func meteringMode(for device: AVCaptureDevice) -> AVCaptureDevice.ExposureMode? {
        guard device.isExposurePointOfInterestSupported else { return nil }
        if device.isExposureModeSupported(.continuousAutoExposure) { return .continuousAutoExposure }
        if device.isExposureModeSupported(.autoExpose) { return .autoExpose }
        return nil
    }

    private func configureFocusExposure(_ device: AVCaptureDevice) {
        focusExposureObservations.forEach { $0.invalidate() }
        focusExposureObservations = [
            device.observe(\.exposureTargetBias, options: .new) { [weak self] _, _ in
                self?.refreshFocusExposureState()
            },
            device.observe(\.activeFormat, options: .new) { [weak self] _, _ in
                self?.refreshFocusExposureState()
            }
        ]
        publishFocusExposureState(device)
    }

    private func refreshFocusExposureState() {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.zoomDevice else { return }
            self.publishFocusExposureState(device)
        }
    }

    private func publishFocusExposureState(_ device: AVCaptureDevice) {
        let focus = Self.focusMode(for: device) != nil
        let metering = Self.meteringMode(for: device) != nil
        let minimum = device.minExposureTargetBias, maximum = device.maxExposureTargetBias
        let validRange = minimum.isFinite && maximum.isFinite && minimum <= maximum
        let range: ClosedRange<Float> = validRange ? minimum...maximum : 0...0
        let biasSupported = validRange && minimum < maximum && device.isExposureModeSupported(.continuousAutoExposure)
        let bias = device.exposureTargetBias
        DispatchQueue.main.async {
            self.supportsFocus = focus
            self.supportsMetering = metering
            self.supportsExposureBias = biasSupported
            self.exposureBiasRange = range
            if bias.isFinite { self.exposureBias = bias }
        }
    }

    @MainActor func clearFocusExposureError() { focusExposureError = nil }

    /// point is local to the visible preview, bufferSize is the latest physically
    /// rotated CV frame. The existing angle is read only to invert touch geometry.
    @MainActor func focus(at point: CGPoint, previewSize: CGSize, bufferSize: CGSize) {
        guard isRunning, isOrientationReady, !isSwitchingZoom, let expectedAngle = requestedAngle else { return }
        focusExposureError = nil
        sessionQueue.async {
            guard self.canAdjustFocusExposure, let device = self.zoomDevice,
                  let angle = self.connectionAngle, angle == expectedAngle else { return }
            let mirrored = self.videoOutput.connection(with: .video)?.isVideoMirrored == true
            guard let target = FocusExposureGeometry.devicePoint(at: point, previewSize: previewSize,
                bufferSize: bufferSize, connectionAngle: angle, mirrored: mirrored) else {
                DispatchQueue.main.async { self.focusExposureError = "取景位置尚未就绪，请稍后重试。" }
                return
            }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                let focusMode = Self.focusMode(for: device)
                let exposureMode = Self.meteringMode(for: device)
                guard focusMode != nil || exposureMode != nil else {
                    DispatchQueue.main.async { self.focusExposureError = "当前镜头不支持点按对焦或测光。" }
                    return
                }
                if let focusMode {
                    device.focusPointOfInterest = target
                    device.focusMode = focusMode
                }
                if let exposureMode {
                    device.exposurePointOfInterest = target
                    device.exposureMode = exposureMode
                }
                self.publishFocusExposureState(device)
            } catch {
                DispatchQueue.main.async { self.focusExposureError = "对焦未完成：\(error.localizedDescription)" }
            }
        }
    }

    /// Hardware EV compensation, distinct from the recipe's rendered exposure.
    @MainActor func setExposureBias(_ value: Float) {
        guard value.isFinite, isRunning, isOrientationReady, !isSwitchingZoom else { return }
        focusExposureError = nil
        sessionQueue.async {
            guard self.canAdjustFocusExposure, let device = self.zoomDevice else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                guard device.isExposureModeSupported(.continuousAutoExposure),
                      let bias = FocusExposureGeometry.exposureBias(value,
                        minimum: device.minExposureTargetBias, maximum: device.maxExposureTargetBias),
                      device.minExposureTargetBias < device.maxExposureTargetBias else {
                    DispatchQueue.main.async { self.focusExposureError = "当前镜头不支持曝光补偿。" }
                    return
                }
                if device.exposureMode != .continuousAutoExposure { device.exposureMode = .continuousAutoExposure }
                device.setExposureTargetBias(bias, completionHandler: nil)
                self.publishFocusExposureState(device)
            } catch {
                DispatchQueue.main.async { self.focusExposureError = "曝光调整未完成：\(error.localizedDescription)" }
            }
        }
    }

    func capture(followsFrontPreview: Bool, completion: @escaping (Result<Data, Error>) -> Void) {
        sessionQueue.async {
            guard self.session.isRunning, self.photoHandler == nil, !self.photoCaptureInFlight,
                  !Self.usesNativePreview, !self.zoomRampInFlight, self.zoomDevice?.isRampingVideoZoom != true,
                  let angle = self.connectionAngle,
                  let connection = self.photoOutput.connection(with: .video),
                  connection.isVideoRotationAngleSupported(angle) else {
                DispatchQueue.main.async { completion(.failure(CameraError.notReady)) }
                return
            }
            // Freeze the system angle already applied to video. Review/export
            // decode this EXIF once; the image pipeline never rotates it again.
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = self.sessionPosition == .front && followsFrontPreview &&
                    self.videoOutput.connection(with: .video)?.isVideoMirrored == true
            }
            connection.videoRotationAngle = angle
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
                print("OK_ORIENTATION shutterPhotoAngle=\(connection.videoRotationAngle) shutterMirrored=\(connection.isVideoMirrored)")
                fflush(stdout)
            }
            #endif
            self.photoHandler = completion
            self.photoCaptureInFlight = true
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            if let dimensions = self.captureDimensions { settings.maxPhotoDimensions = dimensions }
            settings.flashMode = .off
            settings.photoQualityPrioritization = .balanced
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    @objc private func sessionDidStart() {
        sessionQueue.async { self.synchronizeSessionState(event: "did-start") }
    }

    @objc private func sessionDidStop() {
        sessionQueue.async {
            if !self.session.isRunning { self.cancelZoomRamp() }
            self.synchronizeSessionState(event: "did-stop")
        }
    }

    @objc private func interrupted(_ note: Notification) {
        let reason = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue
        let reasonText = reason.map(String.init) ?? "unknown"
        sessionQueue.async {
            self.cancelZoomRamp()
            self.synchronizeSessionState(event: "interruption-began(reason=\(reasonText))")
        }
    }

    @objc private func interruptionEnded() {
        sessionQueue.async { self.logSessionEvent("interruption-ended") }
        // Resume only an existing foreground request, once the system releases
        // the interruption. configureAndStart rechecks both conditions.
        configureAndStart()
    }

    @objc private func runtimeError(_ note: Notification) {
        let error = note.userInfo?[AVCaptureSessionErrorKey] as? NSError
        let domain = error?.domain ?? "unknown"
        let code = error?.code ?? 0
        sessionQueue.async {
            self.cancelZoomRamp()
            self.sessionFailure = "相机暂时不可用，请点重试恢复取景。"
            self.synchronizeSessionState(event: "runtime-error(domain=\(domain),code=\(code))")
            // No error-triggered restart loop. The retry button or a later normal
            // foreground start can make another attempt after resources recover.
        }
    }
}

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let revision = activeFrameRevision,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--frame-diagnostics") {
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastFrameDiagnostic >= 2, CVPixelBufferIsPlanar(buffer),
               CVPixelBufferGetPlaneCount(buffer) > 0,
               CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess {
                defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
                if let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) {
                    let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
                    let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
                    let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
                    let pixels = base.assumingMemoryBound(to: UInt8.self)
                    var sum = 0, low = 255, high = 0, count = 0
                    for y in stride(from: 0, to: height, by: max(1, height / 24)) {
                        for x in stride(from: 0, to: width, by: max(1, width / 24)) {
                            let value = Int(pixels[y * rowBytes + x])
                            sum += value; low = min(low, value); high = max(high, value); count += 1
                        }
                    }
                    if count > 0 {
                        print("OK_FRAME luma_mean=\(sum / count) min=\(low) max=\(high)")
                        fflush(stdout)
                        lastFrameDiagnostic = now
                    }
                }
            }
        }
        #endif
        onFrame?(buffer)
        if !receivedFrame {
            receivedFrame = true
            DispatchQueue.main.async {
                guard self.orientationRevision == revision, self.isRunning else { return }
                self.isOrientationReady = true
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
                    print("OK_CONNECTION firstFrameReady revision=\(revision)")
                    fflush(stdout)
                }
                #endif
            }
        }
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let result: Result<Data, Error>
        if let error { result = .failure(error) }
        else if let data = photo.fileDataRepresentation() { result = .success(data) }
        else { result = .failure(CameraError.invalidPhoto) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
            let exif = photo.metadata["Orientation"] ?? "unknown"
            let size = photo.resolvedSettings.photoDimensions
            print("OK_ORIENTATION captureOrientation=\(exif) dimensions=\(size.width)x\(size.height)")
            fflush(stdout)
        }
        #endif
        sessionQueue.async { self.processedPhoto = result }
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        sessionQueue.async {
            // Deliver only after AVFoundation releases this capture, so the UI
            // cannot re-enable its next shutter while the device is still busy.
            self.photoCaptureInFlight = false
            let result: Result<Data, Error> = error.map { .failure($0) }
                ?? self.processedPhoto ?? .failure(CameraError.invalidPhoto)
            self.processedPhoto = nil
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
        case .unavailable: return "没有可用的相机。请在 iPhone 真机上拍摄。"
        case .notReady: return "相机尚未就绪，请稍后重试。"
        case .invalidPhoto: return "未能读取照片，请重拍。"
        case .zoomUnavailable: return "当前拍摄配置不支持这个倍率。"
        }
    }
}
