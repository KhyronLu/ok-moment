import CoreImage
import Foundation
import Metal

/// Metal translation of the recovered head-frame offset passes. The geometry
/// and atlas retain their own provenance; neck protection is an App adaptation.
enum PajiHeadFrameRenderer {
    enum Failure: Error { case unavailable, invalidGeometry, invalidResource }
    struct NeckProtection {
        enum Transition {
            case legacy
            /// Bounds the fade's added gradient for a locally constant lookup;
            /// it does not constrain the native lookup's own spatial gradient.
            case adaptive(maximumGradient: Float)
            /// Monotone C2 radial limit with a separate image-border limit.
            case bounded(maximumGradient: Float)
        }
        let chin: CGPoint // normalized, top-left origin
        let eyeAxis: CGVector // direction in image pixels
        var fadePixels: Float
        let anchorOffsetPixels: Float
        let transition: Transition
        init(chin: CGPoint, eyeAxis: CGVector, fadePixels: Float = 8,
             anchorOffsetPixels: Float = 0, transition: Transition = .legacy) {
            self.chin = chin; self.eyeAxis = eyeAxis; self.fadePixels = fadePixels
            self.anchorOffsetPixels = anchorOffsetPixels; self.transition = transition
        }
    }

    static func supports() -> Bool { (try? HeadFrameGPU.shared.get()) != nil }
    static func prewarm() throws { _ = try HeadFrameGPU.shared.get() }

    static func apply(_ image: CIImage, mesh: PajiHeadFrameGeometry.Mesh, strength: Float,
                      neck: NeckProtection? = nil) throws -> CIImage {
        guard strength.isFinite, (0...1).contains(strength) else { throw Failure.invalidGeometry }
        guard strength >= 0.01 else { return image }
        let bounds = image.extent.integral
        guard bounds.width > 0, bounds.height > 0, bounds.width <= 16_384, bounds.height <= 16_384,
              bounds.width*bounds.height <= 14_000_000 else { throw Failure.invalidGeometry }
        let gpu = try HeadFrameGPU.shared.get()
        // Geometry is relative to the actual image, while CI backs its processor
        // with an integral canvas. Keep their subpixel origins distinct.
        let shift = SIMD2(Float(image.extent.minX-bounds.minX), Float(bounds.maxY-image.extent.maxY))
        let settings = try HeadFrameSettings(mesh: mesh, size: bounds.size, imageSize: image.extent.size,
                                            pixelShift: shift, strength: strength,
                                            neck: neck, indices: gpu.indices)
        let normalized = image.transformed(by: .init(translationX: -bounds.minX, y: -bounds.minY))
        let extent = CGRect(origin: .zero, size: bounds.size)
        return try HeadFrameProcessor.apply(withExtent: extent, inputs: [normalized], arguments: [
            "settings": settings, "bounds": CIVector(cgRect: extent)])
            .transformed(by: .init(translationX: bounds.minX, y: bounds.minY)).cropped(to: image.extent)
    }
}

private struct HeadAtlasVertex {
    var position: SIMD2<Float>
    var uv: SIMD2<Float>
    var scale: SIMD2<Float>
}
private struct HeadFlatVertex { var position: SIMD2<Float>; var uv: SIMD2<Float> }
private struct HeadWeightVertex { var position: SIMD2<Float>; var weight: Float }
private struct HeadUniforms {
    var imageSize: SIMD2<Float>
    var rotation: SIMD2<Float>
    var sourceOffset: SIMD2<Int32> = .zero
    var outputOffset: SIMD2<Int32> = .zero
    var neck: SIMD4<Float> = .zero
    var settings: SIMD4<Float> // strength, neck fade, minimum weight; w: 0=legacy,+gradient=adaptive,-gradient=bounded
}

private final class HeadFrameSettings: NSObject {
    let atlas: [HeadAtlasVertex]
    let background: [HeadFlatVertex]
    let weights: [HeadWeightVertex]
    var uniforms: HeadUniforms

