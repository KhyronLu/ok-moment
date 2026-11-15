import XCTest
@testable import OKMoment

final class PajiHeadFrameScaleTests: XCTestCase {
    func testCanonicalMeshHasIdentityScaleAndCompleteTopology() throws {
        XCTAssertEqual(PajiHeadFrameScale.canonical122.count, 122)
        XCTAssertEqual(PajiHeadFrameScale.triangleIndices.count, 218*3)
        XCTAssertEqual(PajiHeadFrameScale.drawTriangleIndices, PajiHeadFrameScale.triangleIndices)
        XCTAssertEqual(Set(PajiHeadFrameScale.triangleIndices), Set(0..<122))
        let scales = try PajiHeadFrameScale.compute(mesh122: PajiHeadFrameScale.canonical122, rollDegrees: 0)
        for scale in scales {
            XCTAssertEqual(scale.x, 1, accuracy: 0.000001)
            XCTAssertEqual(scale.y, 1, accuracy: 0.000001)
        }
    }

    func testNonrigidScalesAndControlDeltasMatchRecoveredReference() throws {
        struct Fixture: Decodable {
            let mesh122: [[Float]]
            let roll_degrees: Float
            let native_intensity: Float
            let expected_scales122: [[Float]]
            let expected_displacements24: [[Float]]
        }
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: Self.self)
        #endif
        let url = try XCTUnwrap(bundle.url(forResource: "paji_head_frame_scale_nonrigid", withExtension: "json"))
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let mesh = fixture.mesh122.map { SIMD2($0[0], $0[1]) }
        let scales = try PajiHeadFrameScale.compute(mesh122: mesh, rollDegrees: fixture.roll_degrees)
        for (actual, expected) in zip(scales, fixture.expected_scales122) {
            XCTAssertEqual(actual.x, expected[0], accuracy: 0.000002)
            XCTAssertEqual(actual.y, expected[1], accuracy: 0.000002)
        }
        let offsets = try PajiHeadFrameScale.control24Displacements(scales24: Array(scales.prefix(24)),
            rollDegrees: fixture.roll_degrees, nativeIntensity: fixture.native_intensity)
        for (actual, expected) in zip(offsets, fixture.expected_displacements24) {
            XCTAssertEqual(actual.x, expected[0], accuracy: 0.00001)
            XCTAssertEqual(actual.y, expected[1], accuracy: 0.00001)
        }
    }

    func testRotationZeroStrengthAndScaleBounds() throws {
        let rotation = try PajiHeadFrameScale.rotation(rollDegrees: 90)
        XCTAssertEqual(rotation.x, 0, accuracy: 0.000001)
        XCTAssertEqual(rotation.y, -1, accuracy: 0.000001)
        let scales = try PajiHeadFrameScale.compute(mesh122: PajiHeadFrameScale.canonical122.map { $0*50 }, rollDegrees: 0)
        XCTAssertTrue(scales.allSatisfy { (0...5).contains($0.x) && (0...5).contains($0.y) })
        XCTAssertTrue(scales.contains { $0.x == 5 || $0.y == 5 })
        let offsets = try PajiHeadFrameScale.control24Displacements(scales24: Array(scales.prefix(24)),
            rollDegrees: 32, nativeIntensity: 0)
        XCTAssertEqual(offsets, Array(repeating: SIMD2<Float>.zero, count: 24))
    }

    func testRejectsMissingOrNonfiniteInputs() {
        XCTAssertThrowsError(try PajiHeadFrameScale.compute(mesh122: [], rollDegrees: 0))
        XCTAssertThrowsError(try PajiHeadFrameScale.compute(mesh122: PajiHeadFrameScale.canonical122, rollDegrees: .infinity))
        var invalid = PajiHeadFrameScale.canonical122
        invalid[0].x = .nan
        XCTAssertThrowsError(try PajiHeadFrameScale.compute(mesh122: invalid, rollDegrees: 0))
        XCTAssertThrowsError(try PajiHeadFrameScale.control24Displacements(scales24: [], rollDegrees: 0, nativeIntensity: 1))
    }
}
