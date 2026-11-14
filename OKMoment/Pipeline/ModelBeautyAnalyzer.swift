import CoreImage
import CoreML
import Foundation

struct ModelBeautyAnalysis: Sendable {
    struct Face: Sendable {
        // Top-left normalized coordinates in the cropped image.
        let left: CGPoint; let right: CGPoint; let chin: CGPoint
        let leftEye: CGPoint; let rightEye: CGPoint
    }
    let faces: [Face]
    /// Packed RGBA8 texture in top-to-bottom row order, 288×384.
    let texture: Data?
    /// Computed once per inference so each preview frame can use a flat model
    /// prediction without repeatedly reducing a large texture on the GPU.
    let averageTexture: Data?

    init(faces: [Face], texture: Data?) {
        self.faces = faces
        self.texture = texture
        guard let texture, texture.count == 288*384*4 else { averageTexture = nil; return }
        let sums = texture.withUnsafeBytes { bytes -> (Int, Int, Int) in
            let p = bytes.bindMemory(to: UInt8.self)
            var r = 0, g = 0, b = 0
            for i in stride(from:0,to:p.count,by:4) { r += Int(p[i]); g += Int(p[i+1]); b += Int(p[i+2]) }
            return (r,g,b)
        }
        let n = 288*384
        averageTexture = Data([UInt8((sums.0+n/2)/n),UInt8((sums.1+n/2)/n),UInt8((sums.2+n/2)/n),255])
    }

    /// Smooth only nearby face matches. Large motion or a new face takes the
    /// new position immediately, so a previous subject cannot pull it back.
    func stabilized(previous: ModelBeautyAnalysis?) -> ModelBeautyAnalysis {
        guard let previous else { return self }
        var available = Array(previous.faces.indices)
        let adjusted = faces.map { face -> Face in
            let center = CGPoint(x:(face.left.x+face.right.x)/2,y:(face.left.y+face.right.y)/2)
            guard let match = available.min(by:{ a,b in
                let ca=previous.faces[a],cb=previous.faces[b]
                let da=hypot((ca.left.x+ca.right.x)/2-center.x,(ca.left.y+ca.right.y)/2-center.y)
                let db=hypot((cb.left.x+cb.right.x)/2-center.x,(cb.left.y+cb.right.y)/2-center.y)
                return da < db
            }) else { return face }
            let old = previous.faces[match]
            let distance = hypot((old.left.x+old.right.x)/2-center.x,(old.left.y+old.right.y)/2-center.y)
            guard distance < 0.04 else { return face }
            available.removeAll { $0 == match }
            func blend(_ a:CGPoint,_ b:CGPoint) -> CGPoint { CGPoint(x:a.x*0.3+b.x*0.7,y:a.y*0.3+b.y*0.7) }
            return Face(left:blend(old.left,face.left),right:blend(old.right,face.right),
                        chin:blend(old.chin,face.chin),leftEye:blend(old.leftEye,face.leftEye),
                        rightEye:blend(old.rightEye,face.rightEye))
        }
        return ModelBeautyAnalysis(faces:adjusted,texture:texture)
    }
}

/// Serializes access to model instances. Preview calls run on a utility queue;
/// still export calls run off the main thread via RenderWorker.
final class ModelBeautyAnalyzer: @unchecked Sendable {
    static let shared = ModelBeautyAnalyzer()
    private let lock = NSLock()
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private lazy var context = CIContext(options: [.workingColorSpace: colorSpace,
                                                    .outputColorSpace: colorSpace,
                                                    .cacheIntermediates: false])
    private var detector: FaceDetectionModel?
    private var videoAlign: FaceAlignmentModel?
    private var stillAlign: FaceAlignmentModel?
    private var touliang: TouliangModel?
    private let bundle: Bundle
    enum Failure: Error { case invalidImage }

    init(bundle: Bundle = .main) { self.bundle = bundle }

