import CoreGraphics
import Foundation

/// Built-in editorial pose templates + imported reference-photo skeleton support.
/// Coordinates are normalized `[0...1]` in upright viewfinder space (`(0,0)` top-left, `(1,1)` bottom-right).
enum PoseTemplateKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case halfBodyEditorial
    case candidThreeQuarter
    case cafeSeated
    case fullBodyLongLeg
    case customReference

    var id: String { rawValue }

    var title: String {
        switch self {
        case .halfBodyEditorial: return "半身人像"
        case .candidThreeQuarter: return "街拍三分"
        case .cafeSeated: return "松弛坐姿"
        case .fullBodyLongLeg: return "全身显高"
        case .customReference: return "样片同款"
        }
    }

    static var builtInCases: [Self] {
        [.halfBodyEditorial, .candidThreeQuarter, .cafeSeated, .fullBodyLongLeg]
    }
}

/// Normalized upright `[0...1]` target framing & clean minimalist guide landmarks (`(0,0)` top-left).
struct PoseTemplateTarget: Equatable, Sendable {
    let kind: PoseTemplateKind
    /// Target head center in upright viewfinder coordinates (`(0,0)` top-left).
    let headCenter: CGPoint
    /// Target head vertical diameter as a fraction of viewfinder height.
    let headHeight: CGFloat
    /// Left and right shoulder target points in upright viewfinder coordinates.
    let leftShoulder: CGPoint
    let rightShoulder: CGPoint
    /// Optional torso/elbow/wrist/hip guide polylines for minimalist silhouette rendering.
    let guidePolylines: [[CGPoint]]
    /// True when a slightly low/level camera pitch should guard against downward-tilted short-leg distortion.
    let prefersLowCameraPitch: Bool

    static func builtIn(_ kind: PoseTemplateKind) -> Self {
        switch kind {
        case .halfBodyEditorial, .customReference:
            return Self(
                kind: .halfBodyEditorial,
                headCenter: CGPoint(x: 0.50, y: 0.30),
                headHeight: 0.21,
                leftShoulder: CGPoint(x: 0.33, y: 0.49),
                rightShoulder: CGPoint(x: 0.67, y: 0.51),
                guidePolylines: [
                    // Relaxed angled shoulders & upper torso contour
                    [CGPoint(x: 0.26, y: 0.86), CGPoint(x: 0.31, y: 0.52), CGPoint(x: 0.42, y: 0.46),
                     CGPoint(x: 0.58, y: 0.47), CGPoint(x: 0.69, y: 0.53), CGPoint(x: 0.74, y: 0.86)]
                ],
                prefersLowCameraPitch: false
            )
        case .candidThreeQuarter:
            // Placed on the right golden third (x = 0.61) looking into open negative space on the left
            return Self(
                kind: .candidThreeQuarter,
                headCenter: CGPoint(x: 0.60, y: 0.29),
                headHeight: 0.19,
                leftShoulder: CGPoint(x: 0.47, y: 0.47),
                rightShoulder: CGPoint(x: 0.72, y: 0.50),
                guidePolylines: [
                    [CGPoint(x: 0.43, y: 0.88), CGPoint(x: 0.46, y: 0.49), CGPoint(x: 0.58, y: 0.45),
                     CGPoint(x: 0.72, y: 0.51), CGPoint(x: 0.75, y: 0.88)],
                    // Subtle raised foreground hand/bag line
                    [CGPoint(x: 0.47, y: 0.52), CGPoint(x: 0.39, y: 0.67), CGPoint(x: 0.48, y: 0.72)]
                ],
                prefersLowCameraPitch: false
            )
        case .cafeSeated:
            return Self(
                kind: .cafeSeated,
                headCenter: CGPoint(x: 0.46, y: 0.31),
                headHeight: 0.20,
                leftShoulder: CGPoint(x: 0.30, y: 0.50),
                rightShoulder: CGPoint(x: 0.63, y: 0.52),
                guidePolylines: [
                    // Seated torso + table-resting triangular arm composition
                    [CGPoint(x: 0.27, y: 0.80), CGPoint(x: 0.30, y: 0.51), CGPoint(x: 0.46, y: 0.46),
                     CGPoint(x: 0.63, y: 0.52), CGPoint(x: 0.68, y: 0.80)],
                    [CGPoint(x: 0.30, y: 0.53), CGPoint(x: 0.24, y: 0.74), CGPoint(x: 0.48, y: 0.74), CGPoint(x: 0.45, y: 0.48)],
                    // Subtle tabletop reference line
                    [CGPoint(x: 0.14, y: 0.78), CGPoint(x: 0.86, y: 0.78)]
                ],
                prefersLowCameraPitch: false
            )
        case .fullBodyLongLeg:
            return Self(
                kind: .fullBodyLongLeg,
                headCenter: CGPoint(x: 0.50, y: 0.22),
                headHeight: 0.11,
                leftShoulder: CGPoint(x: 0.41, y: 0.33),
                rightShoulder: CGPoint(x: 0.59, y: 0.34),
                guidePolylines: [
                    // Upper torso -> waist -> elongated A-line leg stance reaching bottom 88% line
                    [CGPoint(x: 0.41, y: 0.33), CGPoint(x: 0.50, y: 0.31), CGPoint(x: 0.59, y: 0.34)],
                    [CGPoint(x: 0.41, y: 0.33), CGPoint(x: 0.37, y: 0.54), CGPoint(x: 0.44, y: 0.52), CGPoint(x: 0.42, y: 0.88)],
                    [CGPoint(x: 0.59, y: 0.34), CGPoint(x: 0.63, y: 0.53), CGPoint(x: 0.56, y: 0.52), CGPoint(x: 0.59, y: 0.88)]
                ],
                prefersLowCameraPitch: true
            )
        }
    }

