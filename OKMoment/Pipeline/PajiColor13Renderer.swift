import CoreImage
import Foundation
import Metal

/// Immutable parameters enter a lazy CI graph. All work stays on the CI-owned
/// Metal command buffer: no CPU pixel readbacks, waits, or hidden resize on export.
enum PajiColor13Renderer {
    static func preflight(parameters: PajiAdjustments, size: CGSize) throws {
        guard !parameters.isNeutral else { return }
        let dimensions = try dimensions(size)
        _ = try PajiColor13GPU.shared.get()
        _ = try PajiColor13Graph(width: dimensions.x, height: dimensions.y, parameters: parameters)
    }

    static func apply(to image: CIImage, parameters: PajiAdjustments) throws -> CIImage {
        guard !parameters.isNeutral else { return image }
        try preflight(parameters: parameters, size: image.extent.size)
        let size = try dimensions(image.extent.size)
        let bounds = CGRect(x: 0, y: 0, width: size.x, height: size.y)
        let normalized = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX,
                                                                  y: -image.extent.minY))
        let result = try PajiColor13Processor.apply(withExtent: bounds, inputs: [normalized], arguments: [
            "parameters": PajiColor13Box(parameters), "bounds": CIVector(cgRect: bounds)])
        return result.transformed(by: CGAffineTransform(translationX: image.extent.minX,
                                                        y: image.extent.minY)).cropped(to: image.extent)
    }

    /// Keep nonthrowing CI graph construction from silently dropping a requested
    /// edit. Static preview/export preflight exposes the original error first.
    static func failedImage(extent: CGRect, error: Error) -> CIImage {
        (try? PajiColor13Failure.apply(withExtent: extent, inputs: nil,
                                      arguments: ["error": error as NSError])) ?? CIImage.empty()
    }

    private static func dimensions(_ size: CGSize) throws -> SIMD2<Int> {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              size.width <= 16384, size.height <= 16384 else { throw PajiColor13Error.unsupportedSize }
        return SIMD2(Int(ceil(size.width)), Int(ceil(size.height)))
    }
}

private final class PajiColor13Box: NSObject {
    let parameters: PajiAdjustments
    init(_ parameters: PajiAdjustments) { self.parameters = parameters }
}

private final class PajiColor13Processor: CIImageProcessorKernel {
    override class func formatForInput(at input: Int32) -> CIFormat { .BGRA8 }
    override class var outputFormat: CIFormat { .BGRA8 }
    override class var synchronizeInputs: Bool { false }
    override class func roi(forInput input: Int32, arguments: [String: Any]?, outputRect: CGRect) -> CGRect {
        // Statistics depend on the entire image. Never run independent per-tile
        // statistics or truncate the blur halo to Core Image's requested output tile.
        (arguments?["bounds"] as? CIVector)?.cgRectValue ?? outputRect
    }
    override class func process(with inputs: [CIImageProcessorInput]?, arguments: [String: Any]?,
                                output: CIImageProcessorOutput) throws {
        guard let input = inputs?.first, let source = input.metalTexture,
              let destination = output.metalTexture, let command = output.metalCommandBuffer,
              let parameters = arguments?["parameters"] as? PajiColor13Box,
              let bounds = (arguments?["bounds"] as? CIVector)?.cgRectValue else {
            throw PajiColor13Error.rendererUnavailable("缺少 Metal 纹理")
        }
        let gpu = try PajiColor13GPU.shared.get()
        guard gpu.device.registryID == command.commandQueue.device.registryID else {
            throw PajiColor13Error.rendererUnavailable("GPU 设备不一致")
        }
        let graph = try PajiColor13Graph(width: Int(bounds.width), height: Int(bounds.height), parameters: parameters.parameters)
        try gpu.encode(graph, source: source, sourceOffset: SIMD2(Int(bounds.minX - input.region.minX),
            Int(input.region.maxY - bounds.maxY)), destination: destination,
            outputOffset: SIMD2(Int(output.region.minX - bounds.minX), Int(bounds.maxY - output.region.maxY)),
            command: command)
    }
}

