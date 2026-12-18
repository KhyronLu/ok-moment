#if canImport(UIKit)
import AVFoundation
import CoreImage
import PhotosUI
import SwiftUI
import UIKit
import Vision
import os

/// Real-time 6Hz low-power on-device Pose Director & Decisive Auto-Shutter monitor.
/// Completely dormant (zero CPU/GPU/Vision work) whenever `isEnabled == false`.
/// Isolated from root `CameraScreen` so high-frequency updates only redraw `PoseDirectorViewfinderOverlay`.
@MainActor
final class PoseDirectorMonitor: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published var selectedKind: PoseTemplateKind = .halfBodyEditorial {
        didSet {
            if selectedKind != .customReference {
                activeTarget = .builtIn(selectedKind)
            } else if let customTarget {
                activeTarget = customTarget
            }
            stateMachine.reset()
        }
    }
    @Published private(set) var activeTarget: PoseTemplateTarget = .builtIn(.halfBodyEditorial)
    @Published private(set) var customTarget: PoseTemplateTarget?
    @Published var autoShutterEnabled = false {
        didSet { stateMachine.reset() }
    }
    @Published var voiceEnabled = false {
        didSet {
            if !voiceEnabled { synthesizer.stopSpeaking(at: .immediate) }
        }
    }
    @Published private(set) var feedback = PoseGuidanceFeedback(
        status: .waitingForSubject,
        alignmentScore: 0,
        photographerHint: "请人物入画 · 对准引导轮廓",
        voiceCue: nil,
        readyForDecisiveShutter: false,
        horizontalNudge: 0
    )
    @Published private(set) var importingReference = false
    @Published var referenceError: String?

    var onAutoShutter: (() -> Void)?

    private var isViewfinderActive = false
    private var stateMachine = PoseDirectorStateMachine()
    private let synthesizer = AVSpeechSynthesizer()
    private var previousHeadCenter: CGPoint?
    private var previousJoints: [String: CGPoint] = [:]
    private var previousSampleTime: TimeInterval?

    private struct GateState {
        var active = false
        var busy = false
        var lastSubmitTime: TimeInterval = 0
        var generation: UInt64 = 0
    }
    nonisolated private let gate = OSAllocatedUnfairLock(initialState: GateState())
    nonisolated private let visionQueue = DispatchQueue(label: "com.okmoment.pose-director", qos: .utility)

    func update(enabled: Bool, active: Bool) {
        let shouldRun = enabled && active
        if isEnabled != enabled { isEnabled = enabled }
        isViewfinderActive = active
        gate.withLock { state in
            if state.active != shouldRun {
                state.active = shouldRun
                state.generation &+= 1
                state.busy = false
            }
        }
        if !shouldRun {
            stateMachine.reset()
            previousHeadCenter = nil
            previousJoints = [:]
            previousSampleTime = nil
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    /// Non-blocking camera frame entry called on `videoQueue`.
    /// Immediately returns in ~1ns when Pose Director is OFF or within the 165ms (~6Hz) throttle interval.
    nonisolated func submit(pixelBuffer: CVPixelBuffer, downwardPitchDegrees: Double) {
        let now = ProcessInfo.processInfo.systemUptime
        let acceptedGen: UInt64? = gate.withLock { state in
            guard state.active, !state.busy, now - state.lastSubmitTime >= 0.165 else { return nil }
            state.busy = true
            state.lastSubmitTime = now
            return state.generation
        }
        guard let gen = acceptedGen else { return }

        // Downscale to <=320px CGImage on utility queue so CVPixelBuffer isn't retained longer than needed
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        visionQueue.async { [weak self] in
            guard let self else { return }
            defer {
                self.gate.withLock { state in
                    if state.generation == gen { state.busy = false }
                }
            }
            let rawObservation = autoreleasepool {
                Self.detectRawSubject(in: ciImage)
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let stillCurrent = self.gate.withLock { $0.active && $0.generation == gen }
                guard stillCurrent else { return }
                self.consumeDetection(rawObservation, pitchDegrees: downwardPitchDegrees, at: now)
            }
        }
    }

    private struct RawSubjectDetection: Sendable {
        let headCenter: CGPoint
        let headHeight: CGFloat
        let shoulderCenter: CGPoint?
        let eyeOpenness: Double
        let handFaceOcclusion: Bool
        let joints: [String: CGPoint]
    }

    nonisolated private static func detectRawSubject(in sourceImage: CIImage) -> RawSubjectDetection? {
        let extent = sourceImage.extent
        guard extent.width > 16, extent.height > 16 else { return nil }
        let pipeline = ImagePipeline.shared
        let scale = min(1.0, 320.0 / max(extent.width, extent.height))
        let scaled = sourceImage
            .transformed(by: .init(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: .init(scaleX: scale, y: scale))
        guard let cg = pipeline.context.createCGImage(scaled, from: scaled.extent, format: .RGBA8, colorSpace: pipeline.colorSpace) else {
            return nil
        }

        let faceReq = VNDetectFaceLandmarksRequest()
        faceReq.revision = VNDetectFaceLandmarksRequestRevision3
        let bodyReq = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])
        do {
            try handler.perform([faceReq, bodyReq])
        } catch {
            try? handler.perform([faceReq])
        }

        let imageSize = CGSize(width: cg.width, height: cg.height)
        let primaryFace = (faceReq.results ?? []).max {
            ($0.boundingBox.width * $0.boundingBox.height) < ($1.boundingBox.width * $1.boundingBox.height)
        }

        var joints: [String: CGPoint] = [:]
        if let body = bodyReq.results?.first {
            let keys: [(String, VNHumanBodyPoseObservation.JointName)] = [
                ("nose", .nose), ("neck", .neck),
                ("leftShoulder", .leftShoulder), ("rightShoulder", .rightShoulder),
                ("leftElbow", .leftElbow), ("rightElbow", .rightElbow),
                ("leftWrist", .leftWrist), ("rightWrist", .rightWrist)
            ]
            for (name, jName) in keys {
                if let pt = try? body.recognizedPoint(jName), pt.confidence >= 0.25 {
                    joints[name] = pt.location
                }
            }
        }

        guard primaryFace != nil || joints["nose"] != nil || (joints["leftShoulder"] != nil && joints["rightShoulder"] != nil) else {
            return nil
        }

        let headCenter: CGPoint
        let headHeight: CGFloat
        var eyeEAR = 0.26

        if let face = primaryFace {
            headCenter = CGPoint(x: face.boundingBox.midX, y: 1.0 - face.boundingBox.midY)
            headHeight = face.boundingBox.height * 1.28
            let lEAR = face.landmarks?.leftEye.map { LiveKeyFrameScoring.eyeAspectRatio(points: $0.pointsInImage(imageSize: imageSize)) } ?? 0.26
            let rEAR = face.landmarks?.rightEye.map { LiveKeyFrameScoring.eyeAspectRatio(points: $0.pointsInImage(imageSize: imageSize)) } ?? 0.26
            eyeEAR = min(lEAR, rEAR)
        } else if let nose = joints["nose"] {
            headCenter = CGPoint(x: nose.x, y: 1.0 - nose.y)
            if let ls = joints["leftShoulder"], let rs = joints["rightShoulder"] {
                headHeight = max(0.09, hypot(rs.x - ls.x, rs.y - ls.y) * 0.72)
            } else {
                headHeight = 0.16
            }
        } else if let ls = joints["leftShoulder"], let rs = joints["rightShoulder"] {
            let midX = (ls.x + rs.x) * 0.5
            let midY = 1.0 - (ls.y + rs.y) * 0.5
            let span = max(0.10, hypot(rs.x - ls.x, rs.y - ls.y))
            headCenter = CGPoint(x: midX, y: max(0.08, midY - span * 0.62))
            headHeight = span * 0.72
        } else {
            return nil
        }

        let shoulderCenter: CGPoint? = {
            guard let ls = joints["leftShoulder"], let rs = joints["rightShoulder"] else { return nil }
            return CGPoint(x: (ls.x + rs.x) * 0.5, y: 1.0 - (ls.y + rs.y) * 0.5)
        }()

        let poseEval = LiveKeyFrameScoring.evaluatePose(joints: joints, primaryFaceRect: primaryFace?.boundingBox)
        return RawSubjectDetection(
            headCenter: headCenter,
            headHeight: headHeight,
            shoulderCenter: shoulderCenter,
            eyeOpenness: eyeEAR,
            handFaceOcclusion: poseEval.handFaceOcclusion,
            joints: joints
        )
    }

    private func consumeDetection(_ raw: RawSubjectDetection?, pitchDegrees: Double, at now: TimeInterval) {
        let observation: PoseSubjectObservation?
        if let raw {
            let dt = previousSampleTime.map { max(0.05, now - $0) } ?? 0.2
            let headVel: Double = previousHeadCenter.map {
                hypot(Double(raw.headCenter.x - $0.x), Double(raw.headCenter.y - $0.y)) / dt
            } ?? 0
            let skelVel = LiveKeyFrameScoring.jointVelocity(from: previousJoints, to: raw.joints, dt: dt)
            let combinedVel = previousSampleTime == nil ? 0 : (0.55 * skelVel + 0.45 * headVel)

            previousHeadCenter = raw.headCenter
            previousJoints = raw.joints
            previousSampleTime = now

            observation = PoseSubjectObservation(
                headCenter: raw.headCenter,
                headHeight: raw.headHeight,
                shoulderCenter: raw.shoulderCenter,
                eyeOpenness: raw.eyeOpenness,
                handFaceOcclusion: raw.handFaceOcclusion,
                motionVelocity: combinedVel,
                cameraDownwardPitchDegrees: pitchDegrees
            )
        } else {
            previousHeadCenter = nil
            previousJoints = [:]
            previousSampleTime = nil
            observation = nil
        }

        let previousStatus = feedback.status
        let result = stateMachine.step(
            observation: observation,
            target: activeTarget,
            autoShutterEnabled: autoShutterEnabled,
            voiceEnabled: voiceEnabled,
            now: now
        )
        feedback = result.feedback

        if result.feedback.status == .lockedReady && previousStatus != .lockedReady {
            CameraHaptics.levelSnap()
        }
        if let phrase = result.speechToUtter {
            speak(phrase)
        }
        if result.shouldFireShutter {
            onAutoShutter?()
        }
    }

    private func speak(_ text: String) {
        guard voiceEnabled, isEnabled, isViewfinderActive else { return }
        if synthesizer.isSpeaking { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = 0.50
        utterance.pitchMultiplier = 1.02
        utterance.volume = 0.92
        synthesizer.speak(utterance)
    }

    /// Extracts a custom pose silhouette from any user-picked reference photo completely on-device.
    func importReferencePhoto(data: Data) async {
        importingReference = true
        referenceError = nil
        defer { importingReference = false }

        let extracted: PoseTemplateTarget? = await Task.detached(priority: .userInitiated) {
            guard let ci = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
            let extent = ci.extent
            guard extent.width > 16, extent.height > 16 else { return nil }
            let scale = min(1.0, 640.0 / max(extent.width, extent.height))
            let normalized = ci
                .transformed(by: .init(translationX: -extent.minX, y: -extent.minY))
                .transformed(by: .init(scaleX: scale, y: scale))
            let pipeline = ImagePipeline.shared
            guard let cg = pipeline.context.createCGImage(normalized, from: normalized.extent,
                                                          format: .RGBA8, colorSpace: pipeline.colorSpace) else {
                return nil
            }
            let faceReq = VNDetectFaceRectanglesRequest()
            let bodyReq = VNDetectHumanBodyPoseRequest()
            let handler = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])
            try? handler.perform([faceReq, bodyReq])

            let bestFace = (faceReq.results ?? []).max {
                ($0.boundingBox.width * $0.boundingBox.height) < ($1.boundingBox.width * $1.boundingBox.height)
            }?.boundingBox

            var joints: [String: CGPoint] = [:]
            if let body = bodyReq.results?.first {
                let allJoints: [(String, VNHumanBodyPoseObservation.JointName)] = [
                    ("nose", .nose), ("neck", .neck),
                    ("leftShoulder", .leftShoulder), ("rightShoulder", .rightShoulder),
                    ("leftElbow", .leftElbow), ("rightElbow", .rightElbow),
                    ("leftWrist", .leftWrist), ("rightWrist", .rightWrist),
                    ("leftHip", .leftHip), ("rightHip", .rightHip),
                    ("leftKnee", .leftKnee), ("rightKnee", .rightKnee),
                    ("leftAnkle", .leftAnkle), ("rightAnkle", .rightAnkle)
                ]
                for (name, jName) in allJoints {
                    if let pt = try? body.recognizedPoint(jName), pt.confidence >= 0.22 {
                        joints[name] = pt.location
                    }
                }
            }
            return PoseTemplateTarget.fromVisionReference(faceBoundingBox: bestFace, jointsBottomLeft: joints)
        }.value

        if let extracted {
            customTarget = extracted
            activeTarget = extracted
            selectedKind = .customReference
            CameraHaptics.detent()
        } else {
            referenceError = "未在样片中识别到清晰人物姿态，请换一张有人像的照片。"
        }
    }
}

