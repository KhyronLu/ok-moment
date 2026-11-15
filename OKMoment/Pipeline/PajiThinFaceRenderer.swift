import CoreImage
import Foundation
import Metal

/// Metal translation of the paji-thin-face 1.0.1 lookup/weight/total/merge/
/// five-sample AddLookup stages. Geometry is supplied independently. The
/// optional neck guard and preserving the caller's alpha are OK Moment
/// adaptations; this does not claim native GLES/App pixel equivalence.
enum PajiThinFaceRenderer {
    enum Failure: Error {
        case unavailable, invalidGeometry, unsupportedSize, allocationFailed
        case shaderCompilation(String)
    }

    struct NeckProtection: Sendable {
        enum Transition: Sendable {
            case legacy
            /// Bounds the gradient added by the fade for a locally constant
            /// displacement. The lookup's own spatial gradient is independent.
            case adaptive(maximumGradient: Float)
            /// Monotone C2 radial cap, plus an image-border cap. This mode is
            /// intentionally separate from the historical adaptive transition.
            case bounded(maximumGradient: Float)
        }
        /// Relative to the actual source extent, top-left (0,0), bottom-right (1,1).
        let chin: CGPoint
        /// Eye-line direction in top-left pixel coordinates. The magnitude is ignored.
        let eyeAxis: CGVector
        /// Full deformation begins this many source pixels above the chin plane.
        let fadePixels: CGFloat
        /// Moves the protected plane below the chin along the eye-line normal.
        let anchorOffsetPixels: CGFloat
        let transition: Transition
        init(chin: CGPoint, eyeAxis: CGVector, fadePixels: CGFloat = 8,
             anchorOffsetPixels: CGFloat = 0, transition: Transition = .legacy) {
            self.chin = chin; self.eyeAxis = eyeAxis; self.fadePixels = fadePixels
            self.anchorOffsetPixels = anchorOffsetPixels; self.transition = transition
        }
    }

    static func supports() -> Bool { (try? ThinFaceGPU.shared.get()) != nil }
    static func prewarm() throws { _ = try ThinFaceGPU.shared.get() }

    static func apply(_ image: CIImage, mesh: PajiThinFaceGeometry.Mesh,
                      neck: NeckProtection? = nil) throws -> CIImage {
        guard !image.extent.isEmpty, !image.extent.isInfinite,
              image.extent.minX.isFinite, image.extent.minY.isFinite,
              image.extent.width.isFinite, image.extent.height.isFinite,
              image.extent.width <= 16_384, image.extent.height <= 16_384,
              image.extent.width*image.extent.height <= 32_000_000 else { throw Failure.unsupportedSize }
        guard mesh.imageSize.width > 0, mesh.imageSize.height > 0,
              mesh.imageSize.width.isFinite, mesh.imageSize.height.isFinite,
              mesh.vertices.count.isMultiple(of: 3),
              mesh.vertices.allSatisfy({ $0.sourcePixel.x.isFinite && $0.sourcePixel.y.isFinite &&
                  $0.targetPixel.x.isFinite && $0.targetPixel.y.isFinite && $0.weight.isFinite && (0...1).contains($0.weight) }) else {
            throw Failure.invalidGeometry
        }
        if let neck {
            let length = hypot(neck.eyeAxis.dx,neck.eyeAxis.dy)
            guard neck.chin.x.isFinite, neck.chin.y.isFinite, length.isFinite, length > 0,
                  Float(neck.chin.x*mesh.imageSize.width).isFinite,
                  Float(neck.chin.y*mesh.imageSize.height).isFinite,
                  neck.fadePixels.isFinite, Float(neck.fadePixels).isFinite,
                  neck.fadePixels > 0, neck.anchorOffsetPixels.isFinite,
                  Float(neck.anchorOffsetPixels).isFinite, neck.anchorOffsetPixels >= 0 else { throw Failure.invalidGeometry }
            switch neck.transition {
            case .adaptive(let gradient), .bounded(let gradient):
                guard gradient.isFinite, gradient > 0, gradient <= 1 else { throw Failure.invalidGeometry }
            case .legacy: break
            }
        }
        // A truly identity mesh avoids even the original packed neutral-field
        // quantization. Callers also skip this node at zero beauty strength.
        if mesh.vertices.allSatisfy({ $0.sourcePixel == $0.targetPixel }) { return image }
        _ = try ThinFaceGPU.shared.get()
        let extent = image.extent.integral
        let bounds = CGRect(origin:.zero,size:extent.size)
        let normalized = image.transformed(by:CGAffineTransform(translationX:-extent.minX,y:-extent.minY))
        let shift = SIMD2<Float>(Float(image.extent.minX-extent.minX),Float(extent.maxY-image.extent.maxY))
        let settings = ThinFaceSettings(mesh:mesh,neck:neck,pixelShift:shift)
        let output = try ThinFaceProcessor.apply(withExtent:bounds,inputs:[normalized],arguments:[
            "settings":settings,"bounds":CIVector(cgRect:bounds)])
        return output.transformed(by:CGAffineTransform(translationX:extent.minX,y:extent.minY)).cropped(to:image.extent)
    }
}

