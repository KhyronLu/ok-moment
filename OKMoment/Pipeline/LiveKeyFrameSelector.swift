import AVFoundation
import CoreImage
import Foundation
import Vision

/// Non-destructive key-frame timestamp stored inside `EditStack.tweaks`.
/// Absent (`nil`) means the original 12MP shutter JPEG (`original.img`) is used.
/// `original.img`, `original.mov`, `capturedStack`, and `recipeSnapshot` stay immutable.
enum LivePhotoKeyFrame {
    static let key = "live.v1.keyTime"

    static func time(in stack: EditStack) -> Double? {
        guard let value = stack.tweaks[key], value.isFinite, value >= 0 else { return nil }
        return Double(value)
    }

    static func applying(_ seconds: Double?, to stack: EditStack) -> EditStack {
        var next = stack
        if let seconds, seconds.isFinite, seconds >= 0 {
            next.tweaks[key] = Float(seconds)
        } else {
            next.tweaks.removeValue(forKey: key)
        }
        return next
    }
}

struct LiveKeyFrameFaceMetrics: Equatable, Sendable {
    let faceCount: Int
    /// Worst (minimum) isotropic-pixel Eye Aspect Ratio across prominent faces so any blinking subject penalizes the frame.
    let minEyeOpenness: Double
    let meanEyeOpenness: Double
    /// 0...1 symmetry between left and right eye openness (penalizes asymmetric wink / mid-blink).
    let eyeSymmetry: Double
    /// 0...1 natural smile or relaxed mouth vs. mid-speech / awkward open mouth.
    let mouthNaturalness: Double
    /// 0...1 Apple Vision `VNDetectFaceCaptureQualityRequest` score.
    let captureQuality: Double
    /// 0...1 head pose stability (penalizes extreme mid-turn yaw/roll).
    let frontality: Double
    /// Normalized Vision bounding box (origin bottom-left) of the primary face.
    let primaryFaceRect: CGRect?

    var isAbsoluteBlink: Bool { minEyeOpenness < 0.148 }
    var hasAwkwardExpression: Bool { mouthNaturalness < 0.58 || captureQuality < 0.44 }
}

/// 2D skeletal body pose & temporal motion composure metrics (`VNDetectHumanBodyPoseRequest`).
struct LiveKeyFramePoseMetrics: Equatable, Sendable {
    /// True when a wrist/hand overlaps or intrudes into the primary face region (scratching nose, wiping hair, blocking mouth).
    let handFaceOcclusion: Bool
    /// 0...1 postural balance & composure (shoulder levelness, head-neck alignment, non-flailing elbows/wrists).
    let poseComposure: Double
    /// Normalized 2D joint locations (`nose`, `neck`, `leftWrist`, `rightWrist`, etc.) for inter-frame joint velocity.
    let trackedJoints: [String: CGPoint]
}

struct LiveKeyFrameCandidate: Identifiable, Equatable, Sendable {
    let id: String
    /// `nil` represents the original high-resolution shutter still (`original.img`).
    let timeSeconds: Double?
    /// Timeline timestamp in seconds (equals shutter time when `timeSeconds == nil`).
    let displayTimeSeconds: Double
    let face: LiveKeyFrameFaceMetrics?
    let pose: LiveKeyFramePoseMetrics?
    let sharpness: Double
    let exposureBalance: Double
    /// Raw inter-frame optical + skeletal velocity (lower = calmer / more poised; local minimum = Action Apex).
    var motionVelocity: Double = 0

    // Populated by `LiveKeyFrameScoring.evaluate`:
    var score: Double = 0
    /// 0...1 relative eye openness against this person's own 88th-percentile open eyes in the same clip.
    var relativeEyeOpenness: Double = 1.0
    /// 0...1 composite pose & stillness composure score for UI telemetry.
    var motionComposureScore: Double = 1.0
    var isDetectedBlink: Bool = false
    var isDetectedAwkwardMotion: Bool = false
    var isActionApex: Bool = false

    var isOriginalShutter: Bool { timeSeconds == nil }
}

struct LiveKeyFrameRecommendation: Equatable, Sendable {
    /// `nil` means the original 12MP shutter JPEG is already the best frame.
    let recommendedTimeSeconds: Double?
    let shutterTimeSeconds: Double
    let durationSeconds: Double
    let reason: String
    let improvedOverShutter: Bool
    let candidates: [LiveKeyFrameCandidate]
}

