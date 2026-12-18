import Foundation

/// Display-domain statistics, not a light meter or an estimate of the scene's true white point.
/// The caller supplies opaque, encoded-sRGB RGBA8 from a small analysis image.
struct EnvironmentStatistics: Equatable, Sendable {
    let sampleCount: Int
    let meanLuminance: Float
    let p05: Float
    let p25: Float
    let p50: Float
    let p75: Float
    let p95: Float
    let blackClippedFraction: Float
    let whiteClippedFraction: Float
    let meanSaturation: Float
    let saturationP90: Float
    let saturatedFraction: Float
    let neutralFraction: Float
    /// Relative R−B and G−(R+B)/2 measured only among low-chroma midtone candidates.
    let warmthCast: Float
    let tintCast: Float
    let neutralCastConfidence: Float
    let edgeStrength: Float
    let detailFraction: Float
    let broadEdgeFraction: Float
    let fineEdgeFraction: Float
    let noiseEstimate: Float
    let skinFraction: Float
    let meanRed: Float
    let meanGreen: Float
    let meanBlue: Float
    let luminanceHistogram: [Float]
    let luminanceGrid: [Float]

    static func measure(rgba: [UInt8], width: Int, height: Int, rowBytes: Int) -> Self? {
        // Bound analysis memory and reject overflow/truncated/padded input safely.
        guard width > 0, height > 0, width <= 4_096, height <= 4_096 else { return nil }
        let count = width * height
        guard count <= 1_048_576, rowBytes >= width * 4 else { return nil }
        let (lastRow, overflow) = (height - 1).multipliedReportingOverflow(by: rowBytes)
        let (required, addedOverflow) = lastRow.addingReportingOverflow(width * 4)
        guard !overflow, !addedOverflow, required <= rgba.count else { return nil }
        var luminance = [Float](repeating: -1, count: count)
        var histogram = [Int](repeating: 0, count: 256)
        var saturationHistogram = [Int](repeating: 0, count: 256)
        var grid = [Float](repeating: 0, count: 16), gridCount = [Int](repeating: 0, count: 16)
        var neutralCells = Set<Int>()
        var neutralWarmth: [Float] = [], neutralTint: [Float] = [], neutralLights: [Float] = []
        var samples = 0, black = 0, white = 0, saturated = 0, skin = 0
        var sum: Float = 0, sumR: Float = 0, sumG: Float = 0, sumB: Float = 0, sumS: Float = 0
        for y in 0..<height {
            for x in 0..<width {
                let i = y * rowBytes + x * 4
                // Partial alpha would require knowing premultiplication and compositing background.
                guard rgba[i + 3] >= 250 else { continue }
                let r = Float(rgba[i]) / 255, g = Float(rgba[i + 1]) / 255, b = Float(rgba[i + 2]) / 255
                let light = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let maximum = max(r, max(g, b)), minimum = min(r, min(g, b))
                let saturation = maximum > 0 ? (maximum - minimum) / maximum : 0
                luminance[y * width + x] = light
                histogram[min(255, Int((light * 255).rounded()))] += 1
                saturationHistogram[min(255, Int((saturation * 255).rounded()))] += 1
                samples += 1; sum += light; sumR += r; sumG += g; sumB += b; sumS += saturation
                if light <= 0.015 { black += 1 }
                if light >= 0.985 { white += 1 }
                if saturation >= 0.8 { saturated += 1 }
                let cell = min(3, y * 4 / height) * 4 + min(3, x * 4 / width)
                grid[cell] += light; gridCount[cell] += 1
                // Candidates are evidence, not presumed gray pixels. Require coverage and
                // multiple luminance levels below; a solid colored wall cannot establish WB.
                if saturation <= 0.18 && light >= 0.15 && light <= 0.85 {
                    let mean = max((r + g + b) / 3, 0.1)
                    neutralWarmth.append((r - b) / mean)
                    neutralTint.append((g - (r + b) / 2) / mean)
                    neutralLights.append(light); neutralCells.insert(cell)
                }
                // Broad skin-like chroma only attenuates suggestions; it is not face detection.
                if r > 0.28 && r > g && g > b && r - b > 0.07 &&
                    r - g < 0.26 && g - b < 0.25 && saturation >= 0.12 && saturation <= 0.65 {
                    skin += 1
                }
            }
        }
        guard samples >= 16, samples >= count / 2 else { return nil }
        let n = Float(samples)
        func quantile(_ bins: [Int], _ fraction: Float) -> Float {
            let target = max(1, Int(ceil(Float(samples) * fraction)))
            var total = 0
            for (i, value) in bins.enumerated() { total += value; if total >= target { return Float(i) / 255 } }
            return 1
        }
        func median(_ values: [Float]) -> Float {
            guard !values.isEmpty else { return 0 }
            let sorted = values.sorted(); return sorted[sorted.count / 2]
        }
        let warm = median(neutralWarmth), tint = median(neutralTint)
        let neutral = Float(neutralLights.count) / n
        let neutralRange = (neutralLights.max() ?? 0) - (neutralLights.min() ?? 0)
        let coverage = Float(neutralCells.count) / 16
        let deviation = max(median(neutralWarmth.map { abs($0 - warm) }),
                            median(neutralTint.map { abs($0 - tint) }))
        let confidence: Float
        if neutral >= 0.18 && coverage >= 0.5 && neutralRange >= 0.12 && deviation <= 0.035 {
            confidence = min(1, neutral / 0.5) * coverage * max(0, 1 - deviation / 0.05)
        } else { confidence = 0 }
        var edges: Float = 0, detailed = 0, edgeSamples = 0
        var broadEdges = 0, fineEdges = 0, widthSamples = 0
        var residuals: [Float] = []
        if width >= 3 && height >= 3 {
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let i = y * width + x
                    let c = luminance[i], l = luminance[i - 1], r = luminance[i + 1]
                    let u = luminance[i - width], d = luminance[i + width]
                    guard min(c, min(l, min(r, min(u, d)))) >= 0 else { continue }
                    let gradient = max(abs(r - l), abs(d - u)) / 2
                    edges += gradient; edgeSamples += 1
                    if gradient >= 0.025 && gradient <= 0.2 { detailed += 1 }
                    residuals.append(abs(c - (l + r + u + d) / 4))
                    if x >= 6 && x < width - 6 && y >= 6 && y < height - 6 {
                        let step = abs(r - l) >= abs(d - u) ? 1 : width
                        let m6 = luminance[i - 6 * step], m4 = luminance[i - 4 * step], m3 = luminance[i - 3 * step]
                        let p3 = luminance[i + 3 * step], p4 = luminance[i + 4 * step], p6 = luminance[i + 6 * step]
                        guard min(m6, min(m4, min(m3, min(p3, min(p4, p6))))) >= 0 else { continue }
                        widthSamples += 1
                        let coarseGradient = abs(p3 - m3) / 6
                        let amplitude = abs(p4 - m4)
                        let shoulder = max(abs(p6 - p4), abs(m4 - m6)) / 2
                        // A wide transition with distinct flat shoulders is weak softness
                        // evidence. Gradients/texture alone do not establish blur.
                        if amplitude >= 0.25 && gradient >= 0.018 && coarseGradient > 0.005 &&
                            shoulder <= gradient * 0.25 {
                            let concentration = gradient / coarseGradient
                            if concentration <= 1.7 && gradient <= 0.14 { broadEdges += 1 }
                            else if concentration >= 2.1 { fineEdges += 1 }
                        }
                    }
                }
            }
        }
        let mean = sum / n
        return Self(sampleCount: samples, meanLuminance: mean,
            p05: quantile(histogram, 0.05), p25: quantile(histogram, 0.25), p50: quantile(histogram, 0.5),
            p75: quantile(histogram, 0.75), p95: quantile(histogram, 0.95),
            blackClippedFraction: Float(black) / n, whiteClippedFraction: Float(white) / n,
            meanSaturation: sumS / n, saturationP90: quantile(saturationHistogram, 0.9),
            saturatedFraction: Float(saturated) / n, neutralFraction: neutral,
            warmthCast: warm, tintCast: tint, neutralCastConfidence: confidence,
            edgeStrength: edgeSamples > 0 ? edges / Float(edgeSamples) : 0,
            detailFraction: edgeSamples > 0 ? Float(detailed) / Float(edgeSamples) : 0,
            broadEdgeFraction: widthSamples > 0 ? Float(broadEdges) / Float(widthSamples) : 0,
            fineEdgeFraction: widthSamples > 0 ? Float(fineEdges) / Float(widthSamples) : 0,
            noiseEstimate: median(residuals) * 0.8944, skinFraction: Float(skin) / n,
            meanRed: sumR / n, meanGreen: sumG / n, meanBlue: sumB / n,
            luminanceHistogram: stride(from: 0, to: 256, by: 4).map { start in
                Float(histogram[start..<(start + 4)].reduce(0, +)) / n
            },
            luminanceGrid: grid.indices.map { gridCount[$0] > 0 ? grid[$0] / Float(gridCount[$0]) : mean })
    }

    /// Continuous statistics avoid brittle histogram-bin fingerprints during small AE changes.
    func distance(to other: Self) -> Float {
        var cdf: Float = 0, otherCDF: Float = 0, wasserstein: Float = 0
        for (a, b) in zip(luminanceHistogram, other.luminanceHistogram) {
            cdf += a; otherCDF += b; wasserstein += abs(cdf - otherCDF)
        }
        wasserstein /= Float(max(1, luminanceHistogram.count))
        let grid = zip(luminanceGrid, other.luminanceGrid).map { abs($0 - $1) }.reduce(0, +)
            / Float(max(1, luminanceGrid.count))
        let color = max(abs(meanRed - other.meanRed), max(abs(meanGreen - other.meanGreen), abs(meanBlue - other.meanBlue)))
        return max(wasserstein, max(grid, max(color * 0.8, abs(meanSaturation - other.meanSaturation) * 0.7)))
    }
}

