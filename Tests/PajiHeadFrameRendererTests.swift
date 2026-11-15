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
}