/// Pure, deterministic V2 computational photography scoring engine for Live Photo Key-Frame selection.
/// Combines:
/// 1. Within-clip adaptive relative eye openness (`EAR / clipReferenceOpenEAR`) to catch blinks across any eye shape.
/// 2. Facial expression naturalness + Apple neural `faceCaptureQuality`.
/// 3. Human body pose composure & hand-over-face occlusion penalty (`VNDetectHumanBodyPoseRequest`).
/// 4. Temporal motion velocity & local-minimum "Action Apex" detection so limbs/hair/posture settle naturally.
/// 5. Temporal neighbor consistency (picks the stable middle of an open-eye window, never 1 frame before a blink).
enum LiveKeyFrameScoring {
    /// Rotation-invariant isotropic Eye Aspect Ratio using central-60% eyelid chord opening.
    /// Filtering outer corner tails gives sharper separation between open eyes and closed eyes in Vision Revision 3.
    static func eyeAspectRatio(points: [CGPoint]) -> Double {
        guard points.count >= 4 else { return 0.24 }
        var maxDistSq: CGFloat = 0
        var pA = points[0]
        var pB = points[1]
        for i in 0..<points.count {
            for j in (i + 1)..<points.count {
                let dx = points[j].x - points[i].x
                let dy = points[j].y - points[i].y
                let d2 = dx * dx + dy * dy
                if d2 > maxDistSq {
                    maxDistSq = d2
                    pA = points[i]
                    pB = points[j]
                }
            }
        }
        let width = sqrt(Double(maxDistSq))
        guard width > 1e-5 else { return 0 }
        let ux = Double(pB.x - pA.x) / width
        let uy = Double(pB.y - pA.y) / width
        let vx = -uy
        let vy = ux

        var fullMin = Double.greatestFiniteMagnitude
        var fullMax = -Double.greatestFiniteMagnitude
        var centralTop: [Double] = []
        var centralBottom: [Double] = []

        for p in points {
            let rx = Double(p.x - pA.x)
            let ry = Double(p.y - pA.y)
            let along = (rx * ux + ry * uy) / width
            let perp = rx * vx + ry * vy
            if perp < fullMin { fullMin = perp }
            if perp > fullMax { fullMax = perp }
            if along >= 0.18 && along <= 0.82 {
                if perp >= 0 { centralTop.append(perp) }
                if perp <= 0 { centralBottom.append(perp) }
            }
        }

        let fullSpan = max(0, fullMax - fullMin)
        // When central upper & lower eyelid points exist, use their robust mean chord span.
        if !centralTop.isEmpty && !centralBottom.isEmpty {
            let upper = centralTop.reduce(0, +) / Double(centralTop.count)
            let lower = centralBottom.reduce(0, +) / Double(centralBottom.count)
            let chordSpan = max(0, upper - lower)
            // Blend 65% central chord + 35% full envelope for stability across 6-pt and 8-pt contours.
            let effectiveHeight = 0.65 * (chordSpan * 1.18) + 0.35 * fullSpan
            return min(0.65, effectiveHeight / width)
        }
        return min(0.65, fullSpan / width)
    }

    /// Evaluates naturalness of the mouth in isotropic coordinates: favors a relaxed closed mouth
    /// or warm upturned smile, penalizing wide mid-speech / grimace / asymmetric open mouths.
    static func mouthNaturalness(outerLips: [CGPoint], innerLips: [CGPoint]?) -> Double {
        guard outerLips.count >= 4 else { return 0.78 }
        // Find mouth corners (maximum horizontal pair) for rotation invariance
        var maxDistSq: CGFloat = 0
        var cA = outerLips[0]
        var cB = outerLips[1]
        for i in 0..<outerLips.count {
            for j in (i + 1)..<outerLips.count {
                let d2 = pow(outerLips[j].x - outerLips[i].x, 2) + pow(outerLips[j].y - outerLips[i].y, 2)
                if d2 > maxDistSq {
                    maxDistSq = d2
                    cA = outerLips[i]
                    cB = outerLips[j]
                }
            }
        }
        let leftCorner = cA.x <= cB.x ? cA : cB
        let rightCorner = cA.x <= cB.x ? cB : cA
        let width = sqrt(Double(maxDistSq))
        guard width > 1e-5 else { return 0.78 }

        let ux = Double(rightCorner.x - leftCorner.x) / width
        let uy = Double(rightCorner.y - leftCorner.y) / width
        let vx = -uy
        let vy = ux // perpendicular upward axis in upright Vision coordinates (+Y up)

        let meanPerp = outerLips.reduce(0.0) { acc, p in
            acc + Double(p.x - leftCorner.x) * vx + Double(p.y - leftCorner.y) * vy
        } / Double(outerLips.count)
        // Corner height relative to mouth centroid along perpendicular upward axis (+ = upturned smile)
        let smileLift = (0.0 - meanPerp) / width

        let openRatio: Double
        if let inner = innerLips, inner.count >= 4 {
            let projs = inner.map { Double($0.x - leftCorner.x) * vx + Double($0.y - leftCorner.y) * vy }
            openRatio = max(0, ((projs.max() ?? 0) - (projs.min() ?? 0)) / width)
        } else {
            let projs = outerLips.map { Double($0.x - leftCorner.x) * vx + Double($0.y - leftCorner.y) * vy }
            openRatio = max(0, ((projs.max() ?? 0) - (projs.min() ?? 0)) / width - 0.28)
        }

        if openRatio < 0.11 {
            return min(1.0, 0.86 + max(-0.08, min(0.14, smileLift * 1.5)))
        }
        if openRatio <= 0.27 && smileLift >= -0.015 {
            return min(1.0, 0.91 + max(0, min(0.09, smileLift * 1.3)))
        }
        let excess = max(0, openRatio - 0.22)
        let smileMitigation = max(0, smileLift) * 1.4
        return max(0.18, min(0.75, 0.70 - excess * 1.65 + smileMitigation))
    }

    /// Computes normalized skeletal velocity (units/sec) between two consecutive frames' joint dictionaries.
    /// Wrists and elbows carry higher weight because mid-swing arms/hands create the most awkward poses.
    static func jointVelocity(from prev: [String: CGPoint], to next: [String: CGPoint], dt: Double) -> Double {
        guard dt > 1e-3, !prev.isEmpty, !next.isEmpty else { return 0 }
        let weights: [String: Double] = [
            "leftWrist": 2.2, "rightWrist": 2.2,
            "leftElbow": 1.5, "rightElbow": 1.5,
            "nose": 1.6, "neck": 1.0,
            "leftShoulder": 1.1, "rightShoulder": 1.1
        ]
        var weightedDisp = 0.0
        var weightTotal = 0.0
        for (joint, w) in weights {
            guard let p0 = prev[joint], let p1 = next[joint] else { continue }
            let d = hypot(Double(p1.x - p0.x), Double(p1.y - p0.y))
            weightedDisp += (d / dt) * w
            weightTotal += w
        }
        guard weightTotal > 0 else { return 0 }
        return weightedDisp / weightTotal
    }