struct AutoAdjustmentDelta: Equatable, Sendable {
    let values: [PajiAdjustment: Float]
    let reason: String
    init(values: [PajiAdjustment: Float], reason: String) {
        self.values = values.filter { $0.value.isFinite && abs($0.value) > 0.000_001 }
        self.reason = reason
    }
    func applying(to stack: EditStack) -> EditStack {
        var result = stack
        for (field, delta) in values {
            let key = "paji13." + field.rawValue
            let stored = stack.tweaks[key] ?? field.neutral
            let base = stored.isFinite ? min(1, max(0, stored)) : field.neutral
            // All output is finite even for an externally constructed large delta.
            let value = min(1, max(0, base + min(1, max(-1, delta))))
            if value != base || stack.tweaks[key] != nil { result.tweaks[key] = value }
        }
        return result
    }
    func hasMeaningfulChange(to stack: EditStack) -> Bool {
        let result = applying(to: stack)
        return PajiAdjustment.allCases.contains { field in
            let key = "paji13." + field.rawValue
            let base = stack.tweaks[key] ?? field.neutral
            let value = result.tweaks[key] ?? field.neutral
            return base.isFinite && abs(value - base) * (field.isSpatial ? 100 : 200) >= 1.99
        }
    }
}

/// Conservative display-domain heuristics. This is not scene recognition, white balancing
/// by average RGB, reconstruction of clipped detail, or a substitute for visual acceptance.
enum AutoAdjustmentEstimator {
    /// A conservative defect cost for comparing actual same-frame renderings. Lower is
    /// better; this does not rank aesthetic taste. A well-balanced image has near-zero cost.
    static func correctionCost(_ s: EnvironmentStatistics) -> Float {
        let range = s.p95 - s.p05
        let exposure = max(0, 0.25 - s.p50) * 1.8 + max(0, s.p50 - 0.78) * 1.8
        let clipping = s.blackClippedFraction * 0.6 + s.whiteClippedFraction * 0.8
        let contrast = range > 0.04 ? max(0, 0.2 - range) * 0.4 + max(0, range - 0.93) * 0.5 : 0
        let saturation = max(0, s.meanSaturation - 0.68) * 0.3 + max(0, s.saturatedFraction - 0.3) * 0.1
        let cast = s.neutralCastConfidence >= 0.55
            ? (abs(s.warmthCast) + abs(s.tintCast)) * s.neutralCastConfidence * 0.5 : 0
        return exposure + clipping + contrast + saturation + cast
    }