    /// Builds a custom PoseTemplateTarget from Vision joints/face detected in a user-selected reference photo.
    /// Input Vision coordinates have origin at bottom-left `(0,0)`; converted here to upright top-left `(0,0)`.
    static func fromVisionReference(faceBoundingBox: CGRect?, jointsBottomLeft: [String: CGPoint]) -> Self? {
        func flip(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(0.95, max(0.05, p.x)), y: min(0.95, max(0.05, 1.0 - p.y)))
        }
        let headCenter: CGPoint
        let headHeight: CGFloat
        if let face = faceBoundingBox, face.width > 0.03, face.height > 0.03 {
            headCenter = CGPoint(x: face.midX, y: 1.0 - face.midY)
            headHeight = min(0.36, max(0.08, face.height * 1.32))
        } else if let nose = jointsBottomLeft["nose"] {
            let upNose = flip(nose)
            let span: CGFloat = {
                if let ls = jointsBottomLeft["leftShoulder"], let rs = jointsBottomLeft["rightShoulder"] {
                    return max(0.10, hypot(rs.x - ls.x, rs.y - ls.y) * 0.72)
                }
                return 0.16
            }()
            headCenter = upNose
            headHeight = min(0.32, max(0.09, span))
        } else {
            return nil
        }

        let ls = jointsBottomLeft["leftShoulder"].map(flip)
            ?? CGPoint(x: max(0.12, headCenter.x - headHeight * 0.75), y: min(0.90, headCenter.y + headHeight * 0.92))
        let rs = jointsBottomLeft["rightShoulder"].map(flip)
            ?? CGPoint(x: min(0.88, headCenter.x + headHeight * 0.75), y: min(0.90, headCenter.y + headHeight * 0.92))

