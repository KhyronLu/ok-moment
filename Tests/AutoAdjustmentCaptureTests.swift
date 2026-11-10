import CoreVideo
import XCTest
@testable import OKMoment

@MainActor
final class AutoAdjustmentCaptureTests: XCTestCase {
    private func withModel(_ test: (CaptureModel) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = PreferenceStore(root: root)
        preferences.beauty = BeautyParams(smooth: 0.2, slimFace: 0.3, brighten: 0.1)
        let model = CaptureModel(preferences: preferences, captureStore: try CaptureStore(root: root))
        XCTAssertNil(model.errorMessage)
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 8, 8, kCVPixelFormatType_32BGRA,
                                         nil, &buffer), kCVReturnSuccess)
        model.frames.updateFrame(try XCTUnwrap(buffer))
        try test(model)
    }

    private func proposal(_ model: CaptureModel, recipe: CameraRecipe? = nil) throws -> AutoAdjustmentProposal {
        let pixel: [UInt8] = [40, 40, 40, 255]
        let pixels = Array(repeating: pixel, count: 64).flatMap { $0 }
        let environment = try XCTUnwrap(EnvironmentStatistics.measure(rgba: pixels, width: 8, height: 8, rowBytes: 32))
        let delta = AutoAdjustmentDelta(values: [.exposure: 0.05, .shadows: 0.04], reason: "光线偏暗")
        let candidate = recipe.map { AutoRecipeSuggestion(recipe: $0,
            delta: AutoAdjustmentDelta(values: [.highlights: -0.04], reason: "收回高光")) }
        return AutoAdjustmentProposal(delta: delta, baseStack: model.stack,
            environment: environment, recipeSuggestion: candidate)
    }

    func testSuggestionIsInertUntilApplyAndUndoPreservesLaterBeautyAndStyleEdits() throws {
        try withModel { model in
            model.setTweak("grain", 0.12)
            let before = model.stack
            let suggestion = try proposal(model)
            XCTAssertEqual(try XCTUnwrap(model.frames.snapshot()).stack, before)
            XCTAssertNil(model.adjustmentUndo)
            XCTAssertTrue(model.applyAutoAdjustment(suggestion))
            XCTAssertEqual(model.stack.beauty, before.beauty)
            XCTAssertEqual(model.stack.recipeId, before.recipeId)
            XCTAssertEqual(model.stack.tweaks["paji13.exposure"]!, 0.55, accuracy: 0.00001)
            XCTAssertEqual(model.stack.tweaks["paji13.shadows"]!, 0.54, accuracy: 0.00001)
            XCTAssertEqual(try XCTUnwrap(model.frames.snapshot()).stack, model.stack)
            model.setSlimFace(0.6)
            model.setTweak("grain", 0.21)
            XCTAssertTrue(model.undoAutoAdjustment())
            var expected = before
            expected.beauty.slimFace = 0.6; expected.tweaks["grain"] = 0.21
            XCTAssertEqual(model.stack, expected)
            XCTAssertEqual(try XCTUnwrap(model.frames.snapshot()).stack, expected)
            XCTAssertFalse(model.undoAutoAdjustment())
        }
    }

    func testStaleSuggestionCannotOverwriteManualEditAndManualColorEditClearsUndo() throws {
        try withModel { model in
            let stale = try proposal(model)
            model.setPajiAdjustment(.warmth, 0.6)
            let edited = model.stack
            XCTAssertFalse(model.applyAutoAdjustment(stale))
            XCTAssertEqual(model.stack, edited)
            XCTAssertTrue(model.applyAutoAdjustment(try proposal(model)))
            model.setPajiAdjustment(.warmth, 0.64)
            XCTAssertNil(model.adjustmentUndo)
            XCTAssertFalse(model.undoAutoAdjustment())
            XCTAssertEqual(model.stack.tweaks["paji13.warmth"], 0.64)
        }
    }

    func testRecipeSuggestionRequiresSeparateConsentAndUsesItsOwnDeltaThenUndoesTogether() throws {
        try withModel { model in
            let recipe = try XCTUnwrap(model.recipes.first { !$0.isOriginal && $0.id != model.selectedRecipe.id })
            let before = model.stack
            let suggestion = try proposal(model, recipe: recipe)
            XCTAssertTrue(model.applyAutoAdjustment(suggestion))
            XCTAssertEqual(model.selectedRecipe.id, before.recipeId)
            XCTAssertNil(model.stack.tweaks["paji13.highlights"])
            XCTAssertTrue(model.undoAutoAdjustment())
            XCTAssertTrue(model.applyAutoAdjustment(suggestion, includeRecipe: true))
            XCTAssertEqual(model.selectedRecipe, recipe)
            XCTAssertEqual(model.stack.recipeId, recipe.id)
            XCTAssertEqual(model.preferences.lastRecipeID, recipe.id)
            XCTAssertNil(model.stack.tweaks["paji13.exposure"])
            XCTAssertEqual(model.stack.tweaks["paji13.highlights"]!, 0.46, accuracy: 0.00001)
            XCTAssertEqual(model.stack.beauty, before.beauty)
            XCTAssertTrue(model.undoAutoAdjustment())
            XCTAssertEqual(model.stack, before)
            XCTAssertEqual(model.selectedRecipe.id, before.recipeId)
            XCTAssertEqual(model.preferences.lastRecipeID, before.recipeId)
        }
    }

    func testUnknownRecipeAndMissingRecipeAreRejectedWithoutChangingStack() throws {
        try withModel { model in
            let before = model.stack
            XCTAssertFalse(model.applyAutoAdjustment(try proposal(model), includeRecipe: true))
            var unknown = model.selectedRecipe; unknown.id = "not-installed"
            XCTAssertFalse(model.applyAutoAdjustment(try proposal(model, recipe: unknown), includeRecipe: true))
            XCTAssertEqual(model.stack, before)
            XCTAssertNil(model.adjustmentUndo)
        }
    }
}
