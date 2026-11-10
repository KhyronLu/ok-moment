import CoreImage
import Foundation
import Metal

/// The supplied personal recipes operate on encoded sRGB RGBA8, including their
/// intermediate color rounding and final detail truncation. Quality chooses the
/// reference coefficients only; it never changes the caller's image resolution.
enum PersonalRecipeRenderer {
    enum Quality: String, Sendable { case preview, full }
    static let prefix = "colorstyle_20261110_recipes_trial1_"
    private static let suffixes = ["fuji_nc_recipe.rgba32f", "ricoh_neg_recipe.rgba32f", "ricoh_posi_recipe.rgba32f"]

    static func handles(_ name: String?) -> Bool {
        guard let name, name.hasPrefix(prefix) else { return false }
        return suffixes.contains(String(name.dropFirst(prefix.count)))
    }

    static func prewarm() throws { _ = try PersonalRecipeGPU.shared.get() }

    static func preflight(name: String, size: CGSize, quality: Quality) throws {
        guard handles(name) else { throw PersonalRecipeError.invalidName }
        let dimensions = try dimensions(size)
        let gpu = try PersonalRecipeGPU.shared.get()
        let lut = try ColorStyleLUTCache.shared.load(name: name)
        guard lut.device.registryID == gpu.device.registryID else { throw PersonalRecipeError.rendererUnavailable }
        _ = PersonalRecipeGraph(size: dimensions, name: name, quality: quality, strength: 1)
    }

    static func apply(to image: CIImage, name: String, strength: Float, quality: Quality) throws -> CIImage {
        guard handles(name) else { throw PersonalRecipeError.invalidName }
        guard strength.isFinite else { throw PersonalRecipeError.invalidStrength }
        guard image.extent.minX.isFinite, image.extent.minY.isFinite,
              !image.extent.isEmpty, !image.extent.isInfinite else { throw PersonalRecipeError.unsupportedSize }
        let amount = min(1, max(0, strength))
        // No quantization, texture allocation or color styling at zero strength.
        if amount == 0 { return image }
        let extent = image.extent.integral
        try preflight(name: name, size: extent.size, quality: quality)
        let bounds = CGRect(origin: .zero, size: extent.size)
        let normalized = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let lut = try ColorStyleLUTCache.shared.load(name: name)
        let result = try PersonalRecipeProcessor.apply(withExtent: bounds, inputs: [normalized], arguments: [
            "settings": PersonalRecipeSettings(name: name, strength: amount, quality: quality, lut: lut),
            "bounds": CIVector(cgRect: bounds)])
        return result.transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
            .cropped(to: image.extent)
    }

    private static func dimensions(_ size: CGSize) throws -> SIMD2<Int> {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              size.width <= 16_384, size.height <= 16_384 else { throw PersonalRecipeError.unsupportedSize }
        let width = Int(ceil(size.width)), height = Int(ceil(size.height))
        // Full spatial processing uses roughly 36 B/pixel of owned textures plus
        // CI's input/output and decode memory. Reject rather than silently resize.
        guard width * height <= 14_000_000 else { throw PersonalRecipeError.unsupportedSize }
        return SIMD2(width, height)
    }
}

private final class PersonalRecipeSettings: NSObject {
    let name: String
    let strength: Float
    let quality: PersonalRecipeRenderer.Quality
    let lut: MTLBuffer
    init(name: String, strength: Float, quality: PersonalRecipeRenderer.Quality, lut: MTLBuffer) {
        self.name = name; self.strength = strength; self.quality = quality; self.lut = lut
    }
}