    /// Evaluates postural composure & checks whether either wrist intrudes into the face region.
    static func evaluatePose(joints: [String: CGPoint], primaryFaceRect: CGRect?) -> LiveKeyFramePoseMetrics {
        guard !joints.isEmpty else {
            return LiveKeyFramePoseMetrics(handFaceOcclusion: false, poseComposure: 0.85, trackedJoints: [:])
        }

        // 1. Hand-over-face / face-touching check
        var handNearFace = false
        let effectiveFaceRect: CGRect? = primaryFaceRect ?? joints["nose"].map {
            CGRect(x: $0.x - 0.09, y: $0.y - 0.11, width: 0.18, height: 0.22)
        }
        if let face = effectiveFaceRect {
            let guardZone = face.insetBy(dx: -face.width * 0.22, dy: -face.height * 0.20)
            for wristKey in ["leftWrist", "rightWrist"] {
                if let wrist = joints[wristKey], guardZone.contains(wrist) {
                    handNearFace = true
                }
            }
        }

        // 2. Shoulder symmetry & head-neck composure
        var composure = 0.92
        if let ls = joints["leftShoulder"], let rs = joints["rightShoulder"] {
            let span = max(0.05, hypot(Double(rs.x - ls.x), Double(rs.y - ls.y)))
            let shoulderTilt = abs(Double(rs.y - ls.y)) / span
            if shoulderTilt > 0.22 {
                composure -= min(0.28, (shoulderTilt - 0.22) * 0.75)
            }
            // Awkward extreme elbow hike above shoulder line mid-flail
            let shoulderMidY = Double(ls.y + rs.y) * 0.5
            for elbowKey in ["leftElbow", "rightElbow"] {
                if let elbow = joints[elbowKey], Double(elbow.y) > shoulderMidY + span * 0.35 {
                    composure -= 0.10
                }
            }
            // Head-to-shoulder lateral off-axis wrenching
            if let nose = joints["nose"] {
                let midX = Double(ls.x + rs.x) * 0.5
                let lateralOffset = abs(Double(nose.x) - midX) / span
                if lateralOffset > 0.38 {
                    composure -= min(0.20, (lateralOffset - 0.38) * 0.5)
                }
            }
        }
        if handNearFace { composure -= 0.35 }
        return LiveKeyFramePoseMetrics(
            handFaceOcclusion: handNearFace,
            poseComposure: max(0.15, min(1.0, composure)),
            trackedJoints: joints
        )
    }

