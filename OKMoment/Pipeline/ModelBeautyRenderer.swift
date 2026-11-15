import CoreImage
import Foundation

/// Applies versioned model beauty to the same cropped image used for analysis.
enum ModelBeautyRenderer {
    static func supports(_ beauty: BeautyParams, version: Int = 1) -> Bool {
        if beauty.thinFace > 0 || beauty.headFrame > 0 {
            guard version >= 8, beauty.thinFace <= 0 || PajiThinFaceRenderer.supports(),
                  beauty.headFrame <= 0 || PajiHeadFrameRenderer.supports() else { return false }
        }
        if version >= 3 {
            return (beauty.brighten <= 0 || flatLift != nil) &&
                (beauty.smooth <= 0 || (version >= 4 ? frequencySmooth != nil : contourSmooth != nil)) &&
                (beauty.slimFace <= 0 || (version >= 4 ? meshWarp != nil : contourWarp != nil))
        }
        return (beauty.brighten <= 0 || lift != nil) &&
        (beauty.smooth <= 0 || (version == 2 ? smoothV2 != nil : smooth != nil)) &&
        (beauty.slimFace <= 0 || (version == 2 ? warpV2 != nil : warp != nil))
    }
    private static let flatLift = CIColorKernel(source: """
        kernel vec4 flatLift(__sample src, vec3 prediction, float amount) {
            vec3 a = clamp(src.rgb, 0.0, 1.0);
            vec3 low = 2.0*a*prediction + a*a*(1.0-2.0*prediction);
            vec3 high = sqrt(a)*(2.0*prediction-1.0) + 2.0*a*(1.0-prediction);
            vec3 c = mix(low, high, step(vec3(0.5), prediction));
            return vec4(mix(a, clamp(c,0.0,1.0), amount), src.a);
        }
        """)
    private static let contourSmooth = CIColorKernel(source: """
        kernel vec4 contourSmooth(__sample src, __sample blurred, __sample mask,
                                  vec4 eyes, vec4 mouth, vec2 eyeRadius, float amount) {
            vec2 p=destCoord();
            float eye1=smoothstep(0.65,1.4,length(p-eyes.xy)/eyeRadius.x);
            float eye2=smoothstep(0.65,1.4,length(p-eyes.zw)/eyeRadius.y);
            float lips=smoothstep(0.65,1.4,length((p-mouth.xy)/mouth.zw));
            float delta=length(src.rgb-blurred.rgb);
            float edge=1.0-smoothstep(0.10,0.31,delta);
            return vec4(mix(src.rgb, blurred.rgb, mask.r*eye1*eye2*lips*edge*amount*0.85),src.a);
        }
        """)
    private static let contourWarp = CIWarpKernel(source: """
        kernel vec2 contourWarp(vec4 jaw, vec4 basis, vec4 widths, vec4 limits, vec2 mouth) {
            vec2 p=destCoord(), axis=basis.xy, chin=basis.zw;
            float l=1.0-smoothstep(0.0,1.0,length(p-jaw.xy)/widths.x);
            float r=1.0-smoothstep(0.0,1.0,length(p-jaw.zw)/widths.y);
            float lateral=dot(p-chin,axis);
            float side=limits.z;
            l*=smoothstep(0.0,side,-lateral);
            r*=smoothstep(0.0,side,lateral);
            float lips=smoothstep(limits.w*0.55,limits.w,length(p-mouth));
            float taper=(1.0-smoothstep(0.0,1.0,length(p-chin)/limits.x))*limits.y;
            return p+axis*(lips*(r*widths.w-l*widths.z)+lateral*taper);
        }
        """)
    private static let frequencySmooth = CIColorKernel(source: """
        kernel vec4 frequencySmooth(__sample src, __sample fine, __sample base, __sample mask,
                                     vec4 eyes, vec4 mouth, float radius, float amount) {
            vec2 p=destCoord();
            float a=smoothstep(0.85,1.6,length(p-eyes.xy)/radius);
            float b=smoothstep(0.85,1.6,length(p-eyes.zw)/radius);
            float lips=smoothstep(0.75,1.5,length((p-mouth.xy)/mouth.zw));
            vec3 luma=vec3(0.2126,0.7152,0.0722);
            float detail=dot(src.rgb-fine.rgb,luma);
            float uneven=dot(fine.rgb-base.rgb,luma);
            float edge=1.0-smoothstep(0.09,0.24,length(fine.rgb-base.rgb));
            float balance=clamp(0.10*detail+0.65*uneven,-0.055,0.055);
            float correction=balance*mask.r*a*b*lips*edge*amount;
            return vec4(clamp(src.rgb-vec3(correction),0.0,src.a),src.a);
        }
        """)
    private static let meshWarp = CIWarpKernel(source: """
        kernel vec2 meshWarp(vec4 basis, vec4 region, vec4 a, vec4 b, vec4 c,
                              vec4 d, vec4 e, vec4 f, vec4 profile, vec4 frame, float amount, float protectNeck) {
            vec2 p=destCoord(), delta=p-basis.zw, axis=basis.xy;
            float localX=dot(delta,axis);
            float localY=dot(delta,vec2(axis.y,-axis.x));
            if (protectNeck>0.5 && localY>=0.0) return p;
            float y=(localY-region.x)/region.y;
            if (y<=0.0 || y>=5.0) return p;
            vec4 row=a;
            if (y<1.0) row=mix(a,b,y);
            else if (y<2.0) row=mix(b,c,y-1.0);
            else if (y<3.0) row=mix(c,d,y-2.0);
            else if (y<4.0) row=mix(d,e,y-3.0);
            else {
                float tail=y-4.0;
                if (protectNeck>0.5) {
                    float lastY=region.x+4.0*region.y;
                    tail=clamp((localY-lastY)/max(0.001,-lastY),0.0,1.0);
                }
                row=mix(e,f,tail);
            }
            float leftSpan=max(0.0,row.y-row.x);
            float rightSpan=max(0.0,row.z-row.y);
            float leftGain=min(region.w*0.045,leftSpan*0.16);
            float rightGain=min(region.w*0.045,rightSpan*0.16);
            float left=smoothstep(row.x-region.z,row.x,localX)
                       *(1.0-smoothstep(row.x,row.y+0.001,localX));
            float right=smoothstep(row.y-0.001,row.z,localX)
                        *(1.0-smoothstep(row.z,row.z+region.z,localX));
            if (abs(profile.x)>0.001) {
                float lower=smoothstep(profile.z-region.y*0.20,profile.z+region.y*0.75,localY);
                float mouthDist=length(vec2(localX-profile.y,1.6*(localY-profile.z)));
                float clearMouth=smoothstep(profile.w,profile.w*1.55,mouthDist);
                float jaw=mix(1.0,lower*clearMouth,abs(profile.x));
                left*=jaw*(1.0-0.88*max(0.0,-profile.x));
                right*=jaw*(1.0-0.88*max(0.0,profile.x));
            }
            float border=1.0;
            if (frame.z>frame.x) {
                vec2 inset=min(p-frame.xy,frame.zw-p);
                border=smoothstep(1.0,max(4.0,region.w*0.068),min(inset.x,inset.y));
            }
            return p+axis*(right*rightGain-left*leftGain)*row.w*amount*border;
        }
        """)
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

