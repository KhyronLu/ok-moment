import XCTest
@testable import OKMoment

final class AutoAdjustmentTests: XCTestCase {
    private var base: EditStack { EditStack(recipeId: "original_srgb_v1", recipeStrength: 1, beauty: .zero) }
    private func measured(_ pixel: (Int, Int) -> (Float, Float, Float)) -> EnvironmentStatistics {
        let size = 64
        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size { for x in 0..<size {
            let c = pixel(x, y), i = (y * size + x) * 4
            for (j, v) in [c.0, c.1, c.2].enumerated() { bytes[i + j] = UInt8((min(1, max(0, v)) * 255).rounded()) }
        } }
        return EnvironmentStatistics.measure(rgba: bytes, width: size, height: size, rowBytes: size * 4)!
    }
    private func gradient(_ lower: Float, _ upper: Float) -> EnvironmentStatistics {
        measured { x, _ in let v = lower + (upper - lower) * Float(x) / 63; return (v, v, v) }
    }
    private var dark: EnvironmentStatistics { gradient(0.04, 0.19) }
    private var bright: EnvironmentStatistics { gradient(0.78, 0.98) }
    private var balanced: EnvironmentStatistics { gradient(0.08, 0.92) }
    private func delta(_ s: EnvironmentStatistics) -> AutoAdjustmentDelta { AutoAdjustmentEstimator.estimate(s) }
    private func bars(blurred: Bool, skin: Bool = false) -> EnvironmentStatistics {
        // The same step-edge subject, optionally convolved with a Gaussian (sigma=2).
        let weights: [Float] = (-6...6).map { exp(-Float($0 * $0) / 8) }
        let total = weights.reduce(0, +)
        func value(_ x: Int) -> Float { ((max(0, min(63, x)) / 16) % 2 == 0) ? 0.25 : 0.75 }
        return measured { x, _ in
            let v = blurred ? zip(-6...6, weights).reduce(Float(0)) { $0 + value(x + $1.0) * $1.1 } / total : value(x)
            if skin { return (v * 1.25, v * 0.95, v * 0.75) }
            return (v, v, v)
        }
    }

    func testMeasurementRejectsMalformedInputAndIgnoresPaddingAndTransparency() {
        XCTAssertNil(EnvironmentStatistics.measure(rgba: [], width: 0, height: 8, rowBytes: 32))
        XCTAssertNil(EnvironmentStatistics.measure(rgba: [], width: 8, height: 8, rowBytes: 31))
        XCTAssertNil(EnvironmentStatistics.measure(rgba: [], width: 8, height: 8, rowBytes: Int.max))
        var padded = [UInt8](repeating: 0, count: 4 * 24)
        for y in 0..<4 { for x in 0..<4 {
            let i = y * 24 + x * 4; padded[i] = 128; padded[i + 1] = 128
            padded[i + 2] = 128; padded[i + 3] = 255
        } }
        let stats = EnvironmentStatistics.measure(rgba: padded, width: 4, height: 4, rowBytes: 24)
        XCTAssertEqual(stats?.sampleCount, 16)
        XCTAssertEqual(stats!.meanLuminance, Float(128) / 255, accuracy: 0.001)
        XCTAssertEqual(stats!.luminanceHistogram.reduce(0, +), 1, accuracy: 0.0001)
        XCTAssertNil(EnvironmentStatistics.measure(rgba: [UInt8](repeating: 0, count: 64), width: 4, height: 4, rowBytes: 16))
    }

    func testDarkBrightBalancedGrayAndFlatPictures() {
        XCTAssertGreaterThan(delta(dark).values[.exposure] ?? 0, 0)
        XCTAssertLessThan(delta(bright).values[.exposure] ?? 0, 0)
        XCTAssertLessThan(delta(bright).values[.highlights] ?? 0, 0)
        XCTAssertTrue(delta(balanced).values.isEmpty)
        let gray = measured { _, _ in (0.46, 0.46, 0.46) }
        XCTAssertTrue(delta(gray).values.isEmpty, "A gray card is not automatically too dark or desaturated")
        XCTAssertEqual(AutoAdjustmentEstimator.correctionCost(balanced), 0, accuracy: 0.001)
        let flat = gradient(0.43, 0.59)
        XCTAssertGreaterThan(delta(flat).values[.contrast] ?? 0, 0)
        XCTAssertNil(delta(flat).values[.sharpness])
        XCTAssertNil(delta(flat).values[.clarity])
    }