        var lines: [[CGPoint]] = []
        let chainPairs: [[String]] = [
            ["leftWrist", "leftElbow", "leftShoulder", "neck", "rightShoulder", "rightElbow", "rightWrist"],
            ["leftShoulder", "leftHip", "leftKnee", "leftAnkle"],
            ["rightShoulder", "rightHip", "rightKnee", "rightAnkle"],
            ["leftHip", "rightHip"]
        ]
        for chain in chainPairs {
            var pts: [CGPoint] = []
            for key in chain {
                if let raw = jointsBottomLeft[key] { pts.append(flip(raw)) }
            }
            if pts.count >= 2 { lines.append(pts) }
        }
        if lines.isEmpty {
            lines.append([
                CGPoint(x: max(0.10, ls.x - 0.04), y: min(0.90, ls.y + 0.30)),
                ls, rs,
                CGPoint(x: min(0.90, rs.x + 0.04), y: min(0.90, rs.y + 0.30))
            ])
        }
        let isFullBody = headHeight <= 0.14 || jointsBottomLeft["leftAnkle"] != nil || jointsBottomLeft["rightAnkle"] != nil
        return Self(
            kind: .customReference,
            headCenter: headCenter,
            headHeight: headHeight,
            leftShoulder: ls,
            rightShoulder: rs,
            guidePolylines: lines,
            prefersLowCameraPitch: isFullBody
        )
    }
}

/// Real-time observed subject state fed into `PoseDirectorEvaluator` (upright `[0...1]` top-left coordinates).
struct PoseSubjectObservation: Equatable, Sendable {
    let headCenter: CGPoint
    let headHeight: CGFloat
    let shoulderCenter: CGPoint?
    let eyeOpenness: Double
    let handFaceOcclusion: Bool
    /// Normalized subject motion velocity (`0` = completely still; `> 0.35` = moving quickly).
    let motionVelocity: Double
    /// Camera downward pitch in degrees (`> 10` means phone is tilted downward, shortening legs in full-body shots).
    let cameraDownwardPitchDegrees: Double
}

enum PoseGuidanceStatus: Equatable, Sendable {
    case waitingForSubject
    case adjustingPosition
    case adjustingCameraAngle
    case waitingForComposure
    case lockedReady
}

struct PoseGuidanceFeedback: Equatable, Sendable {
    let status: PoseGuidanceStatus
    /// 0...1 overall alignment & readiness score.
    let alignmentScore: Double
    /// Concise guidance shown to the photographer (and Duo outer screen).
    let photographerHint: String
    /// Concise spoken phrase for 18 Pro solo tripod voice guidance (`nil` when silent/no change needed).
    let voiceCue: String?
    /// True when subject is aligned, eyes open, hands clear of face, and motion has settled (Action Apex).
    let readyForDecisiveShutter: Bool
    /// Horizontal nudge direction in upright viewfinder coordinates (`-1` move left in frame, `+1` move right, `0` centered).
    let horizontalNudge: Int
}

/// Stateful evaluator tracking within-session personal open-eye baseline and consecutive readiness ticks
/// so Decisive Auto-Shutter only fires on a genuinely poised, eyes-open, aligned moment.
struct PoseDirectorStateMachine: Sendable {
    private var openEyeHistory: [Double] = []
    private var consecutiveReadyTicks = 0
    private var lastAutoShutterTime: TimeInterval = -100
    private var lastVoiceTime: TimeInterval = -100
    private var lastSpokenCue: String = ""

    /// Number of consecutive ready ticks (~0.33s at 6Hz) required before firing Decisive Auto-Shutter.
    var requiredReadyTicks: Int = 2
    /// Minimum seconds between two automatic captures.
    var autoShutterCooldown: TimeInterval = 3.6
    /// Minimum seconds between two spoken voice guidance cues.
    var voiceCooldown: TimeInterval = 2.8

    mutating func reset() {
        openEyeHistory.removeAll()
        consecutiveReadyTicks = 0
    }