    static func preparePreview(in context: CIContext) {
        try? PajiThinFaceRenderer.prewarm()
        try? PajiHeadFrameRenderer.prewarm()
        let bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
        let points = [CGPoint(x: 0.14, y: 0.22), CGPoint(x: 0.23, y: 0.62),
                      CGPoint(x: 0.48, y: 0.82), CGPoint(x: 0.73, y: 0.65), CGPoint(x: 0.81, y: 0.19)]
        let face = ModelBeautyAnalysis.Face(left: points[0], right: points[4], chin: points[2],
            leftEye: CGPoint(x: 0.32, y: 0.32), rightEye: CGPoint(x: 0.64, y: 0.31),
            contour: .init(boundary: points, jawLeft: points[1], jawRight: points[3], mouth: CGPoint(x: 0.51, y: 0.61)))
        guard let image = CIFilter(name: "CICheckerboardGenerator", parameters: ["inputWidth": 4])?
            .outputImage?.cropped(to: bounds) else { return }
        let rendered = apply(image, beauty: BeautyParams(smooth: 1, slimFace: 1),
                             analysis: .init(faces: [face], texture: nil), version: 6)
        _ = context.createCGImage(rendered, from: bounds)
    }

    static func apply(_ image: CIImage, beauty: BeautyParams, analysis: ModelBeautyAnalysis, version: Int = 1) -> CIImage {
        let bounds = image.extent
        guard !bounds.isEmpty, !bounds.isInfinite else { return image }
        if version >= 3 { return applyContourBeauty(image, beauty: beauty, analysis: analysis, version: version) }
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

    private static func applyContourBeauty(_ image: CIImage, beauty: BeautyParams,
                                           analysis: ModelBeautyAnalysis, version: Int) -> CIImage {
        let bounds = image.extent
        var result = image
        if beauty.brighten > 0, let color = analysis.averageTexture, let kernel = flatLift {
            let channels = Array(color)
            let prediction = CIVector(x: CGFloat(channels[0])/255, y: CGFloat(channels[1])/255, z: CGFloat(channels[2])/255)
            result = kernel.apply(extent: bounds, arguments: [result, prediction, min(1, beauty.brighten)]) ?? result
        }
        guard beauty.needsFaceGeometry else { return result }
        func pixel(_ p: CGPoint) -> CGPoint {
            CGPoint(x: bounds.minX + p.x*bounds.width, y: bounds.maxY - p.y*bounds.height)
        }
        let mainShapeIndex = analysis.faces.indices.filter { analysis.faces[$0].shape != nil }.max {
            let a = analysis.faces[$0].contour?.bounds ?? .zero, b = analysis.faces[$1].contour?.bounds ?? .zero
            return a.width*a.height < b.width*b.height
        }
        for (index, face) in analysis.faces.enumerated() {
            guard let contour = face.contour else { continue }
            let r = contour.bounds
            var gain = face.gain
            if version >= 6 {
                let margin = min(r.minX, r.minY, 1-r.maxX, 1-r.maxY)
                let inside = min(1, max(0, (margin+0.025)/0.085))
                let size = min(1, max(0, (0.90-max(r.width, r.height))/0.16))
                let visible = min(inside, size)
                gain *= visible*visible*(3-2*visible)
            }
            guard gain > 0.001 else { continue }
            let eye1 = pixel(face.leftEye), eye2 = pixel(face.rightEye)
            let left = pixel(face.left), right = pixel(face.right), chin = pixel(face.chin)
            let mouth = pixel(contour.mouth)
            let eyeSpan = hypot(eye2.x-eye1.x, eye2.y-eye1.y)
            let width = hypot(right.x-left.x, right.y-left.y)
            guard width > 6, eyeSpan > 3 else { continue }

            if beauty.smooth > 0 {
                let size = ModelBeautyAnalysis.Face.Contour.maskSize
                let target = CGRect(x: bounds.minX + r.minX*bounds.width,
                                    y: bounds.maxY - r.maxY*bounds.height,
                                    width: r.width*bounds.width, height: r.height*bounds.height)
                let roi = target.integral.intersection(bounds)
                if !roi.isEmpty {
                    let mask = CIImage(bitmapData: contour.mask, bytesPerRow: size, size: CGSize(width: size, height: size),
                                       format: .R8, colorSpace: nil)
                        .transformed(by: CGAffineTransform(scaleX: target.width/CGFloat(size), y: target.height/CGFloat(size)))
                        .transformed(by: CGAffineTransform(translationX: target.minX, y: target.minY))
                    let eyes = CIVector(x: eye1.x, y: eye1.y, z: eye2.x, w: eye2.y)
                    let lips = CIVector(x: mouth.x, y: mouth.y, z: max(1, eyeSpan*0.47), w: max(1, width*0.095))
                    let eyeRadius = max(1, eyeSpan*0.32)
                    let clamped = result.clampedToExtent()
                    let softened = clamped.applyingFilter("CIGaussianBlur", parameters: [
                        kCIInputRadiusKey: max(0.8, min(26, width*0.022))])
                    let amount = min(1, beauty.smooth)*Float(gain)
                    let patch: CIImage?
                    if version >= 4 {
                        let fine = clamped.applyingFilter("CIGaussianBlur", parameters: [
                            kCIInputRadiusKey: max(0.6, min(9, width*0.006))])
                        patch = frequencySmooth?.apply(extent: roi, arguments: [
                            result, fine, softened, mask, eyes, lips, eyeRadius, amount])
                    } else {
                        patch = contourSmooth?.apply(extent: roi, arguments: [
                            result, softened, mask, eyes, lips, CIVector(x: eyeRadius, y: eyeRadius), amount])
                    }
                    if let patch { result = patch.composited(over: result) }
                }
            }

            if beauty.slimFace > 0, version >= 4 {
                let outline = (version >= 5 ? contour.jawBoundary : contour.boundary).map(pixel)
                if let mesh = FaceSlimMesh.make(boundary: outline, chin: chin, eyes: (eye1, eye2),
                                                mouth: version >= 5 ? mouth : nil),
                   let kernel = meshWarp {
                    let roi = CGRect(x: bounds.minX+r.minX*bounds.width, y: bounds.maxY-r.maxY*bounds.height,
                                     width: r.width*bounds.width, height: r.height*bounds.height)
                        .insetBy(dx: -mesh.padding-2, dy: -mesh.padding-2).integral.intersection(bounds)
                    guard !roi.isEmpty else { continue }
                    let basis = CIVector(x: mesh.axis.x, y: mesh.axis.y, z: chin.x, w: chin.y)
                    let region = CIVector(x: mesh.top, y: mesh.step, z: mesh.padding, w: mesh.width)
                    var arguments: [Any] = [basis, region]
                    arguments += mesh.rows.map { CIVector(x: $0.left, y: $0.center, z: $0.right, w: $0.gain) }
                    arguments.append(CIVector(x: mesh.profile, y: mesh.mouth.x, z: mesh.mouth.y, w: width*0.10))
                    let safe = version >= 6 ? CIVector(x: bounds.minX, y: bounds.minY, z: bounds.maxX, w: bounds.maxY)
                        : CIVector(x: 0, y: 0, z: 0, w: 0)
                    arguments.append(safe)
                    arguments.append(min(1, beauty.slimFace)*Float(gain))
                    arguments.append(version >= 8 ? Float(1) : Float(0))
                    let border = mesh.width*0.045+2
                    if let patch = kernel.apply(extent: roi, roiCallback: { _, rect in rect.insetBy(dx: -border, dy: -border) },
                                                image: version >= 6 ? result : result.clampedToExtent(), arguments: arguments) {
                        result = patch.composited(over: result)
                    }
                }
            } else if beauty.slimFace > 0, let kernel = contourWarp {
                let axis = CGPoint(x: (eye2.x-eye1.x)/eyeSpan, y: (eye2.y-eye1.y)/eyeSpan)
                let jawLeft = pixel(contour.jawLeft), jawRight = pixel(contour.jawRight)
                // A profile collapses the far-side jaw toward the chin. Use
                // each side's actual span to avoid pulling invisible features.
                let leftSpan = max(0, (chin.x-jawLeft.x)*axis.x + (chin.y-jawLeft.y)*axis.y)
                let rightSpan = max(0, (jawRight.x-chin.x)*axis.x + (jawRight.y-chin.y)*axis.y)
                let radius = max(3, width*0.21)
                let leftAmount = min(width*0.048, leftSpan*0.17)*CGFloat(min(1, beauty.slimFace))
                let rightAmount = min(width*0.048, rightSpan*0.17)*CGFloat(min(1, beauty.slimFace))
                let chinRadius = width*0.18
                let roi = CGRect(x: min(jawLeft.x, jawRight.x, chin.x), y: min(jawLeft.y, jawRight.y, chin.y),
                                 width: max(jawLeft.x, jawRight.x, chin.x) - min(jawLeft.x, jawRight.x, chin.x),
                                 height: max(jawLeft.y, jawRight.y, chin.y) - min(jawLeft.y, jawRight.y, chin.y))
                    .insetBy(dx: -radius-2, dy: -radius-2).integral.intersection(bounds)
                guard !roi.isEmpty else { continue }
                let jaw = CIVector(x: jawLeft.x, y: jawLeft.y, z: jawRight.x, w: jawRight.y)
                let basis = CIVector(x: axis.x, y: axis.y, z: chin.x, w: chin.y)
                let widths = CIVector(x: radius, y: radius, z: leftAmount, w: rightAmount)
                let taper = min(1, min(leftSpan, rightSpan)/(width*0.20))*CGFloat(min(1, beauty.slimFace))*0.10
                let limits = CIVector(x: chinRadius, y: taper, z: width*0.1, w: width*0.13)
                if let patch = kernel.apply(extent: roi, roiCallback: { _, rect in rect.insetBy(dx: -radius, dy: -radius) },
                                            image: result.clampedToExtent(),
                                            arguments: [jaw, basis, widths, limits, CIVector(x: mouth.x, y: mouth.y)]) {
                    result = patch.composited(over: result)
                }
            }
            if version >= 8, index == mainShapeIndex, let shape = face.shape,
               beauty.thinFace > 0 || beauty.headFrame > 0 {
                let size = bounds.size
                let points = shape.points282.map { CGPoint(x: $0.x*size.width, y: $0.y*size.height) }
                let axis = CGVector(dx: (face.rightEye.x-face.leftEye.x)*size.width,
                                    dy: (face.rightEye.y-face.leftEye.y)*size.height)
                let fade = max(1, eyeSpan*0.08)
                let eyeCenter = CGPoint(x: (face.leftEye.x+face.rightEye.x)*0.5,
                                        y: (face.leftEye.y+face.rightEye.y)*0.5)
                let eyeToChin = abs((face.chin.x-eyeCenter.x)*size.width*(-axis.dy/eyeSpan) +
                                    (face.chin.y-eyeCenter.y)*size.height*(axis.dx/eyeSpan))
                // Let the upper neck follow the jaw. Pinning the entire chin
                // plane detached it from the narrowed face in real photographs.
                let anchorOffset = version >= 10 ? max(eyeSpan*0.6,eyeToChin*0.35) : 0
                if beauty.thinFace > 0,
                   let mesh = PajiThinFaceGeometry.make(points282: points,
                       yaw: CGFloat(PajiThinFaceGeometry.yawClamp(sdkYawDegrees: shape.sdkYawDegrees)),
                       strength: min(1, beauty.thinFace)*Float(gain), size: size,
                       contourMode: version >= 11 ? .naturalJaw : .recovered) {
                    let calibrated = version >= 10 ? FaceShapeSafety.limitingChinSharpening(mesh,
                        maximumReductionDegrees: 5*min(1,beauty.thinFace)*Float(gain)) : mesh
                    let neck = PajiThinFaceRenderer.NeckProtection(chin: face.chin, eyeAxis: axis, fadePixels: fade,
                        anchorOffsetPixels: anchorOffset,
                        transition: version >= 10 ? .bounded(maximumGradient: 0.45) :
                            version >= 9 ? .adaptive(maximumGradient: 0.45) : .legacy)
                    do { result = try PajiThinFaceRenderer.apply(result, mesh: calibrated, neck: neck) }
                    catch { NSLog("Thin-face rendering failed: %@", error.localizedDescription) }
                }
                if beauty.headFrame > 0,
                   let mesh = PajiHeadFrameGeometry.make(points106: Array(points.prefix(106)), size: size,
                       sdkYawDegrees: shape.sdkYawDegrees, sdkRollDegrees: shape.sdkRollDegrees,
                       strength: min(1, beauty.headFrame)*Float(gain)) {
                    let neck = PajiHeadFrameRenderer.NeckProtection(chin: face.chin, eyeAxis: axis, fadePixels: Float(fade),
                        anchorOffsetPixels: Float(anchorOffset),
                        transition: version >= 10 ? .bounded(maximumGradient: 0.45) :
                            version >= 9 ? .adaptive(maximumGradient: 0.45) : .legacy)
                    do { result = try PajiHeadFrameRenderer.apply(result, mesh: mesh,
                        strength: min(1, beauty.headFrame)*Float(gain), neck: neck) }
                    catch { NSLog("Head-frame rendering failed: %@", error.localizedDescription) }
                }
            }
        }
        return result.cropped(to: bounds)
    }
}
