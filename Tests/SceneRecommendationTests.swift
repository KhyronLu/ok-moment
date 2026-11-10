import XCTest
@testable import OKMoment

final class SceneRecommendationTests: XCTestCase {
    private let portrait = SceneSignals(faceConfidence: 0.9)
    private let colorful = SceneSignals(colorfulScene: 0.9)

    func testPriorityAndConservativeConfidence() {
        let all = SceneSignals(faceConfidence: 0.9, colorfulScene: 0.9, street: 0.9,
                               monochromeScene: 0.9, daily: 0.9)
        XCTAssertEqual(SceneRecommendationEngine.classify(all)?.recipeID, "colorstyle_20261108_fuji_nc")
        XCTAssertEqual(SceneRecommendationEngine.classify(colorful)?.recipeID, "colorstyle_20261108_ricoh_posi")
        XCTAssertEqual(SceneRecommendationEngine.classify(SceneSignals(street: 0.9))?.recipeID, "colorstyle_20261108_ricoh_neg")
        XCTAssertNil(SceneRecommendationEngine.classify(SceneSignals(monochromeScene: 0.9, saturation: 0.1)))
        XCTAssertEqual(SceneRecommendationEngine.classify(SceneSignals(daily: 0.9))?.recipeID, "colorstyle_20261108_fuji_cc")
        XCTAssertNil(SceneRecommendationEngine.classify(SceneSignals()))
        XCTAssertNil(SceneRecommendationEngine.classify(SceneSignals(luminance: 0.02, saturation: 0.01)))
        XCTAssertNil(SceneRecommendationEngine.classify(SceneSignals(portrait: 0.3, skinFraction: 0.5)))
        XCTAssertNil(SceneRecommendationEngine.classify(SceneSignals(colorfulScene: 0.4)))
    }

    func testStableOneSecondAndSelectionNeverMutatesAutomatically() {
        var engine = SceneRecommendationEngine()
        engine.update(portrait, at: 10)
        engine.update(portrait, at: 10.66)
        XCTAssertNil(engine.recommendation)
        engine.update(portrait, at: 11.34)
        XCTAssertEqual(engine.recommendation?.recipeID, "colorstyle_20261108_fuji_nc")
        XCTAssertEqual(engine.selectedRecipeID, "colorstyle_20261108_ricoh_neg")
        engine.selectedRecipeID = "colorstyle_20261108_fuji_nc"
        XCTAssertNil(engine.recommendation)
        engine.selectedRecipeID = "colorstyle_20261108_fuji_cc"
        XCTAssertEqual(engine.recommendation?.recipeID, "colorstyle_20261108_fuji_nc")
    }

    func testDismissSurvivesUncertaintyDisableAndSameScene() {
        var engine = SceneRecommendationEngine()
        engine.update(portrait, at: 0); engine.update(portrait, at: 1)
        engine.dismiss()
        XCTAssertNil(engine.recommendation)
        engine.update(SceneSignals(), at: 2)
        engine.update(portrait, at: 3); engine.update(portrait, at: 4)
        XCTAssertNil(engine.recommendation)
        engine.suspend()
        engine.update(portrait, at: 10); engine.update(portrait, at: 11)
        XCTAssertNil(engine.recommendation)
        XCTAssertEqual(engine.dismissedScene, .portrait)
    }

    func testOnlyStableDifferentCategoryRearmsDismissal() {
        var engine = SceneRecommendationEngine()
        engine.update(portrait, at: 0); engine.update(portrait, at: 1); engine.dismiss()
        engine.update(colorful, at: 2) // A one-frame scene switch must not re-arm.
        engine.update(portrait, at: 2.5); engine.update(portrait, at: 3.5)
        XCTAssertNil(engine.recommendation)
        engine.update(colorful, at: 4); engine.update(colorful, at: 5)
        XCTAssertEqual(engine.recommendation?.recipeID, "colorstyle_20261108_ricoh_posi")
        XCTAssertNil(engine.dismissedScene)
        engine.update(portrait, at: 6); engine.update(portrait, at: 7)
        XCTAssertEqual(engine.recommendation?.recipeID, "colorstyle_20261108_fuji_nc")
    }

