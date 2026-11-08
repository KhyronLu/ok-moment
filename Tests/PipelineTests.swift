import CoreImage
import CoreVideo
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

    func testAllFourPreviewRotationsKeepCornerOrderInMetalAndStillImage() throws {
        let red: [UInt8] = [255, 0, 0, 255], green: [UInt8] = [0, 255, 0, 255]
        let blue: [UInt8] = [0, 0, 255, 255], yellow: [UInt8] = [255, 255, 0, 255]
        // Non-square, asymmetric input with a nonzero origin catches axis swaps,
        // mirroring, wrong rotation sign and untranslated negative output bounds.
        let input = CIImage(bitmapData: Data(red + red + green + green + blue + blue + yellow + yellow),
            bytesPerRow: 16, size: CGSize(width: 4, height: 2), format: .RGBA8,
            colorSpace: pipeline.colorSpace)
            .transformed(by: CGAffineTransform(translationX: 13, y: -7))
        let expectations: [(CGFloat, [[UInt8]])] = [
            (0, [red, green, blue, yellow]), (90, [blue, red, yellow, green]),
            (180, [yellow, blue, green, red]), (270, [green, yellow, red, blue])
        ]
        let device = try XCTUnwrap(pipeline.device)
        let queue = try XCTUnwrap(device.makeCommandQueue())
        for (angle, expected) in expectations {
            let source = pipeline.orientedPreviewSource(input, angle: angle)
            let width = angle == 90 || angle == 270 ? 2 : 4
            let height = angle == 90 || angle == 270 ? 4 : 2
            XCTAssertEqual(source.extent, CGRect(x: 0, y: 0, width: width, height: height))
            let image = try XCTUnwrap(pipeline.context.createCGImage(source, from: source.extent,
                format: .RGBA8, colorSpace: pipeline.colorSpace))
            let still = try XCTUnwrap(image.dataProvider?.data) as Data
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                width: width, height: height, mipmapped: false)
            descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
            descriptor.storageMode = .shared
            let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
            let command = try XCTUnwrap(queue.makeCommandBuffer())
            try pipeline.renderPreview(source, to: texture, commandBuffer: command)
            command.commit(); command.waitUntilCompleted()
            XCTAssertNil(command.error)
            var preview = [UInt8](repeating: 0, count: width * height * 4)
            preview.withUnsafeMutableBytes {
                texture.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                                 from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            }
            for (index, corner) in [(0, 0), (width - 1, 0), (0, height - 1), (width - 1, height - 1)].enumerated() {
                let (x, y) = corner
                let metalOffset = (y * width + x) * 4, cgOffset = y * image.bytesPerRow + x * 4
                XCTAssertEqual(Array(preview[metalOffset..<metalOffset + 4]), expected[index], "Metal \(angle)°")
                XCTAssertEqual(Array(still[cgOffset..<cgOffset + 4]), expected[index], "CG \(angle)°")
            }
        }
    }

    func testCaptureAspectFollowsDifferenceBetweenPreviewAndPhotoAngles() {
        XCTAssertEqual(ImagePipeline.captureAspect(previewAspect: 9 / 16, previewAngle: 90, captureAngle: 90), 9 / 16)
        XCTAssertEqual(ImagePipeline.captureAspect(previewAspect: 9 / 16, previewAngle: 90, captureAngle: 0), 16 / 9)
        XCTAssertEqual(ImagePipeline.captureAspect(previewAspect: 9 / 16, previewAngle: 90, captureAngle: 270), 9 / 16)
        XCTAssertEqual(ImagePipeline.captureAspect(previewAspect: 4 / 3, previewAngle: 0, captureAngle: 270), 3 / 4)
        XCTAssertEqual(ImagePipeline.normalizedRightAngle(-90), 270)
        XCTAssertEqual(ImagePipeline.normalizedRightAngle(450), 90)
        XCTAssertEqual(ImagePipeline.normalizedRightAngle(.nan), 0)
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
        let width = 8, height = 6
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
        XCTAssertThrowsError(try pipeline.jpegData(
            source: Data("not an image".utf8), recipe: .neutral,
            stack: EditStack(recipeId: "neutral", recipeStrength: 0, beauty: .zero, tweaks: [:])
        ))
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
