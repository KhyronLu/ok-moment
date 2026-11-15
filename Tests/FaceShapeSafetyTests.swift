import Foundation
import XCTest
@testable import OKMoment

final class FaceShapeSafetyTests: XCTestCase {
    private func mesh(strength: Float = 1, scale: Float = 1, roll: Float = 0) -> PajiThinFaceGeometry.Mesh {
        let source = (0...32).map { i -> SIMD2<Float> in
            let t = Float(i)*Float.pi/32
            return SIMD2(-80*cos(t),100*sin(t))
        }
        let triangle = (0...32).map { i -> SIMD2<Float> in
            let side = Float(i-16)/16
            return SIMD2(side*80,100*(1-abs(side)))
        }
        func transform(_ p: SIMD2<Float>) -> SIMD2<Float> {
            SIMD2(p.x*cos(roll)-p.y*sin(roll),p.x*sin(roll)+p.y*cos(roll))*scale+SIMD2(180,40)
        }
        let original = source.map(transform)
        let target = zip(source,triangle).map { transform($0+($1-$0)*strength) }
        let vertices = zip(original,target).map {
            PajiThinFaceGeometry.Vertex(sourcePixel:$0,targetPixel:$1,weight:1)
        }
        return .init(vertices:vertices,sourceContour:original,targetContour:target,faceWidth:160*scale,
                     imageSize:CGSize(width:400,height:400))
    }

    func testStrongSharpeningIsLimitedAtEveryChinSpanWithoutMovingTheTip() throws {
        let input = mesh(), result = FaceShapeSafety.limitingChinSharpening(input)
        XCTAssertGreaterThan(FaceShapeSafety.angle(input.sourceContour,span:1)!,170)
        XCTAssertLessThan(FaceShapeSafety.angle(input.targetContour,span:1)!,90)
        for span in 1...4 {
            let before = try XCTUnwrap(FaceShapeSafety.angle(input.sourceContour,span:span))
            let after = try XCTUnwrap(FaceShapeSafety.angle(result.targetContour,span:span))
            XCTAssertGreaterThanOrEqual(after,before-5.001)
        }
        XCTAssertEqual(result.targetContour[16],input.sourceContour[16])
        XCTAssertNotEqual(result.targetContour[8],input.sourceContour[8])
        XCTAssertNotEqual(result.targetContour[8],input.targetContour[8])
        XCTAssertEqual(result.vertices.map(\.sourcePixel),input.vertices.map(\.sourcePixel))
        XCTAssertEqual(result.vertices.map(\.weight),input.vertices.map(\.weight))
    }

    func testCalibrationIsRotationAndPixelScaleInvariant() {
        func retained(_ input: PajiThinFaceGeometry.Mesh) -> Float {
            let result = FaceShapeSafety.limitingChinSharpening(input)
            let a = result.targetContour[8]-input.sourceContour[8]
            let b = input.targetContour[8]-input.sourceContour[8]
            return sqrt((a.x*a.x+a.y*a.y)/(b.x*b.x+b.y*b.y))
        }
        let normal = retained(mesh())
        XCTAssertEqual(normal,retained(mesh(scale:4,roll:0.4)),accuracy:0.001)
        XCTAssertEqual(normal,retained(mesh(scale:0.5,roll:-0.6)),accuracy:0.001)
    }

    func testIncreasingStrengthDoesNotReverseTheJawDisplacement() {
        var last: Float = -1
        for step in 0...20 {
            let amount = Float(step)/20
            let input = mesh(strength:amount)
            let output = FaceShapeSafety.limitingChinSharpening(input,maximumReductionDegrees:5*amount)
            let v = output.targetContour[8]-input.sourceContour[8]
            let distance = sqrt(v.x*v.x+v.y*v.y)
            XCTAssertGreaterThanOrEqual(distance,last-0.01)
            if step > 0 { XCTAssertGreaterThan(distance,last+0.0005) }
            last = distance
        }
    }

    func testUnchangedAndAlreadyNaturalShapesRemainExact() {
        for amount: Float in [0,0.01] {
            let input = mesh(strength:amount)
            let output = FaceShapeSafety.limitingChinSharpening(input)
            XCTAssertEqual(output.targetContour,input.targetContour)
            XCTAssertEqual(output.vertices.map(\.targetPixel),input.vertices.map(\.targetPixel))
        }
    }

    func testOneCollapsedChinTripletDoesNotDisableTheRemainingContour() {
        let input = mesh()
        var source = input.sourceContour, target = input.targetContour
        source[15] = source[16]; target[15] = target[16]
        let vertices = zip(source,target).map { PajiThinFaceGeometry.Vertex(sourcePixel:$0,targetPixel:$1,weight:1) }
        let partial = PajiThinFaceGeometry.Mesh(vertices: vertices, sourceContour: source,
            targetContour: target, faceWidth: input.faceWidth, imageSize: input.imageSize)
        let output = FaceShapeSafety.limitingChinSharpening(partial)
        XCTAssertNotEqual(output.targetContour[8],source[8])
        for span in 2...4 {
            XCTAssertGreaterThanOrEqual(FaceShapeSafety.angle(output.targetContour,span:span)!,
                FaceShapeSafety.angle(source,span:span)!-5.001)
        }
    }
}
