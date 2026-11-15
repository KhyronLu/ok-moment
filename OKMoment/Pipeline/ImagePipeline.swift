import CoreImage
import ImageIO
import Metal
#if canImport(UIKit)
import UIKit
#endif

/// One color pipeline for camera frames, editing previews, and full-resolution exports.
/// Legacy captures retain V0 beauty; new model beauty is explicitly versioned.
final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    let device: MTLDevice?
    let context: CIContext
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let lutCache = CubeLUTCache()
    private let colorStyles = ColorStyleLUTCache.shared
    private let noise: CIImage

    init() {
        let device = MTLCreateSystemDefaultDevice()
        self.device = device
        let options: [CIContextOption: Any] = [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            .outputColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            .cacheIntermediates: false
        ]
        context = device.map { CIContext(mtlDevice: $0, options: options) }
            ?? CIContext(options: options)
        // A repeatable grayscale tile, generated once, rather than time-varying random noise.
        var seed: UInt32 = 0x4f4b_2026
        var pixels = [UInt8](repeating: 0, count: 256 * 256 * 4)
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            seed = 1_664_525 &* seed &+ 1_013_904_223
            let value = UInt8(truncatingIfNeeded: seed >> 24)
            pixels[offset] = value
            pixels[offset + 1] = value
            pixels[offset + 2] = value
            pixels[offset + 3] = 255
        }
        noise = CIImage(bitmapData: Data(pixels), bytesPerRow: 256 * 4,
                        size: CGSize(width: 256, height: 256), format: .RGBA8,
                        colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    func beautySource(_ source: CIImage, recipe: CameraRecipe, stack: EditStack,
                      quality: PersonalRecipeRenderer.Quality) -> CIImage {
        var original = source
        if let aspect = stack.tweaks["cropAspect"], aspect.isFinite, aspect > 0 {
            original = centerCrop(original, aspect: CGFloat(aspect))
        }
        // Display-only budget for the multi-pass personal looks. Full export never
        // takes this path; it keeps the captured pixels and the package's full coefficients.
        if quality == .preview, PersonalRecipeRenderer.handles(recipe.lutName) {
            let scale = min(1, 1280 / max(original.extent.width, original.extent.height))
            if scale < 1 { original = original.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) }
        }
        return original
    }

    func process(_ source: CIImage, recipe: CameraRecipe, stack: EditStack,
                 quality: PersonalRecipeRenderer.Quality = .preview,
                 beautyAnalysis: ModelBeautyAnalysis? = nil) -> CIImage {
        var original = beautySource(source, recipe:recipe, stack:stack, quality:quality)
        let extent = original.extent
        let beautyVersion = stack.modelBeautyVersion
        if stack.usesContourBeauty, let beautyVersion, let beautyAnalysis {
            // Geometry and skin operate on image pixels before the full-frame
            // personal recipe. Cropped beauty passes downstream of that
            // processor can propagate a clamped face tile into the background.
            let geometry = BeautyParams(smooth: stack.beauty.smooth, slimFace: stack.beauty.slimFace,
                                        thinFace: stack.beauty.thinFace, headFrame: stack.beauty.headFrame)
            original = ModelBeautyRenderer.apply(original, beauty: geometry, analysis: beautyAnalysis, version: beautyVersion)
        }
        var result = original
        // “Original” bypasses recipe styling only. Personal beauty, crop and
        // deliberate manual adjustments remain independent below.
        if let name = recipe.lutName, PersonalRecipeRenderer.handles(name) {
            // New version owns quantization, spatial effects and the whole-look
            // intensity. Never stack the old default LUT or a second intensity blend.
            do {
                result = try PersonalRecipeRenderer.apply(to: original, name: name,
                    strength: stack.recipeStrength, quality: quality)
            } catch {
                result = PajiColor13Renderer.failedImage(extent: extent, error: error)
            }
        } else if !recipe.isOriginal {
            var styled = original
            if let name = recipe.lutName, ColorStyleLUTCache.handles(name) {
                // RecipeLibrary preflights all shipped styles before exposing the picker.
                // The immutable atlas is shared by preview, review and export.
                do { styled = try colorStyles.apply(to: original, name: name) }
                catch { NSLog("ColorStyle render failed: %@", error.localizedDescription) }
            } else if let name = recipe.lutName, let lut = lutCache.load(name: name) {
                styled = styled.applyingFilter("CIColorCubeWithColorSpace", parameters: [
                    "inputCubeDimension": lut.dimension,
                    "inputCubeData": lut.data,
                    "inputColorSpace": colorSpace
                ])
            }
            styled = styled.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: 1 + bounded(recipe.contrast, -0.8, 1)
            ])
            styled = warm(styled, amount: recipe.warmth)
            styled = fade(styled, amount: recipe.fade)
            if recipe.vignette > 0 {
                styled = styled.applyingFilter("CIVignette", parameters: [
                    kCIInputIntensityKey: bounded(recipe.vignette, 0, 1) * 1.5,
                    kCIInputRadiusKey: min(extent.width, extent.height) * 0.5
                ])
            }
            styled = grain(styled, amount: recipe.grain)
            // Strength affects only the recipe; personal beauty and tweaks stay independent.
            result = original.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: styled,
                kCIInputTimeKey: bounded(stack.recipeStrength, 0, 1)
            ]).cropped(to: extent)
        }
        result = warm(result, amount: stack.tweaks["warmth"] ?? 0)
        result = fade(result, amount: stack.tweaks["fade"] ?? 0)
        result = grain(result, amount: stack.tweaks["grain"] ?? 0)
        if let exposure = stack.tweaks["exposure"], exposure != 0 {
            result = result.applyingFilter("CIExposureAdjust", parameters: [
                kCIInputEVKey: bounded(exposure, -2, 2)
            ])
        }
        let modelBeauty = beautyVersion != nil
        let smooth = bounded(stack.beauty.smooth, 0, 1)
        if !modelBeauty && smooth > 0 {
            result = result.applyingFilter("CINoiseReduction", parameters: [
                "inputNoiseLevel": smooth * 0.035,
                kCIInputSharpnessKey: 0.2
            ])
        }
        let brighten = bounded(stack.beauty.brighten, 0, 1)
        if !modelBeauty && brighten > 0 {
            result = result.applyingFilter("CIColorControls", parameters: [
                kCIInputBrightnessKey: brighten * 0.12
            ])
        }
        if let beautyVersion, let beautyAnalysis {
            let effects = stack.usesContourBeauty ? BeautyParams(brighten: stack.beauty.brighten) : stack.beauty
            result = ModelBeautyRenderer.apply(result, beauty: effects, analysis: beautyAnalysis, version: beautyVersion)
        }
        if stack.tweaks.keys.contains(where: { $0.hasPrefix("paji13.") }) {
            do {
                let parameters = try PajiAdjustments(tweaks: stack.tweaks)
                result = try PajiColor13Renderer.apply(to: result.cropped(to: extent), parameters: parameters)
            } catch {
                result = PajiColor13Renderer.failedImage(extent: extent, error: error)
            }
        }
        return result.cropped(to: extent)
    }

    func jpegData(source: Data, recipe: CameraRecipe, stack: EditStack) throws -> Data {
        try validateSavedStyle(recipe)
        let image = try decoded(source, preserveProfile: recipe.isOriginal || ColorStyleLUTCache.handles(recipe.lutName))
        try validatePersonalRecipe(image, recipe: recipe, stack: stack, quality: .full)
        try validateColor13(image, stack: stack)
        let analysis = try analyzeBeauty(image,recipe:recipe,stack:stack,quality:.full)
        let output = process(image, recipe: recipe, stack: stack, quality: .full, beautyAnalysis:analysis)
        guard let data = context.jpegRepresentation(of: output, colorSpace: colorSpace,
            options: [CIImageRepresentationOption(rawValue:
                kCGImageDestinationLossyCompressionQuality as String): 0.94]) else {
            throw PipelineError.renderFailed
        }
        return data
    }

    func encodedData(source: Data, recipe: CameraRecipe, stack: EditStack,
                     format: PhotoExportFormat) throws -> Data {
        if format == .jpeg { return try jpegData(source: source, recipe: recipe, stack: stack) }
        try validateSavedStyle(recipe)
        let image = try decoded(source, preserveProfile: recipe.isOriginal || ColorStyleLUTCache.handles(recipe.lutName))
        try validatePersonalRecipe(image, recipe: recipe, stack: stack, quality: .full)
        try validateColor13(image, stack: stack)
        let analysis = try analyzeBeauty(image,recipe:recipe,stack:stack,quality:.full)
        let output = process(image, recipe: recipe, stack: stack, quality: .full, beautyAnalysis:analysis)
        guard let data = context.heifRepresentation(of: output, format: .RGBA8, colorSpace: colorSpace,
            options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.94]) else {
            throw PipelineError.heifUnavailable
        }
        return data
    }

    /// The capture connection supplies upright pixels. Only normalize, center
    /// and aspect-fill here; do not rotate or mirror the CI image.
    func imageFittedForPreview(_ image: CIImage, size: CGSize) -> CIImage {
        let extent = image.extent
        let fit = max(size.width / extent.width, size.height / extent.height)
        let centered = image.transformed(by: CGAffineTransform(
            translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: fit, y: fit))
            .transformed(by: CGAffineTransform(
                translationX: (size.width - extent.width * fit) / 2,
                y: (size.height - extent.height * fit) / 2))
        return centered.cropped(to: CGRect(origin: .zero, size: size))
    }

    /// Explicitly map the CI top row to texture row zero at the output boundary.
    /// Do not combine this with a Y transform on the CIImage. A CGImage output and
    /// a CAMetalDrawable must share upright content, not implicit render defaults.
    /// The selfie preview is mirrored at its video connection. Photos retain readable text.
    func renderPreview(_ image: CIImage, to texture: MTLTexture,
                       commandBuffer: MTLCommandBuffer) throws {
        let size = CGSize(width: texture.width, height: texture.height)
        let fitted = imageFittedForPreview(image, size: size)
        let destination = CIRenderDestination(mtlTexture: texture, commandBuffer: commandBuffer)
        destination.colorSpace = colorSpace
        destination.isFlipped = true
        destination.alphaMode = .premultiplied
        _ = try context.startTask(toRender: fitted, from: fitted.extent,
                                  to: destination, at: .zero)
    }

    #if canImport(UIKit)
    func preview(source: Data, recipe: CameraRecipe, stack: EditStack,
                 maxDimension: CGFloat = 1400) throws -> UIImage {
        try validateSavedStyle(recipe)
        let original = try decoded(source, preserveProfile: recipe.isOriginal || ColorStyleLUTCache.handles(recipe.lutName))
        var image = original
        let scale = min(1, max(1, maxDimension) / max(image.extent.width, image.extent.height))
        if scale < 1 { image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) }
        try validatePersonalRecipe(image, recipe: recipe, stack: stack, quality: .preview)
        try validateColor13(image, stack: stack)
        let analysis = try analyzeBeauty(stack.usesContourBeauty ? original : image,
                                         recipe:recipe,stack:stack,quality:.preview)
        let output = process(image, recipe: recipe, stack: stack, beautyAnalysis:analysis)
        guard let cgImage = context.createCGImage(output, from: output.extent,
                                                  format: .RGBA8, colorSpace: colorSpace) else {
            throw PipelineError.renderFailed
        }
        return UIImage(cgImage: cgImage)
    }
    #endif

    func analyzeBeauty(_ image: CIImage, recipe: CameraRecipe, stack: EditStack,
                               quality: PersonalRecipeRenderer.Quality) throws -> ModelBeautyAnalysis? {
        guard stack.modelBeautyVersion != nil,
              stack.beauty.needsFaceGeometry || stack.beauty.brighten > 0 else { return nil }
        guard ModelBeautyRenderer.supports(stack.beauty,version:stack.modelBeautyVersion ?? 1) else { throw PipelineError.renderFailed }
        let version = stack.modelBeautyVersion ?? 1
        let capturedTone = version >= 7 && stack.beauty.brighten > 0 ? stack.capturedTouliangTone : nil
        var beauty = stack.beauty
        if capturedTone != nil { beauty.brighten = 0 }
        let input = beautySource(image,recipe:recipe,stack:stack,quality:stack.usesContourBeauty ? .full : quality)
        let result = beauty == .zero ? ModelBeautyAnalysis(faces: [], texture: nil)
            : try ModelBeautyAnalyzer.shared.analyze(input, beauty: beauty, preview: false, version: version)
        return capturedTone.map { result.usingCapturedTone($0) } ?? result
    }

    private func validatePersonalRecipe(_ image: CIImage, recipe: CameraRecipe, stack: EditStack,
                                        quality: PersonalRecipeRenderer.Quality) throws {
        guard let name = recipe.lutName, PersonalRecipeRenderer.handles(name), stack.recipeStrength > 0 else { return }
        let input = stack.tweaks["cropAspect"].flatMap { $0.isFinite && $0 > 0 ? centerCrop(image, aspect: CGFloat($0)) : nil } ?? image
        try PersonalRecipeRenderer.preflight(name: name, size: input.extent.size, quality: quality)
    }

    private func validateColor13(_ image: CIImage, stack: EditStack) throws {
        guard stack.tweaks.keys.contains(where: { $0.hasPrefix("paji13.") }) else { return }
        let parameters = try PajiAdjustments(tweaks: stack.tweaks)
        var input = image
        if let aspect = stack.tweaks["cropAspect"], aspect.isFinite, aspect > 0 {
            input = centerCrop(input, aspect: CGFloat(aspect))
        }
        try PajiColor13Renderer.preflight(parameters: parameters, size: input.extent.size)
    }

    private func validateSavedStyle(_ recipe: CameraRecipe) throws {
        guard !recipe.isOriginal else { return }
        // A historical snapshot may reference an asset absent from the current
        // picker. Never export that record as an apparently valid unfiltered image.
        if let name = recipe.lutName, ColorStyleLUTCache.handles(name) {
            _ = try colorStyles.load(name: name)
        }
    }

    func decoded(_ data: Data, preserveProfile: Bool) throws -> CIImage {
        // Keep original recipes' decoding behavior for immutable saved snapshots.
        // Display LUTs and original_srgb_v1 convert embedded profiles, never relabel P3 as sRGB.
        var options: [CIImageOption: Any] = [.applyOrientationProperty: true]
        if !preserveProfile { options[.colorSpace] = colorSpace }
        guard let image = CIImage(data: data, options: options) else {
            throw PipelineError.invalidImage
        }
        return image
    }

    private func warm(_ image: CIImage, amount: Float) -> CIImage {
        let value = bounded(amount, -1, 1)
        guard value != 0 else { return image }
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 1 + CGFloat(value) * 0.12, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 1 + CGFloat(value) * 0.025, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 1 - CGFloat(value) * 0.12, w: 0)
        ])
    }

    private func fade(_ image: CIImage, amount: Float) -> CIImage {
        let value = CGFloat(bounded(amount, 0, 1))
        guard value > 0 else { return image }
        let slope = 1 - value * 0.28
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: slope, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: slope, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: slope, w: 0),
            "inputBiasVector": CIVector(x: value * 0.14, y: value * 0.14, z: value * 0.14, w: 0)
        ])
    }

    private func grain(_ image: CIImage, amount: Float) -> CIImage {
        let strength = CGFloat(bounded(amount, 0, 1))
        guard strength > 0 else { return image }
        let extent = image.extent
        let scale = max(extent.width, extent.height) / 1400
        let tile = noise.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .applyingFilter("CIAffineTile").cropped(to: extent)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: strength * 0.32)
            ])
        return tile.applyingFilter("CISoftLightBlendMode", parameters: [
            kCIInputBackgroundImageKey: image
        ]).cropped(to: extent)
    }

    private func centerCrop(_ image: CIImage, aspect: CGFloat) -> CIImage {
        let extent = image.extent
        var size = extent.size
        if size.width / size.height > aspect { size.width = size.height * aspect }
        else { size.height = size.width / aspect }
        return image.cropped(to: CGRect(x: extent.midX - size.width / 2,
                                        y: extent.midY - size.height / 2,
                                        width: size.width, height: size.height))
    }

    private func bounded(_ value: Float, _ lower: Float, _ upper: Float) -> Float {
        value.isFinite ? min(upper, max(lower, value)) : 0
    }
}

enum PipelineError: LocalizedError {
    case invalidImage, renderFailed, heifUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidImage: "无法读取这张原图。"
        case .renderFailed: "照片处理失败，请重试。"
        case .heifUnavailable: "当前设备无法导出 HEIF，可选择 JPEG。"
        }
    }
}
