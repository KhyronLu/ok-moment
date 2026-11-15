import XCTest
@testable import OKMoment

final class PajiHeadFrameGeometryTests: XCTestCase {
    private struct Fixture: Decodable { let cases: [Sample] }
    private struct Sample: Decodable {
        let width: Double, height: Double
        let yaw: Float, roll: Float, strength: Float
        let points106: [[Double]], vectors: [[Float]], rotation: [Float]
        var points: [CGPoint] { points106.map { CGPoint(x: $0[0], y: $0[1]) } }
        var size: CGSize { CGSize(width: width, height: height) }
    }

    private func samples() throws -> [Sample] {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: Self.self)
        #endif
        let url = try XCTUnwrap(bundle.url(forResource: "paji_head_frame_geometry_synthetic", withExtension: "json"))
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url)).cases
    }

    func testRecoveredNativeVectorsMatchThreeIndependentSyntheticReferences() throws {
        let cases = try samples()
        XCTAssertEqual(cases.count, 3)
        for sample in cases {
            let mesh = try XCTUnwrap(PajiHeadFrameGeometry.make(points106: sample.points, size: sample.size,
                sdkYawDegrees: sample.yaw, sdkRollDegrees: sample.roll, strength: sample.strength))
            XCTAssertEqual(mesh.vectors.map(\.count), [0,1308,244,244,48,48,1152,1152,1584,792])
            for slot in 0..<10 {
                // Pixel positions are up to hundreds; normalized clip/UV and
                // scales retain tighter tolerances after Float storage.
                let tolerance: Float = [2,4,5].contains(slot) ? 0.00002 : 0.000001
                for (actual, expected) in zip(mesh.vectors[slot], sample.vectors[slot]) {
                    XCTAssertEqual(actual, expected, accuracy: tolerance,
                                   "yaw=\(sample.yaw), roll=\(sample.roll), slot=\(slot)")
                }
            }
            XCTAssertEqual(mesh.rotation.x, sample.rotation[0], accuracy: 0.000001)
            XCTAssertEqual(mesh.rotation.y, sample.rotation[1], accuracy: 0.000001)
        }
    }

    func testZeroStrengthKeepsSourceAndDestinationControlsIdentical() throws {
        let sample = try XCTUnwrap(samples().first)
        let mesh = try XCTUnwrap(PajiHeadFrameGeometry.make(points106: sample.points, size: sample.size,
            sdkYawDegrees: 0, sdkRollDegrees: 0, strength: 0))
        XCTAssertEqual(mesh.vectors[4], mesh.vectors[5])
        // A zero-yaw caller's coordinates are retained; orientation belongs to
        // the caller, rather than an implicit y flip or selfie mirroring.
        XCTAssertEqual(mesh.vectors[4][0], Float(sample.points[0].x), accuracy: 0.000001)
        XCTAssertEqual(mesh.vectors[4][1], Float(sample.points[0].y), accuracy: 0.000001)
        let pos = mesh.vectors[6], uv = mesh.vectors[7]
        for i in pos.indices { XCTAssertEqual(pos[i], 2*uv[i]-1, accuracy: 0.000001) }
    }

    func testDegenerateFiniteFaceStaysFiniteAndRejectsInvalidInput() {
        let points = [CGPoint](repeating: CGPoint(x: 40,y: 50), count: 106)
        let valid = PajiHeadFrameGeometry.make(points106: points, size: CGSize(width: 96,height: 128),
            sdkYawDegrees: 20, sdkRollDegrees: 10, strength: 1)
        XCTAssertNotNil(valid)
        XCTAssertTrue(valid?.vectors.flatMap { $0 }.allSatisfy(\.isFinite) == true)
        XCTAssertNil(PajiHeadFrameGeometry.make(points106: [], size: CGSize(width: 96,height: 128),
            sdkYawDegrees: 0, sdkRollDegrees: 0, strength: 1))
        XCTAssertNil(PajiHeadFrameGeometry.make(points106: points, size: .zero,
            sdkYawDegrees: 0, sdkRollDegrees: 0, strength: 1))
        XCTAssertNil(PajiHeadFrameGeometry.make(points106: points, size: CGSize(width: 96,height: 128),
            sdkYawDegrees: .nan, sdkRollDegrees: 0, strength: 1))
        var invalid = points; invalid[17].x = .infinity
        XCTAssertNil(PajiHeadFrameGeometry.make(points106: invalid, size: CGSize(width: 96,height: 128),
            sdkYawDegrees: 0, sdkRollDegrees: 0, strength: 1))
    }
}
