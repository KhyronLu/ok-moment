import CoreImage
import ImageIO
import Foundation

/// Low-resolution, local measurements; this object never mutates a recipe or stack.
/// Each worker owns an instance, separate from the main preview/export context.
final class EnvironmentAnalysis {
    typealias Measurements = (rendered: EnvironmentStatistics, environment: EnvironmentStatistics)
    typealias Operation = (CIImage, CIImage, CameraRecipe, EditStack) throws -> Measurements
    static let maximumDimension = 192
    private let analysisDimension: Int
    private let pipeline = ImagePipeline()
    init(maximumDimension: Int = 192) {
        analysisDimension = max(32, min(Self.maximumDimension, maximumDimension))
    }
    private lazy var context: CIContext = {
        let options: [CIContextOption: Any] = [.cacheIntermediates: false, .priorityRequestLow: true,
            .workingColorSpace: pipeline.colorSpace, .outputColorSpace: pipeline.colorSpace]
        return pipeline.device.map { CIContext(mtlDevice: $0, options: options) } ?? CIContext(options: options)
    }()

    static func analyze(data: Data, recipe: CameraRecipe, stack: EditStack) throws -> Measurements {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData,
                [kCGImageSourceShouldCache: false] as CFDictionary),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumDimension,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { throw PipelineError.invalidImage }
        try Task.checkCancellation()
        // ImageIO applied EXIF exactly once; CI receives upright pixels and the embedded profile.
        let native = CIImage(cgImage: thumbnail)
        let legacy = CIImage(cgImage: thumbnail, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        var modelBeauty: ModelBeautyAnalysis?
        if stack.modelBeautyVersion != nil,
           stack.beauty.smooth > 0 || stack.beauty.slimFace > 0 || stack.beauty.brighten > 0 {
            let pipeline = ImagePipeline.shared
            if stack.usesContourBeauty {
                let preserveProfile = recipe.isOriginal || ColorStyleLUTCache.handles(recipe.lutName)
                let original = try pipeline.decoded(data, preserveProfile: preserveProfile)
                modelBeauty = try pipeline.analyzeBeauty(original, recipe: recipe, stack: stack, quality: .full)
            } else {
                let input = pipeline.beautySource(native,recipe:recipe,stack:stack,quality:.preview)
                modelBeauty = try ModelBeautyAnalyzer.shared.analyze(input,beauty:stack.beauty,preview:false)
            }
        }
        return try EnvironmentAnalysis().analyze(source: native, legacySource: legacy, recipe: recipe, stack: stack,beautyAnalysis:modelBeauty)
    }

    func analyze(source: CIImage, legacySource: CIImage? = nil,
                 recipe: CameraRecipe, stack: EditStack,
                 beautyAnalysis: ModelBeautyAnalysis? = nil) throws -> Measurements {
        try Task.checkCancellation()
        let raw = try scaled(source, aspect: stack.tweaks["cropAspect"])
        let environment = try statistics(raw)
        let input: CIImage
        if recipe.isOriginal || ColorStyleLUTCache.handles(recipe.lutName) { input = raw }
        else { input = try scaled(legacySource ?? source, aspect: stack.tweaks["cropAspect"]) }
        // Throw before rendering rather than mistaking a failed local-adjustment graph for a dark scene.
        let parameters = try PajiAdjustments(tweaks: stack.tweaks)
        try PajiColor13Renderer.preflight(parameters: parameters, size: input.extent.size)
        if let name = recipe.lutName, ColorStyleLUTCache.handles(name) {
            _ = try ColorStyleLUTCache.shared.load(name: name)
        }
        try Task.checkCancellation()
        if stack.modelBeautyVersion != nil,
           stack.beauty.smooth > 0 || stack.beauty.slimFace > 0 || stack.beauty.brighten > 0,
           beautyAnalysis == nil { throw PipelineError.renderFailed }
        let rendered = try statistics(pipeline.process(input, recipe: recipe, stack: stack,beautyAnalysis:beautyAnalysis))
        try Task.checkCancellation()
        return (rendered, environment)
    }

    private func scaled(_ image: CIImage, aspect: Float?) throws -> CIImage {
        let extent = image.extent
        guard extent.width.isFinite, extent.height.isFinite, extent.width > 0, extent.height > 0,
              extent.minX.isFinite, extent.minY.isFinite else { throw PipelineError.invalidImage }
        var source = image
        if let aspect, aspect.isFinite, aspect > 0 {
            let ratio = CGFloat(aspect)
            let size = extent.width / extent.height > ratio
                ? CGSize(width: extent.height * ratio, height: extent.height)
                : CGSize(width: extent.width, height: extent.width / ratio)
            source = source.cropped(to: CGRect(x: extent.midX - size.width / 2,
                y: extent.midY - size.height / 2, width: size.width, height: size.height))
        }
        let e = source.extent, dimension = CGFloat(analysisDimension)
        let scale = min(1, dimension / max(e.width, e.height))
        let bounds = CGRect(x: 0, y: 0, width: max(1, floor(e.width * scale)), height: max(1, floor(e.height * scale)))
        return source.transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale)).cropped(to: bounds)
    }

    private func statistics(_ image: CIImage) throws -> EnvironmentStatistics {
        // createCGImage reports failed CI graphs, unlike a void bitmap render.
        guard let cg = context.createCGImage(image, from: image.extent.integral,
                format: .RGBA8, colorSpace: pipeline.colorSpace),
              let data = cg.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else { throw PipelineError.invalidImage }
        guard let result = EnvironmentStatistics.measure(
            rgba: Array(UnsafeBufferPointer(start: bytes, count: CFDataGetLength(data))),
            width: cg.width, height: cg.height, rowBytes: cg.bytesPerRow) else { throw PipelineError.invalidImage }
        return result
    }
}
