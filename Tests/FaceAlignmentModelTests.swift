import XCTest
@testable import OKMoment

final class FaceAlignmentModelTests: XCTestCase {
    func testDetectedFaceCropAndNormalization() throws {
        let face = FaceDetectionDecode.Face(x1:40,y1:40,x2:160,y2:160,score:0.9,points:[])
        let crop = try XCTUnwrap(FaceAlignmentInput.prepare(gray:[UInt8](repeating:127,count:200*200),
                                                            width:200,height:200,face:face))
        XCTAssertEqual(crop.transform[0],0.75,accuracy:0.0001)
        XCTAssertEqual(crop.transform[2],28,accuracy:0.0001)
        XCTAssertEqual(crop.transform[5],28,accuracy:0.0001)
        XCTAssertTrue(crop.tensor.allSatisfy { abs($0) < 0.00001 })
        XCTAssertNil(FaceAlignmentInput.prepare(gray:[],width:200,height:200,face:face))
    }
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