private final class ThinFaceSettings: NSObject {
    let mesh: PajiThinFaceGeometry.Mesh
    let neck: PajiThinFaceRenderer.NeckProtection?
    let pixelShift: SIMD2<Float>
    init(mesh: PajiThinFaceGeometry.Mesh, neck: PajiThinFaceRenderer.NeckProtection?, pixelShift: SIMD2<Float>) {
        self.mesh = mesh; self.neck = neck; self.pixelShift = pixelShift
    }
}

private final class ThinFaceProcessor: CIImageProcessorKernel {
    override class func formatForInput(at input: Int32) -> CIFormat { .BGRA8 }
    override class var outputFormat: CIFormat { .BGRA8 }
    override class var synchronizeInputs: Bool { false }
    override class func roi(forInput input: Int32, arguments: [String:Any]?, outputRect: CGRect) -> CGRect {
        (arguments?["bounds"] as? CIVector)?.cgRectValue ?? outputRect
    }
    override class func process(with inputs: [CIImageProcessorInput]?, arguments: [String:Any]?,
                                output: CIImageProcessorOutput) throws {
        guard let input = inputs?.first, let source = input.metalTexture,
              let target = output.metalTexture, let command = output.metalCommandBuffer,
              let settings = arguments?["settings"] as? ThinFaceSettings,
              let bounds = (arguments?["bounds"] as? CIVector)?.cgRectValue else {
            throw PajiThinFaceRenderer.Failure.unavailable
        }
        let gpu = try ThinFaceGPU.shared.get()
        guard command.commandQueue.device.registryID == gpu.device.registryID else {
            throw PajiThinFaceRenderer.Failure.unavailable
        }
        try gpu.encode(source:source,target:target,settings:settings,size:SIMD2(Int(bounds.width),Int(bounds.height)),
            sourceOffset:SIMD2(Int32(bounds.minX-input.region.minX),Int32(input.region.maxY-bounds.maxY)),
            outputOffset:SIMD2(Int32(output.region.minX-bounds.minX),Int32(bounds.maxY-output.region.maxY)),command:command)
    }
}

private struct ThinFaceGPUVertex {
    var source: SIMD2<Float>
    var target: SIMD2<Float>
    var weight: Float
    var padding: Float = 0
}
private struct ThinFaceApplyParameters {
    var size: SIMD2<Float>
    var sourceOffset: SIMD2<Int32>
    var outputOffset: SIMD2<Int32>
    var chin: SIMD2<Float>
    var axis: SIMD2<Float>
    var fadePixels: Float
    var protectNeck: UInt32
    var neckMaximumGradient: Float
}