    func testRecipeStyleIsNotCancelledAndExistingToneCorrectionIsNotRepeated() {
        let warmRendering = measured { x, _ in let v = 0.2 + Float(x) / 63 * 0.55; return (v * 1.06, v, v * 0.94) }
        XCTAssertNotNil(delta(warmRendering).values[.warmth], "Standalone rendered analysis detects the cast")
        let preserved = AutoAdjustmentEstimator.estimate(rendered: warmRendering, environment: balanced)
        XCTAssertTrue(preserved.values.isEmpty, "An intentional warm look on a balanced source is not environmental color error")
        let alreadyBrightened = AutoAdjustmentEstimator.estimate(rendered: balanced, environment: dark)
        XCTAssertTrue(alreadyBrightened.values.isEmpty, "A recipe which already corrected the darkness needs no second exposure lift")
        let opposite = AutoAdjustmentEstimator.estimate(rendered: bright, environment: dark)
        XCTAssertNil(opposite.values[.exposure], "Conflicting directions are not environmental evidence")
        let partiallyBrightened = gradient(0.12, 0.27)
        let remaining = AutoAdjustmentEstimator.estimate(rendered: partiallyBrightened, environment: dark)
        XCTAssertGreaterThan(remaining.values[.exposure] ?? 0, 0)
        for (field, value) in remaining.values {
            XCTAssertLessThanOrEqual(abs(value), abs(delta(dark).values[field] ?? 0))
            XCTAssertLessThanOrEqual(abs(value), abs(delta(partiallyBrightened).values[field] ?? 0))
        }
        var engine = AutoAdjustmentEngine()
        engine.update(rendered: warmRendering, environment: balanced, stack: base, at: 0)
        engine.update(rendered: warmRendering, environment: balanced, stack: base, at: 1)
        XCTAssertNil(engine.proposal)
    }

    func testHighContrastAndSaturationAreSmallBoundedCorrections() {
        let high = measured { x, _ in let v: Float = x < 32 ? 0 : 1; return (v, v, v) }
        let correction = delta(high)
        XCTAssertLessThan(correction.values[.highlights] ?? 0, 0)
        XCTAssertGreaterThan(correction.values[.shadows] ?? 0, 0)
        XCTAssertLessThan(correction.values[.contrast] ?? 0, 0)
        XCTAssertNil(correction.values[.sharpness])
        let red = measured { _, _ in (0.9, 0.15, 0.1) }
        XCTAssertLessThan(delta(red).values[.saturation] ?? 0, 0)
        XCTAssertLessThan(delta(red).values[.vibrance] ?? 0, 0)
        for sample in [dark, bright, high, red, gradient(0.3, 0.6)] {
            let result = delta(sample)
            for (field, value) in result.values {
                XCTAssertTrue(value.isFinite)
                XCTAssertLessThanOrEqual(abs(value), field.isSpatial ? 0.08 : 0.09)
            }
            XCTAssertGreaterThanOrEqual(AutoAdjustmentEstimator.correctionCost(sample), 0)
        }
        XCTAssertGreaterThan(AutoAdjustmentEstimator.correctionCost(high), AutoAdjustmentEstimator.correctionCost(balanced) + 0.04)
    }