    init(mesh: PajiHeadFrameGeometry.Mesh, size: CGSize, imageSize: CGSize,
         pixelShift: SIMD2<Float>, strength: Float,
         neck: PajiHeadFrameRenderer.NeckProtection?, indices: [Int]) throws {
        let lengths = [0,1308,244,244,48,48,1152,1152,1584,792]
        guard mesh.vectors.count == lengths.count,
              zip(mesh.vectors, lengths).allSatisfy({ $0.count == $1 && $0.allSatisfy(\.isFinite) }),
              mesh.rotation.x.isFinite, mesh.rotation.y.isFinite,
              indices.count == 654, indices.allSatisfy({ (0..<122).contains($0) }) else {
            throw PajiHeadFrameRenderer.Failure.invalidGeometry
        }
        func pair(_ vector: Int, _ i: Int) -> SIMD2<Float> {
            SIMD2(mesh.vectors[vector][2*i], mesh.vectors[vector][2*i+1])
        }
        let dimensions = SIMD2(Float(size.width), Float(size.height))
        let logicalSize = SIMD2(Float(imageSize.width), Float(imageSize.height))
        let aligned = logicalSize == dimensions && pixelShift == .zero
        func canvasUV(_ uv: SIMD2<Float>) -> SIMD2<Float> { aligned ? uv : (uv*logicalSize+pixelShift)/dimensions }
        func canvasClip(_ clip: SIMD2<Float>) -> SIMD2<Float> { aligned ? clip : canvasUV((clip+1)*0.5)*2-1 }
        atlas = indices.enumerated().map { slot, index in
            HeadAtlasVertex(position: (pair(2,index)+pixelShift)/dimensions, uv: pair(1,slot), scale: pair(3,index))
        }
        background = (0..<576).map { HeadFlatVertex(position: canvasClip(pair(6,$0)), uv: canvasUV(pair(7,$0))) }
        weights = (0..<792).map { HeadWeightVertex(position: canvasClip(pair(8,$0)), weight: mesh.vectors[9][$0]) }
        var params = HeadUniforms(imageSize: dimensions, rotation: mesh.rotation,
                                  settings: SIMD4(strength,0,0.07,0))
        if let neck {
            let span = hypot(neck.eyeAxis.dx, neck.eyeAxis.dy)
            guard span.isFinite, span > 0, neck.chin.x.isFinite, neck.chin.y.isFinite,
                  neck.fadePixels.isFinite, neck.fadePixels > 0,
                  neck.anchorOffsetPixels.isFinite, neck.anchorOffsetPixels >= 0 else { throw PajiHeadFrameRenderer.Failure.invalidGeometry }
            let chin = SIMD2(Float(neck.chin.x)*logicalSize.x, Float(neck.chin.y)*logicalSize.y)+pixelShift
            // The eye line defines a plane, independent of which endpoint was
            // reported first. Match the thin-face guard's downward-facing side.
            let sign: Float = neck.eyeAxis.dx < 0 ? -1 : 1
            params.neck = SIMD4(chin.x, chin.y, Float(-neck.eyeAxis.dy/span)*sign,
                                Float(neck.eyeAxis.dx/span)*sign)
            params.neck.x += params.neck.z*neck.anchorOffsetPixels
            params.neck.y += params.neck.w*neck.anchorOffsetPixels
            params.settings.y = neck.fadePixels
            switch neck.transition {
            case .adaptive(let gradient):
                guard gradient.isFinite, gradient > 0, gradient <= 1 else { throw PajiHeadFrameRenderer.Failure.invalidGeometry }
                params.settings.w = gradient
            case .bounded(let gradient):
                guard gradient.isFinite, gradient > 0, gradient <= 1 else { throw PajiHeadFrameRenderer.Failure.invalidGeometry }
                params.settings.w = -gradient
            case .legacy: break
            }
        }
        uniforms = params
    }
}

private final class HeadFrameProcessor: CIImageProcessorKernel {
    override class func formatForInput(at input: Int32) -> CIFormat { .BGRA8 }
    override class var outputFormat: CIFormat { .BGRA8 }
    override class var synchronizeInputs: Bool { false }
    override class func roi(forInput input: Int32, arguments: [String: Any]?, outputRect: CGRect) -> CGRect {
        (arguments?["bounds"] as? CIVector)?.cgRectValue ?? outputRect
    }
    override class func process(with inputs: [CIImageProcessorInput]?, arguments: [String: Any]?,
                                output: CIImageProcessorOutput) throws {
        guard let input = inputs?.first, let source = input.metalTexture,
              let target = output.metalTexture, let command = output.metalCommandBuffer,
              let bounds = (arguments?["bounds"] as? CIVector)?.cgRectValue,
              let settings = arguments?["settings"] as? HeadFrameSettings else { throw PajiHeadFrameRenderer.Failure.unavailable }
        var uniforms = settings.uniforms
        uniforms.sourceOffset = SIMD2(Int32(bounds.minX-input.region.minX), Int32(input.region.maxY-bounds.maxY))
        uniforms.outputOffset = SIMD2(Int32(output.region.minX-bounds.minX), Int32(bounds.maxY-output.region.maxY))
        try HeadFrameGPU.shared.get().encode(source: source, destination: target, command: command,
                                            settings: settings, uniforms: uniforms)
    }
}