    static func evaluate(candidates rawCandidates: [LiveKeyFrameCandidate],
                         shutterTime: Double,
                         duration: Double) -> LiveKeyFrameRecommendation {
        guard !rawCandidates.isEmpty else {
            return LiveKeyFrameRecommendation(
                recommendedTimeSeconds: nil,
                shutterTimeSeconds: shutterTime,
                durationSeconds: duration,
                reason: "原快门帧最佳（完整高清）",
                improvedOverShutter: false,
                candidates: []
            )
        }

        let maxSharpness = max(1e-5, rawCandidates.map(\.sharpness).max() ?? 1)
        let faceEARs = rawCandidates.compactMap { ($0.face?.faceCount ?? 0) > 0 ? $0.face?.minEyeOpenness : nil }.sorted()
        let hasAnyFace = !faceEARs.isEmpty

        // Within-clip 88th-percentile open-eye reference adapts automatically to each person's natural eye shape!
        let clipRefEAR: Double = {
            guard !faceEARs.isEmpty else { return 0.26 }
            let idx = min(faceEARs.count - 1, Int(Double(faceEARs.count - 1) * 0.88))
            return max(0.16, faceEARs[idx])
        }()
        let clipMaxQuality = rawCandidates.compactMap { $0.face?.captureQuality }.max() ?? 0.75

        // Motion velocity normalization & local Action-Apex detection across chronologically ordered movie frames
        let movieIndices = rawCandidates.indices
            .filter { !rawCandidates[$0].isOriginalShutter }
            .sorted { rawCandidates[$0].displayTimeSeconds < rawCandidates[$1].displayTimeSeconds }

        var candidates = rawCandidates
        // Interpolate shutter still's motionVelocity from nearest movie samples if not pre-populated
        if let origIdx = candidates.firstIndex(where: \.isOriginalShutter),
           candidates[origIdx].motionVelocity == 0, !movieIndices.isEmpty {
            let nearest = movieIndices.min {
                abs(candidates[$0].displayTimeSeconds - shutterTime) < abs(candidates[$1].displayTimeSeconds - shutterTime)
            }!
            candidates[origIdx].motionVelocity = candidates[nearest].motionVelocity
        }

        let motionValues = candidates.map(\.motionVelocity).sorted()
        let p90Motion: Double = {
            guard !motionValues.isEmpty else { return 1 }
            let idx = min(motionValues.count - 1, Int(Double(motionValues.count - 1) * 0.90))
            return max(0.035, motionValues[idx])
        }()
        let hasSignificantClipMotion = (motionValues.max() ?? 0) > 0.045

        // Flag local motion minima ("Action Apex / 动作定格点") on timeline
        for pos in movieIndices.indices {
            let idx = movieIndices[pos]
            let v = candidates[idx].motionVelocity
            let prevV = pos > 0 ? candidates[movieIndices[pos - 1]].motionVelocity : v
            let nextV = pos + 1 < movieIndices.count ? candidates[movieIndices[pos + 1]].motionVelocity : v
            let relV = min(1.5, v / p90Motion)
            if hasSignificantClipMotion && v <= prevV + 0.004 && v <= nextV + 0.004 && relV < 0.48 {
                candidates[idx].isActionApex = true
            }
        }

        // First-pass per-frame quality & hard-defect flags
        for i in candidates.indices {
            var item = candidates[i]
            let relSharp = min(1.0, max(0.0, item.sharpness / maxSharpness))
            let relMotion = hasSignificantClipMotion ? min(1.35, max(0.0, item.motionVelocity / p90Motion)) : 0.0
            let poseComp = item.pose?.poseComposure ?? 0.88
            let handOccluded = item.pose?.handFaceOcclusion == true
            let stillness = max(0.0, 1.0 - min(1.0, relMotion * 0.85))
            item.motionComposureScore = max(0.0, min(1.0, 0.58 * stillness + 0.42 * poseComp))
            item.isDetectedAwkwardMotion = handOccluded || (hasSignificantClipMotion && relMotion > 0.72) || poseComp < 0.58

            let dt = abs(item.displayTimeSeconds - shutterTime)
            let proximity = exp(-(dt * dt) / (2.0 * 0.65 * 0.65))

            if hasAnyFace {
                if let face = item.face, face.faceCount > 0 {
                    let relEye = min(1.15, max(0.0, face.minEyeOpenness / clipRefEAR))
                    item.relativeEyeOpenness = min(1.0, relEye)
                    // Blink if < 75% of this person's own open-eye baseline in the clip, OR absolute closed threshold
                    let isBlink = face.isAbsoluteBlink || (clipRefEAR >= 0.18 && relEye < 0.75)
                    let isSquint = !isBlink && (relEye < 0.87 || face.minEyeOpenness < 0.185)
                    item.isDetectedBlink = isBlink

                    let eyeScore = min(1.0, max(0.0, (relEye - 0.45) / 0.52))
                    var value = 0.34 * eyeScore
                        + 0.22 * face.captureQuality
                        + 0.17 * face.mouthNaturalness
                        + 0.15 * item.motionComposureScore
                        + 0.08 * relSharp
                        + 0.04 * (face.eyeSymmetry * face.frontality)
                        + 0.025 * proximity

                    if isBlink {
                        value -= 0.65
                    } else if isSquint {
                        value -= 0.26
                    }
                    if face.mouthNaturalness < 0.54 {
                        value -= 0.18
                    }
                    if handOccluded {
                        value -= 0.42
                    }
                    if hasSignificantClipMotion && relMotion > 0.68 {
                        value -= 0.26 * relMotion
                    }
                    if item.isActionApex && !isBlink {
                        value += 0.09
                    }
                    // Modest 12MP tie-breaker ONLY when original shutter is genuinely eyes-wide-open, poised, and crisp!
                    if item.isOriginalShutter
                        && !isBlink && !isSquint
                        && !item.isDetectedAwkwardMotion
                        && !face.hasAwkwardExpression
                        && face.mouthNaturalness >= 0.72
                        && face.captureQuality >= clipMaxQuality - 0.07
                        && relSharp >= 0.80 {
                        value += 0.048
                    }
                    item.score = value
                } else {
                    // Lost the face in a portrait clip -> strong penalty
                    item.relativeEyeOpenness = 0
                    item.score = 0.12 * relSharp + 0.02 * proximity - 0.35
                }
            } else {
                var value = 0.62 * relSharp
                    + 0.24 * item.motionComposureScore
                    + 0.11 * item.exposureBalance
                    + 0.03 * proximity
                if hasSignificantClipMotion && relMotion > 0.72 {
                    value -= 0.24 * relMotion
                }
                if item.isActionApex {
                    value += 0.08
                }
                if item.isOriginalShutter && !item.isDetectedAwkwardMotion && relSharp >= 0.80 {
                    value += 0.10
                }
                item.score = value
            }
            candidates[i] = item
        }

        // Second-pass temporal window stability: reward interior frames flanked on BOTH sides
        // (including the shutter instant!) by open-eye, calm neighbors so we pick the safe middle
        // of an open-eye window rather than the frame right before/after a blink!
        let timelineIndices = candidates.indices.sorted {
            if abs(candidates[$0].displayTimeSeconds - candidates[$1].displayTimeSeconds) > 1e-4 {
                return candidates[$0].displayTimeSeconds < candidates[$1].displayTimeSeconds
            }
            return candidates[$0].isOriginalShutter && !candidates[$1].isOriginalShutter
        }
        if timelineIndices.count >= 3 {
            var bonusByIndex: [Int: Double] = [:]
            for pos in timelineIndices.indices {
                let idx = timelineIndices[pos]
                guard !candidates[idx].isDetectedBlink, !candidates[idx].isDetectedAwkwardMotion else { continue }
                let hasPrev = pos > 0
                let hasNext = pos + 1 < timelineIndices.count
                let prevClean = hasPrev && !candidates[timelineIndices[pos - 1]].isDetectedBlink && !candidates[timelineIndices[pos - 1]].isDetectedAwkwardMotion
                let nextClean = hasNext && !candidates[timelineIndices[pos + 1]].isDetectedBlink && !candidates[timelineIndices[pos + 1]].isDetectedAwkwardMotion
                if prevClean && nextClean {
                    bonusByIndex[idx] = 0.055
                } else if (hasPrev && !prevClean) || (hasNext && !nextClean) {
                    // Immediately adjacent to a blink or sudden motion -> edge-of-blink caution penalty
                    bonusByIndex[idx] = -0.035
                }
            }
            for (idx, delta) in bonusByIndex {
                candidates[idx].score += delta
            }
        }

        let originalShutter = candidates.first(where: \.isOriginalShutter)
        let bestOverall = candidates.max(by: { $0.score < $1.score }) ?? candidates[0]

        let shutterScore = originalShutter?.score ?? -Double.greatestFiniteMagnitude
        let margin = bestOverall.score - shutterScore
        let shouldReplace = !bestOverall.isOriginalShutter && margin > 0.020

        if !shouldReplace {
            return LiveKeyFrameRecommendation(
                recommendedTimeSeconds: nil,
                shutterTimeSeconds: shutterTime,
                durationSeconds: duration,
                reason: "原快门帧最佳（完整高清）",
                improvedOverShutter: false,
                candidates: candidates
            )
        }

        let reason: String
        if let orig = originalShutter {
            if orig.isDetectedBlink && !bestOverall.isDetectedBlink {
                reason = "已避开闭眼 · 定格最佳眼神"
            } else if let of = orig.face, let bf = bestOverall.face,
                      bf.minEyeOpenness - of.minEyeOpenness >= 0.035 && orig.relativeEyeOpenness < 0.88 {
                reason = "已避开眨眼 · 眼神更自然"
            } else if orig.pose?.handFaceOcclusion == true && bestOverall.pose?.handFaceOcclusion != true {
                reason = "已避开手部遮挡 · 姿态更舒展"
            } else if orig.isDetectedAwkwardMotion && !bestOverall.isDetectedAwkwardMotion {
                reason = "已避开怪动作 · 定格自然姿态"
            } else if let of = orig.face, let bf = bestOverall.face,
                      (bf.mouthNaturalness - of.mouthNaturalness >= 0.08 || bf.captureQuality - of.captureQuality >= 0.07) {
                reason = "已选更自然表情与神态"
            } else if bestOverall.sharpness > orig.sharpness * 1.14 {
                reason = hasAnyFace ? "已避开快门抖动 · 人像更清晰" : "已避开快门抖动 · 画面更清晰"
            } else if bestOverall.isActionApex {
                reason = "已定格动作最稳瞬间"
            } else {
                reason = hasAnyFace ? "已优选最佳神态与姿态帧" : "已优选更稳封面帧"
            }
        } else {
            reason = "已优选最佳封面帧"
        }

        return LiveKeyFrameRecommendation(
            recommendedTimeSeconds: bestOverall.timeSeconds,
            shutterTimeSeconds: shutterTime,
            durationSeconds: duration,
            reason: reason,
            improvedOverShutter: true,
            candidates: candidates
        )
    }
}