private final class PersonalRecipeProcessor: CIImageProcessorKernel {
    override class func formatForInput(at input: Int32) -> CIFormat { .BGRA8 }
    override class var outputFormat: CIFormat { .BGRA8 }
    override class var synchronizeInputs: Bool { false }
    override class func roi(forInput input: Int32, arguments: [String: Any]?, outputRect: CGRect) -> CGRect {
        // Neighborhood effects and radial shading use the complete original bounds,
        // even when CI requests only an output crop/tile. No independent tile edges.
        (arguments?["bounds"] as? CIVector)?.cgRectValue ?? outputRect
    }
    override class func process(with inputs: [CIImageProcessorInput]?, arguments: [String: Any]?,
                                output: CIImageProcessorOutput) throws {
        guard let input = inputs?.first, let source = input.metalTexture,
              let destination = output.metalTexture, let command = output.metalCommandBuffer,
              let settings = arguments?["settings"] as? PersonalRecipeSettings,
              let bounds = (arguments?["bounds"] as? CIVector)?.cgRectValue else {
            throw PersonalRecipeError.rendererUnavailable
        }
        let gpu = try PersonalRecipeGPU.shared.get()
        guard command.commandQueue.device.registryID == gpu.device.registryID,
              settings.lut.device.registryID == gpu.device.registryID else { throw PersonalRecipeError.rendererUnavailable }
        let graph = PersonalRecipeGraph(size: SIMD2(Int(bounds.width), Int(bounds.height)),
            name: settings.name, quality: settings.quality, strength: settings.strength)
        try gpu.encode(graph, lut: settings.lut, source: source,
            sourceOffset: SIMD2(Int32(bounds.minX - input.region.minX), Int32(input.region.maxY - bounds.maxY)),
            destination: destination,
            outputOffset: SIMD2(Int32(output.region.minX - bounds.minX), Int32(bounds.maxY - output.region.maxY)),
            command: command)
    }
}

private enum PersonalRecipeUniforms {
    case none
    case shade(Float)
    case gaussian(radius: Int, axis: Int, weights: [Float])
    case band(coefficient: Float, accumulate: Bool)
    case detail(edge: SIMD4<Float>, flat: SIMD4<Float>)
    case mix(Float)
}

private struct PersonalRecipePass {
    let kernel: String
    let inputs: [Int]
    let size: SIMD2<Int>
    let format: MTLPixelFormat
    let uniforms: PersonalRecipeUniforms
}

/// Immutable resource IDs make last-use reuse explicit. This graph is per invocation;
/// no mutable textures or uniforms escape into a later frame or another renderer.
private struct PersonalRecipeGraph {
    var passes: [PersonalRecipePass] = []
    let size: SIMD2<Int>
    private(set) var result: Int = 0
    init(size: SIMD2<Int>, name: String, quality: PersonalRecipeRenderer.Quality, strength: Float) {
        self.size = size
        let original = add("personalCopy", [], size, .rgba8Unorm)
        var color = add("colorStyle", [original], size, .rgba8Unorm)
        let fuji = name.hasSuffix("fuji_nc_recipe.rgba32f")
        if name.hasSuffix("ricoh_posi_recipe.rgba32f") {
            color = add("recipeShade", [color], size, .rgba8Unorm, .shade(6502.0 / 4096.0))
        }
        if !fuji {
            let y = add("recipeLuma", [color], size, .r32Float)
            let coefficients: [Float] = [1, 1.056640625, 1.0712890625, 1.0712890625,
                                       1.0712890625, 1.0712890625, 1.056640625, 1.0498046875]
            var previous = y
            var accumulation: Int?
            for k in 1..<coefficients.count {
                let current = gaussian(y, sigma: Double(size.x) / 6112 * pow(2, Double(k)))
                accumulation = add("recipeBand", [previous, current, accumulation ?? y], size, .r32Float,
                    .band(coefficient: coefficients[k] - 1, accumulate: accumulation != nil))
                previous = current
            }
            color = add("recipeClarityOutput", [color, accumulation!], size, .rgba8Unorm)
        }
        let y = add("recipeLuma", [color], size, .r32Float)
        let levels = [0.5, 1.0, 2.0, 4.0].map { gaussian(y, sigma: $0) }
        let edge: SIMD4<Float>, flat: SIMD4<Float>
        switch (fuji, quality) {
        case (false, .preview): edge = SIMD4(1.334, 1.183, 1.015, 0.988); flat = SIMD4(1.475, 1.217, 0.996, 0.998)
        case (false, .full): edge = SIMD4(1.001, 1.178, 1.334, 1.177); flat = SIMD4(0.775, 0.904, 1.166, 1.082)
        case (true, .preview): edge = SIMD4(1.349, 1.181, 1.027, 1.003); flat = SIMD4(1.462, 1.218, 1.029, 1.006)
        case (true, .full): edge = SIMD4(1.305, 1.463, 1.384, 1.201); flat = SIMD4(0.69, 0.902, 1.208, 1.101)
        }
        let detailed = add("recipeDetail", [color, y] + levels, size, .rgba8Unorm, .detail(edge: edge, flat: flat))
        result = add("recipeMix", [original, detailed], size, .rgba8Unorm, .mix(strength))
    }

