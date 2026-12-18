import CoreGraphics
import Foundation
import XCTest
@testable import OKMoment

final class CameraUpgradesCoreTests: XCTestCase {
    func testAspectRatiosFitBoundsAccuratelyAndCycle() {
        let tall = CGSize(width: 390, height: 640)
        for ratio in CameraAspectRatio.allCases {
            let fitted = ratio.fittedSize(in: tall)
            XCTAssertGreaterThan(fitted.width, 0)
            XCTAssertGreaterThan(fitted.height, 0)
            XCTAssertLessThanOrEqual(fitted.width, tall.width)
            XCTAssertLessThanOrEqual(fitted.height, tall.height)
            XCTAssertEqual(fitted.width / fitted.height, ratio.portraitRatio, accuracy: 0.015)
        }
        let wide = CGSize(width: 600, height: 300)
        let fourThree = CameraAspectRatio.fourThree.fittedSize(in: wide)
        XCTAssertEqual(fourThree.height, 300)
        XCTAssertEqual(fourThree.width, 225)
        XCTAssertEqual(CameraAspectRatio.fourThree.fittedSize(in: .zero), .zero)
        XCTAssertEqual(CameraAspectRatio.fourThree.fittedSize(in: CGSize(width: -10, height: 100)), .zero)
        XCTAssertEqual(CameraAspectRatio.fourThree.next, .threeTwo)
        XCTAssertEqual(CameraAspectRatio.threeTwo.next, .square)
        XCTAssertEqual(CameraAspectRatio.square.next, .sixteenNine)
        XCTAssertEqual(CameraAspectRatio.sixteenNine.next, .fourThree)
    }

    func testFlashAndTimerModesCycleCleanly() {
        XCTAssertEqual(CameraFlashMode.off.next, .auto)
        XCTAssertEqual(CameraFlashMode.auto.next, .on)
        XCTAssertEqual(CameraFlashMode.on.next, .off)
        XCTAssertEqual(CameraTimerMode.off.next, .three)
        XCTAssertEqual(CameraTimerMode.three.next, .ten)
        XCTAssertEqual(CameraTimerMode.ten.next, .off)
        XCTAssertNil(CameraTimerMode.off.shortBadge)
        XCTAssertEqual(CameraTimerMode.three.shortBadge, "3s")
        XCTAssertEqual(CameraTimerMode.ten.shortBadge, "10s")
    }

    func testThumbnailCacheKeyIsDeterministicAndInvalidatesOnEdits() {
        let id = UUID()
        let recipe = CameraRecipe.neutral
        let baseStack = EditStack(recipeId: recipe.id, recipeStrength: 0.8, beauty: .zero,
                                  tweaks: ["grain": 0.1, "warmth": 0.2])
        let sameStack = EditStack(recipeId: recipe.id, recipeStrength: 0.8, beauty: .zero,
                                  tweaks: ["warmth": 0.2, "grain": 0.1])
        let k1 = ThumbnailCacheKey.digest(recordID: id, recipe: recipe, stack: baseStack, maxDimension: 360)
        let k2 = ThumbnailCacheKey.digest(recordID: id, recipe: recipe, stack: sameStack, maxDimension: 360)
        XCTAssertEqual(k1, k2)

        var edited = baseStack
        edited.tweaks["paji13.exposure"] = 0.6
        let kEdited = ThumbnailCacheKey.digest(recordID: id, recipe: recipe, stack: edited, maxDimension: 360)
        XCTAssertNotEqual(k1, kEdited)

        let kSize = ThumbnailCacheKey.digest(recordID: id, recipe: recipe, stack: baseStack, maxDimension: 240)
        XCTAssertNotEqual(k1, kSize)
        XCTAssertTrue(k1.hasPrefix(id.uuidString + "-"))
    }