    /// Preserve deliberate recipe styling: a correction must be supported by both the
    /// source environment and the current rendered result, in the same direction.
    static func estimate(rendered: EnvironmentStatistics, environment: EnvironmentStatistics) -> AutoAdjustmentDelta {
        let output = estimate(rendered), source = estimate(environment)
        var values: [PajiAdjustment: Float] = [:]
        for (field, value) in output.values {
            guard let evidence = source.values[field], value * evidence > 0 else { continue }
            values[field] = (value > 0 ? 1 : -1) * min(abs(value), abs(evidence))
        }
        let ui = Dictionary(uniqueKeysWithValues: values.map { ($0.key, $0.value * ($0.key.isSpatial ? 100 : 200)) })
        return AutoAdjustmentDelta(values: values, reason: reason(forUI: ui))
    }

    static func estimate(_ s: EnvironmentStatistics) -> AutoAdjustmentDelta {
        let range = s.p95 - s.p05
        var ui: [PajiAdjustment: Float] = [:]
        func put(_ field: PajiAdjustment, _ value: Float, cap: Float) {
            let limited = min(cap, max(-cap, value)).rounded()
            if abs(limited) >= 2 { ui[field] = limited }
        }
        let flat = range < 0.08
        if s.p50 < 0.32 {
            let limit: Float = s.p95 > 0.9 ? 4 : (flat ? 8 : 16)
            put(.exposure, (0.32 - s.p50) * 65, cap: limit)
        } else if s.p50 > 0.68 {
            put(.exposure, (0.68 - s.p50) * 55, cap: flat ? 8 : 14)
        }
        if s.p50 < 0.36 && s.p95 < 0.86 { put(.brightness, (0.36 - s.p50) * 22, cap: 6) }
        if s.p50 > 0.7 && s.p05 > 0.2 { put(.brightness, (0.7 - s.p50) * 22, cap: 6) }
        if s.p95 > 0.9 {
            put(.highlights, -(s.p95 - 0.9) * 90 - s.whiteClippedFraction * 12, cap: 18)
        } else if s.p95 < 0.72 && range > 0.18 && s.p50 > 0.32 {
            put(.highlights, (0.72 - s.p95) * 28, cap: 6)
        }
        if s.p25 < 0.18 && s.p75 > 0.25 {
            put(.shadows, (0.18 - s.p25) * 65 + s.blackClippedFraction * 8, cap: 14)
        }
        if range > 0.84 { put(.contrast, -(range - 0.84) * 45, cap: 8) }
        else if range > 0.08 && range < 0.35 { put(.contrast, (0.35 - range) * 32, cap: 8) }
        if range > 0.15 && s.p05 > 0.15 {
            put(.blackPoint, (s.p05 - 0.15) * 35, cap: 8)
        } else if s.blackClippedFraction > 0.025 && s.p75 > 0.3 {
            put(.blackPoint, -s.blackClippedFraction * 20, cap: 6)
        }
        if !flat && s.p50 < 0.38 { put(.brilliance, (0.38 - s.p50) * 25, cap: 8) }
        else if range > 0.08 && range < 0.3 { put(.brilliance, (0.3 - range) * 24, cap: 5) }
        let skinDamping = 1 - min(0.75, s.skinFraction * 1.5)
        if s.meanSaturation > 0.62 || s.saturatedFraction > 0.2 {
            put(.saturation, -max((s.meanSaturation - 0.62) * 28, s.saturatedFraction * 8), cap: 8)
        } else if s.meanSaturation < 0.16 && s.saturationP90 > 0.2 {
            put(.saturation, (0.16 - s.meanSaturation) * 35 * skinDamping, cap: 4)
        }
        if s.meanSaturation < 0.28 && s.saturationP90 > 0.16 {
            put(.vibrance, (0.28 - s.meanSaturation) * 32 * skinDamping, cap: 6)
        } else if s.meanSaturation > 0.65 {
            put(.vibrance, -(s.meanSaturation - 0.65) * 20, cap: 5)
        }
        if s.neutralCastConfidence >= 0.55 {
            put(.warmth, -s.warmthCast * 65 * s.neutralCastConfidence, cap: 8)
            // Positive Paji tint moves toward magenta; positive measured cast is green.
            put(.tint, s.tintCast * 65 * s.neutralCastConfidence, cap: 8)
        }
        let widthEvidence = s.broadEdgeFraction + s.fineEdgeFraction
        if s.broadEdgeFraction >= 0.025 && widthEvidence > 0 &&
            s.broadEdgeFraction / widthEvidence >= 0.7 &&
            s.detailFraction >= 0.03 && s.noiseEstimate < 0.018 &&
            range > 0.25 && s.blackClippedFraction + s.whiteClippedFraction < 0.1 {
            put(.sharpness, min(6, 2 + s.broadEdgeFraction * 12) * skinDamping, cap: 6)
            put(.clarity, min(4, 2 + s.broadEdgeFraction * 8) * skinDamping, cap: 4)
        }
        // Avoid stacking several global brightening controls into a large step.
        let globalFields: [PajiAdjustment] = [.exposure, .brightness, .brilliance]
        let globalTotal = globalFields.reduce(Float(0)) { $0 + abs(ui[$1] ?? 0) }
        if globalTotal > 24 {
            for field in globalFields where ui[field] != nil { ui[field] = (ui[field]! * 24 / globalTotal).rounded() }
        }
        return AutoAdjustmentDelta(values: Dictionary(uniqueKeysWithValues:
            ui.map { ($0.key, $0.value / ($0.key.isSpatial ? 100 : 200)) }), reason: reason(forUI: ui))
    }