    func testWhiteBalanceRequiresDistributedNeutralEvidenceNotRedWallOrBeigeWall() {
        let warm = measured { x, _ in let v = 0.2 + Float(x) / 63 * 0.55; return (v * 1.06, v, v * 0.94) }
        let green = measured { x, _ in let v = 0.2 + Float(x) / 63 * 0.5; return (v, v * 1.1, v) }
        XCTAssertGreaterThan(warm.neutralCastConfidence, 0.55)
        XCTAssertLessThan(delta(warm).values[.warmth] ?? 0, 0)
        XCTAssertGreaterThan(delta(green).values[.tint] ?? 0, 0)
        for wall in [measured({ _, _ in (0.9, 0.15, 0.1) }), measured({ _, _ in (0.55, 0.5, 0.46) })] {
            XCTAssertEqual(wall.neutralCastConfidence, 0)
            XCTAssertNil(delta(wall).values[.warmth])
            XCTAssertNil(delta(wall).values[.tint])
        }
    }

    func testDetailRequiresTextureAndLowNoiseAndIsAttenuatedForSkin() {
        let texture = measured { x, _ in let v = 0.5 + 0.18 * sin(Float(x) * .pi / 8); return (v, v, v) }
        let crisp = bars(blurred: false), blurred = bars(blurred: true)
        let skin = bars(blurred: true, skin: true)
        var seed: UInt32 = 9
        let noise = measured { _, _ in
            seed = 1_664_525 &* seed &+ 1_013_904_223
            let v = 0.35 + Float(seed >> 24) / 255 * 0.3
            return (v, v, v)
        }
        XCTAssertNil(delta(texture).values[.sharpness], "Texture alone is not blur evidence")
        XCTAssertNil(delta(texture).values[.clarity])
        XCTAssertNil(delta(crisp).values[.sharpness], "A crisp version of the same subject should not be sharpened")
        XCTAssertNil(delta(crisp).values[.clarity])
        XCTAssertGreaterThan(blurred.broadEdgeFraction, crisp.broadEdgeFraction)
        XCTAssertGreaterThan(delta(blurred).values[.sharpness] ?? 0, 0)
        XCTAssertGreaterThan(delta(blurred).values[.clarity] ?? 0, 0)
        XCTAssertGreaterThan(noise.noiseEstimate, 0.018)
        XCTAssertNil(delta(noise).values[.sharpness])
        XCTAssertNil(delta(noise).values[.clarity])
        XCTAssertGreaterThan(skin.skinFraction, 0.5)
        XCTAssertLessThan(delta(skin).values[.sharpness] ?? 0, delta(blurred).values[.sharpness] ?? 0)
        XCTAssertLessThan(delta(skin).values[.clarity] ?? 0, delta(blurred).values[.clarity] ?? 0)
    }

    func testAllThirteenParametersHaveEvidenceDrivenOpportunities() {
        let high = measured { x, _ in let v: Float = x < 32 ? 0 : 1; return (v, v, v) }
        let warm = measured { x, _ in let v = 0.2 + Float(x) / 63 * 0.55; return (v * 1.06, v, v * 0.94) }
        let green = measured { x, _ in let v = 0.2 + Float(x) / 63 * 0.5; return (v, v * 1.1, v) }
        let texture = measured { x, _ in let v = 0.5 + 0.18 * sin(Float(x) * .pi / 8); return (v, v, v) }
        let red = measured { _, _ in (0.9, 0.15, 0.1) }
        let fields = Set([dark, bright, high, warm, green, texture, bars(blurred: true), red, gradient(0.43, 0.59)].flatMap { delta($0).values.keys })
        XCTAssertEqual(fields, Set(PajiAdjustment.allCases))
    }

