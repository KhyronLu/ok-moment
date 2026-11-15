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
            let explicit = try XCTUnwrap(PajiThinFaceGeometry.make(points282:sample.points,yaw:sample.yaw,
                strength:sample.strength,size:sample.size,contourMode:.recovered,triangles:triangles))
            XCTAssertEqual(explicit.vertices.map(\.targetPixel),mesh.vertices.map(\.targetPixel))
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

    private func projected(_ points: [CGPoint], verticalScale: CGFloat = 1,
                           roll: CGFloat = 0, scale: CGFloat = 1) -> [CGPoint] {
        let c = cos(roll), s = sin(roll)
        return points.map { point in
            let x = point.x-500, y = (point.y-500)*verticalScale
            return CGPoint(x:(x*c-y*s)*scale+700,y:(x*s+y*c)*scale+800)
        }
    }

    private func axis(_ contour: [SIMD2<Float>]) -> SIMD2<Double> {
        let difference = contour[32]-contour[0]
        let length = hypot(Double(difference.x),Double(difference.y))
        return SIMD2(Double(difference.x)/length,Double(difference.y)/length)
    }

    private func dot(_ p: SIMD2<Float>, _ axis: SIMD2<Double>) -> Double {
        Double(p.x)*axis.x+Double(p.y)*axis.y
    }

    private func chinAngle(_ contour: [SIMD2<Float>], span: Int) -> Double {
        let left = contour[16-span]-contour[16], right = contour[16+span]-contour[16]
        let product = Double(left.x)*Double(right.x)+Double(left.y)*Double(right.y)
        let length = hypot(Double(left.x),Double(left.y))*hypot(Double(right.x),Double(right.y))
        return acos(min(1,max(-1,product/length)))*180/Double.pi
    }

    func testNaturalJawKeepsProjectedWidthRatioAcrossPitchRollScaleAndStrength() throws {
        let sample = try XCTUnwrap(fixture().cases.first), triangles = try topology()
        // These are controlled 2D vertical projections, not a 3D pose model.
        let pitches: [CGFloat] = [0.6,1,1.4], rolls: [CGFloat] = [-0.45,0,0.55], scales: [CGFloat] = [0.5,1,1.7]
        for pitch in pitches {
            for roll in rolls {
                for scale in scales {
                    let points = projected(sample.points,verticalScale:pitch,roll:roll,scale:scale)
                    let strengths: [Float] = [0,0.5,1]
                    var previousWidths = [Double.infinity,Double.infinity]
                    for strength in strengths {
                        let mesh = try XCTUnwrap(PajiThinFaceGeometry.make(points282:points,yaw:0,
                            strength:strength,size:CGSize(width:2400,height:2800),contourMode:.naturalJaw,triangles:triangles))
                        let u = axis(mesh.sourceContour), n = SIMD2(-u.y,u.x)
                        XCTAssertEqual(mesh.sourceContour[16],mesh.targetContour[16],"The chin tip stays fixed")
                        for i in 0..<33 {
                            XCTAssertEqual(dot(mesh.targetContour[i]-mesh.sourceContour[i],n),0,accuracy:0.001,
                                           "Natural jaw must preserve the face-frame normal component")
                        }
                        for (j,pair) in [(8,24),(12,20)].enumerated() {
                            let sourceWidth = dot(mesh.sourceContour[pair.1]-mesh.sourceContour[pair.0],u)
                            let targetWidth = dot(mesh.targetContour[pair.1]-mesh.targetContour[pair.0],u)
                            XCTAssertGreaterThan(sourceWidth,0)
                            XCTAssertEqual(targetWidth/sourceWidth,1-0.08*Double(strength),accuracy:0.000002)
                            XCTAssertLessThanOrEqual(targetWidth,previousWidths[j]+0.001)
                            previousWidths[j] = targetWidth
                        }
                        for span in 1...4 {
                            XCTAssertLessThanOrEqual(abs(chinAngle(mesh.targetContour,span:span)-chinAngle(mesh.sourceContour,span:span)),5,
                                                    "The central jaw uses one 0.92 horizontal scale, without a moving slanted chord")
                        }
                        if strength == 0 {
                            XCTAssertEqual(mesh.vertices.map(\.sourcePixel),mesh.vertices.map(\.targetPixel))
                        }
                    }
                }
            }
        }
    }

    func testNaturalJawUsesSymmetricC2EarRampAndPropagatesToTheOuterRing() throws {
        let sample = try XCTUnwrap(fixture().cases.first), triangles = try topology()
        let mesh = try XCTUnwrap(PajiThinFaceGeometry.make(points282:sample.points,yaw:0,strength:1,
            size:sample.size,contourMode:.naturalJaw,triangles:triangles))
        let u = axis(mesh.sourceContour), chin = mesh.sourceContour[16]
        for i in 0..<33 {
            let distance = min(i,32-i)
            let t = min(1,max(0,Double(distance-2)/3))
            let zone = t*t*t*(t*(6*t-15)+10)
            let before = dot(mesh.sourceContour[i]-chin,u), after = dot(mesh.targetContour[i]-chin,u)
            XCTAssertEqual(after,before*(1-0.08*zone),accuracy:0.0002)
            if distance <= 2 { XCTAssertEqual(mesh.sourceContour[i],mesh.targetContour[i]) }
        }
        let ringMoves = zip(triangles.flatMap { $0 },mesh.vertices).contains {
            (300..<397).contains($0.0) && $0.1.sourcePixel != $0.1.targetPixel
        }
        XCTAssertTrue(ringMoves,"Natural jaw must reuse the recovered outer-ring propagation")
    }

    func testNaturalJawContourIsCovariantUnderRollScaleAndTranslation() throws {
        let sample = try XCTUnwrap(fixture().cases.first), triangles = try topology()
        let reference = try XCTUnwrap(PajiThinFaceGeometry.make(points282:sample.points,yaw:0,strength:1,
            size:sample.size,contourMode:.naturalJaw,triangles:triangles))
        let roll: CGFloat = 0.61, scale: CGFloat = 1.7
        let transformed = try XCTUnwrap(PajiThinFaceGeometry.make(points282:projected(sample.points,roll:roll,scale:scale),
            yaw:0,strength:1,size:CGSize(width:2400,height:2800),contourMode:.naturalJaw,triangles:triangles))
        let expected = projected(reference.targetContour.map { CGPoint(x:CGFloat($0.x),y:CGFloat($0.y)) },roll:roll,scale:scale)
        for (actual,target) in zip(transformed.targetContour,expected) {
            XCTAssertEqual(Double(actual.x),Double(target.x),accuracy:0.002)
            XCTAssertEqual(Double(actual.y),Double(target.y),accuracy:0.002)
        }
    }
}
