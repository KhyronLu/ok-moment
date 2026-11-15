import Foundation
import XCTest
@testable import OKMoment

final class FocusExposureTests: XCTestCase {
    func testCenterRemainsCenterAtEveryConnectionQuarterTurn() throws {
        for angle: CGFloat in [0, 90, 180, 270, 360, -90, 450] {
            let point = try XCTUnwrap(FocusExposureGeometry.devicePoint(at: CGPoint(x: 150, y: 300),
                previewSize: CGSize(width: 300, height: 600), bufferSize: CGSize(width: 400, height: 300),
                connectionAngle: angle))
            assertPoint(point, equals: CGPoint(x: 0.5, y: 0.5))
        }
    }

    func testFourCornersUndoConnectionRotationWithoutMirroring() throws {
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 300, y: 0),
                       CGPoint(x: 300, y: 400), CGPoint(x: 0, y: 400)]
        // Independent expected sensor corners, ordered TL, TR, BR, BL in the view.
        let expected: [[CGPoint]] = [
            [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)],
            [CGPoint(x: 0, y: 1), CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1)],
            [CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1), CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0)],
            [CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1), CGPoint(x: 0, y: 0)]
        ]
        for turn in 0..<4 {
            for index in corners.indices {
                let result = try XCTUnwrap(FocusExposureGeometry.devicePoint(at: corners[index],
                    previewSize: CGSize(width: 300, height: 400), bufferSize: CGSize(width: 300, height: 400),
                    connectionAngle: CGFloat(turn * 90)))
                assertPoint(result, equals: expected[turn][index])
            }
        }
    }

    func testAspectFillMapsVisibleCropInsteadOfFullBuffer() throws {
        let leftTop = try XCTUnwrap(FocusExposureGeometry.devicePoint(at: .zero,
            previewSize: CGSize(width: 200, height: 200), bufferSize: CGSize(width: 400, height: 300),
            connectionAngle: 0))
        assertPoint(leftTop, equals: CGPoint(x: 0.125, y: 0))
        let rightBottom = try XCTUnwrap(FocusExposureGeometry.devicePoint(at: CGPoint(x: 200, y: 200),
            previewSize: CGSize(width: 200, height: 200), bufferSize: CGSize(width: 400, height: 300),
            connectionAngle: 90))
        assertPoint(rightBottom, equals: CGPoint(x: 1, y: 0.125))
        let interior = try XCTUnwrap(FocusExposureGeometry.devicePoint(at: CGPoint(x: 75, y: 150),
            previewSize: CGSize(width: 300, height: 600), bufferSize: CGSize(width: 300, height: 400),
            connectionAngle: 0))
        assertPoint(interior, equals: CGPoint(x: 1 / CGFloat(3), y: 0.25))
        let topCrop = try XCTUnwrap(FocusExposureGeometry.devicePoint(at: .zero,
            previewSize: CGSize(width: 400, height: 200), bufferSize: CGSize(width: 400, height: 400),
            connectionAngle: 180))
        assertPoint(topCrop, equals: CGPoint(x: 1, y: 0.75))
        let mirroredCrop = try XCTUnwrap(FocusExposureGeometry.devicePoint(at: .zero,
            previewSize: CGSize(width: 200, height: 200), bufferSize: CGSize(width: 400, height: 300),
            connectionAngle: 90, mirrored: true))
        assertPoint(mirroredCrop, equals: CGPoint(x: 0, y: 0.125))
    }

    func testInvalidGeometryAndNonQuarterTurnAnglesAreRejected() {
        let size = CGSize(width: 300, height: 400)
        for point in [CGPoint(x: -1, y: 0), CGPoint(x: 301, y: 0), CGPoint(x: 0, y: 401),
                      CGPoint(x: CGFloat.nan, y: 0), CGPoint(x: 0, y: CGFloat.infinity)] {
            XCTAssertNil(FocusExposureGeometry.devicePoint(at: point, previewSize: size,
                bufferSize: size, connectionAngle: 0))
        }
        for bad in [CGSize.zero, CGSize(width: -1, height: 400), CGSize(width: 300, height: 0),
                    CGSize(width: CGFloat.nan, height: 400), CGSize(width: 300, height: CGFloat.infinity)] {
            XCTAssertNil(FocusExposureGeometry.devicePoint(at: .zero, previewSize: bad,
                bufferSize: size, connectionAngle: 0))
            XCTAssertNil(FocusExposureGeometry.devicePoint(at: .zero, previewSize: size,
                bufferSize: bad, connectionAngle: 0))
        }
        for angle: CGFloat in [.nan, .infinity, 45, 89.9] {
            XCTAssertNil(FocusExposureGeometry.devicePoint(at: .zero, previewSize: size,
                bufferSize: size, connectionAngle: angle))
        }
    }

    func testExposureBiasClampsToHardwareRangeAndRejectsNonfiniteValues() {
        XCTAssertEqual(FocusExposureGeometry.exposureBias(0.75, minimum: -2, maximum: 3), 0.75)
        XCTAssertEqual(FocusExposureGeometry.exposureBias(-10, minimum: -2, maximum: 3), -2)
        XCTAssertEqual(FocusExposureGeometry.exposureBias(10, minimum: -2, maximum: 3), 3)
        XCTAssertEqual(FocusExposureGeometry.exposureBias(1, minimum: 0, maximum: 0), 0)
        XCTAssertNil(FocusExposureGeometry.exposureBias(0, minimum: 2, maximum: -2))
        for invalid: Float in [.nan, .infinity, -.infinity] {
            XCTAssertNil(FocusExposureGeometry.exposureBias(invalid, minimum: -2, maximum: 2))
            XCTAssertNil(FocusExposureGeometry.exposureBias(0, minimum: invalid, maximum: 2))
            XCTAssertNil(FocusExposureGeometry.exposureBias(0, minimum: -2, maximum: invalid))
        }
    }

    private func assertPoint(_ actual: CGPoint, equals expected: CGPoint,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.x, expected.x, accuracy: 0.000001, file: file, line: line)
        XCTAssertEqual(actual.y, expected.y, accuracy: 0.000001, file: file, line: line)
    }
}
