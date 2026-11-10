import CoreImage
import CoreVideo
import ImageIO
import Metal
import XCTest
@testable import OKMoment

final class PipelineTests: XCTestCase {
    private let pipeline = ImagePipeline()

    func testChangingStackChangesPixelsAndRestoringStackRestoresExactPixels() {
        let source = sampleImage()
        let recipe = filmRecipe()
        let captured = EditStack(recipeId: recipe.id, recipeStrength: 0.7, beauty: .zero, tweaks: [:])
        let first = pixels(pipeline.process(source, recipe: recipe, stack: captured))
        var edited = captured
        edited.recipeStrength = 0.2
        edited.tweaks = ["warmth": -0.5, "fade": 0.3, "grain": 0.4]
        let changed = pixels(pipeline.process(source, recipe: recipe, stack: edited))
        let restored = pixels(pipeline.process(source, recipe: recipe, stack: captured))
        XCTAssertNotEqual(first, changed)
        // In particular, grain must be repeatable rather than changing on every render.
        XCTAssertEqual(first, restored)
    }

    func testSystemPhotoEXIFDecodedOnceAcrossExportAndReview() throws {
        // System connections may select any cardinal sensor angle. Decode EXIF
        // once; exported/rebaked content must not be rotated a second time.
        let width = 80, height = 48
        let colors: [[UInt8]] = [[255, 0, 0, 255], [0, 255, 0, 255],
                                [0, 0, 255, 255], [255, 255, 0, 255]]
        var bytes = [UInt8]()
        for y in 0..<height {
            for x in 0..<width {
                bytes += colors[(y < height / 2 ? 0 : 2) + (x < width / 2 ? 0 : 1)]
            }
        }
        let sensor = CIImage(bitmapData: Data(bytes), bytesPerRow: width * 4,
            size: CGSize(width: width, height: height), format: .RGBA8, colorSpace: pipeline.colorSpace)
        let cgSensor = try XCTUnwrap(pipeline.context.createCGImage(sensor, from: sensor.extent))
        let cases: [(Int, [Int], Bool)] = [
            (1, [0, 1, 2, 3], false), (3, [3, 2, 1, 0], false),
            (6, [2, 0, 3, 1], true), (8, [1, 3, 0, 2], true)
        ]
        for (orientation, order, swapsAxes) in cases {
            let original = NSMutableData()
            let destination = try XCTUnwrap(CGImageDestinationCreateWithData(original, "public.jpeg" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, cgSensor, [kCGImagePropertyOrientation: orientation,
                kCGImageDestinationLossyCompressionQuality: 1] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            let source = original as Data
            let originalProperties = try XCTUnwrap(CGImageSourceCreateWithData(source as CFData, nil))
            XCTAssertEqual((CGImageSourceCopyPropertiesAtIndex(originalProperties, 0, nil) as? [CFString: Any])?[kCGImagePropertyOrientation] as? Int, orientation)
            let stack = EditStack(recipeId: "neutral", recipeStrength: 0, beauty: .zero, tweaks: [:])
            let expected = order.map { colors[$0] }
            let outputWidth = swapsAxes ? height : width
            let outputHeight = swapsAxes ? width : height
            func checkImage(_ image: CGImage) throws {
                XCTAssertEqual(image.width, outputWidth)
                XCTAssertEqual(image.height, outputHeight)
                let data = try XCTUnwrap(image.dataProvider?.data) as Data
                for (index, point) in [(outputWidth / 4, outputHeight / 4), (outputWidth * 3 / 4, outputHeight / 4),
                                       (outputWidth / 4, outputHeight * 3 / 4), (outputWidth * 3 / 4, outputHeight * 3 / 4)].enumerated() {
                    let offset = point.1 * image.bytesPerRow + point.0 * 4
                    for channel in 0..<3 {
                        XCTAssertEqual(Int(data[offset + channel]), Int(expected[index][channel]), accuracy: 8)
                    }
                }
            }
            for format in PhotoExportFormat.allCases {
                let exported: Data
                do {
                    exported = try pipeline.encodedData(source: source, recipe: .neutral, stack: stack, format: format)
                } catch let error as PipelineError where format == .heif {
                    // Hardware/runtime encoder availability differs. Only this
                    // explicit capability error is allowed; no JPEG substitution
                    // and no swallowing invalid source/render failures as a skip.
                    guard case .heifUnavailable = error else { throw error }
                    XCTAssertTrue(error.localizedDescription.contains("HEIF"))
                    XCTAssertTrue(error.localizedDescription.contains("JPEG"))
                    print("HEIF encoding unavailable on this test host; verified explicit error only: \(error.localizedDescription)")
                    continue
                }
                if format == .jpeg {
                    // Existing callers and the new format-selecting API agree.
                    XCTAssertEqual(exported, try pipeline.jpegData(source: source, recipe: .neutral, stack: stack))
                }
                let reexported = try pipeline.encodedData(source: exported, recipe: .neutral, stack: stack, format: format)
                for data in [exported, reexported] {
                    let decoded = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
                    let actualType = try XCTUnwrap(CGImageSourceGetType(decoded)) as String
                    let expectedType = format == .jpeg ? "public.jpeg" : "public.heic"
                    XCTAssertEqual(actualType, expectedType, "\(format.title) must contain its actual codec")
                    XCTAssertEqual(format.uniformTypeIdentifier, actualType, "Photos must receive the encoded data's UTI")
                    let properties = CGImageSourceCopyPropertiesAtIndex(decoded, 0, nil) as? [CFString: Any]
                    XCTAssertEqual(properties?[kCGImagePropertyPixelWidth] as? Int, outputWidth)
                    XCTAssertEqual(properties?[kCGImagePropertyPixelHeight] as? Int, outputHeight)
                    XCTAssertEqual(properties?[kCGImagePropertyOrientation] as? Int ?? 1, 1,
                                   "Exported pixels are upright; sensor EXIF must not rotate them again")
                    let image = try XCTUnwrap(CIImage(data: data, options: [.applyOrientationProperty: true]))
                    try checkImage(XCTUnwrap(pipeline.context.createCGImage(image, from: image.extent,
                        format: .RGBA8, colorSpace: pipeline.colorSpace)))
                }
            }
            #if canImport(UIKit)
            let review = try pipeline.preview(source: source, recipe: .neutral, stack: stack)
            try checkImage(XCTUnwrap(review.cgImage))
            #endif
        }
    }

    func testOriginalIsPixelNeutralWhileBeautyAndManualTweaksStayIndependent() {
        let source = sampleImage()
        var recipe = CameraRecipe.neutral
        recipe.id = "original_srgb_v1"; recipe.name = "原图"; recipe.defaultStrength = 1
        let baseline = pixels(source)
        var stack = EditStack(recipeId: recipe.id, recipeStrength: 1, beauty: .zero)
        for strength: Float in [0, 0.5, 1] {
            stack.recipeStrength = strength
            XCTAssertEqual(pixels(pipeline.process(source, recipe: recipe, stack: stack)), baseline)
        }
        // The versioned original bypasses the recipe stage, not the independent user stack.
        stack.beauty.brighten = 0.5
        XCTAssertNotEqual(pixels(pipeline.process(source, recipe: recipe, stack: stack)), baseline)
        stack.beauty = .zero
        stack.tweaks["warmth"] = 0.6
        XCTAssertNotEqual(pixels(pipeline.process(source, recipe: recipe, stack: stack)), baseline)
        stack.tweaks = [:]
        XCTAssertEqual(pixels(pipeline.process(source, recipe: recipe, stack: stack)), baseline)
        stack.tweaks["cropAspect"] = 1
        XCTAssertEqual(pipeline.process(source, recipe: recipe, stack: stack).extent.size,
                       CGSize(width: 32, height: 32))
    }

    func testOriginalP3ExportConvertsToSRGBAndPreservesHistoricalDecode() throws {
        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let color: [UInt8] = [210, 80, 40, 255]
        let bytes = Array(repeating: color, count: 32 * 32).flatMap { $0 }
        let source = CIImage(bitmapData: Data(bytes), bytesPerRow: 32 * 4,
            size: CGSize(width: 32, height: 32), format: .RGBA8, colorSpace: p3)
        let input = try XCTUnwrap(pipeline.context.pngRepresentation(of: source, format: .RGBA8,
                                                                   colorSpace: p3, options: [:]))
        let tagged = try XCTUnwrap(CIImage(data: input, options: [.applyOrientationProperty: true]))
        let relabelled = try XCTUnwrap(CIImage(data: input,
            options: [.applyOrientationProperty: true, .colorSpace: pipeline.colorSpace]))
        let expected = pixels(tagged), historical = pixels(relabelled)
        let profileDifference = zip(expected, historical).map { abs(Int($0) - Int($1)) }.max() ?? 0
        XCTAssertGreaterThan(profileDifference, 12, "Fixture must detect relabelling P3 as sRGB")
        var recipe = CameraRecipe.neutral
        recipe.id = "original_srgb_v1"; recipe.name = "原图"; recipe.defaultStrength = 1
        let stack = EditStack(recipeId: recipe.id, recipeStrength: 1, beauty: .zero)
        for format in PhotoExportFormat.allCases {
            let data: Data
            do { data = try pipeline.encodedData(source: input, recipe: recipe, stack: stack, format: format) }
            catch let error as PipelineError where format == .heif {
                guard case .heifUnavailable = error else { throw error }
                print("Original P3: HEIF encoder unavailable on this host; JPEG/profile regression remains required")
                continue
            }
            let decoder = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(decoder, 0, nil))
            XCTAssertEqual(image.colorSpace?.name, CGColorSpace.sRGB, "Export must carry an sRGB profile")
            let actual = pixels(try XCTUnwrap(CIImage(data: data)))
            XCTAssertEqual(actual.count, expected.count)
            let maximum = zip(actual, expected).map { abs(Int($0) - Int($1)) }.max() ?? 255
            XCTAssertLessThanOrEqual(maximum, 4, "\(format.title) must convert the embedded P3 profile before encoding")
        }
        // Existing neutral snapshots deliberately retain their old sRGB input interpretation.
        let legacy = try pipeline.jpegData(source: input, recipe: .neutral,
            stack: EditStack(recipeId: "neutral", recipeStrength: 0, beauty: .zero))
        let legacyExpected = try XCTUnwrap(pipeline.context.jpegRepresentation(of: relabelled,
            colorSpace: pipeline.colorSpace, options: [CIImageRepresentationOption(rawValue:
                kCGImageDestinationLossyCompressionQuality as String): 0.94]))
        XCTAssertEqual(pixels(try XCTUnwrap(CIImage(data: legacy))),
                       pixels(try XCTUnwrap(CIImage(data: legacyExpected))))
        #if canImport(UIKit)
        let preview = try pipeline.preview(source: input, recipe: recipe, stack: stack)
        let cg = try XCTUnwrap(preview.cgImage)
        XCTAssertEqual(pixels(CIImage(cgImage: cg)), expected,
                       "Review must share the same profile-preserving decode as export")
        #endif
    }

    func testZeroRecipeStrengthPreservesOriginalPixels() {
        let source = sampleImage()
        let recipe = filmRecipe()
        let stack = EditStack(recipeId: recipe.id, recipeStrength: 0, beauty: .zero, tweaks: [:])
        XCTAssertEqual(pixels(pipeline.process(source, recipe: recipe, stack: stack)), pixels(source))
    }

    func testMetalPreviewHasSameTopAndBottomAsStillImage() throws {
        // A nonzero origin also covers the centered crop's coordinate normalization.
        let upper = CIImage(color: CIColor(red: 1, green: 0, blue: 0))
            .cropped(to: CGRect(x: 10, y: 21, width: 2, height: 1))
        let lower = CIImage(color: CIColor(red: 0, green: 0, blue: 1))
            .cropped(to: CGRect(x: 10, y: 20, width: 2, height: 1))
        let source = upper.composited(over: lower)
        let device = try XCTUnwrap(pipeline.device, "This regression check requires real Metal access")
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 2, height: 2, mipmapped: false)
        descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let command = try XCTUnwrap(queue.makeCommandBuffer())
        try pipeline.renderPreview(source, to: texture, commandBuffer: command)
        command.commit()
        command.waitUntilCompleted()
        XCTAssertNil(command.error)
        var textureBytes = [UInt8](repeating: 0, count: 16)
        textureBytes.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: 8,
                             from: MTLRegionMake2D(0, 0, 2, 2), mipmapLevel: 0)
        }
        let cgImage = try XCTUnwrap(pipeline.context.createCGImage(
            source, from: source.extent, format: .RGBA8, colorSpace: pipeline.colorSpace))
        let cgBytes = try XCTUnwrap(cgImage.dataProvider?.data) as Data
        XCTAssertEqual(Array(textureBytes[0..<4]), [255, 0, 0, 255])
        XCTAssertEqual(Array(textureBytes[8..<12]), [0, 0, 255, 255])
        XCTAssertEqual(Array(textureBytes[0..<4]), Array(cgBytes[0..<4]))
        XCTAssertEqual(Array(textureBytes[8..<12]),
                       Array(cgBytes[cgImage.bytesPerRow..<cgImage.bytesPerRow + 4]))
    }

    func testBGRAPixelBufferPreservesAllFourCornersInMetalAndCGImage() throws {
        // Raw buffer rows are top-to-bottom. Four different corners distinguish
        // 180-degree rotation, vertical reflection, and horizontal reflection.
        // This exercises real Core Video storage and a real GPU texture, but does
        // not stand in for AVCaptureVideoDataOutput or CAMetalDrawable presentation.
        let width = 6, height = 8
        let bgra: [[UInt8]] = [
            [0, 0, 255, 255],     // top-left: red
            [0, 255, 0, 255],     // top-right: green
            [255, 0, 0, 255],     // bottom-left: blue
            [0, 255, 255, 255]    // bottom-right: yellow
        ]
        var createdBuffer: CVPixelBuffer?
        let attributes: [CFString: Any] = [
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]
        ]
        let creationStatus = CVPixelBufferCreate(kCFAllocatorDefault, width, height,
            kCVPixelFormatType_32BGRA, attributes as CFDictionary, &createdBuffer)
        XCTAssertEqual(creationStatus, kCVReturnSuccess)
        let buffer = try XCTUnwrap(createdBuffer)
        let lockStatus = CVPixelBufferLockBaseAddress(buffer, [])
        XCTAssertEqual(lockStatus, kCVReturnSuccess)
        guard lockStatus == kCVReturnSuccess else { return }
        do {
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            let address = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
                .assumingMemoryBound(to: UInt8.self)
            let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
            for y in 0..<height {
                for x in 0..<width {
                    let color = bgra[(y < height / 2 ? 0 : 2) + (x < width / 2 ? 0 : 1)]
                    let offset = y * rowBytes + x * 4
                    for channel in 0..<4 { address[offset + channel] = color[channel] }
                }
            }
        }
        let source = CIImage(cvPixelBuffer: buffer, options: [.colorSpace: pipeline.colorSpace])
        let stack = EditStack(recipeId: CameraRecipe.neutral.id, recipeStrength: 0,
                              beauty: .zero, tweaks: [:])
        let filtered = pipeline.process(source, recipe: .neutral, stack: stack)
        let device = try XCTUnwrap(pipeline.device, "This regression check requires real Metal access")
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let command = try XCTUnwrap(queue.makeCommandBuffer())
        try pipeline.renderPreview(filtered, to: texture, commandBuffer: command)
        command.commit()
        command.waitUntilCompleted()
        XCTAssertNil(command.error)
        var textureBytes = [UInt8](repeating: 0, count: width * height * 4)
        textureBytes.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        let cgImage = try XCTUnwrap(pipeline.context.createCGImage(
            filtered, from: filtered.extent, format: .RGBA8, colorSpace: pipeline.colorSpace))
        let cgBytes = try XCTUnwrap(cgImage.dataProvider?.data) as Data
        let corners = [(0, 0), (width - 1, 0), (0, height - 1), (width - 1, height - 1)]
        for (index, corner) in corners.enumerated() {
            let (x, y) = corner
            let textureOffset = (y * width + x) * 4
            let cgOffset = y * cgImage.bytesPerRow + x * 4
            let expectedRGBA = [bgra[index][2], bgra[index][1], bgra[index][0], bgra[index][3]]
            let textureRGBA = [textureBytes[textureOffset + 2], textureBytes[textureOffset + 1],
                               textureBytes[textureOffset], textureBytes[textureOffset + 3]]
            let stillRGBA = Array(cgBytes[cgOffset..<cgOffset + 4])
            XCTAssertEqual(textureRGBA, expectedRGBA, "Metal corner \(index) moved or reflected")
            XCTAssertEqual(stillRGBA, expectedRGBA, "CGImage corner \(index) moved or reflected")
            XCTAssertEqual(textureRGBA, stillRGBA, "Preview and still differ at corner \(index)")
        }
        withExtendedLifetime(buffer) {}
    }

    func testPersonalBeautyAndTweaksRemainActiveAtZeroRecipeStrength() {
        let source = sampleImage()
        let recipe = filmRecipe()
        var stack = EditStack(recipeId: recipe.id, recipeStrength: 0, beauty: .zero, tweaks: [:])
        stack.tweaks["warmth"] = 0.7
        let tweaked = pixels(pipeline.process(source, recipe: recipe, stack: stack))
        XCTAssertNotEqual(tweaked, pixels(source))
        stack.tweaks = [:]
        stack.beauty.brighten = 0.6
        XCTAssertNotEqual(pixels(pipeline.process(source, recipe: recipe, stack: stack)), pixels(source))
    }

    func testCropAspectUsesCenteredOriginalComposition() {
        let source = sampleImage(width: 80, height: 60)
        var stack = EditStack(recipeId: "neutral", recipeStrength: 0, beauty: .zero, tweaks: [:])
        stack.tweaks["cropAspect"] = 1
        let cropped = pipeline.process(source, recipe: .neutral, stack: stack)
        let expected = CGRect(x: 10, y: 0, width: 60, height: 60)
        XCTAssertEqual(cropped.extent, expected)
        XCTAssertEqual(pixels(cropped), pixels(source.cropped(to: expected)))

        stack.tweaks["cropAspect"] = 2
        XCTAssertEqual(pipeline.process(source, recipe: .neutral, stack: stack).extent,
                       CGRect(x: 0, y: 10, width: 80, height: 40))
    }

    func testInvalidCropAspectDoesNotDestroyImageExtent() {
        let source = sampleImage()
        for aspect: Float in [0, -1, .nan, .infinity] {
            let stack = EditStack(recipeId: "neutral", recipeStrength: 0,
                                  beauty: .zero, tweaks: ["cropAspect": aspect])
            XCTAssertEqual(pipeline.process(source, recipe: .neutral, stack: stack).extent, source.extent)
        }
    }

    func testMissingLUTFallsBackToRecipeParameters() {
        let source = sampleImage()
        var recipe = filmRecipe()
        let stack = EditStack(recipeId: recipe.id, recipeStrength: 0.7, beauty: .zero, tweaks: [:])
        let withoutLUT = pixels(pipeline.process(source, recipe: recipe, stack: stack))
        recipe.lutName = "missing-test-lut-356FE3D8.cube"
        XCTAssertEqual(pixels(pipeline.process(source, recipe: recipe, stack: stack)), withoutLUT)
    }

    func testInvalidOriginalDataReturnsAnError() {
        for format in PhotoExportFormat.allCases {
            XCTAssertThrowsError(try pipeline.encodedData(
                source: Data("not an image".utf8), recipe: .neutral,
                stack: EditStack(recipeId: "neutral", recipeStrength: 0, beauty: .zero, tweaks: [:]),
                format: format
            )) { error in
                guard let error = error as? PipelineError, case .invalidImage = error else {
                    XCTFail("\(format.title) must report corrupt input, not an encoder-capability error: \(error)")
                    return
                }
            }
        }
    }

    func testCubeParserAccepts32CubeAndAddsOpaqueAlpha() throws {
        let cube = try XCTUnwrap(CubeLUTCache.parse(validCube()))
        XCTAssertEqual(cube.dimension, 32)
        XCTAssertEqual(cube.data.count, 32 * 32 * 32 * 4 * MemoryLayout<Float>.size)
        let first = cube.data.withUnsafeBytes { bytes in
            (0..<4).map { bytes.loadUnaligned(fromByteOffset: $0 * MemoryLayout<Float>.size, as: Float.self) }
        }
        XCTAssertEqual(first, [0.1, 0.2, 0.3, 1])
    }

    func testCubeParserRejectsMalformedAndUnsupportedInput() {
        let malformed = [
            "", "LUT_3D_SIZE 2\n", "LUT_3D_SIZE 32\n0 0 0\n",
            "LUT_3D_SIZE 32\nLUT_3D_SIZE 32\n",
            "LUT_3D_SIZE 32\nDOMAIN_MIN -1 0 0\n",
            "LUT_3D_SIZE 32\nDOMAIN_MAX 2 2 2\n",
            "LUT_3D_SIZE 32\nnan 0 0\n", "LUT_3D_SIZE 32\ninf 0 0\n",
            "LUT_3D_SIZE 32\n0 0\n", "0 0 0\nLUT_3D_SIZE 32\n",
            validCube() + "0 0 0\n"
        ]
        for (index, contents) in malformed.enumerated() {
            XCTAssertNil(CubeLUTCache.parse(contents), "Malformed LUT case \(index) should be rejected")
        }
    }

    private func sampleImage(width: Int = 48, height: Int = 32) -> CIImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                bytes[offset] = UInt8(30 + x * 160 / width)
                bytes[offset + 1] = UInt8(25 + y * 170 / height)
                bytes[offset + 2] = UInt8(50 + (x + y) * 120 / (width + height))
            }
        }
        return CIImage(bitmapData: Data(bytes), bytesPerRow: width * 4,
                       size: CGSize(width: width, height: height), format: .RGBA8,
                       colorSpace: pipeline.colorSpace)
    }

    private func pixels(_ image: CIImage) -> Data {
        let width = Int(image.extent.width)
        let height = Int(image.extent.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            pipeline.context.render(image, toBitmap: buffer.baseAddress!, rowBytes: width * 4,
                                    bounds: image.extent, format: .RGBA8, colorSpace: pipeline.colorSpace)
        }
        return Data(bytes)
    }

    private func filmRecipe() -> CameraRecipe {
        CameraRecipe(id: "test_film", name: "测试胶片", lutName: nil,
                     grain: 0.22, fade: 0.2, contrast: -0.05, warmth: 0.35, vignette: 0.25,
                     beauty: .zero, defaultStrength: 0.7)
    }

    private func validCube() -> String {
        "TITLE \"Test cube\"\n# comments are allowed\nLUT_3D_SIZE 32\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n"
            + String(repeating: "0.1 0.2 0.3\n", count: 32 * 32 * 32)
    }
}