private struct PajiColor13Pass {
    let shader: String
    let inputs: [Int]
    let size: SIMD2<Int>
    let format: MTLPixelFormat
    let values: [String: [Float]]
}

/// Each resource ID is immutable. A texture is eligible for reuse only after its
/// last encoder has been recorded; tracked Metal hazards order reuse on the GPU.
private struct PajiColor13Graph {
    var passes: [PajiColor13Pass] = []
    var result = 0
    let size: SIMD2<Int>
    private var sizes: [SIMD2<Int>] = []

    init(width: Int, height: Int, parameters p: PajiAdjustments) throws {
        size = SIMD2(width, height)
        let c = try p.coefficients(width: width, height: height)
        let sharp = p[.sharpness] > 0, clarity = p[.clarity] > 0
        let pad = sharp ? c.sharpPadding : 0
        let padded = SIMD2(width + 2 * pad, height + 2 * pad)
        // Resource 0 is the canonical RGBA8 copy of CI's potentially larger input.
        _ = add("copy", [], size, .rgba8Unorm, [:])
        let converted = add("convert.frag", [0], padded, .rgba16Float,
                            ["inputSize": f(size), "origin": [Float(-pad), Float(-pad)]])
        var linear = converted
        if !p.colorsAreNeutral || (!sharp && !clarity) {
            var values: [String: [Float]] = [:]
            for field in PajiAdjustment.allCases where !field.isSpatial { values[field.rawValue] = [p.colorUniform(field)] }
            values.merge(["exposureFactors": c.exposureFactors, "highlightFactors": c.highlightFactors,
                "shadowSoftening": [c.shadowSoftening], "imageSize": f(size),
                "colorPadding": [Float(pad)], "colorTileSize": f(padded),
                "outputEncoded": [sharp || clarity ? 0 : 1]], uniquingKeysWith: { _, new in new })
            var inputs = [converted]
            if p.needsLocalLight {
                let inner = pad == 0 ? converted : add("copy", [converted], size, .rgba16Float,
                                                      ["copyOffset": [Float(pad), Float(pad)]])
                inputs.append(try localMap(inner))
            }
            linear = add("global.frag", inputs, padded, sharp || clarity ? .rgba16Float : .rgba8Unorm, values)
        }
        if !sharp && !clarity { result = linear; return }
        var spatialInputs = [linear]
        if sharp {
            var level = add("spatial/sharpen-mode0.frag", [linear], padded, .rgba16Float, ["colorSize": f(padded)])
            for (index, radius) in c.sharpRadii.enumerated() {
                let i = index + 1
                for axis in 0..<2 {
                    var direction: [Float] = [0, 0]; direction[axis] = 1
                    level = add("spatial/sharpen-mode1.frag", [level], padded, .rgba16Float,
                        ["sharpRadius": [Float(radius)], "direction": direction,
                         "readChannel": [Float(i - (axis == 0 ? 1 : 0))], "writeChannel": [Float(i)]])
                }
            }
            spatialInputs.append(add("spatial/sharpen-mode3.frag", [level, linear], padded, .rgba16Float,
                ["sharpRadius": [Float(c.sharpRadii[0])], "tileSize": f(padded), "colorSize": f(padded),
                 "sharpAmounts": [c.sharpAmount, c.sharpAmount, c.sharpAmount]]))
        }
        var su: [String: [Float]] = ["imageSize": f(size), "sourceSize": f(padded),
            "sourceOrigin": [Float(-pad), Float(-pad)], "sharpPadding": [Float(pad)], "useSharpen": [sharp ? 1 : 0]]
        if clarity {
            let pivot = try clarityPivot(spatialInputs, values: su)
            while spatialInputs.count < 3 { spatialInputs.append(linear) }
            spatialInputs.append(pivot)
            su["definition"] = [c.definition]; su["outputEncoded"] = [1]
            result = add("spatial/spatial-mode3-point.frag", spatialInputs, size, .rgba8Unorm, su)
        } else {
            su["outputEncoded"] = [1]
            result = add("spatial/spatial-mode2.frag", spatialInputs, size, .rgba8Unorm, su)
        }
    }