    func testGeminiParserClampsRangesStripsFencesAndMapsEditStackSafely() throws {
        let original = CameraRecipe(id: "original_srgb_v1", name: "原图", lutName: nil,
            grain: 0, fade: 0, contrast: 0, warmth: 0, vignette: 0, beauty: .zero, defaultStrength: 1)
        let fuji = CameraRecipe(id: "colorstyle_20261110_recipes_trial1_fuji_nc_recipe", name: "我的富士 NC",
            lutName: nil, grain: 0, fade: 0, contrast: 0, warmth: 0, vignette: 0, beauty: .zero, defaultStrength: 1)
        let recipes = [original, fuji]
        let fallbackID = original.id

        let fencedCoach = """
        ```json
        {
          "moodTitle": "阴天通透街景",
          "framingTip": "试试 4× 长焦压缩背景层次",
          "lightingNote": "高光略亮，建议 -0.3 EV",
          "suggestedFocal": "4×",
          "suggestedEV": -0.3,
          "recommendedLook": {
            "title": "胶片青灰",
            "rationale": "保留高光层次",
            "recipeId": "\(fuji.id)",
            "recipeStrength": 1.8,
            "warmth": -0.25,
            "grain": 0.12,
            "fade": 0.05,
            "paji13": {
              "highlights": -150,
              "shadows": 18,
              "clarity": 12
            }
          }
        }
        ```
        """
        let coach = try GeminiResponseParser.parseCoach(jsonText: fencedCoach, recipes: recipes, fallbackRecipeID: fallbackID)
        XCTAssertEqual(coach.moodTitle, "阴天通透街景")
        XCTAssertEqual(coach.suggestedFocal, "4×")
        XCTAssertEqual(coach.suggestedEV ?? 0, -0.3, accuracy: 0.001)
        let look = try XCTUnwrap(coach.recommendedLook)
        XCTAssertEqual(look.recipeId, fuji.id)
        XCTAssertEqual(look.recipeStrength, 1.0, accuracy: 0.001)
        XCTAssertEqual(look.pajiUI[.highlights], -100)
        XCTAssertEqual(look.pajiUI[.shadows], 18)
        XCTAssertEqual(look.pajiUI[.clarity], 12)

        let base = EditStack(recipeId: fallbackID, recipeStrength: 0.5,
                             beauty: BeautyParams(smooth: 0.1, slimFace: 0, brighten: 0),
                             tweaks: ["cropAspect": 0.75])
        let appliedLive = try XCTUnwrap(look.applyingForLive(to: base, recipes: recipes))
        XCTAssertEqual(appliedLive.recipe.id, fuji.id)
        XCTAssertEqual(appliedLive.stack.tweaks["cropAspect"], 0.75)
        XCTAssertEqual(appliedLive.stack.beauty, base.beauty)
        XCTAssertEqual(appliedLive.stack.tweaks["paji13.clarity"] ?? 0, 0.12, accuracy: 0.001)

        // Roll application must keep the capture's original recipeId immutable.
        let appliedRoll = look.applyingForRoll(to: base)
        XCTAssertEqual(appliedRoll.recipeId, base.recipeId)
        XCTAssertEqual(appliedRoll.tweaks["cropAspect"], 0.75)

        // Unknown recipeId falls back safely instead of crashing or returning invalid ID.
        let unknownLookJSON = #"{"looks":[{"title":"测试","rationale":"测试","recipeId":"does_not_exist","recipeStrength":0.7,"warmth":0,"grain":0,"fade":0,"paji13":{}}]}"#
        let parsedLooks = try GeminiResponseParser.parseLooks(jsonText: unknownLookJSON, recipes: recipes, fallbackRecipeID: fallbackID)
        XCTAssertEqual(parsedLooks.first?.recipeId, fallbackID)

        // Masked preview never exposes middle characters.
        let masked = GeminiKeychainStore.maskedPreview("TEST_KEY_1234567890_ABCD")
        XCTAssertEqual(masked, "TEST••••ABCD")
        XCTAssertNotNil(GeminiResponseParser.endpointURL(model: .flashLiteLatest))
    }
}

#if canImport(UIKit)
import CoreImage
import UIKit

@MainActor
final class CameraUpgradesIOSTests: XCTestCase {
    func testClampedPinchZoomBoundsAndRejectsInvalidValues() {
        XCTAssertEqual(CameraController.clampedPinchZoom(base: 2, scale: 1.5, minimum: 1, maximum: 12), 3)
        XCTAssertEqual(CameraController.clampedPinchZoom(base: 2, scale: 0.2, minimum: 1, maximum: 12), 1)
        XCTAssertEqual(CameraController.clampedPinchZoom(base: 4, scale: 5, minimum: 1, maximum: 12), 12)
        for bad: CGFloat in [0, -1, .nan, .infinity] {
            XCTAssertNil(CameraController.clampedPinchZoom(base: bad, scale: 1.2, minimum: 1, maximum: 12))
            XCTAssertNil(CameraController.clampedPinchZoom(base: 2, scale: bad, minimum: 1, maximum: 12))
        }
        XCTAssertNil(CameraController.clampedPinchZoom(base: 2, scale: 1.2, minimum: 5, maximum: 3))
    }