// MARK: - Editorial Minimalist Pose Silhouette Canvas (Shared by 18 Pro & Mirrored Duo Outer Display)

struct PoseSilhouetteCanvas: View {
    let target: PoseTemplateTarget
    let status: PoseGuidanceStatus
    let alignmentScore: Double
    var mirrored: Bool = false

    private var strokeColor: Color {
        switch status {
        case .lockedReady:
            return CameraPalette.accent
        case .waitingForComposure:
            return CameraPalette.accent.opacity(0.78)
        case .adjustingCameraAngle:
            return Color.orange.opacity(0.75)
        case .adjustingPosition, .waitingForSubject:
            return alignmentScore > 0.55 ? CameraPalette.accent.opacity(0.55) : Color.white.opacity(0.38)
        }
    }

    var body: some View {
        Canvas { context, size in
            let w = max(1, size.width)
            let h = max(1, size.height)
            func mapPoint(_ p: CGPoint) -> CGPoint {
                let nx = mirrored ? (1.0 - p.x) : p.x
                return CGPoint(x: nx * w, y: p.y * h)
            }

            let isLocked = status == .lockedReady
            let lineWidth: CGFloat = isLocked ? 1.8 : 1.15
            let dashPattern: [CGFloat] = isLocked ? [] : [5, 4]
            let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: dashPattern)

            // 1. Head oval target (Leica-style subtle dark backing + crisp brightline so it reads on both bright walls & night scenes)
            let headCenter = mapPoint(target.headCenter)
            let headH = target.headHeight * h
            let headW = headH * 0.76
            let headRect = CGRect(x: headCenter.x - headW * 0.5, y: headCenter.y - headH * 0.5, width: headW, height: headH)
            let headPath = Path(ellipseIn: headRect)
            let shadowStyle = StrokeStyle(lineWidth: lineWidth + 1.2, lineCap: .round, lineJoin: .round, dash: dashPattern)

            context.stroke(headPath, with: .color(Color.black.opacity(0.28)), style: shadowStyle)
            if isLocked {
                context.stroke(headPath, with: .color(CameraPalette.accent.opacity(0.28)), lineWidth: 5.0)
            }
            context.stroke(headPath, with: .color(strokeColor), style: style)

            // Subtle optical center cross inside head guide
            var cross = Path()
            cross.move(to: CGPoint(x: headCenter.x - 4, y: headCenter.y))
            cross.addLine(to: CGPoint(x: headCenter.x + 4, y: headCenter.y))
            cross.move(to: CGPoint(x: headCenter.x, y: headCenter.y - 4))
            cross.addLine(to: CGPoint(x: headCenter.x, y: headCenter.y + 4))
            context.stroke(cross, with: .color(strokeColor.opacity(0.55)), lineWidth: 0.75)

            // 2. Smooth organic shoulder & body polylines
            for line in target.guidePolylines where line.count >= 2 {
                let pts = line.map(mapPoint)
                var path = Path()
                path.move(to: pts[0])
                if pts.count == 2 {
                    path.addLine(to: pts[1])
                } else {
                    for i in 1..<pts.count - 1 {
                        let mid = CGPoint(x: (pts[i].x + pts[i + 1].x) * 0.5,
                                          y: (pts[i].y + pts[i + 1].y) * 0.5)
                        path.addQuadCurve(to: mid, control: pts[i])
                    }
                    if let last = pts.last {
                        path.addLine(to: last)
                    }
                }
                context.stroke(path, with: .color(Color.black.opacity(0.26)), style: shadowStyle)
                if isLocked {
                    context.stroke(path, with: .color(CameraPalette.accent.opacity(0.22)), lineWidth: 4.5)
                }
                context.stroke(path, with: .color(strokeColor), style: style)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Main Viewfinder Pose Director Overlay & Compact Control Strip

struct PoseDirectorViewfinderOverlay: View {
    @ObservedObject var monitor: PoseDirectorMonitor
    let isZoomWheelOpen: Bool
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        if monitor.isEnabled {
            ZStack {
                PoseSilhouetteCanvas(
                    target: monitor.activeTarget,
                    status: monitor.feedback.status,
                    alignmentScore: monitor.feedback.alignmentScore,
                    mirrored: false
                )

                // Floating Pose Coaching Banner + Mode Toggles (Row 1) & Template Bar (Row 2)
                VStack(spacing: 6) {
                    Spacer(minLength: 0)

                    if !isZoomWheelOpen {
                        coachingAndModeRow
                        templateBar
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 52)
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await monitor.importReferencePhoto(data: data)
                    }
                    pickerItem = nil
                }
            }
            .alert("样片导入提示", isPresented: Binding(
                get: { monitor.referenceError != nil },
                set: { if !$0 { monitor.referenceError = nil } }
            )) {
                Button("知道了", role: .cancel) { monitor.referenceError = nil }
            } message: {
                Text(monitor.referenceError ?? "")
            }
        }
    }

    private var coachingAndModeRow: some View {
        HStack(spacing: 5) {
            coachingPill

            // Sub-toggle 1: Offline Voice Coach (18 Pro solo tripod rear-cam selfie!)
            Button {
                monitor.voiceEnabled.toggle()
                CameraHaptics.selection()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: monitor.voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text("语音")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(monitor.voiceEnabled ? CameraPalette.background : CameraPalette.textPrimary.opacity(0.88))
                .padding(.horizontal, 8)
                .frame(height: 27)
                .background(monitor.voiceEnabled ? CameraPalette.accent : CameraPalette.background.opacity(0.78), in: Capsule())
                .overlay(Capsule().stroke(monitor.voiceEnabled ? Color.clear : Color.white.opacity(0.18), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel(monitor.voiceEnabled ? "关闭语音摆姿引导" : "开启语音摆姿引导")

            // Sub-toggle 2: Decisive-Moment Auto-Shutter
            Button {
                monitor.autoShutterEnabled.toggle()
                CameraHaptics.selection()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: monitor.autoShutterEnabled ? "bolt.circle.fill" : "camera.aperture")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text("自动拍")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(monitor.autoShutterEnabled ? CameraPalette.background : CameraPalette.textPrimary.opacity(0.88))
                .padding(.horizontal, 8)
                .frame(height: 27)
                .background(monitor.autoShutterEnabled ? CameraPalette.accent : CameraPalette.background.opacity(0.78), in: Capsule())
                .overlay(Capsule().stroke(monitor.autoShutterEnabled ? Color.clear : Color.white.opacity(0.18), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel(monitor.autoShutterEnabled ? "关闭姿态停稳自动抓拍" : "开启姿态停稳自动抓拍")
        }
    }

    private var coachingPill: some View {
        let ready = monitor.feedback.status == .lockedReady
        let angleWarn = monitor.feedback.status == .adjustingCameraAngle
        let dotColor: Color = ready ? CameraPalette.accent : (angleWarn ? .orange : .white.opacity(0.75))

        return HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
                .shadow(color: ready ? CameraPalette.accent.opacity(0.8) : .clear, radius: 3)

            Text(monitor.feedback.photographerHint)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ready ? CameraPalette.accent : CameraPalette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.80)
        }
        .padding(.horizontal, 10)
        .frame(height: 27)
        .background(CameraPalette.background.opacity(0.78), in: Capsule())
        .overlay(
            Capsule().stroke(ready ? CameraPalette.accent.opacity(0.65) : Color.white.opacity(0.18), lineWidth: ready ? 1 : 0.5)
        )
        .layoutPriority(1)
        .allowsHitTesting(false)
    }

    private var templateBar: some View {
        ViewThatFits(in: .horizontal) {
            templateChipsContent
            ScrollView(.horizontal, showsIndicators: false) {
                templateChipsContent
                    .padding(.horizontal, 2)
            }
        }
    }

    private var templateChipsContent: some View {
        HStack(spacing: 4) {
            ForEach(PoseTemplateKind.builtInCases) { kind in
                let active = monitor.selectedKind == kind
                Button {
                    monitor.selectedKind = kind
                    CameraHaptics.selection()
                } label: {
                    Text(kind.title)
                        .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                        .lineLimit(1)
                        .foregroundStyle(active ? CameraPalette.background : CameraPalette.textPrimary)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(active ? CameraPalette.accent : CameraPalette.surface.opacity(0.86), in: Capsule())
                        .overlay(Capsule().stroke(active ? Color.clear : Color.white.opacity(0.14), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
            }

            // Reference Photo Pose Importer (Zero Photo-Library Permission Needed!)
            PhotosPicker(selection: $pickerItem, matching: .images) {
                let active = monitor.selectedKind == .customReference
                HStack(spacing: 3) {
                    if monitor.importingReference {
                        ProgressView().scaleEffect(0.6).tint(CameraPalette.accent)
                    } else {
                        Image(systemName: "photo.badge.plus").font(.system(size: 9.5, weight: .semibold))
                    }
                    Text(monitor.customTarget != nil ? "样片同款" : "导样片")
                        .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(active ? CameraPalette.background : CameraPalette.accent)
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(active ? CameraPalette.accent : CameraPalette.surface.opacity(0.86), in: Capsule())
                .overlay(Capsule().stroke(CameraPalette.accent.opacity(0.42), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
        }
    }
}

/// Subject-facing mirrored Pose Director overlay rendered on iPhone Duo's Outer Screen (`CameraCaptureAccessory`).
struct DuoOuterPoseDirectorOverlay: View {
    @ObservedObject var monitor: PoseDirectorMonitor

    var body: some View {
        if monitor.isEnabled {
            let ready = monitor.feedback.status == .lockedReady
            ZStack {
                PoseSilhouetteCanvas(
                    target: monitor.activeTarget,
                    status: monitor.feedback.status,
                    alignmentScore: monitor.feedback.alignmentScore,
                    mirrored: true
                )
                .padding(.vertical, 36)

                if ready {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(CameraPalette.accent.opacity(0.82), lineWidth: 3)
                        .ignoresSafeArea()
                }

                VStack {
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(ready ? CameraPalette.accent : .white)
                            .frame(width: 7, height: 7)
                        Text(subjectFacingText)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ready ? CameraPalette.accent : .white)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(.black.opacity(0.62), in: Capsule())
                    .overlay(Capsule().stroke(ready ? CameraPalette.accent.opacity(0.65) : .white.opacity(0.20), lineWidth: 0.8))
                    .padding(.bottom, 26)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private var subjectFacingText: String {
        switch monitor.feedback.status {
        case .waitingForSubject:
            return "请走进轮廓中央"
        case .adjustingPosition, .adjustingCameraAngle:
            if monitor.feedback.horizontalNudge < 0 {
                // Frame-left corresponds to mirrored outer-screen right!
                return "往屏幕右边移半步 →"
            } else if monitor.feedback.horizontalNudge > 0 {
                return "← 往屏幕左边移半步"
            }
            return monitor.feedback.voiceCue ?? "微调位置对准轮廓"
        case .waitingForComposure:
            return monitor.feedback.voiceCue ?? "位置很好 · 看镜头保持"
        case .lockedReady:
            return "神态超棒 · 保持微笑 ✨"
        }
    }
}
#endif