    private mutating func referenceOpenEye(adding sample: Double) -> Double {
        if sample.isFinite && sample > 0.08 {
            openEyeHistory.append(sample)
            if openEyeHistory.count > 24 { openEyeHistory.removeFirst() }
        }
        guard !openEyeHistory.isEmpty else { return 0.25 }
        let sorted = openEyeHistory.sorted()
        let idx = min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.85))
        return max(0.17, sorted[idx])
    }

    mutating func step(
        observation: PoseSubjectObservation?,
        target: PoseTemplateTarget,
        autoShutterEnabled: Bool,
        voiceEnabled: Bool,
        now: TimeInterval
    ) -> (feedback: PoseGuidanceFeedback, shouldFireShutter: Bool, speechToUtter: String?) {
        guard let obs = observation else {
            consecutiveReadyTicks = 0
            let fb = PoseGuidanceFeedback(
                status: .waitingForSubject,
                alignmentScore: 0,
                photographerHint: "请人物入画 · 对准引导轮廓",
                voiceCue: "请走进画面中央",
                readyForDecisiveShutter: false,
                horizontalNudge: 0
            )
            let speech = nextSpeech(cue: fb.voiceCue, voiceEnabled: voiceEnabled, now: now)
            return (fb, false, speech)
        }

        let refEye = referenceOpenEye(adding: obs.eyeOpenness)
        let isBlinking = obs.eyeOpenness < 0.148 || (refEye >= 0.18 && obs.eyeOpenness / refEye < 0.75)

        let dx = Double(obs.headCenter.x - target.headCenter.x)
        let dy = Double(obs.headCenter.y - target.headCenter.y)
        let scaleRatio = Double(obs.headHeight / max(0.05, target.headHeight))

        // Position & scale alignment score (0...1)
        let posDist = hypot(dx / 0.18, dy / 0.22)
        let scaleErr = abs(log2(max(0.25, min(4.0, scaleRatio)))) / 0.65
        let rawAlign = max(0.0, min(1.0, 1.0 - 0.68 * min(1.2, posDist * 0.55) - 0.32 * min(1.2, scaleErr * 0.55)))

        // 1. Check full-body downward camera tilt first for photographer framing quality
        if target.prefersLowCameraPitch && obs.cameraDownwardPitchDegrees > 11.0 {
            consecutiveReadyTicks = 0
            let fb = PoseGuidanceFeedback(
                status: .adjustingCameraAngle,
                alignmentScore: min(0.68, rawAlign),
                photographerHint: "手机微压低立正 · 拍腿更修长",
                voiceCue: nil,
                readyForDecisiveShutter: false,
                horizontalNudge: 0
            )
            return (fb, false, nil)
        }

        // 2. Coarse spatial positioning guidance (easy left/right/closer/back instructions)
        if abs(dx) > 0.115 {
            consecutiveReadyTicks = 0
            // dx > 0 means subject is to the right of the target in the viewfinder -> move toward frame-left
            let moveFrameLeft = dx > 0
            let hint = moveFrameLeft ? "引导人物往画面偏左移半步" : "引导人物往画面偏右移半步"
            // From the subject's own perspective facing the rear lens: frame-left is subject's right hand!
            let voice = moveFrameLeft ? "往你右手边移半步" : "往你左手边移半步"
            let fb = PoseGuidanceFeedback(
                status: .adjustingPosition,
                alignmentScore: rawAlign,
                photographerHint: hint,
                voiceCue: voice,
                readyForDecisiveShutter: false,
                horizontalNudge: moveFrameLeft ? -1 : 1
            )
            return (fb, false, nextSpeech(cue: voice, voiceEnabled: voiceEnabled, now: now))
        }

        if scaleRatio < 0.66 {
            consecutiveReadyTicks = 0
            let voice = "稍微往前走近半步"
            let fb = PoseGuidanceFeedback(
                status: .adjustingPosition,
                alignmentScore: rawAlign,
                photographerHint: "人物偏小 · 靠近一点或切 2×/4×",
                voiceCue: voice,
                readyForDecisiveShutter: false,
                horizontalNudge: 0
            )
            return (fb, false, nextSpeech(cue: voice, voiceEnabled: voiceEnabled, now: now))
        }

        if scaleRatio > 1.48 {
            consecutiveReadyTicks = 0
            let voice = "稍微往后退半步"
            let fb = PoseGuidanceFeedback(
                status: .adjustingPosition,
                alignmentScore: rawAlign,
                photographerHint: "距离偏近 · 往后退半步更舒展",
                voiceCue: voice,
                readyForDecisiveShutter: false,
                horizontalNudge: 0
            )
            return (fb, false, nextSpeech(cue: voice, voiceEnabled: voiceEnabled, now: now))
        }

        if abs(dy) > 0.145 {
            consecutiveReadyTicks = 0
            let tiltUp = dy < 0
            let hint = tiltUp ? "镜头微抬高一点留出头顶" : "镜头微下移把人物放入框内"
            let fb = PoseGuidanceFeedback(
                status: .adjustingPosition,
                alignmentScore: rawAlign,
                photographerHint: hint,
                voiceCue: nil,
                readyForDecisiveShutter: false,
                horizontalNudge: 0
            )
            return (fb, false, nil)
        }

        // 3. Subject is inside the target zone! Check pose occlusion, blink, and motion settling (Action Apex)
        if obs.handFaceOcclusion {
            consecutiveReadyTicks = 0
            let voice = "手稍微移开脸部"
            let fb = PoseGuidanceFeedback(
                status: .waitingForComposure,
                alignmentScore: max(0.65, rawAlign * 0.85),
                photographerHint: "手部遮挡面部 · 自然放下即可",
                voiceCue: voice,
                readyForDecisiveShutter: false,
                horizontalNudge: 0
            )
            return (fb, false, nextSpeech(cue: voice, voiceEnabled: voiceEnabled, now: now))
        }

        if obs.motionVelocity > 0.24 {
            consecutiveReadyTicks = 0
            let fb = PoseGuidanceFeedback(
                status: .waitingForComposure,
                alignmentScore: max(0.72, rawAlign * 0.92),
                photographerHint: "构图已对位 · 等动作停稳…",
                voiceCue: "位置很好，保持稳住",
                readyForDecisiveShutter: false,
                horizontalNudge: 0
            )
            return (fb, false, nextSpeech(cue: fb.voiceCue, voiceEnabled: voiceEnabled, now: now))
        }

        if isBlinking {
            consecutiveReadyTicks = 0
            let fb = PoseGuidanceFeedback(
                status: .waitingForComposure,
                alignmentScore: max(0.74, rawAlign * 0.92),
                photographerHint: "检测到眨眼 · 正在守候睁眼瞬间…",
                voiceCue: nil,
                readyForDecisiveShutter: false,
                horizontalNudge: 0
            )
            return (fb, false, nil)
        }

        // 4. DECISIVE MOMENT REACHED: Aligned + Eyes Open + Hands Clear + Motion Settled!
        consecutiveReadyTicks += 1
        let isSteadyReady = consecutiveReadyTicks >= requiredReadyTicks
        var fireShutter = false
        if autoShutterEnabled && isSteadyReady && (now - lastAutoShutterTime >= autoShutterCooldown) {
            fireShutter = true
            lastAutoShutterTime = now
            consecutiveReadyTicks = 0
        }

        let readyCue = autoShutterEnabled ? "很好，保持别动" : "位置正好，可以拍了"
        let speech = fireShutter ? nil : (consecutiveReadyTicks == 1 ? nextSpeech(cue: readyCue, voiceEnabled: voiceEnabled, now: now) : nil)
        let fb = PoseGuidanceFeedback(
            status: .lockedReady,
            alignmentScore: max(0.88, rawAlign),
            photographerHint: autoShutterEnabled ? "神态姿态俱佳 · 自动抓拍就绪" : "神态姿态俱佳 · 现在按快门 ✨",
            voiceCue: readyCue,
            readyForDecisiveShutter: isSteadyReady,
            horizontalNudge: 0
        )
        return (fb, fireShutter, speech)
    }

    private mutating func nextSpeech(cue: String?, voiceEnabled: Bool, now: TimeInterval) -> String? {
        guard voiceEnabled, let cue, !cue.isEmpty else { return nil }
        let minGap = (cue == lastSpokenCue) ? (voiceCooldown * 1.8) : voiceCooldown
        guard now - lastVoiceTime >= minGap else { return nil }
        lastVoiceTime = now
        lastSpokenCue = cue
        return cue
    }
}
