#if canImport(UIKit)
import Combine
import CoreVideo
import UIKit
import XCTest
@testable import OKMoment

final class LiveAdjustmentTests: XCTestCase {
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
        model.frames.updatePreviewRotation(0)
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
