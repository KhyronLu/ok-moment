import Foundation
import XCTest
@testable import OKMoment

final class PajiThinFaceGeometryTests: XCTestCase {
    private struct Fixture: Decodable {
        let cases: [Case]
        let triangles: [[Int]]
        struct Case: Decodable {
            let name: String
            let yaw: CGFloat
            let strength: Float
            let width: CGFloat
            let height: CGFloat
            let points282: [[Float]]
            let points68: [[Float]]
            let source: [[Float]]
            let target: [[Float]]
            let weights: [Float]
            var points: [CGPoint] { points282.map { CGPoint(x: CGFloat($0[0]), y: CGFloat($0[1])) } }
            var size: CGSize { CGSize(width: width,height: height) }
        }
    }
    private func fixture() throws -> Fixture {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: Self.self)
        #endif
        let url = try XCTUnwrap(bundle.url(forResource: "paji_thin_face_cpu_golden",withExtension: "json"))
        return try JSONDecoder().decode(Fixture.self,from:Data(contentsOf:url))
    }
    private func topology() throws -> [[Int]] {
        try fixture().triangles
    }

    func testRecoveredCPUVerticesMatchThreeSyntheticGoldens() throws {
        let triangles = try topology(), inputs = try fixture()
        XCTAssertEqual(inputs.cases.count,3)
        for sample in inputs.cases {
            let prepared = try XCTUnwrap(PajiThinFaceGeometry.prepared68(points282:sample.points))
            let mesh = try XCTUnwrap(PajiThinFaceGeometry.make(points282:sample.points,yaw:sample.yaw,
                strength:sample.strength,size:sample.size,triangles:triangles))
            XCTAssertEqual(prepared.count,68)
            XCTAssertEqual(mesh.vertices.count,1200)
            #if os(iOS)
            let bundled = try XCTUnwrap(PajiThinFaceGeometry.make(points282:sample.points,yaw:sample.yaw,
                strength:sample.strength,size:sample.size))
            XCTAssertEqual(bundled.vertices.map(\.sourcePixel),mesh.vertices.map(\.sourcePixel))
            XCTAssertEqual(bundled.vertices.map(\.targetPixel),mesh.vertices.map(\.targetPixel))
            #endif
            var maximumDifference: Float = 0
            for (actual,expected) in zip(prepared,sample.points68) {
                maximumDifference = max(maximumDifference,max(abs(actual.x-expected[0]),abs(actual.y-expected[1])))
            }
            for i in mesh.vertices.indices {
                let actual = mesh.vertices[i]
                maximumDifference = max(maximumDifference,max(abs(actual.sourcePixel.x-sample.source[i][0]),
                                                               abs(actual.sourcePixel.y-sample.source[i][1])))
                maximumDifference = max(maximumDifference,max(abs(actual.targetPixel.x-sample.target[i][0]),
                                                               abs(actual.targetPixel.y-sample.target[i][1])))
                XCTAssertEqual(actual.weight,sample.weights[i])
            }
            XCTAssertEqual(maximumDifference,0,"Recovered Python CPU geometry differs for \(sample.name)")
        }
    }

    func testRejectsIncompleteNonfiniteAndOutOfRangeGeometry() throws {
        let sample = try XCTUnwrap(fixture().cases.first), triangles = try topology()
        XCTAssertNil(PajiThinFaceGeometry.make(points282:Array(sample.points.dropLast()),yaw:0,
            strength:1,size:sample.size,triangles:triangles))
        var invalid = sample.points
        invalid[2] = CGPoint(x:CGFloat.nan,y:0)
        XCTAssertNil(PajiThinFaceGeometry.make(points282:invalid,yaw:0,strength:1,size:sample.size,triangles:triangles))
        XCTAssertNil(PajiThinFaceGeometry.make(points282:sample.points,yaw:2,strength:1,size:sample.size,triangles:triangles))
        XCTAssertNil(PajiThinFaceGeometry.make(points282:sample.points,yaw:0,strength:1.01,size:sample.size,triangles:triangles))
        XCTAssertNil(PajiThinFaceGeometry.make(points282:sample.points,yaw:0,strength:1,size:.zero,triangles:triangles))
    }

    func testOriginalSurroundingRingsMoveAndAreNotANeckMask() throws {
        let sample = try XCTUnwrap(fixture().cases.last), triangles = try topology()
        let mesh = try XCTUnwrap(PajiThinFaceGeometry.make(points282:sample.points,yaw:sample.yaw,
            strength:1,size:sample.size,triangles:triangles))
        let indices = triangles.flatMap { $0 }
        let ringMovement = zip(indices,mesh.vertices).filter { (300..<397).contains($0.0) }.reduce(Float(0)) {
            $0+abs($1.1.targetPixel.x-$1.1.sourcePixel.x)+abs($1.1.targetPixel.y-$1.1.sourcePixel.y)
        }
        XCTAssertGreaterThan(ringMovement,1,"The recovered algorithm explicitly propagates movement outside the contour")
    }

    func testYawClampConsumesSDKDegrees() {
        XCTAssertEqual(PajiThinFaceGeometry.yawClamp(sdkYawDegrees:15),0.5)
        XCTAssertEqual(PajiThinFaceGeometry.yawClamp(sdkYawDegrees:60),1)
        XCTAssertEqual(PajiThinFaceGeometry.yawClamp(sdkYawDegrees:-60),-1)
    }
}
