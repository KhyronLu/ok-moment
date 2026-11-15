#if canImport(UIKit)
import Combine
import CoreVideo
import UIKit
import XCTest
@testable import OKMoment

final class LiveAdjustmentTests: XCTestCase {
    @MainActor
    func testAdjustmentDraftChangesPreviewAndCancelRestoresRecipeWithoutWritingPreferences() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = PreferenceStore(root: root)
        preferences.beauty = .init(smooth: 0.2, slimFace: 0.1, brighten: 0.3)
        let model = CaptureModel(preferences: preferences, captureStore: try CaptureStore(root: root))
        preferences.lastRecipeID = model.selectedRecipe.id
        model.setAspect(CGSize(width: 9, height: 16))
        model.setPajiAdjustment(.exposure, 0.6)
        model.frames.updateFrame(try tinyPixelBuffer())
        let baseline = model.stack
        let recipe = model.selectedRecipe
        let next = try XCTUnwrap(model.recipes.first { $0.id != recipe.id })

        XCTAssertTrue(model.beginAdjustments())
        model.select(next)
        model.setStrength(0.34)
        model.setSlimFace(0.7)
        model.setPajiAdjustment(.warmth, 0.7)
        // Moving between the three sections must retain the original baseline.
        XCTAssertTrue(model.beginAdjustments())
        XCTAssertEqual(try XCTUnwrap(model.frames.snapshot()).stack, model.stack)
        let persisted = PreferenceStore(root: root)
        XCTAssertEqual(persisted.lastRecipeID, recipe.id)
        XCTAssertEqual(persisted.beauty, baseline.beauty)