    private func f(_ size: SIMD2<Int>) -> [Float] { PajiColor13Schedule.floats(size) }
    @discardableResult private mutating func add(_ shader: String, _ inputs: [Int], _ size: SIMD2<Int>,
                                                _ format: MTLPixelFormat, _ values: [String: [Float]]) -> Int {
        let index = passes.count
        passes.append(PajiColor13Pass(shader: shader, inputs: inputs, size: size, format: format, values: values))
        sizes.append(size)
        return index
    }

    private mutating func localMap(_ source: Int) throws -> Int {
        let plan = try PajiColor13Schedule.local(width: size.x, height: size.y)
        let prep = add("local/stats-captured-statistics_prepare.frag", [source], size, .rgba8Unorm, ["inputSize": f(size)])
        let stats = add("local/stats-captured-statistics_prepared.frag", [prep], SIMD2(31, 31), .rgba8Unorm,
                        ["inputSize": f(size), "sampleLimit": [Float(plan.sampleLimit)]])
        let guide = add("local/local-guide-spatial0.frag", [source, source, source, stats], size, .rgba16Float,
                        ["imageSize": f(size), "sourceSize": f(size)])
        var current = add("copy", [guide], SIMD2(size.x + 2 * plan.pad, size.y + 2 * plan.pad), .r16Float,
                          ["copyOffset": [Float(-plan.pad), Float(-plan.pad)]])
        for pass in plan.passes {
            current = add("local/gaussian-captured-mode\(pass.mode).frag", [current], pass.size, .r16Float, pass.values)
        }
        return add("local/captured-joint-false.frag", [guide, current], size, .rgba16Float,
            ["blurOrigin": [Float(-plan.radius), Float(-plan.radius)],
             "blurSize": f(SIMD2(size.x + 2 * plan.radius, size.y + 2 * plan.radius)), "gridSize": [31, 31]])
    }

    private mutating func clarityPivot(_ inputs: [Int], values: [String: [Float]]) throws -> Int {
        let guide = add("spatial/spatial-mode0-point.frag", inputs, size, .r16Float, values)
        var extra = add("spatial/spatial-mode1.frag", inputs, SIMD2(120, 120), .r16Float, values)
        let weights = try PajiColor13Schedule.densityWeights((25 - 9.9225) / 16 - 0.35809862195673)
        let fixed: [(Int, SIMD2<Int>, [String: [Float]])] = [
            (4, SIMD2(66, 264), ["direction": [1, 0], "factors": [4, 1], "inputOrigin": [0, 0], "inputSize": [120, 120], "outputOrigin": [-18, -72]]),
            (4, SIMD2(66, 66), ["direction": [0, 1], "factors": [1, 4], "inputOrigin": [-18, -72], "inputSize": [66, 264], "outputOrigin": [-18, -18]]),
            (1, SIMD2(66, 66), ["direction": [1, 0], "inputOrigin": [-18, -18], "inputSize": [66, 66], "outputOrigin": [-18, -18], "weights": weights]),
            (1, SIMD2(66, 66), ["direction": [0, 1], "inputOrigin": [-18, -18], "inputSize": [66, 66], "outputOrigin": [-18, -18], "weights": weights]),
            (3, SIMD2(120, 120), ["factors": [4, 4], "inputOrigin": [-18, -18], "inputSize": [66, 66], "outputOrigin": [0, 0]])
        ]
        for (mode, size, values) in fixed { extra = addGaussian(mode, extra, size, values) }
        let plan = try PajiColor13Schedule.clarity(width: size.x, height: size.y)
        var current = guide, origin = SIMD2<Int>(0, 0), shape = size
        if plan.downs.isEmpty {
            origin = SIMD2(-plan.pad, -plan.pad); shape = SIMD2(size.x + 2 * plan.pad, size.y + 2 * plan.pad)
            current = add("copy", [guide], shape, .r16Float, ["copyOffset": f(origin)])
        }
        for (i, down) in plan.downs.enumerated() {
            var low = i == 0 ? SIMD2(-plan.pad, -plan.pad) : origin
            var high = i == 0 ? SIMD2(shape.x + plan.pad, shape.y + plan.pad) : origin &+ shape
            low[down.axis] = Int(floor(Double(low[down.axis]) / Double(down.factor)))
            high[down.axis] = Int(ceil(Double(high[down.axis]) / Double(down.factor)))
            let target = high &- low
            var direction: [Float] = [0, 0], factors: [Float] = [1, 1]
            direction[down.axis] = 1; factors[down.axis] = Float(down.factor)
            current = addGaussian(down.factor == 4 ? 4 : 2, current, target,
                ["direction": direction, "factors": factors, "inputOrigin": f(origin), "inputSize": f(shape), "outputOrigin": f(low)])
            origin = low; shape = target
        }
        let finalShape = SIMD2(size.x + 2 * plan.radius, size.y + 2 * plan.radius)
        for axis in 0..<2 {
            var direction: [Float] = [0, 0]; direction[axis] = 1
            let direct = plan.downs.isEmpty && axis == 1
            let targetOrigin = direct ? SIMD2(-plan.radius, -plan.radius) : origin
            let target = direct ? finalShape : shape
            current = addGaussian(1, current, target, ["direction": direction, "inputOrigin": f(origin),
                "inputSize": f(shape), "outputOrigin": f(targetOrigin), "weights": plan.weights[axis]])
            origin = targetOrigin; shape = target
        }
        if !plan.downs.isEmpty {
            current = addGaussian(3, current, finalShape, ["factors": f(plan.factors), "inputOrigin": f(origin),
                "inputSize": f(shape), "outputOrigin": [Float(-plan.radius), Float(-plan.radius)]])
        }
        return add("spatial/joint-definition.frag", [guide, current, extra], size, .r16Float,
                   ["blurOrigin": [Float(-plan.radius), Float(-plan.radius)], "blurSize": f(finalShape), "gridSize": [120, 120]])
    }

