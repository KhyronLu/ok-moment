import Foundation

// Local analysis budgets and diagnostics; no scene-to-recipe policy.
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
    var recognitionHz: Double { [1.5, 0.75, 0.5, 0][level] }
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
