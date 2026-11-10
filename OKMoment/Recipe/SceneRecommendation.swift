import Foundation

/// Transient evidence only: never serialized into an EditStack or CaptureRecord.
struct SceneSignals: Equatable {
    var faceConfidence: Float = 0
    var portrait: Float = 0
    var colorfulScene: Float = 0
    var street: Float = 0
    var monochromeScene: Float = 0
    var daily: Float = 0
    var luminance: Float = 0.5
    var saturation: Float = 0.5
    var contrast: Float = 0
    var skinFraction: Float = 0
}

struct SceneRecommendation: Equatable, Identifiable {
    enum Scene: String { case portrait, colorful, street, daily }
    let scene: Scene
    let recipeID: String
    /// Short scene/light description; UI can append “ · 推荐 <recipe name>”.
    let reason: String
    var id: String { scene.rawValue }
}

struct SceneRecommendationEngine {
    private(set) var recommendation: SceneRecommendation?
    private(set) var dismissedScene: SceneRecommendation.Scene?
    private var pending: SceneRecommendation?
    private var pendingSince: TimeInterval = 0
    private var lastObservation: TimeInterval?
    private var stable: SceneRecommendation?
    var selectedRecipeID: String = "colorstyle_20261108_ricoh_neg" {
        didSet { refreshVisible() }
    }
    let stabilityDuration: TimeInterval = 1

    static func classify(_ s: SceneSignals) -> SceneRecommendation? {
        // Clear faces win over colorful clothes/backgrounds. Skin alone is not a face.
        if s.faceConfidence >= 0.7 || s.portrait >= 0.65 ||
            (s.portrait >= 0.45 && s.skinFraction >= 0.18) {
            return .init(scene: .portrait, recipeID: "colorstyle_20261108_fuji_nc", reason: "人像场景")
        }
        if s.colorfulScene >= 0.6 && s.saturation >= 0.22 && s.luminance >= 0.16 {
            return .init(scene: .colorful, recipeID: "colorstyle_20261108_ricoh_posi", reason: "鲜明色彩")
        }
        if s.street >= 0.65 {
            return .init(scene: .street, recipeID: "colorstyle_20261108_ricoh_neg", reason: "城市街景")
        }
        if s.monochromeScene >= 0.6 &&
            (s.saturation < 0.25 || s.luminance < 0.2 || s.contrast > 0.28) {
            // The supplied four LUTs have no monochrome look. Stay silent.
            return nil
        }
        // “No evidence” is not a confident daily scene; darkness alone is not night scenery.
        if s.daily >= 0.65 && s.luminance > 0.12 {
            return .init(scene: .daily, recipeID: "colorstyle_20261108_fuji_cc", reason: "日常快照")
        }
        return nil
    }

    mutating func update(_ signals: SceneSignals, at time: TimeInterval) {
        guard time.isFinite else { suspend(); return }
        if let previous = lastObservation, time < previous || time - previous > 1.6 {
            pending = nil; stable = nil
        }
        lastObservation = time
        guard let candidate = Self.classify(signals) else {
            // Uncertainty hides the hint but must not re-arm a dismissed scene.
            pending = nil; stable = nil; recommendation = nil
            return
        }
        if candidate != pending {
            pending = candidate; pendingSince = time
            stable = nil; recommendation = nil
        }
        guard time - pendingSince >= stabilityDuration else { return }
        stable = candidate
        if let dismissedScene, dismissedScene != candidate.scene {
            self.dismissedScene = nil // Only a confidently stable different category re-arms.
        }
        refreshVisible()
    }

    mutating func dismiss() {
        guard let recommendation else { return }
        dismissedScene = recommendation.scene
        self.recommendation = nil
    }

    /// Disable/background: discard stale evidence, retain this-scene dismissal.
    mutating func suspend() {
        pending = nil; stable = nil; recommendation = nil; lastObservation = nil
    }

    private mutating func refreshVisible() {
        guard let stable, stable.scene != dismissedScene,
              stable.recipeID != selectedRecipeID else {
            recommendation = nil; return
        }
        recommendation = stable
    }
}

struct ViewfinderMetrics: Equatable {
    var previewFPS: Double = 0
    var thumbnailFPS: Double = 0
    var recognitionHz: Double = 0
    var thumbnailMilliseconds: Double = 0
    var recognitionMilliseconds: Double = 0
    var thumbnailTargetFPS: Double = 15
    var recognitionTargetHz: Double = 1.5
    var thumbnailDimension: Int = 128
    var droppedThumbnailFrames: Int = 0
    var droppedRecognitionFrames: Int = 0
    var auxiliaryFailures: Int = 0
    var previewSlow: Bool = false
}

/// Hysteresis avoids a fast/slow oscillation. Metrics are observations, not device acceptance.
struct ViewfinderBudget {
    private(set) var level = 0
    private var slowWindows = 0
    private var healthyWindows = 0
    var thumbnailFPS: Double { [15, 10, 6, 3][level] }
    var thumbnailDimension: Int { level == 0 ? 128 : 96 }
    var recognitionHz: Double { [1.5, 1, 1, 0][level] }
    mutating func record(previewFPS: Double) {
        if previewFPS < 24 {
            slowWindows += 1; healthyWindows = 0
            if slowWindows >= 2 { level = min(3, level + 1); slowWindows = 0 }
        } else if previewFPS >= 27 {
            healthyWindows += 1; slowWindows = 0
            if healthyWindows >= 5 { level = max(0, level - 1); healthyWindows = 0 }
        } else { slowWindows = 0; healthyWindows = 0 }
    }
}


/// Keeps a fixed deadline phase instead of rounding each period to the next camera frame.
/// Each due interval is consumed once, including when its frame is dropped as busy.
struct ViewfinderCadence {
    private var nextDue: TimeInterval?
    private var previousRate: Double?
    mutating func reset() { nextDue = nil; previousRate = nil }
    mutating func consumeIfDue(at time: TimeInterval, rate: Double) -> Bool {
        guard time.isFinite, rate.isFinite, rate > 0 else { return false }
        let period = 1 / rate
        if previousRate != rate || nextDue == nil {
            previousRate = rate; nextDue = time
        }
        guard let due = nextDue, time + 0.000_001 >= due else { return false }
        // Skip missed intervals after a stall; never issue catch-up jobs.
        let periods = floor(max(0, time - due) / period) + 1
        nextDue = due + periods * period
        return true
    }
}