/// On-device V2 Vision + Pose + Temporal Action-Apex Live Photo Best-Frame engine.
/// Evaluates `original.img` alongside ~24 dense frames across `original.mov` using:
/// - `VNDetectFaceLandmarksRequest` (Revision 3) in isotropic pixel coordinates + adaptive within-clip eye calibration
/// - `VNDetectFaceCaptureQualityRequest`
/// - `VNDetectHumanBodyPoseRequest` (hand-over-face occlusion, shoulder/head composure, skeletal joint velocity)
/// - Inter-frame subject-weighted optical luma velocity & Action-Apex detection
/// Zero cloud calls, zero mutation of `original.img` or `original.mov`.
enum LiveKeyFrameSelector {
    static func stillImageTime(in movieURL: URL) async -> Double {
        let asset = AVURLAsset(url: movieURL)
        let duration = (try? await asset.load(.duration).seconds) ?? 1.5
        let fallback = max(0, duration * 0.5)
        guard let metadataTracks = try? await asset.loadTracks(withMediaType: .metadata), !metadataTracks.isEmpty else {
            return fallback
        }
        for track in metadataTracks {
            guard let formats = try? await track.load(.formatDescriptions),
                  let format = formats.first,
                  let ids = CMMetadataFormatDescriptionGetIdentifiers(format) as? [String],
                  ids.contains(where: { $0.contains("com.apple.quicktime.still-image-time") }) else { continue }
            guard let reader = try? AVAssetReader(asset: asset) else { continue }
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            guard reader.canAdd(output) else { continue }
            reader.add(output)
            guard reader.startReading() else { continue }
            defer { reader.cancelReading() }
            while let sample = output.copyNextSampleBuffer() {
                if let group = AVTimedMetadataGroup(sampleBuffer: sample),
                   group.items.contains(where: { ($0.identifier?.rawValue ?? "").contains("com.apple.quicktime.still-image-time") }) {
                    let sec = group.timeRange.start.seconds
                    if sec.isFinite && sec >= 0 { return sec }
                }
            }
        }
        return fallback
    }

    static func selectBestFrame(stillData: Data, movieURL: URL, maxSamples: Int = 24) async throws -> LiveKeyFrameRecommendation {
        try Task.checkCancellation()
        let task = Task.detached(priority: .utility) {
            try await analyze(stillData: stillData, movieURL: movieURL, maxSamples: maxSamples)
        }
        return try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
    }

    private struct RawMovieFrameSample {
        var candidate: LiveKeyFrameCandidate
        let thumbLuma: [UInt8] // compact 48x36 grid for temporal optical velocity
    }

    private static let motionGridW = 48
    private static let motionGridH = 36