    func testCollapsedFilmStripSkipsThumbnailRenderingUntilExpanded() async throws {
        let recipes = try RecipeLibrary.load()
        let service = ViewfinderServices(recipes: recipes)
        defer { service.setActive(false) }
        service.setThumbnailsEnabled(false)
        service.setActive(true)
        service.setCropAspect(3 / 4)
        let recipe = try XCTUnwrap(recipes.first)
        let stack = EditStack(recipeId: recipe.id, recipeStrength: recipe.defaultStrength, beauty: .zero)
        let input = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6))
            .cropped(to: CGRect(x: 0, y: 0, width: 160, height: 120))
        service.updateContext(recipe: recipe, stack: stack)
        service.setDemoImage(input, recipe: recipe, stack: stack)
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertTrue(service.thumbnails.isEmpty, "Collapsed strip must skip all 8 thumbnail renders")

        service.setThumbnailsEnabled(true)
        service.setDemoImage(input, recipe: recipe, stack: stack)
        for _ in 0..<200 where service.thumbnails.count != recipes.count {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(service.thumbnails.count, recipes.count)
    }

    func testClearBeautyOverrideResetsLiveStackAndPreferences() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = PreferenceStore(root: root)
        preferences.beauty = BeautyParams(smooth: 0.3, slimFace: 0.5, brighten: 0.2)
        let model = CaptureModel(preferences: preferences, captureStore: try CaptureStore(root: root))
        XCTAssertNotEqual(model.stack.beauty, .zero)
        model.clearBeautyOverrideForCameraFocus()
        XCTAssertNil(preferences.beauty)
        XCTAssertEqual(model.stack.beauty, .zero)

        model.setTweak("grain", 0.2)
        model.setPajiAdjustment(.exposure, 0.7)
        XCTAssertTrue(model.hasManualColorEdits)
        model.resetAllLiveAdjustments()
        XCTAssertFalse(model.hasManualColorEdits)
        XCTAssertNil(model.stack.tweaks["grain"])
        XCTAssertNil(model.stack.tweaks["paji13.exposure"])
    }

    func testRollManualEditingPersistsStackAndPreservesCapturedSnapshot() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try CaptureStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = Data([10, 20, 30, 40])
        let recipe = CameraRecipe.neutral
        let captured = EditStack(recipeId: recipe.id, recipeStrength: 0.65, beauty: .zero,
                                 tweaks: ["cropAspect": 0.75, "grain": 0.05])
        _ = try await store.save(original: original, stack: captured, recipe: recipe)
        let initialRecords = try await store.records()
        let persisted = try XCTUnwrap(initialRecords.first)

        var canMutate = false
        let ops = CameraRollPhotoModel.Operations(
            analyze: { _, _, _ in throw CancellationError() },
            write: { try await store.update($0) },
            preview: { _, _, _ in UIImage() },
            encode: { data, _, _, _ in data },
            savePhoto: { _, _ in }
        )
        let model = CameraRollPhotoModel(record: persisted, store: store,
                                         canMutate: { canMutate }, operations: ops)
        await model.load()

        // Blocked while an auto-export is pending/in-flight.
        model.setTweak("warmth", 0.3)
        XCTAssertNil(model.record.stack.tweaks["warmth"])

        canMutate = true
        model.setStrength(0.42)
        model.setTweak("warmth", 0.25)
        model.setPajiAdjustment(.contrast, 0.72)
        XCTAssertTrue(model.hasEditsFromCapture)
        let flushed = await model.flushManualEdits()
        XCTAssertTrue(flushed)

        let reloadedRecords = try await store.records()
        let reloaded = try XCTUnwrap(reloadedRecords.first)
        XCTAssertEqual(reloaded.stack.recipeStrength, 0.42, accuracy: 0.0001)
        XCTAssertEqual(reloaded.stack.tweaks["warmth"] ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertEqual(reloaded.stack.tweaks["paji13.contrast"] ?? 0, 0.72, accuracy: 0.0001)
        XCTAssertEqual(reloaded.capturedStack, captured)
        XCTAssertEqual(reloaded.recipeSnapshot, recipe)
        let diskOriginal = try await store.original(for: reloaded)
        XCTAssertEqual(diskOriginal, original)

        model.restoreCapturedStack()
        XCTAssertFalse(model.hasEditsFromCapture)
        _ = await model.flushManualEdits()
        let restoredRecords = try await store.records()
        let restored = try XCTUnwrap(restoredRecords.first)
        XCTAssertEqual(restored.stack, captured)
    }

    func testBatchMultiSelectDeleteRemovesSelectedAndUpdatesRemainingRecords() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try CaptureStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = PreferenceStore(root: root)
        let recipe = CameraRecipe.neutral
        let stack = EditStack(recipeId: recipe.id, recipeStrength: 1, beauty: .zero)
        let img = SampleScene.data()
        let r1 = try await store.save(original: img, stack: stack, recipe: recipe)
        let r2 = try await store.save(original: img, stack: stack, recipe: recipe)
        let r3 = try await store.save(original: img, stack: stack, recipe: recipe)

        let model = CaptureModel(preferences: preferences, captureStore: store)
        await model.loadRecords()
        XCTAssertEqual(model.records.count, 3)

        let result = await model.deleteRecords([r1.id, r3.id])
        XCTAssertEqual(Set(result.deletedIDs), Set([r1.id, r3.id]))
        XCTAssertTrue(result.skippedExportingIDs.isEmpty)
        XCTAssertEqual(result.failedCount, 0)
        XCTAssertEqual(model.records.map(\.id), [r2.id])
        XCTAssertNotNil(model.lastImage)

        let persisted = try await store.records()
        XCTAssertEqual(persisted.map(\.id), [r2.id])

        let second = await model.deleteRecords([r2.id])
        XCTAssertEqual(second.deletedIDs, [r2.id])
        XCTAssertTrue(model.records.isEmpty)
        XCTAssertNil(model.lastImage)
    }

    func testTripleCameraExposesOpticalTelephotoOptionAndZoomDialSnapsCleanly() throws {
        // iPhone 18 Pro style triple camera: 0.5× (raw 1), 1× (raw 2), 4× optical telephoto (raw 8)
        let proOptions = CameraController.zoomOptions(
            displayMultiplier: 0.5,
            ultraWideVideoZoomFactor: 1,
            minimum: 1,
            maximum: 24,
            wideNominalFocalLength: 24,
            wideVideoZoomFactor: 2,
            telephotoVideoZoomFactor: 8
        )
        XCTAssertEqual(proOptions.map(\.id), ["ultraWide", "wide", "wide35", "wide50", "two", "telephoto"])
        let tele = try XCTUnwrap(proOptions.first { $0.id == "telephoto" })
        XCTAssertEqual(tele.title, "4×")
        XCTAssertEqual(tele.displayFactor, 4, accuracy: 0.0001)
        XCTAssertEqual(tele.videoZoomFactor, 8, accuracy: 0.0001)

        // Logarithmic zoom dial round-trip & magnetic detent around 4× switch-over point
        let range: ClosedRange<CGFloat> = 0.5...8.0
        for target: CGFloat in [0.5, 1.0, 2.0, 4.0, 8.0] {
            let p = ZoomDialMath.progress(for: target, in: range)
            let restored = ZoomDialMath.factor(forProgress: p, in: range)
            XCTAssertEqual(restored, target, accuracy: 0.001)
        }
        // Equal perceptual spacing: 0.5->1 == 1->2 == 2->4 == 4->8 (0.25 each)
        XCTAssertEqual(ZoomDialMath.progress(for: 1.0, in: range), 0.25, accuracy: 0.001)
        XCTAssertEqual(ZoomDialMath.progress(for: 2.0, in: range), 0.50, accuracy: 0.001)
        XCTAssertEqual(ZoomDialMath.progress(for: 4.0, in: range), 0.75, accuracy: 0.001)

        // Magnetic detent eliminates boundary jitter (e.g. 3.96× snaps cleanly to 4.0×)
        let snapped = ZoomDialMath.snappedFactor(3.96, stops: [0.5, 1, 2, 4])
        XCTAssertEqual(snapped.value, 4.0)
        XCTAssertEqual(snapped.snappedStop, 4.0)
        let free = ZoomDialMath.snappedFactor(2.7, stops: [0.5, 1, 2, 4])
        XCTAssertEqual(free.value, 2.7, accuracy: 0.001)
        XCTAssertNil(free.snappedStop)

        // Curved arc rotation: dragging left zooms IN (1 octave per 100pt), right zooms OUT, clamped cleanly
        let arcRange: ClosedRange<CGFloat> = 0.5...10.0
        XCTAssertEqual(ZoomDialMath.factorByRotating(startFactor: 1.0, horizontalDelta: -100, pointsPerOctave: 100, range: arcRange), 2.0, accuracy: 0.001)
        XCTAssertEqual(ZoomDialMath.factorByRotating(startFactor: 1.0, horizontalDelta: -200, pointsPerOctave: 100, range: arcRange), 4.0, accuracy: 0.001)
        XCTAssertEqual(ZoomDialMath.factorByRotating(startFactor: 1.0, horizontalDelta: 100, pointsPerOctave: 100, range: arcRange), 0.5, accuracy: 0.001)
        XCTAssertEqual(ZoomDialMath.factorByRotating(startFactor: 4.0, horizontalDelta: -500, pointsPerOctave: 100, range: arcRange), 10.0, accuracy: 0.001)
        XCTAssertEqual(ZoomDialMath.factorByRotating(startFactor: 1.0, horizontalDelta: 500, pointsPerOctave: 100, range: arcRange), 0.5, accuracy: 0.001)

        // Formatting and custom-zoom preset ownership (e.g. 1.4× sits on wide pill, 5.6× sits on telephoto pill)
        XCTAssertEqual(ZoomDialMath.formatFactor(0.5), "0.5×")
        XCTAssertEqual(ZoomDialMath.formatFactor(1.0), "1×")
        XCTAssertEqual(ZoomDialMath.formatFactor(1.4), "1.4×")
        XCTAssertEqual(ZoomDialMath.formatFactor(4.02), "4×")
        XCTAssertEqual(ZoomDialMath.formatFactor(8.0), "8×")

        let visiblePresets = proOptions.filter { !$0.isMainCamera || $0.id == "wide" }
        XCTAssertEqual(ZoomDialMath.owningPresetID(for: 0.7, in: visiblePresets), "ultraWide")
        XCTAssertEqual(ZoomDialMath.owningPresetID(for: 1.4, in: visiblePresets), "wide")
        XCTAssertEqual(ZoomDialMath.owningPresetID(for: 2.8, in: visiblePresets), "two")
        XCTAssertEqual(ZoomDialMath.owningPresetID(for: 4.0, in: visiblePresets), "telephoto")
        XCTAssertEqual(ZoomDialMath.owningPresetID(for: 6.5, in: visiblePresets), "telephoto")

        // Arc major stops remain clean & non-crowded (0.5, 1, 2, 4, 8) even when 35mm/50mm exist
        XCTAssertEqual(ZoomDialMath.arcMajorStops(range: arcRange, presets: proOptions), [0.5, 1, 2, 4, 8])
    }

    func testCaptureModelApplyAndUndoAILookPreservesAspect() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = CaptureModel(preferences: PreferenceStore(root: root), captureStore: try CaptureStore(root: root))
        model.setAspect(CGSize(width: 3, height: 4))
        let beforeRecipe = model.selectedRecipe
        let beforeStack = model.stack
        let target = try XCTUnwrap(model.recipes.first { $0.id != beforeRecipe.id && !$0.isOriginal })
        let look = GeminiLookSuggestion(
            title: "街景冷调", rationale: "突出明暗", recipeId: target.id,
            recipeStrength: 0.82, warmth: -0.15, grain: 0.1, fade: 0.04,
            pajiUI: [.highlights: -15, .clarity: 8]
        )
        XCTAssertTrue(model.applyAILook(look))
        XCTAssertEqual(model.selectedRecipe.id, target.id)
        XCTAssertEqual(model.stack.tweaks["cropAspect"], 0.75)
        XCTAssertEqual(model.stack.recipeStrength, 0.82, accuracy: 0.001)
        XCTAssertNotNil(model.aiLookUndo)

        XCTAssertTrue(model.undoAILook())
        XCTAssertEqual(model.selectedRecipe.id, beforeRecipe.id)
        XCTAssertEqual(model.stack, beforeStack)
        XCTAssertNil(model.aiLookUndo)
    }
}
#endif
