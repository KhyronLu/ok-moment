import CoreImage
import Foundation
import XCTest
@testable import OKMoment

final class PajiHeadFrameRendererTests: XCTestCase {
    private struct Sample: Decodable {
        let width: Int, height: Int
        let yaw: Float, roll: Float, strength: Float
        let points106: [[Double]]
    }
    private struct Samples: Decodable { let cases: [Sample] }
    private let color = CGColorSpace(name: CGColorSpace.sRGB)!
    private lazy var context = CIContext(options: [.workingColorSpace: color, .outputColorSpace: color])

    private func resource(_ name: String, _ ext: String) throws -> URL {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: Self.self)
        #endif
        return try XCTUnwrap(bundle.url(forResource: name, withExtension: ext))
    }

    private func pixels(_ image: CIImage, bounds: CGRect? = nil) -> [UInt8] {
        let r = bounds ?? image.extent.integral
        var bytes = [UInt8](repeating: 0, count: Int(r.width*r.height)*4)
        context.render(image, toBitmap: &bytes, rowBytes: Int(r.width)*4, bounds: r, format: .RGBA8, colorSpace: color)
        return bytes
    }

    func testHeadFrameMetalMatchesRecoveredCPUOnSyntheticGrid() throws {
        try PajiHeadFrameRenderer.prewarm()
        let sample = try JSONDecoder().decode(Samples.self, from: Data(contentsOf: resource("paji_head_frame_geometry_synthetic", "json"))).cases[0]
        let input = try XCTUnwrap(CIImage(contentsOf: resource("synthetic_grid_input", "png"), options: [.colorSpace: color]))
        let reference = try XCTUnwrap(CIImage(contentsOf: resource("synthetic_grid_head_expected", "png"), options: [.colorSpace: color]))
        let mesh = try XCTUnwrap(PajiHeadFrameGeometry.make(points106: sample.points106.map { CGPoint(x: $0[0], y: $0[1]) },
            size: CGSize(width: sample.width, height: sample.height), sdkYawDegrees: sample.yaw,
            sdkRollDegrees: sample.roll, strength: sample.strength))
        let rendered = try PajiHeadFrameRenderer.apply(input, mesh: mesh, strength: sample.strength)
        let expected = pixels(reference), actual = pixels(rendered)
        let differences = zip(expected, actual).map { abs(Int($0)-Int($1)) }
        let maximum = differences.max() ?? 0
        let mean = Double(differences.reduce(0,+))/Double(differences.count)
        print("OK_HEAD_METAL_CPU max=\(maximum) mean=\(mean)")
        XCTAssertLessThanOrEqual(maximum, 3)
        XCTAssertLessThanOrEqual(mean, 0.5)
        XCTAssertNotEqual(actual, pixels(input))
        XCTAssertEqual(rendered.extent, input.extent)
    }

    func testHeadFrameZeroAndProtectedNeckPreserveOriginalPixels() throws {
        let sample = try JSONDecoder().decode(Samples.self, from: Data(contentsOf: resource("paji_head_frame_geometry_synthetic", "json"))).cases[0]
        let input = try XCTUnwrap(CIImage(contentsOf: resource("synthetic_grid_input", "png"), options: [.colorSpace: color]))
        let mesh = try XCTUnwrap(PajiHeadFrameGeometry.make(points106: sample.points106.map { CGPoint(x: $0[0], y: $0[1]) },
            size: input.extent.size, sdkYawDegrees: sample.yaw, sdkRollDegrees: sample.roll, strength: 1))
        XCTAssertEqual(pixels(try PajiHeadFrameRenderer.apply(input, mesh: mesh, strength: 0)), pixels(input))
        let neck = PajiHeadFrameRenderer.NeckProtection(chin: CGPoint(x: 0.5, y: 0.7), eyeAxis: CGVector(dx: 1, dy: 0))
        let result = try PajiHeadFrameRenderer.apply(input, mesh: mesh, strength: 1, neck: neck)
        // Pixel-buffer row order is not a top-left geometry coordinate. Select
        // the protected region explicitly in CI's bottom-left image plane.
        let lower = CGRect(x: 0, y: 0, width: input.extent.width, height: floor(input.extent.height*0.3))
        XCTAssertEqual(pixels(result, bounds: lower), pixels(input, bounds: lower))
        XCTAssertNotEqual(pixels(result), pixels(input))
    }

    private func syntheticInputAndMesh(size: CGSize? = nil) throws -> (CIImage, PajiHeadFrameGeometry.Mesh) {
        let sample = try JSONDecoder().decode(Samples.self, from: Data(contentsOf: resource("paji_head_frame_geometry_synthetic", "json"))).cases[0]
        let input = try XCTUnwrap(CIImage(contentsOf: resource("synthetic_grid_input", "png"), options: [.colorSpace: color]))
        let size = size ?? input.extent.size
        let points = sample.points106.map { CGPoint(x: CGFloat($0[0])*size.width/CGFloat(sample.width),
                                                    y: CGFloat($0[1])*size.height/CGFloat(sample.height)) }
        let mesh = try XCTUnwrap(PajiHeadFrameGeometry.make(points106: points, size: size,
            sdkYawDegrees: sample.yaw, sdkRollDegrees: sample.roll, strength: 1))
        return (input, mesh)
    }

    private func largeRamp() throws -> CIImage {
        let kernel = try XCTUnwrap(CIColorKernel(source:"""
        kernel vec4 ramp() { vec2 p=destCoord(); return vec4(p.x/256.0,p.y/256.0,0.25,1.0); }
        """))
        return try XCTUnwrap(kernel.apply(extent:CGRect(x:0,y:0,width:256,height:256),arguments:[]))
    }

    private func constantField(_ delta: SIMD2<Float>) throws -> PajiHeadFrameGeometry.Mesh {
        let (_,geometry) = try syntheticInputAndMesh(size:CGSize(width:256,height:256))
        var vectors = geometry.vectors
        let quad: [SIMD2<Float>] = [SIMD2(-1,-1),SIMD2(1,-1),SIMD2(-1,1),
                                    SIMD2(1,-1),SIMD2(1,1),SIMD2(-1,1)]
        let positions = (0..<96).flatMap { _ in quad }
        vectors[6] = positions.flatMap { [$0.x,$0.y] }
        vectors[7] = positions.flatMap { point -> [Float] in
            let uv = (point+1)*0.5+delta/256
            return [uv.x,uv.y]
        }
        return .init(vectors:vectors,rotation:geometry.rotation)
    }

    private func greenLine(_ image: CIImage, reversed: Bool) -> [Int] {
        let bytes = pixels(image,bounds:CGRect(x:128,y:0,width:1,height:256))
        let values = stride(from:1,to:bytes.count,by:4).map { Int(bytes[$0]) }
        return reversed ? Array(values.reversed()) : values
    }

    func testReversingEyeLineKeepsTheSameNeckProtection() throws {
        let (input, mesh) = try syntheticInputAndMesh()
        let chin = CGPoint(x: 0.5, y: 0.7)
        let forward = PajiHeadFrameRenderer.NeckProtection(chin: chin, eyeAxis: CGVector(dx: 1, dy: 0.35))
        let reversed = PajiHeadFrameRenderer.NeckProtection(chin: chin, eyeAxis: CGVector(dx: -1, dy: -0.35))
        XCTAssertEqual(pixels(try PajiHeadFrameRenderer.apply(input, mesh: mesh, strength: 1, neck: forward)),
                       pixels(try PajiHeadFrameRenderer.apply(input, mesh: mesh, strength: 1, neck: reversed)))
    }

    func testQuantizedCropNeckPlaneUsesReportedImageDimensionsAndOrigin() throws {
        let requested = CGRect(x: 13.25, y: 7.75, width: 95.5, height: 128)
        let (base, _) = try syntheticInputAndMesh()
        let input = base.transformed(by: .init(translationX: requested.minX, y: requested.minY)).cropped(to: requested)
        // CI rounds these nodes' advertised extent outwards. Use that reported
        // plane for detector points; do not mistake the requested crop for a
        // genuinely fractional CI extent.
        XCTAssertEqual(input.extent, requested.integral)
        let (_, mesh) = try syntheticInputAndMesh(size: input.extent.size)
        // A constant synthetic background field makes even a one-row neck
        // boundary error visible, without depending on a face atlas texel being
        // nonzero at this particular row of the recovered synthetic fixture.
        var vectors = mesh.vectors
        let quad: [SIMD2<Float>] = [SIMD2(-1,-1), SIMD2(1,-1), SIMD2(-1,1),
                                    SIMD2(1,-1), SIMD2(1,1), SIMD2(-1,1)]
        let positions = (0..<96).flatMap { _ in quad }
        vectors[6] = positions.flatMap { [$0.x,$0.y] }
        vectors[7] = positions.flatMap { [($0.x+1)*0.5+0.05,($0.y+1)*0.5] }
        let displaced = PajiHeadFrameGeometry.Mesh(vectors: vectors, rotation: mesh.rotation)
        let chin = CGPoint(x: 0.5, y: 0.6875)
        let neck = PajiHeadFrameRenderer.NeckProtection(chin: chin, eyeAxis: CGVector(dx: 1, dy: 0), fadePixels: 0.05)
        let rendered = try PajiHeadFrameRenderer.apply(input, mesh: displaced, strength: 1, neck: neck)
        XCTAssertEqual(rendered.extent, input.extent)
        let chinY = input.extent.maxY-chin.y*input.extent.height
        // Include the last pixel center below the reported image's chin plane.
        let lower = CGRect(x: ceil(input.extent.minX)+1, y: ceil(input.extent.minY),
            width: floor(input.extent.maxX)-ceil(input.extent.minX)-2,
            height: floor(chinY-0.5)+1-ceil(input.extent.minY))
        let difference = zip(pixels(rendered, bounds: lower), pixels(input, bounds: lower)).filter { $0 != $1 }.count
        XCTAssertEqual(difference, 0)
    }

    func testOffsetExtentAndOutputCropMatchFullImageRender() throws {
        let (input, mesh) = try syntheticInputAndMesh()
        let rendered = try PajiHeadFrameRenderer.apply(input, mesh: mesh, strength: 1)
        let shifted = input.transformed(by: .init(translationX: 13, y: 7))
        let shiftedResult = try PajiHeadFrameRenderer.apply(shifted, mesh: mesh, strength: 1)
        XCTAssertEqual(pixels(shiftedResult), pixels(rendered))
        let crop = CGRect(x: 19, y: 23, width: 31, height: 37)
        let globalCrop = rendered.cropped(to: crop)
        let shiftedCrop = shiftedResult.cropped(to: crop.offsetBy(dx: 13, dy: 7))
        XCTAssertEqual(pixels(shiftedCrop), pixels(globalCrop))
    }

    func testAdaptiveNeckTransitionLimitsStrongFieldGradientAndCopiesProtectedPixels() throws {
        let kernel = try XCTUnwrap(CIColorKernel(source: """
        kernel vec4 ramp() { vec2 p=destCoord(); return vec4(p.x/256.0,p.y/256.0,0.25,1.0); }
        """))
        let source = try XCTUnwrap(kernel.apply(extent:CGRect(x:0,y:0,width:256,height:256),arguments:[]))
        let (_, geometry) = try syntheticInputAndMesh(size:source.extent.size)
        var vectors = geometry.vectors
        let quad: [SIMD2<Float>] = [SIMD2(-1,-1),SIMD2(1,-1),SIMD2(-1,1),
                                    SIMD2(1,-1),SIMD2(1,1),SIMD2(-1,1)]
        let positions = (0..<96).flatMap { _ in quad }
        vectors[6] = positions.flatMap { [$0.x,$0.y] }
        let displacement: Float = 12.0/256.0
        vectors[7] = positions.flatMap { point -> [Float] in
            let uv = (point+1)*0.5
            return [uv.x,uv.y+displacement]
        }
        let mesh = PajiHeadFrameGeometry.Mesh(vectors:vectors,rotation:geometry.rotation)
        let chin = CGPoint(x:0.5,y:0.65), axis = CGVector(dx:1,dy:0)
        let legacy = try PajiHeadFrameRenderer.apply(source,mesh:mesh,strength:1,
            neck:.init(chin:chin,eyeAxis:axis))
        let explicitLegacy = try PajiHeadFrameRenderer.apply(source,mesh:mesh,strength:1,
            neck:.init(chin:chin,eyeAxis:axis,transition:.legacy))
        XCTAssertEqual(pixels(legacy),pixels(explicitLegacy),"V8's default must retain its original transition")
        let adaptive = try PajiHeadFrameRenderer.apply(source,mesh:mesh,strength:1,
            neck:.init(chin:chin,eyeAxis:axis,transition:.adaptive(maximumGradient:0.45)))
        let protected = CGRect(x:8,y:0,width:240,height:89)
        XCTAssertEqual(pixels(adaptive,bounds:protected),pixels(source,bounds:protected))
        let line = CGRect(x:128,y:0,width:1,height:256)
        func values(_ image:CIImage)->[Int] {
            let bytes = pixels(image,bounds:line)
            return stride(from:1,to:bytes.count,by:4).map { Int(bytes[$0]) }
        }
        var original = values(source), old = values(legacy), new = values(adaptive)
        if original.first! > original.last! { original.reverse(); old.reverse(); new.reverse() }
        let oldDisplacement = zip(original,old).map { $0.0-$0.1 }, newDisplacement = zip(original,new).map { $0.0-$0.1 }
        let oldJump = (90..<160).map { abs(oldDisplacement[$0+8]-oldDisplacement[$0]) }.max()!
        let newJump = (90..<160).map { abs(newDisplacement[$0+8]-newDisplacement[$0]) }.max()!
        let oldMinimumStep = (90..<160).map { old[$0+1]-old[$0] }.min()!
        let newMinimumStep = (90..<160).map { new[$0+1]-new[$0] }.min()!
        print("OK_HEAD_ADAPTIVE_NECK eightPixelJump=\(newJump) legacy=\(oldJump) minStep=\(newMinimumStep) legacyMin=\(oldMinimumStep)")
        XCTAssertGreaterThan(oldJump,8)
        XCTAssertLessThan(oldMinimumStep,0,"The legacy short band must exercise a fold on this constant field")
        XCTAssertLessThanOrEqual(newJump,6,"0.45 pixels/pixel over eight pixels plus RGBA8 rounding tolerance")
        XCTAssertGreaterThanOrEqual(newMinimumStep,-1)
        XCTAssertLessThanOrEqual(abs(newDisplacement[90]),1)
        XCTAssertGreaterThan(newDisplacement[150],8)
    }

    func testAdaptiveNeckRejectsInvalidGradient() throws {
        let (input,mesh) = try syntheticInputAndMesh()
        let invalid: [Float] = [0,-0.1,1.01,.nan,.infinity]
        for gradient in invalid {
            for transition in [PajiHeadFrameRenderer.NeckProtection.Transition.adaptive(maximumGradient:gradient),.bounded(maximumGradient:gradient)] {
                let neck = PajiHeadFrameRenderer.NeckProtection(chin:CGPoint(x:0.5,y:0.5),eyeAxis:CGVector(dx:1,dy:0),transition:transition)
                XCTAssertThrowsError(try PajiHeadFrameRenderer.apply(input,mesh:mesh,strength:1,neck:neck))
            }
        }
    }

    func testBoundedTransitionIsMonotoneInStrengthAndLimitsNormalGradient() throws {
        let source = try largeRamp()
        let raw = greenLine(source,reversed:false), reversed = raw.first! > raw.last!
        let original = greenLine(source,reversed:reversed)
        let neck = PajiHeadFrameRenderer.NeckProtection(chin:CGPoint(x:0.5,y:0.65),eyeAxis:CGVector(dx:1,dy:0),
            transition:.bounded(maximumGradient:0.45))
        let amounts: [Float] = [1,2,3,5,8,12]
        var previous = -1, final = [Int]()
        for amount in amounts {
            let result = try PajiHeadFrameRenderer.apply(source,mesh:constantField(SIMD2(0,amount)),strength:1,neck:neck)
            final = greenLine(result,reversed:reversed)
            let displacement = original[100]-final[100]
            XCTAssertGreaterThanOrEqual(displacement,previous-1)
            previous = displacement
        }
        let displacement = zip(original,final).map { $0.0-$0.1 }
        let jump = (90..<160).map { abs(displacement[$0+8]-displacement[$0]) }.max()!
        let minimumStep = (90..<160).map { final[$0+1]-final[$0] }.min()!
        XCTAssertLessThanOrEqual(jump,6)
        XCTAssertGreaterThanOrEqual(minimumStep,-1)
        XCTAssertLessThanOrEqual(abs(displacement[90]),1)
        XCTAssertGreaterThan(displacement[150],8)
    }

    func testBoundedFrameCopiesBoundaryAndAvoidsClampedEdgeStripes() throws {
        let source = try largeRamp(), mesh = try constantField(SIMD2(-12,0))
        let neck = PajiHeadFrameRenderer.NeckProtection(chin:CGPoint(x:0.5,y:0.65),eyeAxis:CGVector(dx:1,dy:0),
            anchorOffsetPixels:1000,transition:.bounded(maximumGradient:0.45))
        let rendered = try PajiHeadFrameRenderer.apply(source,mesh:mesh,strength:1,neck:neck)
        for edge in [CGRect(x:0,y:0,width:256,height:1),CGRect(x:0,y:255,width:256,height:1),
                     CGRect(x:0,y:0,width:1,height:256),CGRect(x:255,y:0,width:1,height:256)] {
            XCTAssertEqual(pixels(rendered,bounds:edge),pixels(source,bounds:edge))
        }
        let unprotected = try PajiHeadFrameRenderer.apply(source,mesh:mesh,strength:1)
        let border = CGRect(x:0,y:128,width:1,height:1), nearby = CGRect(x:4,y:128,width:1,height:1)
        XCTAssertEqual(pixels(unprotected,bounds:border)[0],pixels(unprotected,bounds:nearby)[0])
        XCTAssertGreaterThan(Int(pixels(rendered,bounds:nearby)[0]),Int(pixels(rendered,bounds:border)[0])+2)
    }

    func testAnchorOffsetLetsUpperNeckFollowAndProtectsTheLowerRegion() throws {
        let source = try largeRamp(), mesh = try constantField(SIMD2(0,12))
        let chin = CGPoint(x:0.5,y:0.5), axis = CGVector(dx:1,dy:0)
        let oldAnchor = PajiHeadFrameRenderer.NeckProtection(chin:chin,eyeAxis:axis,transition:.bounded(maximumGradient:0.45))
        let movedAnchor = PajiHeadFrameRenderer.NeckProtection(chin:chin,eyeAxis:axis,anchorOffsetPixels:32,
            transition:.bounded(maximumGradient:0.45))
        let old = try PajiHeadFrameRenderer.apply(source,mesh:mesh,strength:1,neck:oldAnchor)
        let moved = try PajiHeadFrameRenderer.apply(source,mesh:mesh,strength:1,neck:movedAnchor)
        let upperNeck = CGRect(x:128,y:110,width:1,height:1), lower = CGRect(x:8,y:0,width:240,height:96)
        XCTAssertEqual(pixels(old,bounds:upperNeck),pixels(source,bounds:upperNeck))
        XCTAssertNotEqual(pixels(moved,bounds:upperNeck),pixels(source,bounds:upperNeck))
        XCTAssertEqual(pixels(moved,bounds:lower),pixels(source,bounds:lower))
        let reversed = try PajiHeadFrameRenderer.apply(source,mesh:mesh,strength:1,
            neck:.init(chin:chin,eyeAxis:CGVector(dx:-1,dy:0),anchorOffsetPixels:32,transition:.bounded(maximumGradient:0.45)))
        XCTAssertEqual(pixels(moved),pixels(reversed))
        let invalid: [Float] = [-1,.nan,.infinity]
        for offset in invalid {
            XCTAssertThrowsError(try PajiHeadFrameRenderer.apply(source,mesh:mesh,strength:1,
                neck:.init(chin:chin,eyeAxis:axis,anchorOffsetPixels:offset)))
        }
    }

    func testHistoricalLegacyAndV9AdaptiveMatchFrozenPixels() throws {
        let source = try largeRamp(), mesh = try constantField(SIMD2(0,12))
        let cases: [(String,PajiHeadFrameRenderer.NeckProtection.Transition)] = [
            ("paji_v9_head_legacy",.legacy),("paji_v9_head_adaptive",.adaptive(maximumGradient:0.45))]
        for (name,transition) in cases {
            let expected = try XCTUnwrap(CIImage(contentsOf:resource(name,"png"),options:[.colorSpace:color]))
            let result = try PajiHeadFrameRenderer.apply(source,mesh:mesh,strength:1,
                neck:.init(chin:CGPoint(x:0.5,y:0.65),eyeAxis:CGVector(dx:1,dy:0),transition:transition))
            XCTAssertEqual(pixels(result),pixels(expected))
        }
    }
}