    private static func reason(forUI ui: [PajiAdjustment: Float]) -> String {
        let reason: String
        if (ui[.exposure] ?? 0) >= 2 { reason = "光线偏暗，轻提明暗" }
        else if (ui[.highlights] ?? 0) <= -2 || (ui[.exposure] ?? 0) <= -2 { reason = "高光偏亮，轻收明暗" }
        else if ui[.warmth] != nil || ui[.tint] != nil { reason = "中性色有偏色，轻调色彩" }
        else if (ui[.contrast] ?? 0) >= 2 { reason = "反差偏平，轻调层次" }
        else if (ui[.shadows] ?? 0) >= 2 { reason = "阴影偏深，轻提层次" }
        else if (ui[.saturation] ?? 0) <= -2 { reason = "色彩偏浓，轻减饱和" }
        else if ui[.sharpness] != nil { reason = "边缘偏软，轻加细节" }
        else if ui[.saturation] != nil || ui[.vibrance] != nil { reason = "色彩偏淡，轻调饱和" }
        else if !ui.isEmpty { reason = "轻调画面层次" }
        else { reason = "当前画面无需明显调整" }
        return reason
    }
}

struct AutoRecipeSuggestion: Equatable {
    let recipe: CameraRecipe
    /// Estimated from this recipe's actual rendered pixels, not the current recipe's delta.
    let delta: AutoAdjustmentDelta
}

