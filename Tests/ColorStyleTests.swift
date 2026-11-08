import CoreImage
import Foundation
import Metal
import XCTest
@testable import OKMoment

/// Integration tests use the App's actual processing entry point and bundled LUTs.
/// Fixtures are copied unchanged from the ColorStyleKit 2026-11-08 engineering handoff.
/// Passing these numerical checks does not certify camera reproduction or device fps.
final class ColorStyleTests: XCTestCase {
    private let styles = ["fuji_nc", "fuji_cc", "ricoh_neg", "ricoh_posi"]

    func testFourStylesMatchIndependentGoldenPNGsWithinOneCodeValue() throws {
        let pipeline = ImagePipeline()
        let source = try fixtureImage("input_srgb.png", pipeline: pipeline)
        XCTAssertEqual(source.extent.size, CGSize(width: 96, height: 64))
        let original = pixels(source, pipeline: pipeline)
        for style in styles {
            let output = pipeline.process(source, recipe: recipe(style), stack: stack(style, strength: 1))
            XCTAssertEqual(output.extent, source.extent)
            let actual = pixels(output, pipeline: pipeline)
            let expected = pixels(try fixtureImage("\(style).png", pipeline: pipeline), pipeline: pipeline)
            if let worst = actual.indices.max(by: {
                abs(Int(actual[$0]) - Int(expected[$0])) < abs(Int(actual[$1]) - Int(expected[$1]))
            }) {
                let base = (worst / 4) * 4
                print("ColorStyle PNG \(style): max=\(abs(Int(actual[worst]) - Int(expected[worst]))) pixel=\(worst / 4) channel=\(worst % 4) input=\(Array(original[base..<base + 3])) actual=\(Array(actual[base..<base + 3])) expected=\(Array(expected[base..<base + 3]))")
            }
            assertWithinOneCodeValue(actual, expected, label: style)
            XCTAssertTrue(actual != original, "\(style) must load its LUT rather than silently fall back")
        }
    }

    func testZeroStrengthPreservesInputForAllFourStyles() throws {
        let pipeline = ImagePipeline()
        let source = try fixtureImage("input_srgb.png", pipeline: pipeline)
        let expected = pixels(source, pipeline: pipeline)
        for style in styles {
            let output = pipeline.process(source, recipe: recipe(style), stack: stack(style, strength: 0))
            assertWithinOneCodeValue(pixels(output, pipeline: pipeline), expected, label: "\(style) strength zero")
        }
    }

    func testHalfStrengthMixesEncodedSRGBInsteadOfLinearLight() throws {
        let golden = try JSONDecoder().decode(Golden.self, from: fixture("golden.json"))
        // Camera/JPEG inputs are 8-bit. Feed the independently supplied 8-bit
        // golden subset as RGBA8, avoiding iOS CIImage's Float->half import path.
        let selected = golden.input.indices.filter { index in
            golden.input[index].allSatisfy { abs($0 * 255 - ($0 * 255).rounded()) < 0.00002 }
        }
        XCTAssertGreaterThan(selected.count, 256)
        let rgba = selected.flatMap { index in golden.input[index].map { UInt8(($0 * 255).rounded()) } + [255] }
        let pipeline = ImagePipeline()
        let source = CIImage(bitmapData: Data(rgba), bytesPerRow: rgba.count,
                             size: CGSize(width: selected.count, height: 1),
                             format: .RGBA8, colorSpace: pipeline.colorSpace)
        for style in styles {
            let full = try XCTUnwrap(golden.output[style])
            let actual = pixels(pipeline.process(source, recipe: recipe(style),
                                                  stack: stack(style, strength: 0.5)), pipeline: pipeline)
            var maximumError: Float = 0
            for (pixel, point) in selected.enumerated() {
                for channel in 0..<3 {
                    let expected = (golden.input[point][channel] + full[point][channel]) * 0.5
                    maximumError = max(maximumError, abs(Float(actual[pixel * 4 + channel]) / 255 - expected))
                }
            }
            XCTAssertLessThanOrEqual(maximumError, 1 / Float(255),
                                     "\(style): half strength must mix encoded sRGB values")
        }
    }

