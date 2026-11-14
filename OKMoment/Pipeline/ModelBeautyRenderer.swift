import CoreImage
import Foundation

/// Applies versioned model beauty to the same cropped image used for analysis.
enum ModelBeautyRenderer {
    static func supports(_ beauty: BeautyParams, version: Int = 1) -> Bool {
        (beauty.brighten <= 0 || lift != nil) &&
        (beauty.smooth <= 0 || (version == 2 ? smoothV2 != nil : smooth != nil)) &&
        (beauty.slimFace <= 0 || (version == 2 ? warpV2 != nil : warp != nil))
    }
    private static let lift = CIKernel(source: """
        kernel vec4 modelLift(sampler original, sampler texture, vec4 bounds, float amount) {
            vec2 p = destCoord();
            vec4 src = sample(original, samplerTransform(original, p));
            vec2 uv = (p-bounds.xy)/bounds.zw;
            vec4 tex = sample(texture, samplerTransform(texture, uv*vec2(288.0,384.0)));
            vec3 a = clamp(src.rgb, 0.0, 1.0); vec3 b = clamp(tex.rgb, 0.0, 1.0);
            vec3 low = 2.0*a*b + a*a*(1.0-2.0*b);
            vec3 high = sqrt(a)*(2.0*b-1.0) + 2.0*a*(1.0-b);
            vec3 c = mix(low, high, step(vec3(0.5), b));
            return vec4(mix(a, clamp(c,0.0,1.0), amount), src.a);
        }
        """)
    private static let smooth = CIColorKernel(source: """
        kernel vec4 faceSmooth(__sample src, __sample blurred, vec4 ellipse, vec4 eyes, vec4 mouth, float amount) {
            vec2 p = destCoord(); vec2 q = (p-ellipse.xy)/ellipse.zw;
            float mask = 1.0-smoothstep(0.42,1.0,dot(q,q));
            float er = max(1.0,ellipse.z*0.22);
            mask *= smoothstep(er*0.6,er*1.35,length(p-eyes.xy));
            mask *= smoothstep(er*0.6,er*1.35,length(p-eyes.zw));
            mask *= smoothstep(0.6,1.4,length((p-mouth.xy)/mouth.zw));
            return vec4(mix(src.rgb,blurred.rgb,clamp(mask*amount,0.0,1.0)),src.a);
        }
        """)
    private static let warp = CIWarpKernel(source: """
        kernel vec2 faceSlim(vec4 cheeks, float radius, float amount) {
            vec2 p=destCoord(); vec2 left=cheeks.xy; vec2 right=cheeks.zw;
            vec2 axis=normalize(right-left); float r=max(radius,1.0);
            float l=1.0-smoothstep(0.0,1.0,length(p-left)/r);
            float h=1.0-smoothstep(0.0,1.0,length(p-right)/r);
            return p + axis*(h-l)*r*0.12*amount;
        }
        """)

    private static let smoothV2 = CIColorKernel(source: """
        kernel vec4 faceSmoothV2(__sample src, __sample blurred, vec4 ellipse, vec4 eyes, vec4 mouth, float amount) {
            vec2 p = destCoord(); vec2 q = (p-ellipse.xy)/ellipse.zw;
            float mask = 1.0-smoothstep(0.55,1.05,dot(q,q));
            float er = max(1.0,ellipse.z*0.25);
            mask *= smoothstep(er*0.65,er*1.4,length(p-eyes.xy));
            mask *= smoothstep(er*0.65,er*1.4,length(p-eyes.zw));
            mask *= smoothstep(0.65,1.45,length((p-mouth.xy)/mouth.zw));
            float delta = dot(abs(src.rgb-blurred.rgb),vec3(0.299,0.587,0.114));
            float edge = 1.0-smoothstep(0.06,0.24,delta);
            return vec4(mix(src.rgb,blurred.rgb,clamp(mask*edge*amount*0.85,0.0,1.0)),src.a);
        }
        """)
    private static let warpV2 = CIWarpKernel(source: """
        kernel vec2 faceSlimV2(vec4 cheeks, vec2 chin, float width, float amount) {
            vec2 p=destCoord(), left=cheeks.xy, right=cheeks.zw;
            vec2 axis=normalize(right-left);
            vec2 l1=mix(left,chin,0.32), r1=mix(right,chin,0.32);
            vec2 l2=mix(left,chin,0.64), r2=mix(right,chin,0.64);
            float radius=max(1.0,width*0.34);
            float l=max(1.0-smoothstep(0.0,1.0,length(p-l1)/radius),
                        1.0-smoothstep(0.0,1.0,length(p-l2)/radius));
            float r=max(1.0-smoothstep(0.0,1.0,length(p-r1)/radius),
                        1.0-smoothstep(0.0,1.0,length(p-r2)/radius));
            return p+axis*(r-l)*width*0.10*amount;
        }
        """)