    @discardableResult private mutating func add(_ kernel: String, _ inputs: [Int], _ size: SIMD2<Int>,
                                                _ format: MTLPixelFormat, _ uniforms: PersonalRecipeUniforms = .none) -> Int {
        let id = passes.count
        passes.append(PersonalRecipePass(kernel: kernel, inputs: inputs, size: size, format: format, uniforms: uniforms))
        return id
    }
    private mutating func gaussian(_ source: Int, sigma: Double) -> Int {
        guard sigma >= 0.4 else { return source }
        let sourceSize = passes[source].size
        if sigma > 6 {
            let factor = sigma / 3
            let reducedSize = SIMD2(max(1, Int((Double(sourceSize.x) / factor).rounded(.toNearestOrEven))),
                                    max(1, Int((Double(sourceSize.y) / factor).rounded(.toNearestOrEven))))
            let reduced = add("recipeArea", [source], reducedSize, .r32Float)
            let blurred = gaussian(reduced, sigma: 3)
            return add("recipeResize", [blurred], sourceSize, .r32Float)
        }
        let count = Int((sigma * 8 + 1).rounded(.toNearestOrEven)) | 1
        let radius = count / 2
        let values = (-radius...radius).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        let sum = values.reduce(0, +)
        let weights = values.map { Float($0 / sum) }
        let horizontal = add("recipeBlur", [source], sourceSize, .r32Float,
                             .gaussian(radius: radius, axis: 0, weights: weights))
        return add("recipeBlur", [horizontal], sourceSize, .r32Float,
                   .gaussian(radius: radius, axis: 1, weights: weights))
    }
}