    func analyze(_ image: CIImage, beauty: BeautyParams, preview: Bool) throws -> ModelBeautyAnalysis {
        lock.lock(); defer { lock.unlock() }
        let extent = image.extent.integral
        guard !extent.isEmpty, !extent.isInfinite, extent.width.isFinite, extent.height.isFinite else { throw Failure.invalidImage }
        let scale = min(1, 640 / max(extent.width, extent.height))
        let width = max(2, Int((extent.width * scale).rounded()))
        let height = max(2, Int((extent.height * scale).rounded()))
        let transform = CGAffineTransform(translationX:-extent.minX, y:-extent.minY)
            .concatenating(CGAffineTransform(scaleX:CGFloat(width)/extent.width, y:CGFloat(height)/extent.height))
        let scaled = image.transformed(by:transform)
        var rgba = [UInt8](repeating:0, count:width * height * 4)
        context.render(scaled, toBitmap:&rgba, rowBytes:width * 4,
                       bounds:CGRect(x:0,y:0,width:width,height:height), format:.RGBA8, colorSpace:colorSpace)
        // Camera JPEG/video is opaque. Opaque pixels prevent accidental model
        // inputs from carrying premultiplied transparent color.
        for i in stride(from:3, to:rgba.count, by:4) { rgba[i] = 255 }
        var faces: [ModelBeautyAnalysis.Face] = []
        if beauty.smooth > 0 || beauty.slimFace > 0 {
            if detector == nil { detector = try FaceDetectionModel(bundle:bundle) }
            let prepared = try FaceDetectionInput.prepare(rgba:rgba, width:width, height:height)
            let input = try MLMultiArray(shape:[1,1,640,640], dataType:.float32)
            let inputPtr = input.dataPointer.assumingMemoryBound(to:Float.self)
            for i in prepared.pixels.indices { inputPtr[i] = prepared.pixels[i] }
            let boxes = try detector!.predict(prepared:input, geometry:prepared.geometry)
            if preview, videoAlign == nil { videoAlign = try FaceAlignmentModel(variant:.video,bundle:bundle) }
            if !preview, stillAlign == nil { stillAlign = try FaceAlignmentModel(variant:.advanced,bundle:bundle) }
            let alignment = preview ? videoAlign! : stillAlign!
            var gray = [UInt8](repeating:0, count:width * height)
            for i in gray.indices {
                let j = i*4
                gray[i] = UInt8((0.299 * Double(rgba[j]) + 0.587 * Double(rgba[j+1]) + 0.114 * Double(rgba[j+2])).rounded())
            }
            for box in boxes.prefix(3) where box.score >= 0.5 {
                guard let crop = FaceAlignmentInput.prepare(gray:gray,width:width,height:height,face:box) else { continue }
                let result = try alignment.predict(normalizedCrop:crop.tensor,transform:crop.transform)
                guard result.faceScore > 1, result.points.count >= 106 else { continue }
                let points = result.points
                let left = points[4], right = points[28], chin = points[16]
                let le = points[104], re = points[105]
                let bw = box.x2-box.x1, bh = box.y2-box.y1
                func valid(_ p: FaceAlignmentModel.Point) -> Bool {
                    p.x >= box.x1-bw*0.35 && p.x <= box.x2+bw*0.35 &&
                    p.y >= box.y1-bh*0.35 && p.y <= box.y2+bh*0.35
                }
                guard [left,right,chin,le,re].allSatisfy(valid), right.x-left.x > bw*0.2,
                      chin.y > min(le.y,re.y), abs(re.x-le.x) > bw*0.08 else { continue }
                func normalize(_ p: FaceAlignmentModel.Point) -> CGPoint {
                    CGPoint(x:CGFloat(p.x)/CGFloat(width),y:CGFloat(p.y)/CGFloat(height))
                }
                faces.append(.init(left:normalize(left),right:normalize(right),chin:normalize(chin),
                                   leftEye:normalize(le),rightEye:normalize(re)))
            }
        }
        var texture: Data?
        if beauty.brighten > 0 {
            if touliang == nil { touliang = try TouliangModel(bundle:bundle) }
            let raster = try TouliangRaster.Image(width:width,height:height,rgba:rgba)
            let raw = try touliang!.predict(TouliangRaster.prepare(raster))
            let n = 288 * 384
            var bytes = [UInt8](repeating:255,count:n*4)
            for i in 0..<n { for c in 0..<3 {
                bytes[i*4+c] = UInt8((max(0,min(1,raw[c*n+i]))*255).rounded(.toNearestOrEven))
            } }
            texture = Data(bytes)
        }
        return ModelBeautyAnalysis(faces:faces,texture:texture)
    }
}