    func testStaleGapsBackwardTimeAndUncertaintyResetStability() {
        var engine = SceneRecommendationEngine()
        engine.update(portrait, at: 0); engine.update(portrait, at: 20)
        XCTAssertNil(engine.recommendation)
        engine.update(portrait, at: 19)
        XCTAssertNil(engine.recommendation)
        engine.update(portrait, at: 20)
        XCTAssertNotNil(engine.recommendation)
        engine.update(SceneSignals(), at: 20.5)
        XCTAssertNil(engine.recommendation)
        engine.update(portrait, at: 21); engine.update(portrait, at: 21.5)
        XCTAssertNil(engine.recommendation)
    }

    func testStableDifferentCurrentRecipeStillRearmsDismissal() {
        var engine = SceneRecommendationEngine()
        engine.update(portrait, at: 0); engine.update(portrait, at: 1); engine.dismiss()
        let street = SceneSignals(street: 0.9)
        engine.update(street, at: 2); engine.update(street, at: 3)
        XCTAssertNil(engine.recommendation) // The supplied negative-film recipe is already selected.
        XCTAssertNil(engine.dismissedScene)
        engine.update(portrait, at: 4); engine.update(portrait, at: 5)
        XCTAssertNotNil(engine.recommendation)
    }

    func testPerformanceBudgetStartsAtFifteenAndUsesHysteresis() {
        var budget = ViewfinderBudget()
        XCTAssertEqual(budget.thumbnailFPS, 15)
        XCTAssertEqual(budget.recognitionHz, 1.5)
        budget.record(previewFPS: 20)
        XCTAssertEqual(budget.level, 0)
        budget.record(previewFPS: 20)
        XCTAssertEqual(budget.level, 1)
        XCTAssertEqual(budget.thumbnailFPS, 10)
        XCTAssertEqual(budget.thumbnailDimension, 96)
        for _ in 0..<4 { budget.record(previewFPS: 30) }
        XCTAssertEqual(budget.level, 1)
        budget.record(previewFPS: 30)
        XCTAssertEqual(budget.level, 0)
        for _ in 0..<6 { budget.record(previewFPS: 15) }
        XCTAssertEqual(budget.level, 3)
        XCTAssertEqual(budget.recognitionHz, 0)
        XCTAssertEqual(budget.thumbnailFPS, 3)
    }

    func testCadencePreservesFifteenFPSOnThirtyFPSInputWithJitter() {
        var cadence = ViewfinderCadence()
        var admitted = 0
        for frame in 0..<300 {
            let time = Double(frame) / 30 + (frame.isMultiple(of: 3) ? 0.0002 : 0)
            if cadence.consumeIfDue(at: time, rate: 15) { admitted += 1 }
        }
        XCTAssertEqual(admitted, 150, "Late camera arrivals must not shift every next deadline")
    }

    func testCadenceDropsMissedIntervalsWithoutCatchupAndResets() {
        var cadence = ViewfinderCadence()
        XCTAssertTrue(cadence.consumeIfDue(at: 0, rate: 15))
        XCTAssertTrue(cadence.consumeIfDue(at: 10, rate: 15))
        XCTAssertFalse(cadence.consumeIfDue(at: 10, rate: 15))
        XCTAssertFalse(cadence.consumeIfDue(at: 10.01, rate: 15))
        XCTAssertTrue(cadence.consumeIfDue(at: 10.07, rate: 15))
        // Consume a due frame even if its worker is busy; no extra slot is queued.
        XCTAssertFalse(cadence.consumeIfDue(at: 10.08, rate: 15))
        XCTAssertTrue(cadence.consumeIfDue(at: 10.08, rate: 10))
        cadence.reset()
        XCTAssertTrue(cadence.consumeIfDue(at: 10.09, rate: 10))
    }

}
