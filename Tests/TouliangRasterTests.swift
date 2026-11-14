import XCTest
@testable import OKMoment

final class TouliangRasterTests: XCTestCase {
    func testConstantPreparationAndStrengthZeroPreserveSource() throws {
        let source = try TouliangRaster.Image(width: 1, height: 1, rgba: [20, 100, 200, 255])
        let input = try TouliangRaster.prepare(source)
        let n = 288 * 384
        XCTAssertEqual(input.count, 3 * n)
        XCTAssertEqual(input[0], 20.0 / 255, accuracy: 0.00001)
        XCTAssertEqual(input[n], 100.0 / 255, accuracy: 0.00001)
        XCTAssertEqual(input[2*n], 200.0 / 255, accuracy: 0.00001)
        let output = try TouliangRaster.compose(source, texture: [Float](repeating: 0.5, count: 3*n), strength: 0)
        XCTAssertEqual(output.rgba, source.rgba)
        let bright = try TouliangRaster.compose(source, texture: [Float](repeating: 0.8, count: 3*n), strength: 1)
        XCTAssertGreaterThan(bright.rgba[0], source.rgba[0])
        XCTAssertEqual(bright.rgba[3], 255)
        XCTAssertNoThrow(try TouliangRaster.compose(source, texture: [Float](repeating: 1e30, count: 3*n), strength: 1))
        XCTAssertThrowsError(try TouliangRaster.compose(source, texture: [], strength: 1))
    }
}
