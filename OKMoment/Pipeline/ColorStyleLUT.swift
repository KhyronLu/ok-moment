import CoreImage
import CryptoKit
import Foundation
import Metal

/// Versioned display-sRGB handoffs. Names are part of saved recipes:
/// never overwrite these assets when a future color model is delivered.
final class ColorStyleLUTCache {
    struct Manifest: Decodable {
        struct Entry: Decodable {
            let file: String
            let dimension: Int
            let sha256: String
        }
        let schema: String
        let input: String
        let output: String
        let order: String
        let interpolation: String
        let styles: [Entry]
    }

    static var resourceBundle: Bundle {
        #if SWIFT_PACKAGE
        return .module
        #else
        return .main
        #endif
    }

    static func handles(_ name: String?) -> Bool {
        name.flatMap(manifestName(for:)) != nil
    }

    private static func manifestName(for name: String) -> String? {
        if name.hasPrefix("colorstyle_20261108_") { return "colorstyle_20261108" }
        if name.hasPrefix("colorstyle_20261110_recipes_trial1_") { return "colorstyle_20261110_recipes_trial1" }
        return nil
    }

    private let bundle: Bundle
    private let lock = NSLock()
    private var cached: [String: MTLBuffer] = [:]
    static let shared = ColorStyleLUTCache()

    init(bundle: Bundle = ColorStyleLUTCache.resourceBundle) { self.bundle = bundle }

    func load(name: String) throws -> MTLBuffer {
        lock.lock()
        defer { lock.unlock() }
        if let image = cached[name] { return image }
        guard let device = ColorStyleProcessor.device, ColorStyleProcessor.pipeline != nil,
              let manifestName = Self.manifestName(for: name),
              let manifestURL = bundle.url(forResource: manifestName, withExtension: "json") else {
            throw RecipeError.invalid("滤镜渲染器或资源缺失")
        }
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL))
        guard manifest.schema == "iphone-display-look-1",
              manifest.input == "display_sRGB_encoded_0_1", manifest.output == manifest.input,
              manifest.order == "red_fastest_rgba_float32_le", manifest.interpolation == "tetrahedral",
              let entry = manifest.styles.first(where: { $0.file == name }), entry.dimension == 65,
              let url = bundle.url(forResource: name, withExtension: nil) else {
            throw RecipeError.invalid("滤镜颜色合同无效：\(name)")
        }
        let data = try Data(contentsOf: url)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard data.count == 65 * 65 * 65 * 16, hash == entry.sha256 else {
            throw RecipeError.invalid("滤镜文件校验失败：\(name)")
        }
        // Raw Float32 buffers bypass Core Image's intermediate texture precision.
        guard let buffer = data.withUnsafeBytes({ bytes in
            device.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count, options: .storageModeShared)
        }) else { throw RecipeError.invalid("滤镜内存分配失败") }
        cached[name] = buffer
        return buffer
    }

    func apply(to source: CIImage, name: String) throws -> CIImage {
        let buffer = try load(name: name)
        return try ColorStyleProcessor.apply(withExtent: source.extent, inputs: [source],
                                             arguments: ["lut": buffer])
    }
}

/// CI owns per-render image textures and schedules this compute pass in its command
/// buffer. Only immutable LUT buffers / pipeline state are shared. No CPU waits,
/// per-frame allocations, mutable renderer textures or orientation transformations.
final class ColorStyleProcessor: CIImageProcessorKernel {
    static let device = MTLCreateSystemDefaultDevice()
    static let pipeline: MTLComputePipelineState? = {
        guard let device else { return nil }
        do {
            let options = MTLCompileOptions()
            options.fastMathEnabled = false
            let library = try device.makeLibrary(source: metalSource, options: options)
            guard let function = library.makeFunction(name: "colorStyle") else { return nil }
            return try device.makeComputePipelineState(function: function)
        } catch { NSLog("ColorStyle shader compile failed: %@", error.localizedDescription); return nil }
    }()

    // Request float inputs explicitly: CI's fused half-float path can shift values
    // near saturated LUT boundaries. This does not change old recipes' CIContext.
    override class func formatForInput(at input: Int32) -> CIFormat { .RGBAf }
    override class var outputFormat: CIFormat { .RGBAf }
    override class var synchronizeInputs: Bool { false }

    override class func process(with inputs: [CIImageProcessorInput]?, arguments: [String: Any]?,
                                output: CIImageProcessorOutput) throws {
        guard let input = inputs?.first, let source = input.metalTexture,
              let destination = output.metalTexture, let command = output.metalCommandBuffer,
              let lut = arguments?["lut"] as? MTLBuffer, let pipeline,
              let encoder = command.makeComputeCommandEncoder() else { throw PipelineError.renderFailed }
        // Core Image may tile/crop with nonzero origins. Texture rows run top-down.
        var region = SIMD4<Int32>(Int32(output.region.minX - input.region.minX),
                                  Int32(input.region.maxY - output.region.maxY),
                                  Int32(output.region.width), Int32(output.region.height))
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(source, index: 0)
        encoder.setTexture(destination, index: 1)
        encoder.setBuffer(lut, offset: 0, index: 0)
        encoder.setBytes(&region, length: MemoryLayout<SIMD4<Int32>>.size, index: 1)
        let width = pipeline.threadExecutionWidth
        let height = max(1, min(8, pipeline.maxTotalThreadsPerThreadgroup / width))
        encoder.dispatchThreads(MTLSize(width: Int(region.z), height: Int(region.w), depth: 1),
                                threadsPerThreadgroup: MTLSize(width: width, height: height, depth: 1))
        encoder.endEncoding()
    }

    private static let metalSource = """
        #include <metal_stdlib>
        using namespace metal;
        float3 node(device const float4 *lut, uint3 p) {
            return lut[(p.z * 65 + p.y) * 65 + p.x].rgb;
        }
        kernel void colorStyle(texture2d<float, access::read> input [[texture(0)]],
                               texture2d<float, access::write> output [[texture(1)]],
                               device const float4 *lut [[buffer(0)]],
                               constant int4 &region [[buffer(1)]],
                               uint2 gid [[thread_position_in_grid]]) {
            if (gid.x >= uint(region.z) || gid.y >= uint(region.w)) { return; }
            int2 coord = int2(gid) + region.xy;
            if (any(coord < int2(0)) || coord.x >= int(input.get_width()) || coord.y >= int(input.get_height())) {
                output.write(float4(0), gid); return;
            }
            float4 src = input.read(uint2(coord));
            if (src.a <= 0.0) { output.write(float4(0), gid); return; }
            float3 x = clamp(src.rgb / src.a, 0.0f, 1.0f);
            float3 p = x * 64.0f;
            uint3 i = min(uint3(floor(p)), uint3(63));
            float3 f = p - float3(i);
            uint a=0, b=1, c=2, temp;
            if (f[b] > f[a]) { temp=a; a=b; b=temp; }
            if (f[c] > f[b]) { temp=b; b=c; c=temp; }
            if (f[b] > f[a]) { temp=a; a=b; b=temp; }
            float3 y = node(lut,i)*(1.0f-f[a]);
            i[a]++; y += node(lut,i)*(f[a]-f[b]);
            i[b]++; y += node(lut,i)*(f[b]-f[c]);
            i[c]++; y += node(lut,i)*f[c];
            // Preserve precision until the existing encoded-sRGB strength blend.
            output.write(float4(clamp(y,0.0f,1.0f)*src.a,src.a), gid);
        }
        """
}