struct AutoAdjustmentProposal: Equatable, Identifiable {
    let id: UUID
    let delta: AutoAdjustmentDelta
    let baseStack: EditStack
    let environment: EnvironmentStatistics
    let recipeSuggestion: AutoRecipeSuggestion?
    init(id: UUID = UUID(), delta: AutoAdjustmentDelta, baseStack: EditStack,
         environment: EnvironmentStatistics, recipeSuggestion: AutoRecipeSuggestion? = nil) {
        self.id = id; self.delta = delta; self.baseStack = baseStack
        self.environment = environment; self.recipeSuggestion = recipeSuggestion
    }
}

struct AutoAdjustmentTransaction: Equatable {
    let before: EditStack
    let after: EditStack
    private let changedRecipeID: Bool
    private let changedRecipeStrength: Bool
    init?(delta: AutoAdjustmentDelta, stack: EditStack, recipe: CameraRecipe? = nil) {
        var target = stack
        if let recipe { target.recipeId = recipe.id; target.recipeStrength = recipe.defaultStrength }
        changedRecipeID = target.recipeId != stack.recipeId
        changedRecipeStrength = target.recipeStrength != stack.recipeStrength
        guard changedRecipeID || changedRecipeStrength || delta.hasMeaningfulChange(to: target) else { return nil }
        before = stack; after = delta.applying(to: target)
    }
    /// Restore only this transaction's 13 keys (including absence) and the recipe
    /// fields it actually changed. Never erase later beauty or unrelated edits.
    func undo(from current: EditStack) -> EditStack? {
        let keys = PajiAdjustment.allCases.map { "paji13." + $0.rawValue }
        guard keys.allSatisfy({ current.tweaks[$0] == after.tweaks[$0] }),
              !changedRecipeID || current.recipeId == after.recipeId,
              !changedRecipeStrength || current.recipeStrength == after.recipeStrength else { return nil }
        var result = current
        for key in keys { result.tweaks[key] = before.tweaks[key] }
        if changedRecipeID { result.recipeId = before.recipeId }
        if changedRecipeStrength { result.recipeStrength = before.recipeStrength }
        return result
    }
}