    func testDisplayP3InputMatchesExplicitSRGBConversionBeforeStyle() throws {
        let pipeline = ImagePipeline()
        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let colors: [[Float]] = [[0.7, 0.3, 0.25], [0.25, 0.65, 0.3], [0.3, 0.35, 0.75],
                                [0.65, 0.55, 0.25], [0.2, 0.2, 0.2], [0.8, 0.8, 0.8]]
        let sourceP3 = floatImage(colors, colorSpace: p3)
        // An independent color-managed baseline converts the profile before any LUT.
        let baseline = CIContext(options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
            .outputColorSpace: pipeline.colorSpace,
            .cacheIntermediates: false
        ])
        var converted = [Float](repeating: 0, count: colors.count * 4)
        converted.withUnsafeMutableBytes {
            baseline.render(sourceP3, toBitmap: $0.baseAddress!,
                            rowBytes: colors.count * 4 * MemoryLayout<Float>.size,
                            bounds: sourceP3.extent, format: .RGBAf, colorSpace: pipeline.colorSpace)
        }
        XCTAssertTrue(converted.allSatisfy(\.isFinite))
        let explicitSRGB = CIImage(bitmapData: converted.withUnsafeBytes { Data($0) },
                                   bytesPerRow: converted.count * MemoryLayout<Float>.size,
                                   size: CGSize(width: colors.count, height: 1),
                                   format: .RGBAf, colorSpace: pipeline.colorSpace)
        // This fixture must detect ignoring the P3 profile rather than only using grays.
        let mislabelled = floatImage(colors, colorSpace: pipeline.colorSpace)
        let profileDifference = zip(pixels(sourceP3, pipeline: pipeline), pixels(mislabelled, pipeline: pipeline))
            .map { abs(Int($0) - Int($1)) }.max() ?? 0
        XCTAssertGreaterThan(profileDifference, 1)
        for style in styles {
            let direct = pipeline.process(sourceP3, recipe: recipe(style), stack: stack(style, strength: 1))
            let expected = pipeline.process(explicitSRGB, recipe: recipe(style), stack: stack(style, strength: 1))
            assertWithinOneCodeValue(pixels(direct, pipeline: pipeline), pixels(expected, pipeline: pipeline),
                                     label: "\(style): Display P3 input profile conversion")
        }
    }

    func testMetalKernelMatchesIndependentGoldenRGBSamples() throws {
        let golden = try JSONDecoder().decode(Golden.self, from: fixture("golden.json"))
        XCTAssertFalse(golden.input.isEmpty)
        XCTAssertTrue(golden.input.allSatisfy { $0.count == 3 })
        let rgba = golden.input.flatMap { $0 + [Float(1)] }
        for style in styles {
            let expected = try XCTUnwrap(golden.output[style])
            XCTAssertEqual(expected.count, golden.input.count)
            XCTAssertTrue(expected.allSatisfy { $0.count == 3 })
            let actual = try metalPixels(rgba, style: style)
            var maximumError: Float = 0
            var worstPoint = 0
            for point in expected.indices {
                for channel in 0..<3 {
                    let error = abs(actual[point * 4 + channel] - expected[point][channel])
                    if error > maximumError {
                        maximumError = error
                        worstPoint = point
                    }
                }
            }
            // Exercise the production compute kernel directly at Float32 precision.
            // Separate PNG / P3 / half-strength tests cover the complete CI path.
            print("ColorStyle Float \(style): max=\(maximumError) point=\(worstPoint) input=\(golden.input[worstPoint]) actual=\(Array(actual[worstPoint * 4..<worstPoint * 4 + 3])) expected=\(expected[worstPoint])")
            XCTAssertLessThanOrEqual(maximumError, 2e-6,
                                     "\(style): worst golden RGB sample \(worstPoint)")
        }
    }

    func testEditingAndRestoringSerializedCaptureStackRestoresIdenticalPixels() throws {
        let original = try fixture("input_srgb.png")
        let pipeline = ImagePipeline()
        let source = try XCTUnwrap(CIImage(data: original, options: [.colorSpace: pipeline.colorSpace]))
        for style in styles {
            let baseline = stack(style, strength: 0.7)
            var capture = CaptureRecord(id: UUID(), originalFileName: "original.img",
                                        stack: baseline, createdAt: Date(), capturedStack: baseline,
                                        recipeSnapshot: recipe(style))
            let before = pixels(pipeline.process(source, recipe: capture.recipeSnapshot,
                                                 stack: capture.stack), pipeline: pipeline)
            capture.stack.recipeStrength = 0.15
            capture.stack.tweaks = ["warmth": -0.45, "fade": 0.25, "grain": 0.2]
            let edited = pixels(pipeline.process(source, recipe: capture.recipeSnapshot,
                                                 stack: capture.stack), pipeline: pipeline)
            XCTAssertNotEqual(edited, before, "\(style): edits must affect the original")

            let savedJSON = try JSONEncoder().encode(capture)
            var reopened = try JSONDecoder().decode(CaptureRecord.self, from: savedJSON)
            reopened.stack = reopened.capturedStack
            let restored = pixels(pipeline.process(source, recipe: reopened.recipeSnapshot,
                                                   stack: reopened.stack), pipeline: pipeline)
            XCTAssertEqual(restored, before, "\(style): restore must use capture-time LUT and stack")
            XCTAssertEqual(reopened.recipeSnapshot.lutName, "colorstyle_20261108_\(style).rgba32f")
            XCTAssertEqual(try fixture("input_srgb.png"), original)
        }
    }

    func testNonzeroOriginAndCroppedMetalStyleKeepPixelPositions() throws {
        let pipeline = ImagePipeline()
        let source = try fixtureImage("input_srgb.png", pipeline: pipeline)
        for style in styles {
            let full = pipeline.process(source, recipe: recipe(style), stack: stack(style, strength: 1))
            let crop = CGRect(x: 11, y: 9, width: 53, height: 37)
            let shifted = source.cropped(to: crop)
                .transformed(by: CGAffineTransform(translationX: 23, y: -31))
            let result = pipeline.process(shifted, recipe: recipe(style), stack: stack(style, strength: 1))
                .transformed(by: CGAffineTransform(translationX: -23, y: 31))
            assertWithinOneCodeValue(pixels(result, pipeline: pipeline),
                                     pixels(full.cropped(to: crop), pipeline: pipeline), label: style)
        }
    }

    func testMissingAndCorruptedShippedLUTFailValidation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bundle")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let metadata = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": "com.okmoment.tests.corrupt-lut", "CFBundlePackageType": "BNDL"
        ], format: .xml, options: 0)
        try metadata.write(to: root.appendingPathComponent("Info.plist"))
        let resources = ColorStyleLUTCache.resourceBundle
        let manifest = try XCTUnwrap(resources.url(forResource: "colorstyle_20261108", withExtension: "json"))
        try Data(contentsOf: manifest).write(to: root.appendingPathComponent(manifest.lastPathComponent))
        let bundle = try XCTUnwrap(Bundle(url: root))
        let filename = "colorstyle_20261108_fuji_nc.rgba32f"
        XCTAssertThrowsError(try ColorStyleLUTCache(bundle: bundle).load(name: filename))
        let original = try XCTUnwrap(resources.url(forResource: filename, withExtension: nil))
        var broken = try Data(contentsOf: original)
        broken[0] ^= 1 // Same length, but corrupted content must fail SHA verification.
        try broken.write(to: root.appendingPathComponent(filename))
        XCTAssertThrowsError(try ColorStyleLUTCache(bundle: bundle).load(name: filename))
        var missingRecipe = recipe("fuji_nc")
        missingRecipe.lutName = "colorstyle_20261108_missing.rgba32f"
        XCTAssertThrowsError(try ImagePipeline().jpegData(source: fixture("input_srgb.png"),
            recipe: missingRecipe, stack: stack("fuji_nc", strength: 1)))
    }

    private func metalPixels(_ rgba: [Float], style: String) throws -> [Float] {
        let device = try XCTUnwrap(ColorStyleProcessor.device)
        let pipeline = try XCTUnwrap(ColorStyleProcessor.pipeline)
        let width = rgba.count / 4
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float,
            width: width, height: 1, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = [.shaderRead, .shaderWrite]
        let input = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let output = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        rgba.withUnsafeBytes {
            input.replace(region: MTLRegionMake2D(0, 0, width, 1), mipmapLevel: 0,
                          withBytes: $0.baseAddress!, bytesPerRow: rgba.count * 4)
        }
        let buffer = try ColorStyleLUTCache.shared.load(name: "colorstyle_20261108_\(style).rgba32f")
        let command = try XCTUnwrap(device.makeCommandQueue()?.makeCommandBuffer())
        let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
        var region = SIMD4<Int32>(0, 0, Int32(width), 1)
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(input, index: 0); encoder.setTexture(output, index: 1)
        encoder.setBuffer(buffer, offset: 0, index: 0)
        encoder.setBytes(&region, length: MemoryLayout<SIMD4<Int32>>.size, index: 1)
        encoder.dispatchThreads(MTLSize(width: width, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1))
        encoder.endEncoding(); command.commit(); command.waitUntilCompleted()
        XCTAssertNil(command.error)
        var values = [Float](repeating: 0, count: rgba.count)
        values.withUnsafeMutableBytes {
            output.getBytes($0.baseAddress!, bytesPerRow: rgba.count * 4,
                            from: MTLRegionMake2D(0, 0, width, 1), mipmapLevel: 0)
        }
        return values
    }

    private struct Golden: Decodable {
        let input: [[Float]]
        let output: [String: [[Float]]]
    }

    private func recipe(_ style: String) -> CameraRecipe {
        CameraRecipe(id: style, name: style, lutName: "colorstyle_20261108_\(style).rgba32f",
                     grain: 0, fade: 0, contrast: 0, warmth: 0, vignette: 0,
                     beauty: .zero, defaultStrength: 1)
    }

    private func stack(_ style: String, strength: Float) -> EditStack {
        EditStack(recipeId: style, recipeStrength: strength, beauty: .zero, tweaks: [:])
    }

    private func floatImage(_ colors: [[Float]], colorSpace: CGColorSpace) -> CIImage {
        let rgba = colors.flatMap { $0 + [Float(1)] }
        return CIImage(bitmapData: rgba.withUnsafeBytes { Data($0) },
                       bytesPerRow: rgba.count * MemoryLayout<Float>.size,
                       size: CGSize(width: colors.count, height: 1), format: .RGBAf, colorSpace: colorSpace)
    }

    private func fixture(_ filename: String) throws -> Data {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: Self.self)
        #endif
        let url = try XCTUnwrap(bundle.url(forResource: filename, withExtension: nil),
                                "Missing test fixture \(filename); copy fixtures into the test bundle")
        return try Data(contentsOf: url)
    }

    private func fixtureImage(_ filename: String, pipeline: ImagePipeline) throws -> CIImage {
        try XCTUnwrap(CIImage(data: fixture(filename), options: [.applyOrientationProperty: true,
                                                               .colorSpace: pipeline.colorSpace]))
    }

    private func pixels(_ image: CIImage, pipeline: ImagePipeline,
                        file: StaticString = #filePath, line: UInt = #line) -> [UInt8] {
        let width = Int(image.extent.width), height = Int(image.extent.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes {
            pipeline.context.render(image, toBitmap: $0.baseAddress!, rowBytes: width * 4,
                                    bounds: image.extent, format: .RGBA8, colorSpace: pipeline.colorSpace)
        }
        XCTAssertTrue(stride(from: 3, to: bytes.count, by: 4).allSatisfy { bytes[$0] == 255 },
                      "Opaque fixtures must render opaque pixels; check GPU/render availability", file: file, line: line)
        return bytes
    }

    private func floatPixels(_ image: CIImage, pipeline: ImagePipeline) -> [Float] {
        let width = Int(image.extent.width), height = Int(image.extent.height)
        var values = [Float](repeating: 0, count: width * height * 4)
        values.withUnsafeMutableBytes {
            pipeline.context.render(image, toBitmap: $0.baseAddress!, rowBytes: width * 4 * MemoryLayout<Float>.size,
                                    bounds: image.extent, format: .RGBAf, colorSpace: pipeline.colorSpace)
        }
        XCTAssertTrue(values.allSatisfy(\.isFinite), "Rendering must produce finite components")
        XCTAssertTrue(stride(from: 3, to: values.count, by: 4).allSatisfy { abs(values[$0] - 1) < 0.001 })
        return values
    }

    private func assertWithinOneCodeValue(_ actual: [UInt8], _ expected: [UInt8], label: String,
                                         file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, label, file: file, line: line)
        guard actual.count == expected.count else { return }
        let maximumError = zip(actual, expected).map { abs(Int($0) - Int($1)) }.max() ?? 0
        XCTAssertLessThanOrEqual(maximumError, 1,
                                 "\(label): channel order, transfer function, orientation or interpolation mismatch",
                                 file: file, line: line)
    }
}
