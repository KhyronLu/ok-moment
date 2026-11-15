import XCTest
@testable import OKMoment

final class FacePoseModelTests: XCTestCase {
    func testPosePreparationRemovesImageScaleRotationAndTranslation() throws {
        let angle = 0.4
        let points = FacePoseModel.meanPose.map { point in
            CGPoint(x: (point.x*cos(angle)-point.y*sin(angle))*500+1031,
                    y: (point.x*sin(angle)+point.y*cos(angle))*500+879)
        }
        let prepared = try FacePoseModel.prepare(points: points)
        XCTAssertEqual(prepared.tensor.count, 212)
        for i in 0..<106 {
            XCTAssertEqual(prepared.tensor[i*2], Float(FacePoseModel.meanPose[i].x), accuracy: 0.00001)
            XCTAssertEqual(prepared.tensor[i*2+1], Float(FacePoseModel.meanPose[i].y), accuracy: 0.00001)
        }
        XCTAssertEqual(prepared.similarity[0], Float(cos(angle)/500), accuracy: 0.000001)
        XCTAssertEqual(prepared.similarity[1], Float(sin(angle)/500), accuracy: 0.000001)
    }

    func testPosePostprocessUsesSDKOrderSignsAndFitRoll() throws {
        let fitAngle: Float = 0.35
        let raw: [Float] = [0.1, 0.2, 0.3]
        let pi = Float(bitPattern: 0x40490FDA)
        let degrees = try FacePoseModel.sdkDegrees(rawRadians: raw,
            similarity: [cos(fitAngle), sin(fitAngle), 0, 0])
        XCTAssertEqual(degrees[0], -raw[1]*180/pi, accuracy: 0.00001)
        XCTAssertEqual(degrees[1], -raw[0]*180/pi, accuracy: 0.00001)
        XCTAssertEqual(degrees[2], -(raw[2]+fitAngle)*180/pi, accuracy: 0.00002)
        XCTAssertNotEqual(degrees[0], -raw[0]*180/pi)
    }

    func testPoseRejectsInvalidOrDegenerateLandmarks() {
        XCTAssertThrowsError(try FacePoseModel.prepare(points: []))
        XCTAssertThrowsError(try FacePoseModel.prepare(points: Array(repeating: .zero, count: 106)))
        var invalid = FacePoseModel.meanPose
        invalid[10].x = .nan
        XCTAssertThrowsError(try FacePoseModel.prepare(points: invalid))
        XCTAssertThrowsError(try FacePoseModel.sdkDegrees(rawRadians: [0,0,0], similarity: [0,0,0,0]))
    }

    #if os(iOS)
    func testBundledPoseModelPreservesHeadsAndMatchesFP32MeanTemplateReference() throws {
        let prepared = try FacePoseModel.prepare(points: FacePoseModel.meanPose)
        let result = try FacePoseModel().predict(prepared: prepared)
        XCTAssertEqual(result.passthroughPrefix, Array(prepared.tensor.prefix(66)))
        XCTAssertEqual(result.passthroughSuffix, Array(prepared.tensor.suffix(44)))
        let expected: [Float] = [0.03746626526117325, 0.01474810391664505, -0.02860366180539131]
        for (actual, golden) in zip(result.rawRadians, expected) {
            XCTAssertEqual(actual, golden, accuracy: 0.000002)
        }
        XCTAssertTrue(result.sdkYawDegrees.isFinite && result.sdkPitchDegrees.isFinite && result.sdkRollDegrees.isFinite)
    }
    #endif
}