struct AutoAdjustmentEngine {
    private(set) var proposal: AutoAdjustmentProposal?
    private var active = true
    private var suppressedEnvironment: EnvironmentStatistics?
    private var lastTime: TimeInterval?
    private var candidate: Candidate?
    private struct Candidate {
        let environment: EnvironmentStatistics
        let rendered: EnvironmentStatistics
        let stack: EditStack
        let recipeID: String?
        let since: TimeInterval
        var samples: Int
    }
    mutating func update(rendered: EnvironmentStatistics, environment: EnvironmentStatistics,
                         stack: EditStack, at time: TimeInterval,
                         recipeSuggestion: AutoRecipeSuggestion? = nil) {
        guard active, time.isFinite, lastTime.map({ time > $0 }) ?? true else { return }
        if let lastTime, time - lastTime > 3.2 { candidate = nil; proposal = nil }
        lastTime = time
        let suggestion = recipeSuggestion.flatMap { $0.recipe.id != stack.recipeId ? $0 : nil }
        if let suppressedEnvironment, environment.distance(to: suppressedEnvironment) < 0.14 {
            candidate = nil; proposal = nil; return
        }
        if let proposal, proposal.baseStack == stack && environment.distance(to: proposal.environment) <= 0.045 &&
            proposal.recipeSuggestion?.recipe.id == suggestion?.recipe.id {
            return // Keep the accepted candidate's ID/content steady while the user considers it.
        }
        proposal = nil
        if var current = candidate, current.stack == stack, current.recipeID == suggestion?.recipe.id,
           environment.distance(to: current.environment) <= 0.045,
           rendered.distance(to: current.rendered) <= 0.045 {
            current.samples += 1; candidate = current
        } else {
            candidate = Candidate(environment: environment, rendered: rendered, stack: stack,
                                  recipeID: suggestion?.recipe.id, since: time, samples: 1)
        }
        guard let candidate, candidate.samples >= 2, time - candidate.since >= 1 else { return }
        // Even a balanced but clearly different environment may re-arm future suggestions.
        suppressedEnvironment = nil
        let delta = AutoAdjustmentEstimator.estimate(rendered: rendered, environment: environment)
        guard delta.hasMeaningfulChange(to: stack) || suggestion != nil else { return }
        proposal = AutoAdjustmentProposal(delta: delta, baseStack: stack,
                                           environment: environment, recipeSuggestion: suggestion)
    }
    mutating func dismiss() {
        if let proposal { suppressedEnvironment = proposal.environment }
        proposal = nil; candidate = nil
    }
    mutating func applied() { dismiss() }
    mutating func suspend() { active = false; proposal = nil; candidate = nil }
    mutating func resume() {
        guard !active else { return }
        active = true; proposal = nil; candidate = nil
    }
}

/// Distinguishes physical scene overexposure (requiring hardware -EV) from film-grade highlight push
/// (requiring lower recipe strength or highlight recovery), implementing Codex REA §5 insight.
enum HighlightClippingCause: Equatable, Sendable {
    case none
    case sceneOverexposed
    case filmHighlightPush
}

enum HighlightClippingDiagnosis {
    static func diagnose(rendered: EnvironmentStatistics,
                         environment: EnvironmentStatistics?) -> (cause: HighlightClippingCause, label: String) {
        let renderedPct = rendered.whiteClippedFraction * 100
        guard rendered.whiteClippedFraction >= 0.01 else {
            return (.none, String(format: "高光 %.1f%%", renderedPct))
        }
        if let env = environment, env.whiteClippedFraction < 0.007 {
            return (.filmHighlightPush, String(format: "胶片致白 %.1f%% · 降高光", renderedPct))
        }
        return (.sceneOverexposed, String(format: "现场过曝 %.1f%% · 减 EV", renderedPct))
    }
}