    func testApplyingDeltaPreservesBeautyRecipeOtherKeysAndZeroAbsence() {
        var stack = base
        stack.beauty = BeautyParams(smooth: 0.3, slimFace: 0.4, brighten: 0.2)
        stack.tweaks = ["cropAspect": 0.75, "warmth": -0.2, "paji13.exposure": 0.99, "future": 7]
        let update = AutoAdjustmentDelta(values: [.exposure: 0.1, .shadows: 0, .warmth: .nan,
            .tint: .infinity, .sharpness: -1], reason: "测试")
        let result = update.applying(to: stack)
        XCTAssertEqual(result.beauty, stack.beauty)
        XCTAssertEqual(result.recipeId, stack.recipeId)
        XCTAssertEqual(result.recipeStrength, stack.recipeStrength)
        XCTAssertEqual(result.tweaks["cropAspect"], 0.75)
        XCTAssertEqual(result.tweaks["warmth"], -0.2)
        XCTAssertEqual(result.tweaks["future"], 7)
        XCTAssertEqual(result.tweaks["paji13.exposure"], 1)
        XCTAssertNil(result.tweaks["paji13.shadows"])
        XCTAssertNil(result.tweaks["paji13.warmth"])
        XCTAssertNil(result.tweaks["paji13.tint"])
        XCTAssertNil(result.tweaks["paji13.sharpness"])
        XCTAssertTrue(update.hasMeaningfulChange(to: stack))
        XCTAssertFalse(AutoAdjustmentDelta(values: [.exposure: 0.001], reason: "微小").hasMeaningfulChange(to: base))
        XCTAssertEqual(AutoAdjustmentDelta(values: [:], reason: "无").applying(to: stack), stack)
    }

    func testWholeGroupUndoPreservesLaterUnrelatedChangesAndRejectsManualThirteenEdits() throws {
        var stack = base
        stack.tweaks = ["cropAspect": 0.75, "paji13.exposure": 0.6, "paji13.future": 0.4]
        let transaction = try XCTUnwrap(AutoAdjustmentTransaction(delta: delta(dark), stack: stack))
        var current = transaction.after
        current.beauty.brighten = 0.8; current.tweaks["cropAspect"] = 1
        current.recipeId = "later-manual-recipe"
        let restored = try XCTUnwrap(transaction.undo(from: current))
        XCTAssertEqual(restored.tweaks["paji13.exposure"], 0.6)
        XCTAssertNil(restored.tweaks["paji13.brightness"])
        XCTAssertEqual(restored.tweaks["paji13.future"], 0.4)
        XCTAssertEqual(restored.tweaks["cropAspect"], 1)
        XCTAssertEqual(restored.beauty.brighten, 0.8)
        XCTAssertEqual(restored.recipeId, "later-manual-recipe")
        current.tweaks["paji13.clarity"] = 0.1
        XCTAssertNil(transaction.undo(from: current))
    }

    func testOptionalRecipeTransactionIsAtomicAndUndoChecksChangedRecipeFields() throws {
        var stack = base; stack.recipeStrength = 0.6
        var recipe = CameraRecipe.neutral; recipe.id = "colorstyle_20261108_fuji_nc"; recipe.defaultStrength = 1
        let transaction = try XCTUnwrap(AutoAdjustmentTransaction(delta: delta(dark), stack: stack, recipe: recipe))
        XCTAssertEqual(transaction.after.recipeId, recipe.id)
        XCTAssertEqual(transaction.after.recipeStrength, 1)
        XCTAssertEqual(try XCTUnwrap(transaction.undo(from: transaction.after)), stack)
        var edited = transaction.after; edited.recipeStrength = 0.8
        XCTAssertNil(transaction.undo(from: edited))
        edited = transaction.after; edited.recipeId = "other"
        XCTAssertNil(transaction.undo(from: edited))
        XCTAssertNotNil(AutoAdjustmentTransaction(delta: AutoAdjustmentDelta(values: [:], reason: ""), stack: stack, recipe: recipe))
        XCTAssertNil(AutoAdjustmentTransaction(delta: AutoAdjustmentDelta(values: [:], reason: ""), stack: stack))
    }

    func testEngineNeedsStableEnvironmentAndExactBaselineAndSupportsHalfHz() {
        var engine = AutoAdjustmentEngine()
        engine.update(rendered: dark, environment: dark, stack: base, at: 0)
        engine.resume() // Idempotent lifecycle calls must not erase a pending stable sample.
        engine.update(rendered: dark, environment: dark, stack: base, at: 0.7)
        XCTAssertNil(engine.proposal)
        engine.update(rendered: dark, environment: dark, stack: base, at: 1.4)
        let id = engine.proposal?.id
        XCTAssertNotNil(id)
        engine.update(rendered: dark, environment: dark, stack: base, at: 2)
        XCTAssertEqual(engine.proposal?.id, id)
        var changed = base; changed.tweaks["grain"] = 0.1
        engine.update(rendered: dark, environment: dark, stack: changed, at: 2.7)
        XCTAssertNil(engine.proposal)
        engine.update(rendered: dark, environment: dark, stack: changed, at: 4.7)
        XCTAssertEqual(engine.proposal?.baseStack, changed)
    }

