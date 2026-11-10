import XCTest
@testable import OKMoment

final class ViewfinderBudgetTests: XCTestCase {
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
