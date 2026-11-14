#if os(iOS)
import CoreML
import XCTest
@testable import OKMoment

final class FaceDetectionModelTests: XCTestCase {
    func testBundledModelRunsOnZeroTensor() throws {
        let tensor = try MLMultiArray(shape: [1, 1, 640, 640], dataType: .float32)
        for i in 0..<tensor.count { tensor[i] = 0 }
        let model = try FaceDetectionModel()
        let faces = try model.predict(prepared: tensor, geometry: .init(width: 960, height: 960))
        // Frozen PyTorch w001 produces max face score 0.08112 for this input.
        XCTAssertTrue(faces.isEmpty)
    }
}
#endif