        model.cancelAdjustments()
        XCTAssertEqual(model.selectedRecipe, recipe)
        XCTAssertEqual(model.stack, baseline)
        XCTAssertEqual(try XCTUnwrap(model.frames.snapshot()).stack, baseline)
        XCTAssertEqual(model.preferences.beauty, baseline.beauty)
    }

    @MainActor
    func testAdjustmentDonePersistsBeautyAndRecipeWhileKeepingTheLiveCrop() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = PreferenceStore(root: root)
        let model = CaptureModel(preferences: preferences, captureStore: try CaptureStore(root: root))
        let next = try XCTUnwrap(model.recipes.first { $0.id != model.selectedRecipe.id })
        XCTAssertTrue(model.beginAdjustments())
        model.select(next)
        model.setSmooth(0.42)
        model.setSlimFace(0.23)
        model.setBrighten(0.61)
        model.setPajiAdjustment(.exposure, 0.65)
        model.setAspect(CGSize(width: 3, height: 4))
        let accepted = model.stack
        XCTAssertTrue(model.finishAdjustments())
        let reopened = CaptureModel(preferences: PreferenceStore(root: root), captureStore: try CaptureStore(root: root))
        XCTAssertEqual(reopened.selectedRecipe, next)
        XCTAssertEqual(reopened.stack.beauty, accepted.beauty)
        model.cancelAdjustments()
        XCTAssertEqual(model.stack, accepted)
        XCTAssertEqual(model.stack.tweaks["cropAspect"], 0.75)
        XCTAssertEqual(model.stack.tweaks["paji13.exposure"], 0.65)
    }

    func testZoomChoicesUseHardwareDisplayScaleAndRealUltraWideCapability() {
        let wideOnly = CameraController.zoomOptions(displayMultiplier: 1,
            ultraWideVideoZoomFactor: nil, minimum: 1, maximum: 8)
        XCTAssertEqual(wideOnly.map(\.id), ["wide", "two"])
        XCTAssertEqual(wideOnly.map(\.videoZoomFactor), [1, 2])
        XCTAssertFalse(wideOnly.contains(where: \.isUltraWide))

        let dualWide = CameraController.zoomOptions(displayMultiplier: 0.5,
            ultraWideVideoZoomFactor: 1, minimum: 1, maximum: 12)
        XCTAssertEqual(dualWide.map(\.displayFactor), [0.5, 1, 2])
        XCTAssertEqual(dualWide.map(\.videoZoomFactor), [1, 2, 4])
        XCTAssertEqual(dualWide.filter(\.isUltraWide).count, 1)

        // A future device need not use the familiar 0.5× ultra-wide ratio.
        let differentScale = CameraController.zoomOptions(displayMultiplier: 0.6,
            ultraWideVideoZoomFactor: 1, minimum: 1, maximum: 10)
        XCTAssertEqual(differentScale[0].displayFactor, 0.6, accuracy: 0.0001)
        XCTAssertEqual(differentScale[1].videoZoomFactor, 1 / 0.6, accuracy: 0.0001)
        XCTAssertEqual(differentScale[2].videoZoomFactor, 2 / 0.6, accuracy: 0.0001)
    }

    func testZoomChoicesNeverOfferUnsupportedOrInvalidFactors() {
        let capped = CameraController.zoomOptions(displayMultiplier: 0.5,
            ultraWideVideoZoomFactor: 1, minimum: 2, maximum: 3)
        XCTAssertEqual(capped.map(\.id), ["wide"])
        for multiplier: CGFloat in [0, -1, .nan, .infinity] {
            XCTAssertTrue(CameraController.zoomOptions(displayMultiplier: multiplier,
                ultraWideVideoZoomFactor: 1, minimum: 1, maximum: 10).isEmpty)
        }
        XCTAssertTrue(CameraController.zoomOptions(displayMultiplier: 1,
            ultraWideVideoZoomFactor: nil, minimum: 4, maximum: 2).isEmpty)
    }

    func testMainCameraFocalChoicesUsePhysicalWideNominalAndVirtualRawScale() throws {
        for nominal: CGFloat in [24, 26, 28] {
            let options = CameraController.zoomOptions(displayMultiplier: 0.5,
                ultraWideVideoZoomFactor: 1, minimum: 1, maximum: 12,
                wideNominalFocalLength: nominal, wideVideoZoomFactor: 2)
            XCTAssertEqual(options.map(\.id), ["ultraWide", "wide", "wide35", "wide50", "two"])
            let thirtyFive = try XCTUnwrap(options.first { $0.id == "wide35" })
            let fifty = try XCTUnwrap(options.first { $0.id == "wide50" })
            XCTAssertEqual(thirtyFive.title, "35mm")
            XCTAssertEqual(fifty.title, "50mm")
            XCTAssertEqual(thirtyFive.videoZoomFactor, 2 * 35 / nominal, accuracy: 0.0001)
            XCTAssertEqual(fifty.videoZoomFactor, 2 * 50 / nominal, accuracy: 0.0001)
            XCTAssertEqual(thirtyFive.displayFactor, 35 / nominal, accuracy: 0.0001)
            XCTAssertEqual(fifty.displayFactor, 50 / nominal, accuracy: 0.0001)
            XCTAssertEqual(options.last?.videoZoomFactor, 4)
        }
        // The conversion must use the supplied physical-wide raw anchor, not a
        // guessed raw 1× or a fixed ultra-wide display ratio.
        let custom = CameraController.zoomOptions(displayMultiplier: 0.6,
            ultraWideVideoZoomFactor: 1, minimum: 1, maximum: 10,
            wideNominalFocalLength: 28, wideVideoZoomFactor: 1.8)
        XCTAssertEqual(try XCTUnwrap(custom.first { $0.id == "wide35" }).videoZoomFactor,
                       1.8 * 35 / 28, accuracy: 0.0001)
    }

    func testMainCameraFocalChoicesRejectMissingMetadataAndUnavailableCrops() {
        for nominal: CGFloat? in [nil, 0, -26, .nan, .infinity] {
            let options = CameraController.zoomOptions(displayMultiplier: 1,
                ultraWideVideoZoomFactor: nil, minimum: 1, maximum: 8,
                wideNominalFocalLength: nominal)
            XCTAssertEqual(options.map(\.id), ["wide", "two"])
        }
        let capped = CameraController.zoomOptions(displayMultiplier: 0.5,
            ultraWideVideoZoomFactor: 1, minimum: 1, maximum: 3,
            wideNominalFocalLength: 26, wideVideoZoomFactor: 2)
        XCTAssertEqual(capped.map(\.id), ["ultraWide", "wide", "wide35"])
        let longerLens = CameraController.zoomOptions(displayMultiplier: 1,
            ultraWideVideoZoomFactor: nil, minimum: 1, maximum: 8,
            wideNominalFocalLength: 40, wideVideoZoomFactor: 1)
        XCTAssertFalse(longerLens.contains { $0.id == "wide35" }, "A crop cannot widen a 40mm lens to 35mm")
        for raw: CGFloat in [0, -1, .nan, .infinity, 20] {
            XCTAssertEqual(CameraController.zoomOptions(displayMultiplier: 1,
                ultraWideVideoZoomFactor: nil, minimum: 1, maximum: 8,
                wideNominalFocalLength: 26, wideVideoZoomFactor: raw).map(\.id), ["wide", "two"])
        }
    }

    func testMainCameraButtonCyclesFocalsWhileUltraWideAndTwoRemainIndependent() {
        let options = CameraController.zoomOptions(displayMultiplier: 0.5,
            ultraWideVideoZoomFactor: 1, minimum: 1, maximum: 12,
            wideNominalFocalLength: 25, wideVideoZoomFactor: 2)
        XCTAssertEqual(options.filter(\.isMainCamera).map(\.id), ["wide", "wide35", "wide50"])
        for (current, next) in [("wide", "wide35"), ("wide35", "wide50"), ("wide50", "wide"),
                                ("ultraWide", "wide"), ("two", "wide"), ("missing", "wide")] {
            XCTAssertEqual(CameraController.nextMainCameraZoomOption(in: options, selectedID: current)?.id, next)
        }
        // 50mm happens to equal 2× for this lens. Preserve both semantic choices.
        XCTAssertEqual(options.first { $0.id == "wide50" }?.videoZoomFactor,
                       options.first { $0.id == "two" }?.videoZoomFactor)
        let legacy = CameraController.zoomOptions(displayMultiplier: 1,
            ultraWideVideoZoomFactor: nil, minimum: 1, maximum: 8)
        XCTAssertEqual(CameraController.nextMainCameraZoomOption(in: legacy, selectedID: "wide")?.id, "wide")
        XCTAssertNil(CameraController.nextMainCameraZoomOption(in: [], selectedID: "wide"))
    }

    @MainActor
    func testCaptureAdjustmentsImmediatelyReachFramesAndSettingsPreserveThem() throws {
        let model = CaptureModel()
        let originalRecipeID = model.preferences.lastRecipeID
        let originalBeauty = model.preferences.beauty
        defer {
            model.preferences.lastRecipeID = originalRecipeID
            model.preferences.beauty = originalBeauty
        }
        model.frames.updateFrame(try tinyPixelBuffer())
        model.setAspect(CGSize(width: 9, height: 16))
        model.setStrength(0.43)
        XCTAssertEqual(try XCTUnwrap(model.frames.snapshot()).stack.recipeStrength, 0.43)
        for (key, value): (String, Float) in [("warmth", -0.35), ("grain", 0.22), ("fade", 0.17)] {
            model.setTweak(key, value)
            XCTAssertEqual(try XCTUnwrap(model.frames.snapshot()).stack.tweaks[key], value,
                           "Frame parameters must change synchronously with \(key)")
        }
        let beforeSettings = model.stack
        model.preferences.lastRecipeID = model.selectedRecipe.id
        let beauty = BeautyParams(smooth: 0.2, slimFace: 0, brighten: 0.1)
        model.preferences.beauty = beauty
        model.applyPreferences()
        let afterSettings = try XCTUnwrap(model.frames.snapshot())
        XCTAssertEqual(afterSettings.stack.recipeStrength, beforeSettings.recipeStrength)
        XCTAssertEqual(afterSettings.stack.tweaks, beforeSettings.tweaks)
        XCTAssertEqual(afterSettings.stack.beauty, beauty)

        let next = try XCTUnwrap(model.recipes.first { $0.id != model.selectedRecipe.id })
        model.select(next)
        let switched = try XCTUnwrap(model.frames.snapshot())
        XCTAssertEqual(switched.recipe.id, next.id)
        XCTAssertEqual(switched.stack.recipeId, next.id)
        XCTAssertEqual(switched.stack.recipeStrength, next.defaultStrength)
        XCTAssertEqual(switched.stack.tweaks["cropAspect"], 9 / Float(16))
        XCTAssertNil(switched.stack.tweaks["warmth"])
        XCTAssertNil(switched.stack.tweaks["grain"])
        XCTAssertNil(switched.stack.tweaks["fade"])
        XCTAssertEqual(switched.stack.beauty, beauty)
        XCTAssertNil(model.preferences.errorMessage)
    }

    @MainActor
    func testSlimFacePreferenceSurvivesRecipeSwitchAndModelReloadWithoutChangingOtherBeauty() throws {
        let model = CaptureModel()
        let previousID = model.preferences.lastRecipeID
        let previousBeauty = model.preferences.beauty
        defer {
            model.preferences.lastRecipeID = previousID
            model.preferences.beauty = previousBeauty
        }
        let original = model.stack.beauty
        model.setSlimFace(0.37)
        for recipe in model.recipes { model.select(recipe) }
        XCTAssertEqual(model.stack.beauty.slimFace, 0.37)
        XCTAssertEqual(model.stack.beauty.smooth, original.smooth)
        XCTAssertEqual(model.stack.beauty.brighten, original.brighten)
        let reloaded = CaptureModel()
        XCTAssertEqual(reloaded.stack.beauty, model.stack.beauty)
        XCTAssertEqual(reloaded.selectedRecipe.id, model.selectedRecipe.id)
        model.setSlimFace(.nan)
        XCTAssertEqual(model.stack.beauty.slimFace, 0.37)
    }

    func testZoomRampRateUsesLogarithmicDistanceInEitherDirection() throws {
        // The same perceived travel gets the same rate on a physical or virtual
        // raw scale. Constant-rate duration excludes AVFoundation's easing.
        for (from, to): (CGFloat, CGFloat) in [(26, 35), (35, 50), (26, 50)] {
            let expected = Float(log2(Double(to / from)) / 0.25)
            let forward = try XCTUnwrap(CameraController.zoomRampRate(from: from, to: to))
            let reverse = try XCTUnwrap(CameraController.zoomRampRate(from: to, to: from))
            let virtual = try XCTUnwrap(CameraController.zoomRampRate(from: from * 2, to: to * 2))
            XCTAssertEqual(forward, expected, accuracy: 0.00001)
            XCTAssertEqual(reverse, forward, accuracy: 0.00001)
            XCTAssertEqual(virtual, forward, accuracy: 0.00001)
            XCTAssertEqual(log2(Double(to / from)) / Double(forward), 0.25, accuracy: 0.00001)
        }
        XCTAssertEqual(CameraController.zoomRampRate(from: 1, to: 1.001), 0.5)
        XCTAssertEqual(CameraController.zoomRampRate(from: 1, to: 16), 4)
        XCTAssertEqual(CameraController.zoomRampRate(from: 16, to: 1), 4)
    }

    func testZoomRampRateSkipsSameFactorLabelsAndRejectsInvalidValues() throws {
        let options = CameraController.zoomOptions(displayMultiplier: 0.5,
            ultraWideVideoZoomFactor: 1, minimum: 1, maximum: 12,
            wideNominalFocalLength: 25, wideVideoZoomFactor: 2)
        let fifty = try XCTUnwrap(options.first { $0.id == "wide50" })
        let two = try XCTUnwrap(options.first { $0.id == "two" })
        XCTAssertNotEqual(fifty.id, two.id)
        XCTAssertNil(CameraController.zoomRampRate(from: fifty.videoZoomFactor, to: two.videoZoomFactor))
        XCTAssertEqual(CameraController.nextMainCameraZoomOption(in: options, selectedID: fifty.id)?.id, "wide")
        for invalid: CGFloat in [0, -1, 0.5, .nan, .infinity, -.infinity] {
            XCTAssertNil(CameraController.zoomRampRate(from: invalid, to: 2))
            XCTAssertNil(CameraController.zoomRampRate(from: 2, to: invalid))
        }
    }

    @MainActor
    func testReviewPublishesNewImagesWhileSliderIsStillMoving() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try CaptureStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let recipe = CameraRecipe(id: "live_adjustment_test", name: "测试", lutName: nil,
                                  grain: 0, fade: 0, contrast: 0, warmth: 0.25, vignette: 0,
                                  beauty: .zero, defaultStrength: 1)
        let stack = EditStack(recipeId: recipe.id, recipeStrength: 1, beauty: .zero, tweaks: [:])
        let record = try await store.save(original: tinyPNG(), stack: stack, recipe: recipe)
        let model = ReviewModel(record: record, store: store, changed: { _ in })
        await model.load()
        // Warm the actual renderer, so this assertion measures ongoing dragging,
        // rather than first-use shader compilation or initial image loading.
        for _ in 0..<300 where model.image == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let baseline = try XCTUnwrap(model.image?.pngData(), "Initial preview must render")
        var dragging = false
        var imagesWhileDragging = Set<Data>()
        let observation = model.$image.compactMap { $0 }.sink { image in
            guard dragging, let bytes = image.pngData(), bytes != baseline else { return }
            imagesWhileDragging.insert(bytes)
        }
        defer { observation.cancel() }
        dragging = true
        for index in 0..<120 {
            model.setTweak("warmth", Float(index % 30) / 15 - 1)
            // Updates arrive faster than the previous 65 ms end-of-drag debounce.
            try await Task.sleep(for: .milliseconds(10))
        }
        dragging = false
        // Inspect before flush or any post-drag settling: a debounce-only renderer
        // cannot satisfy this by producing just one image after the finger lifts.
        XCTAssertGreaterThanOrEqual(imagesWhileDragging.count, 2)
        XCTAssertNil(model.errorMessage)
        _ = await model.flush() // Drain work before removing this test's directory.
    }

    @MainActor
    func testCapturePajiAdjustmentsReachFramesImmediatelyAndResetPreservesStyle() throws {
        let model = CaptureModel()
        model.frames.updateFrame(try tinyPixelBuffer())
        model.setAspect(CGSize(width: 385, height: 257))
        model.setStrength(0.43)
        model.setTweak("warmth", -0.2)
        model.setTweak("grain", 0.15)
        model.setTweak("fade", 0.1)
        let style = model.stack

        for (index, field) in PajiAdjustment.allCases.enumerated() {
            let value = Float(index + 1) / 20
            model.setPajiAdjustment(field, value)
            let snapshot = try XCTUnwrap(model.frames.snapshot())
            XCTAssertEqual(snapshot.stack.tweaks["paji13." + field.rawValue], value,
                           "Live frames must receive \(field.rawValue) without an async hop")
            XCTAssertEqual(snapshot.stack, model.stack)
        }
        let adjusted = model.stack
        for invalid: Float in [.nan, .infinity, -.infinity] {
            model.setPajiAdjustment(.exposure, invalid)
            XCTAssertEqual(model.stack, adjusted)
            XCTAssertEqual(try XCTUnwrap(model.frames.snapshot()).stack, adjusted)
        }
        model.resetPajiAdjustments()
        XCTAssertEqual(model.stack, style, "Reset must preserve strength, beauty, legacy tweaks and crop")
        XCTAssertEqual(try XCTUnwrap(model.frames.snapshot()).stack, style)
        XCTAssertTrue(try PajiAdjustments(tweaks: model.stack.tweaks).isNeutral)
    }

    @MainActor
    func testReviewPajiFlushResetAndRestorePreserveOriginalAndCaptureSnapshot() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try CaptureStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = pajiPNG()
        let recipe = CameraRecipe.neutral
        let captured = EditStack(recipeId: recipe.id, recipeStrength: 0.43,
            beauty: BeautyParams(smooth: 0, slimFace: 0.1, brighten: 0),
            tweaks: ["warmth": -0.2, "grain": 0.15, "fade": 0.1,
                     "cropAspect": 385 / Float(257), "paji13.exposure": 0.6,
                     "paji13.sharpness": 0.2])
        let record = try await store.save(original: original, stack: captured, recipe: recipe)
        let model = ReviewModel(record: record, store: store, changed: { _ in })
        await model.load()
        for (index, field) in PajiAdjustment.allCases.enumerated() {
            let value = Float(index + 1) / 20
            model.setPajiAdjustment(field, value)
            XCTAssertEqual(model.record.stack.tweaks["paji13." + field.rawValue], value)
        }
        let edited = model.record.stack
        for invalid: Float in [.nan, .infinity, -.infinity] {
            model.setPajiAdjustment(.exposure, invalid)
            XCTAssertEqual(model.record.stack, edited)
        }
        let editedSaved = await model.flush()
        XCTAssertTrue(editedSaved)
        // A fresh store reads JSON from disk, rather than inspecting the editor alone.
        let reopened = try CaptureStore(root: root)
        let editedRecords = try await reopened.records()
        let persisted = try XCTUnwrap(editedRecords.first)
        XCTAssertEqual(persisted.stack, edited)
        XCTAssertEqual(persisted.capturedStack, captured)
        XCTAssertEqual(persisted.recipeSnapshot, recipe)
        let editedOriginal = try await reopened.original(for: persisted)
        XCTAssertEqual(editedOriginal, original)

        model.resetPajiAdjustments()
        var resetExpected = captured
        for field in PajiAdjustment.allCases {
            resetExpected.tweaks.removeValue(forKey: "paji13." + field.rawValue)
        }
        XCTAssertEqual(model.record.stack, resetExpected)
        XCTAssertTrue(try PajiAdjustments(tweaks: model.record.stack.tweaks).isNeutral)
        let resetSaved = await model.flush()
        XCTAssertTrue(resetSaved)
        let resetRecords = try await reopened.records()
        let reset = try XCTUnwrap(resetRecords.first)
        XCTAssertEqual(reset.stack, resetExpected)
        XCTAssertEqual(reset.capturedStack, captured)

        model.restore()
        XCTAssertEqual(model.record.stack, captured, "Restore must recover the shot's 13-control values")
        let restoredSaved = await model.flush()
        XCTAssertTrue(restoredSaved)
        let restoredRecords = try await reopened.records()
        let restored = try XCTUnwrap(restoredRecords.first)
        XCTAssertEqual(restored.stack, captured)
        XCTAssertEqual(restored.capturedStack, captured)
        XCTAssertEqual(restored.recipeSnapshot, recipe)
        let restoredOriginal = try await reopened.original(for: restored)
        XCTAssertEqual(restoredOriginal, original)
        XCTAssertNil(model.errorMessage)
    }

    @MainActor
    func testDeletedReviewRejectsPajiEditsAndResetWithoutResurrectingCapture() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try CaptureStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let recipe = CameraRecipe.neutral
        let stack = EditStack(recipeId: recipe.id, tweaks: ["paji13.exposure": 0.6])
        let record = try await store.save(original: pajiPNG(), stack: stack, recipe: recipe)
        let model = ReviewModel(record: record, store: store, changed: { _ in })
        await model.load()
        model.setPajiAdjustment(.shadows, 0.7)
        model.setPajiAdjustment(.clarity, 0.25)
        let deleted = await model.delete() // Must drain any in-flight parameter/render work.
        XCTAssertTrue(deleted)
        let terminalRecord = model.record
        for field in PajiAdjustment.allCases { model.setPajiAdjustment(field, 0.9) }
        model.resetPajiAdjustments()
        model.restore()
        await model.load()
        let flushed = await model.flush()
        XCTAssertFalse(flushed)
        XCTAssertEqual(model.record, terminalRecord)
        XCTAssertNil(model.image)
        XCTAssertFalse(model.rendering)
        let reopened = try CaptureStore(root: root)
        let remaining = try await reopened.records()
        XCTAssertTrue(remaining.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root
            .appendingPathComponent("Captures").appendingPathComponent(record.id.uuidString).path))
        XCTAssertNil(model.errorMessage)
    }

    @MainActor
    private func pajiPNG() -> Data {
        // Odd dimensions large enough for the local-light pyramid, while keeping
        // model/persistence tests inexpensive. Existing tiny fixtures stay unchanged.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 385, height: 257), format: format).pngData { context in
            UIColor(red: 0.55, green: 0.4, blue: 0.35, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 385, height: 257))
            UIColor(red: 0.2, green: 0.45, blue: 0.7, alpha: 1).setFill()
            context.fill(CGRect(x: 97, y: 65, width: 193, height: 129))
        }
    }

    private func tinyPixelBuffer() throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let result = CVPixelBufferCreate(kCFAllocatorDefault, 2, 2, kCVPixelFormatType_32BGRA, nil, &buffer)
        XCTAssertEqual(result, kCVReturnSuccess)
        return try XCTUnwrap(buffer)
    }

    @MainActor
    private func tinyPNG() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 32, height: 24), format: format).pngData { context in
            UIColor(red: 0.55, green: 0.4, blue: 0.35, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 24))
            UIColor(red: 0.2, green: 0.45, blue: 0.7, alpha: 1).setFill()
            context.fill(CGRect(x: 8, y: 6, width: 16, height: 12))
        }
    }
}
#endif