private final class ThinFaceGPU {
    static let shared: Result<ThinFaceGPU,Error> = Result { try ThinFaceGPU() }
    let device: MTLDevice
    private let lookup: MTLRenderPipelineState
    private let weight: MTLRenderPipelineState
    private let total: MTLComputePipelineState
    private let merge: MTLComputePipelineState
    private let apply: MTLComputePipelineState

    private init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw PajiThinFaceRenderer.Failure.unavailable }
        self.device = device
        let options = MTLCompileOptions(); options.fastMathEnabled = false
        let library: MTLLibrary
        do { library = try device.makeLibrary(source:Self.source,options:options) }
        catch { throw PajiThinFaceRenderer.Failure.shaderCompilation(error.localizedDescription) }
        func raster(_ fragment: String, blending: Bool) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name:"thinVertex")
            descriptor.fragmentFunction = library.makeFunction(name:fragment)
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = .rgba8Unorm
            color.isBlendingEnabled = blending
            if blending {
                color.sourceRGBBlendFactor = .one; color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                color.sourceAlphaBlendFactor = .one; color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor:descriptor)
        }
        func compute(_ name: String) throws -> MTLComputePipelineState {
            guard let function = library.makeFunction(name:name) else { throw PajiThinFaceRenderer.Failure.unavailable }
            return try device.makeComputePipelineState(function:function)
        }
        lookup = try raster("thinLookup",blending:false)
        weight = try raster("thinWeight",blending:true)
        total = try compute("thinTotal"); merge = try compute("thinMerge"); apply = try compute("thinApply")
    }

    func encode(source: MTLTexture, target: MTLTexture, settings: ThinFaceSettings, size: SIMD2<Int>,
                sourceOffset: SIMD2<Int32>, outputOffset: SIMD2<Int32>, command: MTLCommandBuffer) throws {
        let ratio = (Float(size.x)/Float(size.y))*100
        let fieldSize = Int(ratio) == 56 ? SIMD2(324,576) : SIMD2(360,480)
        var retainedTextures: [MTLTexture] = [source,target]
        var retainedBuffers: [MTLBuffer] = []
        defer {
            // CI can supply an unretained command buffer. Keep every per-call
            // resource until its GPU work completes, including on encode errors.
            let textures = retainedTextures, buffers = retainedBuffers
            command.addCompletedHandler { _ in withExtendedLifetime((textures,buffers)) {} }
        }
        func texture() throws -> MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,
                width:fieldSize.x,height:fieldSize.y,mipmapped:false)
            descriptor.usage = [.shaderRead,.shaderWrite,.renderTarget]
            descriptor.storageMode = .private; descriptor.hazardTrackingMode = .tracked
            guard let texture = device.makeTexture(descriptor:descriptor) else { throw PajiThinFaceRenderer.Failure.allocationFailed }
            retainedTextures.append(texture); return texture
        }
        let field = try texture(), weights = try texture(), totalField = try texture(), merged = try texture()
        let vertices = settings.mesh.vertices.map {
            ThinFaceGPUVertex(source:$0.sourcePixel+settings.pixelShift,target:$0.targetPixel+settings.pixelShift,weight:$0.weight)
        }
        guard let buffer = device.makeBuffer(bytes:vertices,length:vertices.count*MemoryLayout<ThinFaceGPUVertex>.stride,
                                            options:.storageModeShared) else { throw PajiThinFaceRenderer.Failure.allocationFailed }
        retainedBuffers.append(buffer)
        var dimensions = SIMD2(Float(size.x),Float(size.y))
        func draw(_ pipeline: MTLRenderPipelineState, into texture: MTLTexture, clear: MTLClearColor) throws {
            let descriptor = MTLRenderPassDescriptor()
            descriptor.colorAttachments[0].texture = texture
            descriptor.colorAttachments[0].loadAction = .clear
            descriptor.colorAttachments[0].storeAction = .store
            descriptor.colorAttachments[0].clearColor = clear
            guard let encoder = command.makeRenderCommandEncoder(descriptor:descriptor) else { throw PajiThinFaceRenderer.Failure.unavailable }
            encoder.setRenderPipelineState(pipeline)
            encoder.setCullMode(.none)
            encoder.setViewport(MTLViewport(originX:0,originY:0,width:Double(fieldSize.x),height:Double(fieldSize.y),znear:0,zfar:1))
            encoder.setVertexBuffer(buffer,offset:0,index:0)
            encoder.setVertexBytes(&dimensions,length:MemoryLayout<SIMD2<Float>>.stride,index:1)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:vertices.count)
            encoder.endEncoding()
        }
        try draw(lookup,into:field,clear:MTLClearColor(red:0.498,green:0.5,blue:0.498,alpha:0.5))
        try draw(weight,into:weights,clear:MTLClearColor(red:0,green:0,blue:0,alpha:1))
        func dispatch(_ pipeline: MTLComputePipelineState, textures: [MTLTexture], parameters: inout ThinFaceApplyParameters) throws {
            guard let encoder = command.makeComputeCommandEncoder() else { throw PajiThinFaceRenderer.Failure.unavailable }
            encoder.setComputePipelineState(pipeline)
            for (index,texture) in textures.enumerated() { encoder.setTexture(texture,index:index) }
            encoder.setBytes(&parameters,length:MemoryLayout<ThinFaceApplyParameters>.stride,index:0)
            let output = textures.last!
            let width = min(16,pipeline.threadExecutionWidth)
            let group = MTLSize(width:width,height:min(16,max(1,pipeline.maxTotalThreadsPerThreadgroup/width)),depth:1)
            encoder.dispatchThreads(MTLSize(width:output.width,height:output.height,depth:1),threadsPerThreadgroup:group)
            encoder.endEncoding()
        }
        var parameters = ThinFaceApplyParameters(size:dimensions,sourceOffset:sourceOffset,outputOffset:outputOffset,
            chin:.zero,axis:SIMD2(1,0),fadePixels:1,protectNeck:0,neckMaximumGradient:0)
        if let neck = settings.neck {
            let imageSize = SIMD2(Float(settings.mesh.imageSize.width),Float(settings.mesh.imageSize.height))
            parameters.chin = SIMD2(Float(neck.chin.x),Float(neck.chin.y))*imageSize+settings.pixelShift
            let length = hypot(neck.eyeAxis.dx,neck.eyeAxis.dy)
            var axis = SIMD2(Float(neck.eyeAxis.dx/length),Float(neck.eyeAxis.dy/length))
            if axis.x < 0 { axis = -axis }
            parameters.axis = axis; parameters.fadePixels = Float(neck.fadePixels); parameters.protectNeck = 1
            parameters.chin += SIMD2(-axis.y,axis.x)*Float(neck.anchorOffsetPixels)
            switch neck.transition {
            case .adaptive(let gradient): parameters.neckMaximumGradient = gradient
            case .bounded(let gradient): parameters.neckMaximumGradient = -gradient
            case .legacy: break
            }
        }
        try dispatch(total,textures:[field,weights,totalField],parameters:&parameters)
        try dispatch(merge,textures:[totalField,merged],parameters:&parameters)
        try dispatch(apply,textures:[source,merged,target],parameters:&parameters)
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct ThinVertex { float2 source; float2 target; float weight; float padding; };
    struct ThinRaster { float4 position [[position]]; float2 vertexCoordinate; float2 textureCoordinate; float weight; };
    struct ThinParameters { float2 size; int2 sourceOffset; int2 outputOffset; float2 chin; float2 axis; float fadePixels; uint protectNeck; float neckMaximumGradient; };
    constexpr sampler thinLinear(coord::normalized,address::clamp_to_edge,filter::linear);
    vertex ThinRaster thinVertex(uint index [[vertex_id]],const device ThinVertex *vertices [[buffer(0)]],constant float2 &size [[buffer(1)]]) {
        ThinVertex input=vertices[index];
        ThinRaster out;
        float2 target=input.target/size;
        out.position=float4(target.x*2.0-1.0,1.0-target.y*2.0,0.0,1.0);
        out.vertexCoordinate=target;
        out.textureCoordinate=input.source/size;
        out.weight=input.weight;
        return out;
    }
    float4 thinPack(float2 encoded) {
        float2 low=fract(encoded);
        return float4((encoded.x-low.x)/255.0,low.x,(encoded.y-low.y)/255.0,low.y);
    }
    float2 thinUnpack(float4 value) { return value.rb*255.0+value.ga; }
    fragment float4 thinLookup(ThinRaster in [[stage_in]]) {
        float2 value=clamp(0.5+(in.textureCoordinate-in.vertexCoordinate)*2.5,0.0,1.0);
        float2 low=fract(value*255.0);
        return float4(value.x-low.x/255.0,low.x,value.y-low.y/255.0,low.y);
    }
    fragment float4 thinWeight(ThinRaster in [[stage_in]]) { return float4(1.0-in.weight,0.0,0.0,0.0); }
    kernel void thinTotal(texture2d<float,access::read> field [[texture(0)]],texture2d<float,access::read> weights [[texture(1)]],
                          texture2d<float,access::write> result [[texture(2)]],uint2 p [[thread_position_in_grid]]) {
        if(p.x>=result.get_width()||p.y>=result.get_height())return;
        float3 weightColor=1.0-weights.read(p).rgb;
        float3 w=1.0/clamp(weightColor,0.001,1.0)-0.999;
        w/=w.x+w.y+w.z;
        // The two unused slots are the original RGBA8 encoded neutral texture.
        float2 neutral=float2(127.0+128.0/255.0);
        float2 value=thinUnpack(field.read(p))*w.x+neutral*w.y+neutral*w.z;
        result.write(thinPack(value),p);
    }
    kernel void thinMerge(texture2d<float,access::read> field [[texture(0)]],texture2d<float,access::write> result [[texture(1)]],
                          uint2 p [[thread_position_in_grid]]) {
        if(p.x>=result.get_width()||p.y>=result.get_height())return;
        float2 value=thinUnpack(field.read(p));
        float2 neutral=float2(127.0+128.0/255.0);
        value+=(neutral-float2(127.5));
        value+=(neutral-float2(127.5));
        result.write(thinPack(value),p);
    }
    float4 thinSample(texture2d<float> source,float2 uv,constant ThinParameters &params) {
        float2 pixel=clamp(uv*params.size,float2(0.5),params.size-0.5)+float2(params.sourceOffset);
        return source.sample(thinLinear,pixel/float2(source.get_width(),source.get_height()));
    }
    float2 thinBounded(float2 delta,float above,float band,float gradient) {
        if(above<=0.0)return float2(0.0);
        float magnitude=length(delta);
        if(magnitude<=0.0)return delta;
        // L is C2 at zero, L<=gradient*above, and max L'=gradient.
        float hh=above*above;
        float limit=(8.0/9.0)*gradient*above*hh/(hh+band*band);
        if(limit<=0.0)return float2(0.0);
        if(magnitude<=0.5*limit)return delta;
        if(magnitude>=1.5*limit)return delta*(limit/magnitude);
        float x=magnitude/limit-0.5;
        float phi=0.5+x-x*x*x+0.5*x*x*x*x;
        return delta*(limit*phi/magnitude);
    }
    kernel void thinApply(texture2d<float> source [[texture(0)]],texture2d<float> field [[texture(1)]],texture2d<float,access::write> result [[texture(2)]],
                          constant ThinParameters &params [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
        if(gid.x>=result.get_width()||gid.y>=result.get_height())return;
        int2 pixel=int2(gid)+params.outputOffset;
        int2 originalPixel=clamp(pixel,int2(0),int2(params.size)-1)+params.sourceOffset;
        float4 original=source.read(uint2(originalPixel));
        float2 uv=(float2(pixel)+0.5)/params.size;
        float fade=1.0,above=0.0;
        if(params.protectNeck!=0) {
            above=dot(float2(pixel)+0.5-params.chin,float2(params.axis.y,-params.axis.x));
            if(above<=0.0) { result.write(original,gid);return; }
        }
        float edge=0.0;
        if(params.neckMaximumGradient<0.0) {
            float2 p=float2(pixel)+0.5;
            edge=min(min(p.x-0.5,params.size.x-0.5-p.x),min(p.y-0.5,params.size.y-0.5-p.y));
            if(edge<=0.0) {result.write(original,gid);return;}
        }
        float4 mask=field.sample(thinLinear,uv);
        float2 delta=(float2(mask.r+mask.g/255.0,mask.b+mask.a/255.0)-0.5)*0.4;
        if(params.neckMaximumGradient<0.0) {
            float gradient=-params.neckMaximumGradient;
            float2 pixels=thinBounded(delta*params.size,above,params.fadePixels,gradient);
            // The border limit is at most gradient*distance-to-edge. Thus the
            // resulting source coordinate stays inside the first/last centers;
            // sampler clamping is not used to hide an out-of-image warp.
            delta=thinBounded(pixels,edge,params.fadePixels,gradient)/params.size;
        } else if(params.protectNeck!=0) {
            if(params.neckMaximumGradient>0.0) {
                // Quintic smootherstep has max derivative 1.875 and zero first
                // and second derivatives at both ends. This local, continuous
                // band cannot introduce a fade gradient larger than the chosen
                // bound for a constant field; it does not repair lookup folds.
                float band=max(params.fadePixels,1.875*length(delta*params.size)/params.neckMaximumGradient);
                float t=clamp(above/band,0.0,1.0);
                fade=t*t*t*(t*(6.0*t-15.0)+10.0);
            } else {
                fade=smoothstep(0.0,params.fadePixels,above);
            }
        }
        float2 warp=uv+delta*fade;
        float2 step=1.0/params.size;
        float s=fract(warp.x*params.size.x-0.5),t=fract(warp.y*params.size.y-0.5);
        float2 pCoords=warp-float2(s,t)*step;
        float s2=s*s,s3=s2*s,t2=t*t,t3=t2*t;
        float4 a=float4(-0.75*s3+1.5*s2-0.75*s,1.25*s3-2.25*s2+1.0,-1.25*s3+1.5*s2+0.75*s,0.75*s3-0.75*s2);
        float4 b=float4(-0.75*t3+1.5*t2-0.75*t,1.25*t3-2.25*t2+1.0,-1.25*t3+1.5*t2+0.75*t,0.75*t3-0.75*t2);
        s=a.y+a.z;t=b.y+b.z;
        float3 sx=float3(-step.x,step.x*a.z/s,step.x*2.0);
        float3 ty=float3(-step.y,step.y*b.z/t,step.y*2.0);
        float3 color=thinSample(source,pCoords+float2(sx.y,ty.y),params).rgb*s*t;
        color+=thinSample(source,pCoords+float2(sx.y,ty.x),params).rgb*(s+(a.x+a.w)*0.5)*b.x;
        color+=thinSample(source,pCoords+float2(sx.z,ty.y),params).rgb*a.w*(t+(b.x+b.w)*0.5);
        color+=thinSample(source,pCoords+float2(sx.y,ty.z),params).rgb*(s+(a.x+a.w)*0.5)*b.w;
        color+=thinSample(source,pCoords+float2(sx.x,ty.y),params).rgb*a.x*(t+(b.x+b.w)*0.5);
        result.write(float4(clamp(color,0.0,1.0),original.a),gid);
    }
    """
}