private final class HeadFrameGPU {
    static let shared: Result<HeadFrameGPU, Error> = Result { try HeadFrameGPU() }
    private let device: MTLDevice
    private let atlas: MTLTexture
    let indices: [Int]
    private let generate: MTLRenderPipelineState
    private let background: MTLRenderPipelineState
    private let weights: MTLRenderPipelineState
    private let merge: MTLComputePipelineState
    private let smooth: MTLComputePipelineState
    private let packedMerge: MTLComputePipelineState
    private let apply: MTLComputePipelineState

    private init() throws {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let device = MTLCreateSystemDefaultDevice(),
              let atlasURL = bundle.url(forResource: "paji_head_frame_atlas", withExtension: "rgba8"),
              let indexURL = bundle.url(forResource: "paji_head_frame_indices", withExtension: "json") else {
            throw PajiHeadFrameRenderer.Failure.unavailable
        }
        self.device = device
        indices = try JSONDecoder().decode([Int].self, from: Data(contentsOf: indexURL))
        let raw = try Data(contentsOf: atlasURL)
        guard raw.count >= 8 else { throw PajiHeadFrameRenderer.Failure.invalidResource }
        let header = Array(raw.prefix(8))
        func uint32(_ start: Int) -> Int {
            (0..<4).reduce(0) { $0 | Int(header[start+$1]) << (8*$1) }
        }
        let width = uint32(0), height = uint32(4)
        guard width == 500, height == 500, raw.count == 8+width*height*4 else { throw PajiHeadFrameRenderer.Failure.invalidResource }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw PajiHeadFrameRenderer.Failure.unavailable }
        raw.withUnsafeBytes { bytes in
            texture.replace(region: MTLRegionMake2D(0,0,width,height), mipmapLevel: 0,
                            withBytes: bytes.baseAddress!.advanced(by: 8), bytesPerRow: width*4)
        }
        atlas = texture
        let options = MTLCompileOptions(); options.fastMathEnabled = false
        let library = try device.makeLibrary(source: Self.shader, options: options)
        func render(_ vertex: String, _ fragment: String, blend: Bool = false) throws -> MTLRenderPipelineState {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: vertex); desc.fragmentFunction = library.makeFunction(name: fragment)
            desc.colorAttachments[0].pixelFormat = .rgba8Unorm
            if blend {
                let attachment = desc.colorAttachments[0]!
                attachment.isBlendingEnabled = true
                attachment.sourceRGBBlendFactor = .one; attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment.sourceAlphaBlendFactor = .one; attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor: desc)
        }
        func compute(_ name: String) throws -> MTLComputePipelineState {
            guard let function = library.makeFunction(name: name) else { throw PajiHeadFrameRenderer.Failure.unavailable }
            return try device.makeComputePipelineState(function: function)
        }
        generate = try render("headAtlasVertex", "headAtlasFragment")
        background = try render("headBackgroundVertex", "headBackgroundFragment")
        weights = try render("headWeightVertex", "headWeightFragment", blend: true)
        merge = try compute("headMerge"); smooth = try compute("headSmooth")
        packedMerge = try compute("headPackedMerge"); apply = try compute("headApply")
    }

    func encode(source: MTLTexture, destination: MTLTexture, command: MTLCommandBuffer,
                settings: HeadFrameSettings, uniforms supplied: HeadUniforms) throws {
        guard command.commandQueue.device.registryID == device.registryID else { throw PajiHeadFrameRenderer.Failure.unavailable }
        let size = SIMD2(Int(supplied.imageSize.x)/4, Int(supplied.imageSize.y)/4)
        guard size.x > 0, size.y > 0 else { throw PajiHeadFrameRenderer.Failure.invalidGeometry }
        var retained: [AnyObject] = [atlas]
        defer {
            if !command.retainedReferences {
                let keepAlive = retained
                command.addCompletedHandler { _ in withExtendedLifetime(keepAlive) {} }
            }
        }
        func texture(_ dimensions: SIMD2<Int>? = nil) throws -> MTLTexture {
            let dimensions = dimensions ?? size
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: dimensions.x, height: dimensions.y, mipmapped: false)
            descriptor.usage = [.renderTarget,.shaderRead,.shaderWrite]; descriptor.storageMode = .private
            guard let value = device.makeTexture(descriptor: descriptor) else { throw PajiHeadFrameRenderer.Failure.unavailable }
            retained.append(value); return value
        }
        func buffer<T>(_ values: [T]) throws -> MTLBuffer {
            guard let value = values.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }) else {
                throw PajiHeadFrameRenderer.Failure.unavailable
            }
            retained.append(value); return value
        }
        let field = try texture(), weightMap = try texture(), merged = try texture(), packed = try texture()
        let tall = Int(supplied.imageSize.x/supplied.imageSize.y*100) == 56
        let combined = try texture(tall ? SIMD2(324,576) : SIMD2(360,480))
        var uniforms = supplied
        func raster(_ pipeline: MTLRenderPipelineState, target: MTLTexture, vertices: MTLBuffer,
                    count: Int, clear: MTLClearColor, load: Bool = false, model: MTLTexture? = nil) throws {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target; pass.colorAttachments[0].loadAction = load ? .load : .clear
            pass.colorAttachments[0].storeAction = .store; pass.colorAttachments[0].clearColor = clear
            guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { throw PajiHeadFrameRenderer.Failure.unavailable }
            encoder.setRenderPipelineState(pipeline); encoder.setCullMode(.none)
            encoder.setVertexBuffer(vertices, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<HeadUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<HeadUniforms>.stride, index: 0)
            if let model { encoder.setFragmentTexture(model, index: 0) }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count); encoder.endEncoding()
        }
        try raster(weights, target: weightMap, vertices: buffer(settings.weights), count: settings.weights.count,
                   clear: MTLClearColor(red: 0.07, green: 0, blue: 0, alpha: 1))
        try raster(generate, target: field, vertices: buffer(settings.atlas), count: settings.atlas.count,
                   clear: MTLClearColor(red: 127/255, green: 127/255, blue: 0, alpha: 1), model: atlas)
        try raster(background, target: field, vertices: buffer(settings.background), count: settings.background.count,
                   clear: MTLClearColor(), load: true)
        func compute(_ pipeline: MTLComputePipelineState, inputs: [MTLTexture], target: MTLTexture) throws {
            guard let encoder = command.makeComputeCommandEncoder() else { throw PajiHeadFrameRenderer.Failure.unavailable }
            encoder.setComputePipelineState(pipeline)
            for (i, texture) in inputs.enumerated() { encoder.setTexture(texture, index: i) }
            encoder.setTexture(target, index: inputs.count)
            encoder.setBytes(&uniforms, length: MemoryLayout<HeadUniforms>.stride, index: 0)
            let width = pipeline.threadExecutionWidth
            let height = max(1,pipeline.maxTotalThreadsPerThreadgroup/width)
            encoder.dispatchThreads(MTLSize(width: target.width, height: target.height, depth: 1),
                                    threadsPerThreadgroup: MTLSize(width: width, height: height, depth: 1))
            encoder.endEncoding()
        }
        try compute(merge, inputs: [field,weightMap], target: merged)
        try compute(smooth, inputs: [merged], target: packed)
        try compute(packedMerge, inputs: [packed], target: combined)
        try compute(apply, inputs: [source,combined], target: destination)
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float2 size,rotation; int2 sourceOffset,outputOffset; float4 neck,settings; };
    struct AtlasIn { float2 position,uv,scale; };
    struct FlatIn { float2 position,uv; };
    struct WeightIn { float2 position; float weight; };
    struct V { float4 position [[position]]; float2 uv,scale,current; float weight; };
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    float4 encodeRG(float2 value) { return float4(value*8.0+0.49804,0,1); }
    float2 decodeRG(float4 value) { return (value.rg-0.49804)*0.125; }
    float4 packed(float2 value) {
        float2 high=clamp(0.5+value*2.5,0.0,1.0),low=fract(high*255.0);
        return float4(high.x-low.x/255.0,low.x,high.y-low.y/255.0,low.y);
    }
    vertex V headAtlasVertex(uint id [[vertex_id]],device const AtlasIn *vertices [[buffer(0)]]) {
        V out; AtlasIn v=vertices[id]; out.position=float4(v.position.x*2-1,1-v.position.y*2,0,1);
        out.uv=v.uv;out.scale=v.scale;return out;
    }
    fragment float4 headAtlasFragment(V v [[stage_in]],texture2d<float> atlas [[texture(0)]],constant U &u [[buffer(0)]]) {
        float2 model=decodeRG(atlas.sample(linearSampler,v.uv))*1000.0;
        float2 rotated=float2(model.x*u.rotation.x-model.y*u.rotation.y,model.x*u.rotation.y+model.y*u.rotation.x);
        return encodeRG(rotated*v.scale*u.settings.x/u.size);
    }
    vertex V headWeightVertex(uint id [[vertex_id]],device const WeightIn *vertices [[buffer(0)]]) {
        V out; WeightIn v=vertices[id];out.position=float4(v.position.x,-v.position.y,0,1);out.weight=v.weight;return out;
    }
    fragment float4 headWeightFragment(V v [[stage_in]]) { return float4(v.weight,0,0,0); }
    vertex V headBackgroundVertex(uint id [[vertex_id]],device const FlatIn *vertices [[buffer(0)]]) {
        V out;FlatIn v=vertices[id];out.position=float4(v.position.x,-v.position.y,0,1);
        out.current=(v.position+1.0)*0.5;out.uv=v.uv;return out;
    }
    fragment float4 headBackgroundFragment(V v [[stage_in]]) { return encodeRG(v.uv-v.current); }
    kernel void headMerge(texture2d<float,access::read> field [[texture(0)]],texture2d<float,access::read> weight [[texture(1)]],
                          texture2d<float,access::write> out [[texture(2)]],constant U &u [[buffer(0)]],uint2 p [[thread_position_in_grid]]) {
        if(any(p>=uint2(out.get_width(),out.get_height())))return;
        float2 offset=decodeRG(field.read(p))*u.size;
        float mass=dot(offset,offset)*weight.read(p).r;
        out.write(encodeRG(offset*(mass/(mass+1e-6))/u.size),p);
    }
    kernel void headSmooth(texture2d<float> input [[texture(0)]],texture2d<float,access::write> out [[texture(1)]],
                           constant U &u [[buffer(0)]],uint2 p [[thread_position_in_grid]]) {
        uint2 size=uint2(out.get_width(),out.get_height());if(any(p>=size))return;
        float2 uv=(float2(p)+0.5)/float2(size),step=4.0/float2(size);
        float2 value=decodeRG(input.sample(linearSampler,uv))*0.4;
        value+=decodeRG(input.sample(linearSampler,uv+float2(-1,-1)*step))*0.05;
        value+=decodeRG(input.sample(linearSampler,uv+float2(0,-1)*step))*0.1;
        value+=decodeRG(input.sample(linearSampler,uv+float2(1,-1)*step))*0.05;
        value+=decodeRG(input.sample(linearSampler,uv+float2(1,0)*step))*0.1;
        value+=decodeRG(input.sample(linearSampler,uv+float2(1,1)*step))*0.05;
        value+=decodeRG(input.sample(linearSampler,uv+float2(0,1)*step))*0.1;
        value+=decodeRG(input.sample(linearSampler,uv+float2(-1,1)*step))*0.05;
        value+=decodeRG(input.sample(linearSampler,uv+float2(-1,0)*step))*0.1;
        out.write(packed(value),p);
    }
    float3 sampleSource(texture2d<float> source,float2 uv,constant U &u) {
        float2 pixel=clamp(uv*u.size,float2(0.5),u.size-0.5)+float2(u.sourceOffset);
        return source.sample(linearSampler,pixel/float2(source.get_width(),source.get_height())).rgb;
    }
    float2 headBounded(float2 delta,float above,float band,float gradient) {
        if(above<=0.0)return float2(0.0);
        float magnitude=length(delta);
        if(magnitude<=0.0)return delta;
        float hh=above*above;
        float limit=(8.0/9.0)*gradient*above*hh/(hh+band*band);
        if(limit<=0.0)return float2(0.0);
        if(magnitude<=0.5*limit)return delta;
        if(magnitude>=1.5*limit)return delta*(limit/magnitude);
        float x=magnitude/limit-0.5;
        float phi=0.5+x-x*x*x+0.5*x*x*x*x;
        return delta*(limit*phi/magnitude);
    }
    kernel void headPackedMerge(texture2d<float> input [[texture(0)]],texture2d<float,access::write> out [[texture(1)]],
                               constant U &u [[buffer(0)]],uint2 p [[thread_position_in_grid]]) {
        uint2 size=uint2(out.get_width(),out.get_height());if(any(p>=size))return;
        float4 head=input.sample(linearSampler,(float2(p)+0.5)/float2(size));
        float2 xy=head.rb*255.0+head.ga+2.0*(127.0+128.0/255.0-127.5);
        float2 low=fract(xy);out.write(float4((xy.x-low.x)/255.0,low.x,(xy.y-low.y)/255.0,low.y),p);
    }
    kernel void headApply(texture2d<float> source [[texture(0)]],texture2d<float> lookup [[texture(1)]],
                          texture2d<float,access::write> out [[texture(2)]],constant U &u [[buffer(0)]],uint2 p [[thread_position_in_grid]]) {
        if(any(p>=uint2(out.get_width(),out.get_height())))return;
        float2 pixel=float2(p)+float2(u.outputOffset)+0.5,uv=pixel/u.size;
        float4 original=source.sample(linearSampler,(pixel+float2(u.sourceOffset))/float2(source.get_width(),source.get_height()));
        float4 code=lookup.sample(linearSampler,uv);
        float2 delta=(float2(code.r+code.g/255.0,code.b+code.a/255.0)-0.5)*0.4;
        if(u.settings.y>0) {
            float below=dot(pixel-u.neck.xy,u.neck.zw);
            if(below>=0) {out.write(original,p);return;}
            if(u.settings.w<0.0) {
                float edge=min(min(pixel.x-0.5,u.size.x-0.5-pixel.x),min(pixel.y-0.5,u.size.y-0.5-pixel.y));
                if(edge<=0.0) {out.write(original,p);return;}
                float gradient=-u.settings.w;
                float2 pixels=headBounded(delta*u.size,-below,u.settings.y,gradient);
                delta=headBounded(pixels,edge,u.settings.y,gradient)/u.size;
            } else if(u.settings.w>0.0) {
                // A C2 band, widened by the final pixel displacement. The 1.875
                // factor is the maximum derivative of quintic smootherstep.
                float band=max(u.settings.y,1.875*length(delta*u.size)/u.settings.w);
                float t=clamp(-below/band,0.0,1.0);
                delta*=t*t*t*(t*(6.0*t-15.0)+10.0);
            } else {
                delta*=1.0-smoothstep(-u.settings.y,0.0,below);
            }
        }
        float2 warped=uv+delta,step=1.0/u.size,phase=fract(warped*u.size-0.5),base=warped-phase*step;
        float s=phase.x,t=phase.y;
        float4 a=float4(-0.75*s*s*s+1.5*s*s-0.75*s,1.25*s*s*s-2.25*s*s+1,
                        -1.25*s*s*s+1.5*s*s+0.75*s,0.75*s*s*s-0.75*s*s);
        float4 b=float4(-0.75*t*t*t+1.5*t*t-0.75*t,1.25*t*t*t-2.25*t*t+1,
                        -1.25*t*t*t+1.5*t*t+0.75*t,0.75*t*t*t-0.75*t*t);
        float x=a.y+a.z,y=b.y+b.z;
        float3 sx=float3(-step.x,step.x*a.z/x,step.x*2),sy=float3(-step.y,step.y*b.z/y,step.y*2);
        float3 rgb=sampleSource(source,base+float2(sx.y,sy.y),u)*x*y;
        rgb+=sampleSource(source,base+float2(sx.y,sy.x),u)*(x+(a.x+a.w)*0.5)*b.x;
        rgb+=sampleSource(source,base+float2(sx.z,sy.y),u)*a.w*(y+(b.x+b.w)*0.5);
        rgb+=sampleSource(source,base+float2(sx.y,sy.z),u)*(x+(a.x+a.w)*0.5)*b.w;
        rgb+=sampleSource(source,base+float2(sx.x,sy.y),u)*a.x*(y+(b.x+b.w)*0.5);
        out.write(float4(clamp(rgb,0.0,1.0),original.a),p);
    }
    """
}
