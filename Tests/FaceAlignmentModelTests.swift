import XCTest
@testable import OKMoment

final class FaceAlignmentModelTests: XCTestCase {
    func testAreaDownsamplingUsesAdaptivePoolingWindows() {
        let input = (0..<(192*192)).map { Float($0) }
        let output = FaceAlignmentModel.area112(input)
        XCTAssertEqual(output.count, 112*112)
        XCTAssertEqual(output[0], 96.5, accuracy: 0.001)
        XCTAssertEqual(output[1], 98, accuracy: 0.001)
    }

    #if os(iOS)
    func testBundledModelsProduceAllHeads() throws {
        for variant in [FaceAlignmentModel.Variant.video, .advanced] {
            let model = try FaceAlignmentModel(variant: variant)
            let result = try model.predict(normalizedCrop: [Float](repeating: 0, count: 192*192),
                                           transform: [1,0,0,0,1,0])
            XCTAssertEqual(result.points.count, 282)
            XCTAssertEqual(result.eyeScore.count, 4)
            XCTAssertEqual(result.mouthScore.count, 2)
        }
    }
    #endif
}
