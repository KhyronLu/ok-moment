import XCTest
@testable import OKMoment

final class FaceDetectionDecodeTests: XCTestCase {
    func testLetterboxAndRGBToGray() throws {
        let (pixels, geometry) = try FaceDetectionInput.prepare(rgba: [255, 0, 0, 255], width: 1, height: 1)
        XCTAssertEqual(geometry.offsetX, 80); XCTAssertEqual(geometry.offsetY, 80)
        XCTAssertEqual(pixels[0], 114.0 / 255, accuracy: 0.00001)
        XCTAssertEqual(pixels[80 * 640 + 80], 76.0 / 255, accuracy: 0.00001)
        XCTAssertThrowsError(try FaceDetectionInput.prepare(rgba: [], width: 1, height: 1))
    }
    func testRawHeadCoordinatesAndInvalidInput() throws {
        var p3 = [Float](repeating: -100, count: 3 * 80 * 80 * 21)
        func set(_ anchor: Int, _ x: Int, _ y: Int) {
            let i = ((anchor * 80 + y) * 80 + x) * 21
            for j in 0..<21 { p3[i+j] = 0 }
            p3[i+4] = 5; p3[i+5] = 5
        }
        set(0, 40, 40)
        let heads = [FaceDetectionDecode.Head(side: 80, values: p3),
                     .init(side: 40, values: [Float](repeating: -100, count: 3 * 40 * 40 * 21)),
                     .init(side: 20, values: [Float](repeating: -100, count: 3 * 20 * 20 * 21))]
        let geometry = FaceDetectionDecode.Geometry(width: 960, height: 960)
        let result = try FaceDetectionDecode.decode(heads, geometry: geometry)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].x1, 484, accuracy: 0.001)
        XCTAssertEqual(result[0].y1, 483, accuracy: 0.001)
        XCTAssertEqual(result[0].x2, 492, accuracy: 0.001)
        XCTAssertEqual(result[0].y2, 493, accuracy: 0.001)
        XCTAssertEqual(result[0].points[0].x, 472, accuracy: 0.001)
        XCTAssertEqual(result[0].points[0].score, 0.5, accuracy: 0.001)
        XCTAssertThrowsError(try FaceDetectionDecode.decode([], geometry: geometry))
    }

    func testNMSRemovesOverlappingLowerConfidenceCandidate() throws {
        var p3 = [Float](repeating: -100, count: 3 * 80 * 80 * 21)
        for anchor in 0...1 {
            let i = ((anchor * 80 + 40) * 80 + 40) * 21
            for j in 0..<21 { p3[i+j] = 0 }
            p3[i+2] = anchor == 0 ? 1 : 0.25
            p3[i+3] = anchor == 0 ? 1 : 0.25
            p3[i+4] = anchor == 0 ? 6 : 5; p3[i+5] = 6
        }
        let heads = [FaceDetectionDecode.Head(side: 80, values: p3),
                     .init(side: 40, values: [Float](repeating: -100, count: 3 * 40 * 40 * 21)),
                     .init(side: 20, values: [Float](repeating: -100, count: 3 * 20 * 20 * 21))]
        XCTAssertEqual(try FaceDetectionDecode.decode(heads, geometry: .init(width: 960, height: 960)).count, 1)
    }
}