    private static func analyze(stillData: Data, movieURL: URL, maxSamples: Int) async throws -> LiveKeyFrameRecommendation {
        let asset = AVURLAsset(url: movieURL)
        let duration = max(0.05, try await asset.load(.duration).seconds)
        let shutterTime = await stillImageTime(in: movieURL)

        var stillCandidate: LiveKeyFrameCandidate?
        let pipeline = ImagePipeline.shared

        // 1. Evaluate the original 12MP shutter JPEG at analysis resolution (<= 512px)
        if let stillCG = decodeForAnalysis(jpegData: stillData, pipeline: pipeline) {
            let (face, pose, sharp, balance, _) = evaluateImage(stillCG)
            stillCandidate = LiveKeyFrameCandidate(
                id: "original",
                timeSeconds: nil,
                displayTimeSeconds: shutterTime,
                face: face,
                pose: pose,
                sharpness: sharp,
                exposureBalance: balance
            )
        }

        // 2. Dense 24-sample streaming scan across [shutterTime - 1.15s, shutterTime + 1.15s] (~11-12 fps)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            let only = stillCandidate.map { [$0] } ?? []
            return LiveKeyFrameScoring.evaluate(candidates: only, shutterTime: shutterTime, duration: duration)
        }
        let preferred = try await videoTrack.load(.preferredTransform)
        let windowStart = max(0, shutterTime - 1.15)
        let windowEnd = min(duration, shutterTime + 1.15)
        let span = max(0.1, windowEnd - windowStart)
        let sampleStride = span / Double(max(1, maxSamples))

        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: windowStart, preferredTimescale: 600),
            duration: CMTime(seconds: span, preferredTimescale: 600)
        )
        let output = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            let only = stillCandidate.map { [$0] } ?? []
            return LiveKeyFrameScoring.evaluate(candidates: only, shutterTime: shutterTime, duration: duration)
        }
        reader.add(output)
        guard reader.startReading() else {
            let only = stillCandidate.map { [$0] } ?? []
            return LiveKeyFrameScoring.evaluate(candidates: only, shutterTime: shutterTime, duration: duration)
        }
        defer { if reader.status == .reading { reader.cancelReading() } }

        var movieSamples: [RawMovieFrameSample] = []
        movieSamples.reserveCapacity(maxSamples + 2)
        var nextSampleTime = windowStart
        var index = 0

        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard pts.isFinite, pts + 0.004 >= nextSampleTime else { continue }
            nextSampleTime = pts + sampleStride
            autoreleasepool {
                guard let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
                let upright = LivePhotoRenderer.upright(CIImage(cvPixelBuffer: buffer), preferred: preferred)
                guard let cg = downscaledCGImage(upright, maxDimension: 512, pipeline: pipeline) else { return }
                let (face, pose, sharp, balance, lumaGrid) = evaluateImage(cg)
                let cand = LiveKeyFrameCandidate(
                    id: String(format: "t-%.3f-%d", pts, index),
                    timeSeconds: pts,
                    displayTimeSeconds: pts,
                    face: face,
                    pose: pose,
                    sharpness: sharp,
                    exposureBalance: balance
                )
                movieSamples.append(RawMovieFrameSample(candidate: cand, thumbLuma: lumaGrid))
                index += 1
            }
            if index >= maxSamples + 2 { break }
        }

        // 3. Compute temporal optical + skeletal joint + face velocity across adjacent movie samples
        if movieSamples.count >= 2 {
            for i in movieSamples.indices {
                var velAccum = 0.0
                var count = 0.0
                for neighbor in [i - 1, i + 1] where neighbor >= 0 && neighbor < movieSamples.count {
                    let dt = max(0.02, abs(movieSamples[i].candidate.displayTimeSeconds - movieSamples[neighbor].candidate.displayTimeSeconds))
                    let lumaVel = opticalVelocity(
                        a: movieSamples[i].thumbLuma,
                        b: movieSamples[neighbor].thumbLuma,
                        subjectRect: movieSamples[i].candidate.face?.primaryFaceRect,
                        dt: dt
                    )
                    let skelVel = LiveKeyFrameScoring.jointVelocity(
                        from: movieSamples[neighbor].candidate.pose?.trackedJoints ?? [:],
                        to: movieSamples[i].candidate.pose?.trackedJoints ?? [:],
                        dt: dt
                    )
                    let faceVel: Double = {
                        guard let r0 = movieSamples[neighbor].candidate.face?.primaryFaceRect,
                              let r1 = movieSamples[i].candidate.face?.primaryFaceRect else { return 0 }
                        return hypot(Double(r1.midX - r0.midX), Double(r1.midY - r0.midY)) / dt
                    }()
                    // Fuse pixel optical motion + skeletal limb velocity + head motion
                    let combined = 0.45 * lumaVel + 0.38 * skelVel + 0.17 * faceVel
                    velAccum += combined
                    count += 1
                }
                if count > 0 {
                    movieSamples[i].candidate.motionVelocity = velAccum / count
                }
            }
        }

        var allCandidates: [LiveKeyFrameCandidate] = []
        if let stillCandidate { allCandidates.append(stillCandidate) }
        allCandidates.append(contentsOf: movieSamples.map(\.candidate))

        return LiveKeyFrameScoring.evaluate(candidates: allCandidates, shutterTime: shutterTime, duration: duration)
    }

    private static func opticalVelocity(a: [UInt8], b: [UInt8], subjectRect: CGRect?, dt: Double) -> Double {
        guard a.count == motionGridW * motionGridH, b.count == a.count, dt > 1e-3 else { return 0 }
        // Subject ROI (expanded downward to include shoulders/hands when a face is present)
        let subjectBox: CGRect? = subjectRect.map {
            CGRect(x: max(0, $0.minX - $0.width * 0.45),
                   y: max(0, $0.minY - $0.height * 1.4),
                   width: min(1, $0.width * 1.9),
                   height: min(1, $0.height * 2.6))
        }
        var diffSum = 0.0
        var weightSum = 0.0
        for y in 0..<motionGridH {
            let normY = 1.0 - (CGFloat(y) + 0.5) / CGFloat(motionGridH)
            for x in 0..<motionGridW {
                let normX = (CGFloat(x) + 0.5) / CGFloat(motionGridW)
                let idx = y * motionGridW + x
                let diff = abs(Double(a[idx]) - Double(b[idx])) / 255.0
                let w: Double = (subjectBox?.contains(CGPoint(x: normX, y: normY)) == true) ? 2.5 : 0.7
                diffSum += diff * w
                weightSum += w
            }
        }
        guard weightSum > 0 else { return 0 }
        // Scale to units/sec comparable to normalized keypoint velocity
        return (diffSum / weightSum) / min(0.25, max(0.03, dt)) * 0.14
    }

    /// Generates lightweight upright filmstrip thumbnails across the Live Photo movie for interactive scrubbing.
    static func filmstripThumbnails(from movieURL: URL, count: Int = 12, maxDimension: CGFloat = 150) async throws -> [(time: Double, image: CGImage)] {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: movieURL)
        let duration = max(0.05, try await asset.load(.duration).seconds)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { return [] }
        let preferred = try await videoTrack.load(.preferredTransform)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }
        defer { if reader.status == .reading { reader.cancelReading() } }

        let targetCount = max(2, count)
        let stride = duration / Double(targetCount)
        let pipeline = ImagePipeline.shared
        var results: [(time: Double, image: CGImage)] = []
        results.reserveCapacity(targetCount)
        var nextTime = 0.0

        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard pts.isFinite, pts + 0.004 >= nextTime else { continue }
            nextTime = pts + stride
            autoreleasepool {
                guard let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
                let upright = LivePhotoRenderer.upright(CIImage(cvPixelBuffer: buffer), preferred: preferred)
                if let cg = downscaledCGImage(upright, maxDimension: maxDimension, pipeline: pipeline) {
                    results.append((pts, cg))
                }
            }
            if results.count >= targetCount { break }
        }
        return results
    }

    // MARK: - Vision (Face + Capture Quality + Human Body Pose) & Sharpness Evaluation

    private static func decodeForAnalysis(jpegData: Data, pipeline: ImagePipeline) -> CGImage? {
        guard let raw = CIImage(data: jpegData, options: [.applyOrientationProperty: true]) else { return nil }
        let normalized = raw.transformed(by: .init(translationX: -raw.extent.minX, y: -raw.extent.minY))
        return downscaledCGImage(normalized, maxDimension: 512, pipeline: pipeline)
    }

    private static func downscaledCGImage(_ image: CIImage, maxDimension: CGFloat, pipeline: ImagePipeline) -> CGImage? {
        let extent = image.extent
        guard extent.width > 1, extent.height > 1 else { return nil }
        let scale = min(1, maxDimension / max(extent.width, extent.height))
        let resized = scale < 1
            ? image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            : image
        let normalized = resized.transformed(by: .init(translationX: -resized.extent.minX, y: -resized.extent.minY))
        return pipeline.context.createCGImage(normalized, from: normalized.extent, format: .RGBA8, colorSpace: pipeline.colorSpace)
    }

    static func evaluateImage(_ cgImage: CGImage) -> (
        face: LiveKeyFrameFaceMetrics?,
        pose: LiveKeyFramePoseMetrics?,
        sharpness: Double,
        exposureBalance: Double,
        lumaGrid: [UInt8]
    ) {
        let (face, pose) = detectFaceAndBodyMetrics(in: cgImage)
        let (sharpness, balance, lumaGrid) = measureSharpnessExposureAndMotionGrid(in: cgImage, focusRect: face?.primaryFaceRect)
        return (face, pose, sharpness, balance, lumaGrid)
    }

    private static func detectFaceAndBodyMetrics(in cgImage: CGImage) -> (LiveKeyFrameFaceMetrics?, LiveKeyFramePoseMetrics?) {
        let landmarksRequest = VNDetectFaceLandmarksRequest()
        landmarksRequest.revision = VNDetectFaceLandmarksRequestRevision3
        let qualityRequest = VNDetectFaceCaptureQualityRequest()
        let bodyPoseRequest = VNDetectHumanBodyPoseRequest()

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([landmarksRequest, qualityRequest, bodyPoseRequest])
        } catch {
            // Fallback if body pose isn't supported in a synthetic test image context
            try? handler.perform([landmarksRequest, qualityRequest])
        }

        let imageSize = CGSize(width: cgImage.width, height: cgImage.height)
        let landmarkFaces = landmarksRequest.results ?? []
        let qualityFaces = qualityRequest.results ?? []

        var faceMetrics: LiveKeyFrameFaceMetrics?
        if !landmarkFaces.isEmpty {
            let sorted = landmarkFaces.sorted { ($0.boundingBox.width * $0.boundingBox.height) > ($1.boundingBox.width * $1.boundingBox.height) }
            let primaryArea = max(1e-5, sorted[0].boundingBox.width * sorted[0].boundingBox.height)
            let prominent = sorted.prefix(4).filter { ($0.boundingBox.width * $0.boundingBox.height) >= primaryArea * 0.25 }

            var minEye = Double.greatestFiniteMagnitude
            var eyeSum = 0.0
            var symSum = 0.0
            var mouthSum = 0.0
            var qualitySum = 0.0
            var frontalitySum = 0.0

            for obs in prominent {
                // CRITICAL: Use isotropic pixel coordinates (`pointsInImage`) rather than `normalizedPoints`
                // so non-square face bounding boxes NEVER distort vertical-to-horizontal eye aspect ratio!
                let leftEAR = obs.landmarks?.leftEye.map {
                    LiveKeyFrameScoring.eyeAspectRatio(points: $0.pointsInImage(imageSize: imageSize))
                } ?? 0.24
                let rightEAR = obs.landmarks?.rightEye.map {
                    LiveKeyFrameScoring.eyeAspectRatio(points: $0.pointsInImage(imageSize: imageSize))
                } ?? 0.24
                let worstEye = min(leftEAR, rightEAR)
                let avgEye = (leftEAR + rightEAR) * 0.5
                let sym = 1.0 - min(1.0, abs(leftEAR - rightEAR) / max(0.15, max(leftEAR, rightEAR)))

                let mouth = obs.landmarks?.outerLips.map { outer in
                    let innerPts = obs.landmarks?.innerLips?.pointsInImage(imageSize: imageSize)
                    return LiveKeyFrameScoring.mouthNaturalness(
                        outerLips: outer.pointsInImage(imageSize: imageSize),
                        innerLips: innerPts
                    )
                } ?? 0.78

                let matchedQuality = qualityFaces.min(by: { a, b in
                    let da = hypot(a.boundingBox.midX - obs.boundingBox.midX, a.boundingBox.midY - obs.boundingBox.midY)
                    let db = hypot(b.boundingBox.midX - obs.boundingBox.midX, b.boundingBox.midY - obs.boundingBox.midY)
                    return da < db
                })?.faceCaptureQuality.map(Double.init) ?? 0.65

                let yaw = abs(obs.yaw?.doubleValue ?? 0)
                let roll = abs(obs.roll?.doubleValue ?? 0)
                let front = max(0.35, 1.0 - min(1.0, yaw / 1.15) * 0.35 - min(1.0, roll / 1.25) * 0.20)

                minEye = min(minEye, worstEye)
                eyeSum += avgEye
                symSum += sym
                mouthSum += mouth
                qualitySum += matchedQuality
                frontalitySum += front
            }

            let count = Double(prominent.count)
            faceMetrics = LiveKeyFrameFaceMetrics(
                faceCount: prominent.count,
                minEyeOpenness: minEye.isFinite ? minEye : 0.24,
                meanEyeOpenness: eyeSum / count,
                eyeSymmetry: symSum / count,
                mouthNaturalness: mouthSum / count,
                captureQuality: qualitySum / count,
                frontality: frontalitySum / count,
                primaryFaceRect: sorted.first?.boundingBox
            )
        }

        var poseMetrics: LiveKeyFramePoseMetrics?
        if let primaryBody = bodyPoseRequest.results?.first {
            let wanted: [(String, VNHumanBodyPoseObservation.JointName)] = [
                ("nose", .nose), ("neck", .neck),
                ("leftShoulder", .leftShoulder), ("rightShoulder", .rightShoulder),
                ("leftElbow", .leftElbow), ("rightElbow", .rightElbow),
                ("leftWrist", .leftWrist), ("rightWrist", .rightWrist),
                ("root", .root)
            ]
            var joints: [String: CGPoint] = [:]
            for (name, jointName) in wanted {
                if let pt = try? primaryBody.recognizedPoint(jointName), pt.confidence >= 0.25 {
                    joints[name] = pt.location
                }
            }
            if !joints.isEmpty {
                poseMetrics = LiveKeyFrameScoring.evaluatePose(
                    joints: joints,
                    primaryFaceRect: faceMetrics?.primaryFaceRect
                )
            }
        }

        return (faceMetrics, poseMetrics)
    }

    private static func measureSharpnessExposureAndMotionGrid(
        in cgImage: CGImage,
        focusRect: CGRect?
    ) -> (sharpness: Double, exposureBalance: Double, lumaGrid: [UInt8]) {
        let srcW = cgImage.width
        let srcH = cgImage.height
        let emptyGrid = [UInt8](repeating: 0, count: motionGridW * motionGridH)
        guard srcW >= 8, srcH >= 8 else { return (0, 0.5, emptyGrid) }

        let colorSpace = CGColorSpaceCreateDeviceGray()

        // 1. Compact 48x36 luma signature for inter-frame temporal motion velocity
        var motionGrid = emptyGrid
        _ = motionGrid.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: motionGridW, height: motionGridH,
                                      bitsPerComponent: 8, bytesPerRow: motionGridW,
                                      space: colorSpace, bitmapInfo: 0) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: motionGridW, height: motionGridH))
            return true
        }

        // 2. 160px Sobel sharpness & exposure balance focused on face/subject ROI
        let targetMax = 160
        let scale = min(1.0, Double(targetMax) / Double(max(srcW, srcH)))
        let w = max(8, Int((Double(srcW) * scale).rounded()))
        let h = max(8, Int((Double(srcH) * scale).rounded()))

        var gray = [UInt8](repeating: 0, count: w * h)
        let ok = gray.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w,
                                      space: colorSpace, bitmapInfo: 0) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return (0, 0.5, motionGrid) }

        let minX: Int, maxX: Int, minY: Int, maxY: Int
        if let rect = focusRect, rect.width > 0.04, rect.height > 0.04 {
            minX = max(1, Int(floor(rect.minX * CGFloat(w))))
            maxX = min(w - 2, Int(ceil(rect.maxX * CGFloat(w))))
            minY = max(1, Int(floor((1.0 - rect.maxY) * CGFloat(h))))
            maxY = min(h - 2, Int(ceil((1.0 - rect.minY) * CGFloat(h))))
        } else {
            minX = max(1, w / 5)
            maxX = min(w - 2, w * 4 / 5)
            minY = max(1, h / 5)
            maxY = min(h - 2, h * 4 / 5)
        }
        guard maxX > minX, maxY > minY else { return (0, 0.5, motionGrid) }

        var energySum: Double = 0
        var lumaSum: Double = 0
        var clippedCount = 0
        var pixelCount = 0

        for y in minY...maxY {
            let row = y * w
            let prev = (y - 1) * w
            let next = (y + 1) * w
            for x in minX...maxX {
                let c = Double(gray[row + x])
                let gx = Double(gray[row + x + 1]) - Double(gray[row + x - 1])
                let gy = Double(gray[next + x]) - Double(gray[prev + x])
                energySum += gx * gx + gy * gy
                lumaSum += c
                if c <= 6 || c >= 249 { clippedCount += 1 }
                pixelCount += 1
            }
        }
        guard pixelCount > 0 else { return (0, 0.5, motionGrid) }
        let sharpness = energySum / Double(pixelCount)
        let meanNorm = (lumaSum / Double(pixelCount)) / 255.0
        let clippedFrac = Double(clippedCount) / Double(pixelCount)
        let exposureBalance = max(0, min(1, 1.0 - abs(meanNorm - 0.50) * 1.1 - clippedFrac * 1.4))
        return (sharpness, exposureBalance, motionGrid)
    }
}
