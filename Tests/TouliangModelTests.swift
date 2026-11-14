#if os(iOS)
import XCTest
@testable import OKMoment

final class TouliangModelTests: XCTestCase {
    func testBundledModelPredictsFiniteTexture() throws {
        let model = try TouliangModel()
        let output = try model.predict([Float](repeating: 0.5, count: 3 * 384 * 288))
        XCTAssertEqual(output.count, 3 * 384 * 288)
        XCTAssertTrue(output.allSatisfy(\.isFinite))
    }
}
#endif
