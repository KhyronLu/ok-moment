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
    var quality = PreviewQuality(level: 0)
}

/// Hysteresis avoids a fast/slow oscillation. Metrics are observations, not device acceptance.
struct ViewfinderBudget {
    private(set) var level = 0
    private var slowWindows = 0
    private var healthyWindows = 0
    var thumbnailFPS: Double { [15, 10, 6, 3][level] }
    var thumbnailDimension: Int { level == 0 ? 128 : 96 }
    var recognitionHz: Double { [1.5, 0.75, 0.5, 0][level] }
    mutating func record(previewFPS: Double, thermal: ProcessInfo.ThermalState = .nominal) {
        let minimum: Int
        switch thermal {
        case .nominal: minimum = 0
        case .fair: minimum = 1
        case .serious: minimum = 2
        case .critical: minimum = 3
        @unknown default: minimum = 1
        }
        level = max(level, minimum)
        defer { level = max(level, minimum) }
        if previewFPS < (level == 3 ? 22 : 24) {
            slowWindows += 1; healthyWindows = 0
            if slowWindows >= 2 { level = min(3, level + 1); slowWindows = 0 }
        } else if previewFPS >= (level == 3 ? 23 : 27) {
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

/// Only live viewfinders use this policy. Saved stacks and full-size output never do.
struct PreviewQuality: Equatable, Sendable {
    let level: Int
    init(level: Int) { self.level = min(3, max(0, level)) }
    var mainDimension: CGFloat { [1440, 1440, 1152, 960][level] }
    var coverDimension: CGFloat { [960, 768, 640, 480][level] }
    var mainFPS: Int { level == 3 ? 24 : 30 }
    var coverFPS: Int { [24, 20, 15, 10][level] }

    func displayStack(_ stack: EditStack) -> EditStack {
        guard level >= 2 else { return stack }
        var copy = stack
        copy.tweaks.removeValue(forKey: FilmFinish.silver.key)
        if level == 3 {
            for key in [FilmFinish.halo.key, FilmFinish.black.key, FilmFinish.gold.key] {
                copy.tweaks.removeValue(forKey: key)
            }
        }
        return copy
    }
}