    static func apply(_ image: CIImage, beauty: BeautyParams, analysis: ModelBeautyAnalysis, version: Int = 1) -> CIImage {
        let bounds = image.extent
        guard !bounds.isEmpty, !bounds.isInfinite else { return image }
        var result = image
        let amount = max(0,min(1,beauty.brighten))
        if amount > 0, let bytes = analysis.texture, bytes.count == 288*384*4, let kernel = lift {
            let color = CGColorSpace(name:CGColorSpace.sRGB)!
            let texture: CIImage
            if version == 2, let average = analysis.averageTexture {
                // Retain the model's global color/brightness prediction, not
                // spatial detail from an older frame, which trails moving hands.
                texture = CIImage(bitmapData:average,bytesPerRow:4,size:CGSize(width:1,height:1),format:.RGBA8,colorSpace:color)
                    .clampedToExtent().cropped(to:CGRect(x:0,y:0,width:288,height:384))
            } else {
                texture = CIImage(bitmapData:bytes,bytesPerRow:288*4,size:CGSize(width:288,height:384),format:.RGBA8,colorSpace:color)
            }
            let geometry = CIVector(x:bounds.minX,y:bounds.minY,z:bounds.width,w:bounds.height)
            result = kernel.apply(extent:bounds,roiCallback:{ index, rect in
                index == 0 ? rect : CGRect(x:0,y:0,width:288,height:384)
            },arguments:[result,texture,geometry,amount]) ?? result
        }
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x:bounds.minX+p.x*bounds.width, y:bounds.maxY-p.y*bounds.height)
        }
        for face in analysis.faces {
            let left = point(face.left), right = point(face.right), chin = point(face.chin)
            let eye1 = point(face.leftEye), eye2 = point(face.rightEye)
            let faceWidth = hypot(right.x-left.x,right.y-left.y)
            guard faceWidth.isFinite, faceWidth > 4 else { continue }
            let slimAmount = max(0,min(1,beauty.slimFace))
            if slimAmount > 0, version == 2, let kernel = warpV2 {
                let radius = faceWidth * 0.45
                let cheeks = CIVector(x:left.x,y:left.y,z:right.x,w:right.y)
                let chinVector = CIVector(x:chin.x,y:chin.y)
                result = kernel.apply(extent:bounds,roiCallback:{ _, rect in rect.insetBy(dx:-radius,dy:-radius) },
                                      image:result.clampedToExtent(),arguments:[cheeks,chinVector,faceWidth,slimAmount]) ?? result
            } else if slimAmount > 0, let kernel = warp {
                let radius = faceWidth * 0.45
                let cheeks = CIVector(x:left.x,y:left.y,z:right.x,w:right.y)
                result = kernel.apply(extent:bounds,roiCallback:{ _, rect in rect.insetBy(dx:-radius,dy:-radius) },
                                      image:result.clampedToExtent(),arguments:[cheeks,radius,slimAmount]) ?? result
            }
            let smoothAmount = max(0,min(1,beauty.smooth))
            if smoothAmount > 0, let kernel = version == 2 ? smoothV2 : smooth {
                let eyeCenter = CGPoint(x:(eye1.x+eye2.x)/2,y:(eye1.y+eye2.y)/2)
                let center = CGPoint(x:(left.x+right.x)/2,y:(eyeCenter.y+chin.y)*0.5)
                let radiusY = max(faceWidth*0.28,abs(eyeCenter.y-chin.y)*0.82)
                let ellipse = CIVector(x:center.x,y:center.y,z:faceWidth*0.58,w:radiusY)
                let eyes = CIVector(x:eye1.x,y:eye1.y,z:eye2.x,w:eye2.y)
                let mouth = CIVector(x:eyeCenter.x*0.3+chin.x*0.7,y:eyeCenter.y*0.3+chin.y*0.7,
                                     z:max(1,faceWidth*0.18),w:max(1,faceWidth*0.075))
                let softened: CIImage
                if version == 2 {
                    let radius = max(1.0,min(36.0,faceWidth*0.025))
                    softened = result.clampedToExtent().applyingFilter("CIGaussianBlur",parameters:[kCIInputRadiusKey:radius]).cropped(to:bounds)
                } else {
                    softened = result.clampedToExtent().applyingFilter("CINoiseReduction",parameters:[
                        "inputNoiseLevel":0.04,"inputSharpness":0.1]).cropped(to:bounds)
                }
                result = kernel.apply(extent:bounds,arguments:[result,softened,ellipse,eyes,mouth,smoothAmount]) ?? result
            }
        }
        return result.cropped(to:bounds)
    }
}