    private mutating func addGaussian(_ mode: Int, _ input: Int, _ size: SIMD2<Int>, _ values: [String: [Float]]) -> Int {
        add(mode == 1 ? "spatial/gaussian-mode1-point.frag" : "local/gaussian-captured-mode\(mode).frag",
            [input], size, .r16Float, values)
    }
}

private final class PajiColor13GPU {
    static let shared: Result<PajiColor13GPU, Error> = Result { try PajiColor13GPU() }
    let device: MTLDevice
    private let pipelines: [String: MTLComputePipelineState]
    private init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw PajiColor13Error.rendererUnavailable("没有 GPU") }
        self.device = device
        let options = MTLCompileOptions(); options.fastMathEnabled = false
        let library = try device.makeLibrary(source: PajiColor13Shaders.source, options: options)
        var pipelines: [String: MTLComputePipelineState] = [:]
        for name in library.functionNames where name.hasPrefix("paji_") {
            guard let function = library.makeFunction(name: name) else { continue }
            pipelines[name] = try device.makeComputePipelineState(function: function)
        }
        self.pipelines = pipelines
    }

    private struct TextureKey: Hashable {
        let width: Int, height: Int
        let format: UInt
    }

    func encode(_ graph: PajiColor13Graph, source: MTLTexture, sourceOffset: SIMD2<Int>,
                destination: MTLTexture, outputOffset: SIMD2<Int>, command: MTLCommandBuffer) throws {
        var lastUse: [Int: Int] = [graph.result: graph.passes.count]
        for (i, pass) in graph.passes.enumerated() {
            for input in pass.inputs { lastUse[input] = max(lastUse[input] ?? 0, i) }
        }
        var textures: [Int: MTLTexture] = [:]
        var pool: [TextureKey: [MTLTexture]] = [:]
        var ownedTextures: [MTLTexture] = []
        // CI owns the command buffer and may select unretained references. Keep
        // only our allocations alive until completion in that case, including an
        // encode failure after earlier passes have already referenced them.
        defer {
            if !command.retainedReferences {
                let retainedTextures = ownedTextures
                command.addCompletedHandler { _ in
                    withExtendedLifetime(retainedTextures) {}
                }
            }
        }
        for (index, pass) in graph.passes.enumerated() {
            guard pass.size.x > 0, pass.size.y > 0, pass.size.x <= 16384, pass.size.y <= 16384 else {
                throw PajiColor13Error.unsupportedSize
            }
            let key = TextureKey(width: pass.size.x, height: pass.size.y, format: pass.format.rawValue)
            let target: MTLTexture
            if let reused = pool[key]?.popLast() { target = reused }
            else {
                let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pass.format,
                    width: pass.size.x, height: pass.size.y, mipmapped: false)
                descriptor.storageMode = .private; descriptor.hazardTrackingMode = .tracked
                descriptor.usage = [.shaderRead, .shaderWrite]
                guard let texture = device.makeTexture(descriptor: descriptor) else { throw PajiColor13Error.allocationFailed }
                target = texture
                if !command.retainedReferences { ownedTextures.append(texture) }
            }
            var values = pass.values
            let inputs = pass.inputs.compactMap { textures[$0] }
            guard inputs.count == pass.inputs.count else {
                throw PajiColor13Error.rendererUnavailable("中间纹理生命周期无效")
            }
            if index == 0 { values["copyOffset"] = PajiColor13Schedule.floats(sourceOffset) }
            try encodePass(pass.shader, sources: inputs.isEmpty ? [source] : inputs, target: target, values: values, command: command)
            textures[index] = target
            for id in Set(pass.inputs) where lastUse[id] == index {
                if let texture = textures.removeValue(forKey: id) {
                    let key = TextureKey(width: texture.width, height: texture.height, format: texture.pixelFormat.rawValue)
                    pool[key, default: []].append(texture)
                }
            }
        }
        guard let result = textures[graph.result] else { throw PajiColor13Error.rendererUnavailable("渲染图无输出") }
        try encodePass("copy", sources: [result], target: destination,
                       values: ["copyOffset": PajiColor13Schedule.floats(outputOffset), "zeroOutside": [1]], command: command)
    }

    private func encodePass(_ shader: String, sources: [MTLTexture], target: MTLTexture,
                            values: [String: [Float]], command: MTLCommandBuffer) throws {
        let name = "paji_" + shader.map { $0.isLetter || $0.isNumber ? $0 : "_" }
        guard let pipeline = pipelines[name], let encoder = command.makeComputeCommandEncoder() else {
            throw PajiColor13Error.rendererUnavailable("缺少 \(name)")
        }
        var uniforms = [SIMD4<Float>](repeating: .zero, count: PajiColor13Shaders.uniformSlots)
        var values = values
        if shader != "copy" { values["outputSize"] = [Float(target.width), Float(target.height)] }
        for (name, value) in values {
            if name == "copyOffset", shader == "copy" {
                uniforms[0] = SIMD4(value[0], value[1], 0, 0); continue
            }
            guard let index = PajiColor13Shaders.uniformIndices[name] else { continue }
            if name == "weights" { for (i, v) in value.enumerated() { uniforms[index + i].x = v } }
            else { for (i, v) in value.prefix(4).enumerated() { uniforms[index][i] = v } }
        }
        if shader == "copy" { uniforms[0].z = values["zeroOutside"]?.first ?? 0 }
        encoder.setComputePipelineState(pipeline)
        for i in 0..<4 { encoder.setTexture(sources[min(i, sources.count - 1)], index: i) }
        encoder.setTexture(target, index: 4)
        uniforms.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 0) }
        let width = pipeline.threadExecutionWidth
        encoder.dispatchThreads(MTLSize(width: target.width, height: target.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: width, height: max(1, min(4, pipeline.maxTotalThreadsPerThreadgroup / width)), depth: 1))
        encoder.endEncoding()
    }
}

private final class PajiColor13Failure: CIImageProcessorKernel {
    override class var outputFormat: CIFormat { .BGRA8 }
    override class func process(with inputs: [CIImageProcessorInput]?, arguments: [String: Any]?,
                                output: CIImageProcessorOutput) throws {
        throw (arguments?["error"] as? NSError) ?? PajiColor13Error.rendererUnavailable("调色图无效") as NSError
    }
}
