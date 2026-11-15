import CoreImage
import Foundation
import XCTest
@testable import OKMoment

final class PajiThinFaceRendererTests: XCTestCase {
    private let color = CGColorSpace(name:CGColorSpace.sRGB)!
    private lazy var context = CIContext(options:[.workingColorSpace:color,.outputColorSpace:color])

    private func image() throws -> CIImage {
        let kernel = try XCTUnwrap(CIColorKernel(source:"""
        kernel vec4 coordinates() {
            vec2 p=destCoord();
            return vec4(p.x/96.0,p.y/96.0,0.25,1.0);
        }
        """))
        return try XCTUnwrap(kernel.apply(extent:CGRect(x:0,y:0,width:64,height:64),arguments:[]))
    }
    private func quad(delta: SIMD2<Float>, weight: Float = 0.3) -> PajiThinFaceGeometry.Mesh {
        let points: [SIMD2<Float>] = [SIMD2(0,0),SIMD2(64,0),SIMD2(0,64),
                                      SIMD2(64,0),SIMD2(64,64),SIMD2(0,64)]
        let vertices = points.map { PajiThinFaceGeometry.Vertex(sourcePixel:$0+delta,targetPixel:$0,weight:weight) }
        return .init(vertices:vertices,sourceContour:[],targetContour:[],faceWidth:40,imageSize:CGSize(width:64,height:64))
    }
    private func pixels(_ image: CIImage, bounds: CGRect? = nil) -> [UInt8] {
        let bounds = bounds ?? image.extent
        var result = [UInt8](repeating:0,count:Int(bounds.width*bounds.height)*4)
        context.render(image,toBitmap:&result,rowBytes:Int(bounds.width)*4,bounds:bounds,format:.RGBA8,colorSpace:color)
        return result
    }

    func testIdentityMeshPreservesInputAndExtentExactly() throws {
        try PajiThinFaceRenderer.prewarm()
        XCTAssertTrue(PajiThinFaceRenderer.supports())
        let source = try image().transformed(by:CGAffineTransform(translationX:13,y:7))
        let result = try PajiThinFaceRenderer.apply(source,mesh:quad(delta:.zero))
        XCTAssertEqual(result.extent,source.extent)
        XCTAssertEqual(pixels(result),pixels(source))
    }

    func testRecoveredLookupMovesXAndYInSourceTopLeftDirection() throws {
        let source = try image()
        let warped = try PajiThinFaceRenderer.apply(source,mesh:quad(delta:SIMD2(4,3)))
        let actual = pixels(warped,bounds:CGRect(x:32,y:32,width:1,height:1))
        let expected = pixels(source,bounds:CGRect(x:36,y:29,width:1,height:1))
        for c in 0..<3 { XCTAssertLessThanOrEqual(abs(Int(actual[c])-Int(expected[c])),2) }
        let unchanged = pixels(source,bounds:CGRect(x:32,y:32,width:1,height:1))
        XCTAssertGreaterThan(Int(actual[0]),Int(unchanged[0])+7)
        XCTAssertLessThan(Int(actual[1]),Int(unchanged[1])-5)
    }

    func testOffsetExtentAndCroppedOutputUseSameGlobalGeometry() throws {
        let source = try image(), mesh = quad(delta:SIMD2(-3,2))
        let normal = try PajiThinFaceRenderer.apply(source,mesh:mesh)
        let offset = try PajiThinFaceRenderer.apply(source.transformed(by:CGAffineTransform(translationX:13,y:7)),mesh:mesh)
        XCTAssertEqual(offset.extent,CGRect(x:13,y:7,width:64,height:64))
        XCTAssertEqual(pixels(normal),pixels(offset))
        let crop = CGRect(x:18,y:19,width:21,height:17)
        let globalCrop = pixels(normal,bounds:crop)
        XCTAssertEqual(pixels(normal.cropped(to:crop)),globalCrop,"A CI output tile must retain full-image UVs")
    }

    func testWeightOneUsesThreeSlotInverseMixtureRatherThanImageAlpha() throws {
        let source = try image()
        // Original weightValue=1 means all three reciprocal weights are equal,
        // so the active displacement is mixed with two neutral slots at 1/3.
        let warped = try PajiThinFaceRenderer.apply(source,mesh:quad(delta:SIMD2(6,0),weight:1))
        let actual = pixels(warped,bounds:CGRect(x:32,y:32,width:1,height:1))
        let expected = pixels(source,bounds:CGRect(x:34,y:32,width:1,height:1))
        for c in 0..<3 { XCTAssertLessThanOrEqual(abs(Int(actual[c])-Int(expected[c])),2) }
        let full = pixels(source,bounds:CGRect(x:38,y:32,width:1,height:1))
        XCTAssertGreaterThan(abs(Int(actual[0])-Int(full[0])),6)
    }

    func testNeckGuardCopiesEveryPixelBelowTheChinAndKeepsUpperEffect() throws {
        let source = try image()
        let neck = PajiThinFaceRenderer.NeckProtection(chin:CGPoint(x:0.5,y:0.55),
            eyeAxis:CGVector(dx:1,dy:0),fadePixels:8)
        let warped = try PajiThinFaceRenderer.apply(source,mesh:quad(delta:SIMD2(4,3)),neck:neck)
        let lower = CGRect(x:0,y:0,width:64,height:28)
        XCTAssertEqual(pixels(warped,bounds:lower),pixels(source,bounds:lower))
        XCTAssertNotEqual(pixels(warped,bounds:CGRect(x:15,y:45,width:32,height:12)),
                          pixels(source,bounds:CGRect(x:15,y:45,width:32,height:12)))
    }

    func testRejectsInvalidNeckAxis() throws {
        let source = try image()
        let neck = PajiThinFaceRenderer.NeckProtection(chin:CGPoint(x:0.5,y:0.5),eyeAxis:.zero)
        XCTAssertThrowsError(try PajiThinFaceRenderer.apply(source,mesh:quad(delta:SIMD2(4,3)),neck:neck))
    }

    func testNeckPlaneRotatesWithTheEyeLine() throws {
        let source = try image(), angle = CGFloat.pi/9
        let neck = PajiThinFaceRenderer.NeckProtection(chin:CGPoint(x:0.5,y:0.5),
            eyeAxis:CGVector(dx:cos(angle),dy:sin(angle)),fadePixels:8)
        let warped = try PajiThinFaceRenderer.apply(source,mesh:quad(delta:SIMD2(4,3)),neck:neck)
        for (x,y) in [(8,8),(56,8),(8,18),(56,18),(8,36)] {
            let rect = CGRect(x:x,y:y,width:1,height:1)
            XCTAssertEqual(pixels(warped,bounds:rect),pixels(source,bounds:rect))
        }
        let above = CGRect(x:56,y:28,width:1,height:1)
        XCTAssertNotEqual(pixels(warped,bounds:above),pixels(source,bounds:above))
    }
}