private final class PersonalRecipeGPU {
    static let shared: Result<PersonalRecipeGPU, Error> = Result { try PersonalRecipeGPU() }
    let device: MTLDevice
    private let pipelines: [String: MTLComputePipelineState]
    private init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw PersonalRecipeError.rendererUnavailable }
        self.device = device
        let options = MTLCompileOptions(); options.fastMathEnabled = false
        let library: MTLLibrary
        do { library = try device.makeLibrary(source: PersonalRecipeShaders.source, options: options) }
        catch { throw PersonalRecipeError.shaderCompilation(error.localizedDescription) }
        var built: [String: MTLComputePipelineState] = [:]
        for name in ["personalCopy", "colorStyle", "recipeShade", "recipeLuma", "recipeBlur", "recipeResize",
                     "recipeArea", "recipeBand", "recipeClarityOutput", "recipeDetail", "recipeMix"] {
            guard let function = library.makeFunction(name: name) else { throw PersonalRecipeError.rendererUnavailable }
            built[name] = try device.makeComputePipelineState(function: function)
        }
        pipelines = built
    }
    private struct TextureKey: Hashable { let width: Int, height: Int, format: UInt }

    func encode(_ graph: PersonalRecipeGraph, lut: MTLBuffer, source: MTLTexture, sourceOffset: SIMD2<Int32>,
                destination: MTLTexture, outputOffset: SIMD2<Int32>, command: MTLCommandBuffer) throws {
        var lastUse: [Int: Int] = [graph.result: graph.passes.count]
        for (index, pass) in graph.passes.enumerated() {
            for input in pass.inputs { lastUse[input] = max(lastUse[input] ?? 0, index) }
        }
        var live: [Int: MTLTexture] = [:]
        var reusable: [TextureKey: [MTLTexture]] = [:]
        var retained: [MTLTexture] = []
        var allocatedBytes = 0
        // CI may supply an unretained command buffer. Retain even on an encode
        // error after earlier passes, until that buffer finishes; never CPU-wait.
        defer {
            if !command.retainedReferences {
                let keepAlive = retained
                command.addCompletedHandler { _ in withExtendedLifetime((keepAlive, lut)) {} }
            }
        }
        for (index, pass) in graph.passes.enumerated() {
            let key = TextureKey(width: pass.size.x, height: pass.size.y, format: pass.format.rawValue)
            let target: MTLTexture
            if let texture = reusable[key]?.popLast() { target = texture }
            else {
                let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pass.format,
                    width: pass.size.x, height: pass.size.y, mipmapped: false)
                descriptor.usage = [.shaderRead, .shaderWrite]
                descriptor.storageMode = .private; descriptor.hazardTrackingMode = .tracked
                guard let texture = device.makeTexture(descriptor: descriptor) else { throw PersonalRecipeError.allocationFailed }
                target = texture
                allocatedBytes += texture.allocatedSize
                if !command.retainedReferences { retained.append(texture) }
            }
            let inputs = pass.inputs.compactMap { live[$0] }
            guard inputs.count == pass.inputs.count else { throw PersonalRecipeError.rendererUnavailable }
            try encodePass(pass, inputs: inputs.isEmpty ? [source] : inputs, target: target,
                           lut: lut, offset: index == 0 ? sourceOffset : .zero, command: command)
            live[index] = target
            for id in Set(pass.inputs) where lastUse[id] == index {
                if let texture = live.removeValue(forKey: id) {
                    let key = TextureKey(width: texture.width, height: texture.height, format: texture.pixelFormat.rawValue)
                    reusable[key, default: []].append(texture)
                }
            }
        }
        guard let result = live[graph.result] else { throw PersonalRecipeError.rendererUnavailable }
        let copy = PersonalRecipePass(kernel: "personalCopy", inputs: [],
            size: SIMD2(destination.width, destination.height), format: destination.pixelFormat, uniforms: .none)
        try encodePass(copy, inputs: [result], target: destination, lut: lut, offset: outputOffset, command: command)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--personal-recipe-diagnostics") {
            NSLog("PersonalRecipe %dx%d passes=%d temporaryBytes=%d output=%dx%d",
                  graph.size.x, graph.size.y, graph.passes.count, allocatedBytes, destination.width, destination.height)
        }
        #endif
    }

    private func encodePass(_ pass: PersonalRecipePass, inputs: [MTLTexture], target: MTLTexture,
                            lut: MTLBuffer, offset: SIMD2<Int32>, command: MTLCommandBuffer) throws {
        guard let pipeline = pipelines[pass.kernel], let encoder = command.makeComputeCommandEncoder() else {
            throw PersonalRecipeError.rendererUnavailable
        }
        encoder.setComputePipelineState(pipeline)
        for (index, input) in inputs.enumerated() { encoder.setTexture(input, index: index) }
        encoder.setTexture(target, index: inputs.count)
        if pass.kernel == "personalCopy" {
            var offset = offset; encoder.setBytes(&offset, length: MemoryLayout<SIMD2<Int32>>.stride, index: 0)
        } else if pass.kernel == "colorStyle" {
            struct ColorParameters { var size: UInt32 = 65; var amount: Float = 1 }
            var values = ColorParameters()
            encoder.setBuffer(lut, offset: 0, index: 0)
            encoder.setBytes(&values, length: MemoryLayout<ColorParameters>.stride, index: 1)
        }
        switch pass.uniforms {
        case .none: break
        case .shade(var amount), .mix(var amount): encoder.setBytes(&amount, length: MemoryLayout<Float>.size, index: 0)
        case .band(let coefficient, let accumulate):
            var value = SIMD2<Float>(coefficient, accumulate ? 1 : 0)
            encoder.setBytes(&value, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        case .gaussian(let radius, let axis, let weights):
            weights.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 0) }
            var configuration = SIMD2<Int32>(Int32(radius), Int32(axis))
            encoder.setBytes(&configuration, length: MemoryLayout<SIMD2<Int32>>.stride, index: 1)
        case .detail(let edge, let flat):
            struct Detail { var edge: SIMD4<Float>; var flat: SIMD4<Float> }
            var configuration = Detail(edge: edge, flat: flat)
            encoder.setBytes(&configuration, length: MemoryLayout<Detail>.stride, index: 0)
        }
        let width = pipeline.threadExecutionWidth
        let height = max(1, min(8, pipeline.maxTotalThreadsPerThreadgroup / width))
        encoder.dispatchThreads(MTLSize(width: target.width, height: target.height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: width, height: height, depth: 1))
        encoder.endEncoding()
    }
}

enum PersonalRecipeError: LocalizedError {
    case invalidName, invalidStrength, unsupportedSize, rendererUnavailable, allocationFailed, shaderCompilation(String)
    var errorDescription: String? {
        switch self {
        case .invalidName: return "无法识别这款个人配方。"
        case .invalidStrength: return "个人配方强度无效，请重新调整。"
        case .unsupportedSize: return "完整个人配方暂支持 1400 万像素以内的图像，不会自动缩图；本地原图与参数仍保留。"
        case .rendererUnavailable: return "个人配方 GPU 渲染器暂不可用，请重试。"
        case .allocationFailed: return "个人配方处理所需内存不足，本地原图仍保留，请稍后重试。"
        case .shaderCompilation(let detail): return "个人配方着色器无法加载：\(detail)"
        }
    }
}