    func testDismissAndApplySuppressUsingEnvironmentEvenAfterRenderChangeUndoAndSuspend() {
        for applied in [false, true] {
            var engine = AutoAdjustmentEngine()
            engine.update(rendered: dark, environment: dark, stack: base, at: 0)
            engine.update(rendered: dark, environment: dark, stack: base, at: 1)
            if applied { engine.applied() } else { engine.dismiss() }
            let adjusted = delta(dark).applying(to: base)
            engine.update(rendered: balanced, environment: dark, stack: adjusted, at: 2)
            engine.update(rendered: dark, environment: dark, stack: base, at: 3)
            XCTAssertNil(engine.proposal)
            engine.suspend()
            engine.update(rendered: bright, environment: bright, stack: base, at: 4)
            engine.update(rendered: bright, environment: bright, stack: base, at: 5)
            XCTAssertNil(engine.proposal, "Late work cannot reactivate a suspended engine")
            engine.resume()
            engine.update(rendered: dark, environment: dark, stack: base, at: 6)
            engine.update(rendered: dark, environment: dark, stack: base, at: 7)
            XCTAssertNil(engine.proposal)
            engine.update(rendered: bright, environment: bright, stack: base, at: 8)
            engine.update(rendered: bright, environment: bright, stack: base, at: 9)
            XCTAssertNotNil(engine.proposal)
        }
    }

    func testBalancedDifferentEnvironmentRearmsAndStaleOrOutOfOrderSamplesDoNotCount() {
        var engine = AutoAdjustmentEngine()
        engine.update(rendered: dark, environment: dark, stack: base, at: 0)
        engine.update(rendered: dark, environment: dark, stack: base, at: 4)
        XCTAssertNil(engine.proposal)
        engine.update(rendered: dark, environment: dark, stack: base, at: 3)
        XCTAssertNil(engine.proposal)
        engine.update(rendered: dark, environment: dark, stack: base, at: 5)
        engine.dismiss()
        engine.update(rendered: balanced, environment: balanced, stack: base, at: 6)
        engine.update(rendered: balanced, environment: balanced, stack: base, at: 7)
        XCTAssertNil(engine.proposal)
        engine.update(rendered: dark, environment: dark, stack: base, at: 8)
        engine.update(rendered: dark, environment: dark, stack: base, at: 9)
        XCTAssertNotNil(engine.proposal)
    }

    func testRecipeOnlySuggestionRequiresStableCandidateIDAndKeepsCandidateSpecificDelta() {
        var engine = AutoAdjustmentEngine()
        var a = CameraRecipe.neutral; a.id = "colorstyle_20261108_fuji_nc"
        var b = a; b.id = "colorstyle_20261108_fuji_cc"
        let candidateDelta = AutoAdjustmentDelta(values: [.warmth: -0.02], reason: "候选色温")
        let first = AutoRecipeSuggestion(recipe: a, delta: candidateDelta)
        let second = AutoRecipeSuggestion(recipe: b, delta: candidateDelta)
        engine.update(rendered: balanced, environment: balanced, stack: base, at: 0, recipeSuggestion: first)
        engine.update(rendered: balanced, environment: balanced, stack: base, at: 0.8, recipeSuggestion: second)
        engine.update(rendered: balanced, environment: balanced, stack: base, at: 1.4, recipeSuggestion: second)
        XCTAssertNil(engine.proposal)
        engine.update(rendered: balanced, environment: balanced, stack: base, at: 2, recipeSuggestion: second)
        XCTAssertEqual(engine.proposal?.recipeSuggestion?.recipe.id, b.id)
        XCTAssertEqual(engine.proposal?.recipeSuggestion?.delta, candidateDelta)
        XCTAssertTrue(engine.proposal?.delta.values.isEmpty == true)
    }
}
