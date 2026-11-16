import CoreImage
import CoreML
import Foundation

struct ModelBeautyAnalysis: Sendable {
    struct Face: Sendable {
        // Top-left normalized coordinates in the cropped image.
        let left: CGPoint; let right: CGPoint; let chin: CGPoint
        let leftEye: CGPoint; let rightEye: CGPoint
        let contour: Contour?
        let gain: CGFloat
        let shape: ShapeGeometry?

        struct ShapeGeometry: Sendable {
            /// Top-left normalized SDK282. Restore image pixels before Pose fitting.
            let points282: [CGPoint]
            let sdkYawDegrees: Float
            let sdkRollDegrees: Float
            let sdkPitchDegrees: Float

            init(points282: [CGPoint], sdkYawDegrees: Float, sdkRollDegrees: Float, sdkPitchDegrees: Float = 0) {
                self.points282 = points282
                self.sdkYawDegrees = sdkYawDegrees
                self.sdkRollDegrees = sdkRollDegrees
                self.sdkPitchDegrees = sdkPitchDegrees
            }

            fileprivate func moving(from old: Self, fraction: CGFloat) -> Self {
                guard points282.count == old.points282.count else { return self }
                return Self(points282: zip(old.points282, points282).map { a, b in
                    CGPoint(x: a.x+(b.x-a.x)*fraction, y: a.y+(b.y-a.y)*fraction)
                }, sdkYawDegrees: old.sdkYawDegrees+(sdkYawDegrees-old.sdkYawDegrees)*Float(fraction),
                   sdkRollDegrees: old.sdkRollDegrees+(sdkRollDegrees-old.sdkRollDegrees)*Float(fraction),
                   sdkPitchDegrees: old.sdkPitchDegrees+(sdkPitchDegrees-old.sdkPitchDegrees)*Float(fraction))
            }
        }

        struct Contour: Sendable {
            let boundary: [CGPoint]
            let jawLeft: CGPoint
            let jawRight: CGPoint
            let mouth: CGPoint
            let bounds: CGRect
            let mask: Data
            let jawBoundary: [CGPoint]
            static let maskSize = 96

            init?(boundary: [CGPoint], jawLeft: CGPoint, jawRight: CGPoint, mouth: CGPoint,
                  jawBoundary: [CGPoint]? = nil) {
                guard boundary.count >= 3, let minX = boundary.map(\.x).min(),
                      let maxX = boundary.map(\.x).max(), let minY = boundary.map(\.y).min(),
                      let maxY = boundary.map(\.y).max(), maxX - minX > 0.01, maxY - minY > 0.01 else { return nil }
                self.boundary = boundary
                self.jawLeft = jawLeft
                self.jawRight = jawRight
                self.mouth = mouth
                self.jawBoundary = jawBoundary ?? boundary
                bounds = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                let side = Self.maskSize
                let vertices = boundary.map { CGPoint(x: ($0.x - minX) / (maxX - minX),
                                                       y: ($0.y - minY) / (maxY - minY)) }
                let edges = zip(vertices, Array(vertices.dropFirst()) + [vertices[0]]).map { start, end in
                    let dx = end.x - start.x, dy = end.y - start.y
                    return (start, dx, dy, max(0.000001, dx * dx + dy * dy))
                }
                var bytes = [UInt8](repeating: 0, count: side * side)
                for y in 0..<side {
                    for x in 0..<side {
                        let px = (CGFloat(x) + 0.5) / CGFloat(side)
                        let py = (CGFloat(y) + 0.5) / CGFloat(side)
                        var inside = false
                        var distanceSquared: CGFloat = 1
                        for (start, dx, dy, lengthSquared) in edges {
                            let ux = px - start.x, uy = py - start.y
                            if (start.y > py) != (start.y + dy > py), ux < (uy / dy) * dx { inside.toggle() }
                            let t = min(1, max(0, (ux * dx + uy * dy) / lengthSquared))
                            let ex = ux - t * dx, ey = uy - t * dy
                            distanceSquared = min(distanceSquared, ex * ex + ey * ey)
                        }
                        if inside {
                            // Keep the blur footprint inside the skin boundary.
                            let t = min(1, max(0, (sqrt(distanceSquared) - 0.045) / 0.065))
                            bytes[y * side + x] = UInt8((255 * t * t * (3 - 2 * t)).rounded())
                        }
                    }
                }
                mask = Data(bytes)
            }

            fileprivate init(from old: Contour, to new: Contour, fraction: CGFloat) {
                func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                    CGPoint(x: a.x+(b.x-a.x)*fraction, y: a.y+(b.y-a.y)*fraction)
                }
                boundary = old.boundary.count == new.boundary.count
                    ? zip(old.boundary, new.boundary).map(mix) : new.boundary
                jawBoundary = old.jawBoundary.count == new.jawBoundary.count
                    ? zip(old.jawBoundary, new.jawBoundary).map(mix) : new.jawBoundary
                jawLeft = mix(old.jawLeft, new.jawLeft)
                jawRight = mix(old.jawRight, new.jawRight)
                mouth = mix(old.mouth, new.mouth)
                let origin = mix(old.bounds.origin, new.bounds.origin)
                let end = mix(CGPoint(x: old.bounds.maxX, y: old.bounds.maxY), CGPoint(x: new.bounds.maxX, y: new.bounds.maxY))
                bounds = CGRect(origin: origin, size: CGSize(width: end.x-origin.x, height: end.y-origin.y))
                mask = new.mask
            }
        }

        init(left: CGPoint, right: CGPoint, chin: CGPoint, leftEye: CGPoint, rightEye: CGPoint,
             contour: Contour? = nil, gain: CGFloat = 1, shape: ShapeGeometry? = nil) {
            self.left = left
            self.right = right
            self.chin = chin
            self.leftEye = leftEye
            self.rightEye = rightEye
            self.contour = contour
            self.gain = gain
            self.shape = shape
        }

        fileprivate var center: CGPoint { CGPoint(x: (left.x+right.x)/2, y: (left.y+right.y)/2) }
        fileprivate func continues(_ old: Self, aspect: CGFloat) -> Bool {
            func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot((a.x-b.x)*aspect, a.y-b.y) }
            let width = distance(left, right), oldWidth = distance(old.left, old.right)
            return width > 0.02*min(1,aspect) && oldWidth > 0.02*min(1,aspect) &&
                distance(center, old.center) < min(0.15, width*0.6) &&
                (0.65...1.55).contains(width/oldWidth) &&
                (old.contour == nil) == (contour == nil)
        }

        fileprivate func motion(from old: Self, interval: TimeInterval, aspect: CGFloat,
                                beforeOld: Self? = nil, previousInterval: TimeInterval? = nil) -> CGFloat {
            func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot((a.x-b.x)*aspect, a.y-b.y) }
            func ramp(_ value: CGFloat, low: CGFloat, high: CGFloat) -> CGFloat {
                let t = min(1,max(0,(value-low)/(high-low)))
                return t*t*(3-2*t)
            }
            func quantile(_ values: [CGFloat], _ fraction: CGFloat) -> CGFloat {
                let sorted = values.filter(\.isFinite).sorted()
                guard !sorted.isEmpty else { return 0 }
                return sorted[Int(ceil(CGFloat(sorted.count-1)*fraction))]
            }
            let width = max(0.0001,distance(left,right)), dt = CGFloat(interval)
            let anchors = [(old.left,left),(old.right,right),(old.chin,chin),
                           (old.leftEye,leftEye),(old.rightEye,rightEye)]
            let anchorMotion = anchors.reduce(CGFloat(0)) { $0+distance($1.0,$1.1) }/CGFloat(anchors.count)
            var displacement = anchorMotion
            var angleMotion = CGFloat(0)
            if let current = shape, let previous = old.shape,
               current.points282.count >= 106, previous.points282.count >= 106 {
                // A few unstable points cannot trigger the fast path. Motion of
                // the jaw or other shared106 points can, even with fixed eyes.
                let deltas = (0..<106).map { distance(current.points282[$0],previous.points282[$0]) }
                displacement = max(displacement,quantile(deltas,0.90),quantile(Array(deltas.prefix(33)),0.80))
                func angularDelta(_ a: Float, _ b: Float) -> CGFloat {
                    guard a.isFinite, b.isFinite else { return 0 }
                    var delta = (CGFloat(a)-CGFloat(b)).truncatingRemainder(dividingBy:360)
                    if delta > 180 { delta -= 360 }
                    if delta < -180 { delta += 360 }
                    return delta
                }
                let currentAngles = [current.sdkPitchDegrees,current.sdkYawDegrees,current.sdkRollDegrees]
                let previousAngles = [previous.sdkPitchDegrees,previous.sdkYawDegrees,previous.sdkRollDegrees]
                let olderAngles = beforeOld?.shape.map { [$0.sdkPitchDegrees,$0.sdkYawDegrees,$0.sdkRollDegrees] }
                let positionSupportsMotion = ramp(displacement/width/dt,low:0.04,high:0.49) >= 0.35
                for axis in 0..<3 {
                    let delta = angularDelta(currentAngles[axis],previousAngles[axis])
                    var speed = CGFloat(0)
                    if abs(delta) >= 3 || positionSupportsMotion {
                        speed = abs(delta)/dt
                    } else if let olderAngles, let previousInterval,
                              previousInterval.isFinite, previousInterval > 0 {
                        let preceding = angularDelta(previousAngles[axis],olderAngles[axis])
                        // Two same-direction raw increments support a real slow
                        // turn. Alternating sub-degree Pose noise cannot start
                        // a fast-cadence/fast-filter feedback loop on its own.
                        if delta*preceding > 0, abs(delta) >= 0.1, abs(preceding) >= 0.1 {
                            speed = min(abs(delta)/dt,abs(preceding)/CGFloat(previousInterval))
                        }
                    }
                    angleMotion = max(angleMotion,ramp(speed,low:4,high:8))
                }
            }
            return max(ramp(displacement/width/dt,low:0.04,high:0.49),
                       angleMotion)
        }
        fileprivate func atGain(_ value: CGFloat) -> Self {
            Self(left: left, right: right, chin: chin, leftEye: leftEye, rightEye: rightEye,
                 contour: contour, gain: value, shape: shape)
        }

        fileprivate func moving(from old: Face, fraction: CGFloat) -> Face {
            func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                CGPoint(x: a.x+(b.x-a.x)*fraction, y: a.y+(b.y-a.y)*fraction)
            }
            let shape = old.contour.flatMap { start in contour.map { Contour(from: start, to: $0, fraction: fraction) } }
            return Face(left: mix(old.left, left), right: mix(old.right, right), chin: mix(old.chin, chin),
                        leftEye: mix(old.leftEye, leftEye), rightEye: mix(old.rightEye, rightEye),
                        contour: shape ?? contour, gain: old.gain+(gain-old.gain)*fraction,
                        shape: self.shape.map { current in old.shape.map { current.moving(from: $0, fraction: fraction) } ?? current })
        }

        fileprivate func filteringGeometry(from old: Face, fraction: CGFloat) -> Face {
            let moved = moving(from: old, fraction: fraction)
            // The skin mask must describe the filtered outline as well. This
            // runs once per inference, never on the per-frame render path.
            let shape = moved.contour.flatMap {
                Contour(boundary: $0.boundary, jawLeft: $0.jawLeft, jawRight: $0.jawRight,
                        mouth: $0.mouth, jawBoundary: $0.jawBoundary)
            }
            return Face(left: moved.left, right: moved.right, chin: moved.chin,
                        leftEye: moved.leftEye, rightEye: moved.rightEye,
                        contour: shape, gain: gain, shape: moved.shape)
        }
    }
    let faces: [Face]
    /// Packed RGBA8 texture in top-to-bottom row order, 288×384.
    let texture: Data?
    /// Computed once per inference so each preview frame can use a flat model
    /// prediction without repeatedly reducing a large texture on the GPU.
    let averageTexture: Data?

    func withoutFaces() -> Self {
        Self(faces: [], texture: texture, averageTexture: averageTexture)
    }

    func updating(faces: [Face]? = nil, tone: ModelBeautyAnalysis? = nil) -> Self {
        Self(faces: faces ?? self.faces, texture: tone?.texture ?? texture, averageTexture: tone?.averageTexture ?? averageTexture)
    }

    func usingCapturedTone(_ tone: Data) -> Self {
        Self(faces: faces, texture: nil, averageTexture: tone)
    }

    func configured(faces: Bool, texture: Bool) -> Self {
        Self(faces: faces ? self.faces : [], texture: texture ? self.texture : nil,
             averageTexture: texture ? averageTexture : nil)
    }

    /// Filter detector noise before interpolating preview frames. Small motion
    /// gets stronger damping at high slim strength; deliberate motion catches
    /// up quickly. Stills retain the unfiltered, single-image geometry.
    func liveGeometryMotion(previousRaw: Self, interval: TimeInterval, imageAspect: CGFloat = 1,
                            beforePreviousRaw: Self? = nil, previousInterval: TimeInterval? = nil) -> Float {
        let aspect = imageAspect.isFinite && imageAspect > 0 ? imageAspect : 1
        let dt = min(0.5,max(0.01,interval))
        var available = Array(previousRaw.faces.indices)
        var motion = CGFloat(0)
        for face in faces {
            guard let match = available.min(by: {
                hypot((previousRaw.faces[$0].center.x-face.center.x)*aspect,previousRaw.faces[$0].center.y-face.center.y) <
                hypot((previousRaw.faces[$1].center.x-face.center.x)*aspect,previousRaw.faces[$1].center.y-face.center.y)
            }), face.continues(previousRaw.faces[match],aspect:aspect) else { continue }
            available.removeAll { $0 == match }
            let old = previousRaw.faces[match]
            let older = beforePreviousRaw?.faces.min {
                hypot(($0.center.x-old.center.x)*aspect,$0.center.y-old.center.y) <
                hypot(($1.center.x-old.center.x)*aspect,$1.center.y-old.center.y)
            }.flatMap { old.continues($0,aspect:aspect) ? $0 : nil }
            motion = max(motion,face.motion(from:old,interval:dt,aspect:aspect,
                                           beforeOld:older,previousInterval:previousInterval))
        }
        return Float(motion)
    }

    func hasContinuousLiveFace(previous: Self, imageAspect: CGFloat = 1) -> Bool {
        let aspect = imageAspect.isFinite && imageAspect > 0 ? imageAspect : 1
        return faces.contains { face in previous.faces.contains { face.continues($0,aspect:aspect) } }
    }

    func stabilizingLiveGeometry(previous: Self, interval: TimeInterval, slimStrength: Float,
                                 rawPrevious: Self? = nil, imageAspect: CGFloat = 1,
                                 rawBeforePrevious: Self? = nil, previousInterval: TimeInterval? = nil) -> Self {
        var available = Array(previous.faces.indices)
        var rawAvailable = Array((rawPrevious ?? previous).faces.indices)
        let raw = rawPrevious ?? previous
        let aspect = imageAspect.isFinite && imageAspect > 0 ? imageAspect : 1
        let dt = min(0.5, max(0.01, interval))
        let strength = CGFloat(min(1, max(0, slimStrength)))
        let filtered = faces.map { face -> Face in
            guard let match = available.min(by: {
                hypot((previous.faces[$0].center.x-face.center.x)*aspect, previous.faces[$0].center.y-face.center.y) <
                hypot((previous.faces[$1].center.x-face.center.x)*aspect, previous.faces[$1].center.y-face.center.y)
            }) else { return face }
            let old = previous.faces[match]
            guard face.continues(old,aspect:aspect),
                  let rawMatch = rawAvailable.min(by: {
                    hypot((raw.faces[$0].center.x-face.center.x)*aspect,raw.faces[$0].center.y-face.center.y) <
                    hypot((raw.faces[$1].center.x-face.center.x)*aspect,raw.faces[$1].center.y-face.center.y)
                  }), face.continues(raw.faces[rawMatch],aspect:aspect) else { return face }
            available.removeAll { $0 == match }
            rawAvailable.removeAll { $0 == rawMatch }
            let oldRaw = raw.faces[rawMatch]
            let older = rawBeforePrevious?.faces.min {
                hypot(($0.center.x-oldRaw.center.x)*aspect,$0.center.y-oldRaw.center.y) <
                hypot(($1.center.x-oldRaw.center.x)*aspect,$1.center.y-oldRaw.center.y)
            }.flatMap { oldRaw.continues($0,aspect:aspect) ? $0 : nil }
            let moving = face.motion(from:oldRaw,interval:dt,aspect:aspect,
                                     beforeOld:older,previousInterval:previousInterval)
            let stationaryTime = 0.16+0.30*strength
            let time = stationaryTime+(0.04-stationaryTime)*moving
            let fraction = 1-exp(-dt/time)
            return face.filteringGeometry(from: old, fraction: fraction)
        }
        return Self(faces: filtered, texture: texture, averageTexture: averageTexture)
    }

    /// Blend landmark updates on each displayed frame. A single inference is
    /// intentionally sparse; a hard jump to its new mesh makes the jaw flicker.
    func transitioning(from previous: Self, fraction: CGFloat, imageAspect: CGFloat = 1) -> Self {
        guard fraction < 1 else { return self }
        let t = max(0, fraction)
        var available = Array(previous.faces.indices)
        let aspect = imageAspect.isFinite && imageAspect > 0 ? imageAspect : 1
        func distance(_ a: Face, _ b: Face) -> CGFloat { hypot((a.center.x-b.center.x)*aspect, a.center.y-b.center.y) }
        var movingFaces = faces.map { face -> Face in
            if let match = available.min(by: { distance(previous.faces[$0], face) < distance(previous.faces[$1], face) }),
               face.continues(previous.faces[match],aspect:aspect) {
                available.removeAll { $0 == match }
                return face.moving(from: previous.faces[match], fraction: t)
            }
            return face.atGain(t)
        }
        if faces.isEmpty { movingFaces = previous.faces.map { $0.atGain($0.gain*(1-t)) } }
        let tone: Data?
        if let target = averageTexture {
            let start = previous.averageTexture ?? Data([128, 128, 128, 255])
            tone = Data(zip(start, target).map { a, b in UInt8((CGFloat(a) + (CGFloat(b)-CGFloat(a))*t).rounded()) })
        } else { tone = nil }
        return Self(faces: movingFaces, texture: texture, averageTexture: tone)
    }

    private init(faces: [Face], texture: Data?, averageTexture: Data?) {
        self.faces = faces
        self.texture = texture
        self.averageTexture = averageTexture
    }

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
            return face.filteringGeometry(from:old,fraction:0.7)
        }
        return ModelBeautyAnalysis(faces:adjusted,texture:texture)
    }
}

/// Serializes access to model instances. Preview calls run on a utility queue;
/// still export calls run off the main thread via RenderWorker.
final class ModelBeautyAnalyzer: @unchecked Sendable {
    static let shared = ModelBeautyAnalyzer()
    static let live = ModelBeautyAnalyzer()
    private let lock = NSLock()
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private lazy var context = CIContext(options: [.workingColorSpace: colorSpace,
                                                    .outputColorSpace: colorSpace,
                                                    .cacheIntermediates: false,
                                                    .priorityRequestLow: true])
    private var detector: FaceDetectionModel?
    private var videoAlign: FaceAlignmentModel?
    private var stillAlign: FaceAlignmentModel?
    private var touliang: TouliangModel?
    private var pose: FacePoseModel?
    private let bundle: Bundle
    enum Failure: Error { case invalidImage }

    init(bundle: Bundle = .main) { self.bundle = bundle }

    func preparePreviewModels() {
        lock.lock(); defer { lock.unlock() }
        if detector == nil { detector = try? FaceDetectionModel(bundle: bundle) }
        if videoAlign == nil { videoAlign = try? FaceAlignmentModel(variant: .video, bundle: bundle) }
        if stillAlign == nil { stillAlign = try? FaceAlignmentModel(variant: .advanced, bundle: bundle) }
        if touliang == nil { touliang = try? TouliangModel(bundle: bundle) }
        if pose == nil { pose = try? FacePoseModel(bundle: bundle) }
    }

    func analyze(_ image: CIImage, beauty: BeautyParams, preview: Bool, version: Int = 1) throws -> ModelBeautyAnalysis {
        lock.lock(); defer { lock.unlock() }
        let extent = version >= 3 ? image.extent : image.extent.integral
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
        if beauty.needsFaceGeometry {
            if detector == nil { detector = try FaceDetectionModel(bundle:bundle) }
            let prepared = try FaceDetectionInput.prepare(rgba:rgba, width:width, height:height)
            let input = try MLMultiArray(shape:[1,1,640,640], dataType:.float32)
            let inputPtr = input.dataPointer.assumingMemoryBound(to:Float.self)
            for i in prepared.pixels.indices { inputPtr[i] = prepared.pixels[i] }
            let boxes = try detector!.predict(prepared:input, geometry:prepared.geometry)
            // V11 uses the same alignment network in the viewfinder and still
            // pipeline. Measured on the target phone, warm analysis cost was
            // comparable; retaining the student here changed the jaw scale.
            let useVideoAlignment = preview && version < 11
            if useVideoAlignment, videoAlign == nil { videoAlign = try FaceAlignmentModel(variant:.video,bundle:bundle) }
            if !useVideoAlignment, stillAlign == nil { stillAlign = try FaceAlignmentModel(variant:.advanced,bundle:bundle) }
            let alignment = useVideoAlignment ? videoAlign! : stillAlign!
            var gray = [UInt8](repeating:0, count:width * height)
            for i in gray.indices {
                let j = i*4
                gray[i] = UInt8((0.299 * Double(rgba[j]) + 0.587 * Double(rgba[j+1]) + 0.114 * Double(rgba[j+2])).rounded())
            }
            for box in boxes.prefix(3) where box.score >= (version >= 3 ? 0.40 : 0.50) {
                guard let crop = FaceAlignmentInput.prepare(gray:gray,width:width,height:height,face:box) else { continue }
                var result = try alignment.predict(normalizedCrop:crop.tensor,transform:crop.transform)
                guard result.faceScore > 1, result.points.count >= 106 else { continue }
                let bw = box.x2-box.x1, bh = box.y2-box.y1
                func valid(_ p: FaceAlignmentModel.Point) -> Bool {
                    p.x >= box.x1-bw*0.35 && p.x <= box.x2+bw*0.35 &&
                    p.y >= box.y1-bh*0.35 && p.y <= box.y2+bh*0.35
                }
                if version >= 3 {
                    let le = result.points[104], re = result.points[105]
                    let roll = atan2(re.y - le.y, re.x - le.x)
                    if valid(le), valid(re), re.x - le.x > bw * 0.08,
                       (0.087...0.79).contains(abs(roll)),
                       let rotated = FaceAlignmentInput.prepare(gray: gray, width: width, height: height, face: box, roll: roll) {
                        let refined = try alignment.predict(normalizedCrop: rotated.tensor, transform: rotated.transform)
                        if refined.faceScore >= max(2.5, result.faceScore - 0.5),
                           [4, 10, 16, 22, 28, 104, 105].allSatisfy({ valid(refined.points[$0]) }) {
                            result = refined
                        }
                    }
                }
                let points = result.points
                let left = points[4], right = points[28], chin = points[16]
                let le = points[104], re = points[105]
                guard [left,right,chin,le,re].allSatisfy(valid), right.x-left.x > bw*0.2,
                      chin.y > min(le.y,re.y), abs(re.x-le.x) > bw*0.08 else { continue }
                func normalize(_ p: FaceAlignmentModel.Point) -> CGPoint {
                    CGPoint(x:CGFloat(p.x)/CGFloat(width),y:CGFloat(p.y)/CGFloat(height))
                }
                var contour: ModelBeautyAnalysis.Face.Contour?
                var shape: ModelBeautyAnalysis.Face.ShapeGeometry?
                if version >= 11 || (version >= 8 && (beauty.thinFace > 0 || beauty.headFrame > 0)) {
                    if pose == nil { pose = try FacePoseModel(bundle: bundle) }
                    let poseInput = points.prefix(106).map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
                    let prediction = try pose!.predict(points: poseInput)
                    shape = .init(points282: points.map(normalize), sdkYawDegrees: prediction.sdkYawDegrees,
                                  sdkRollDegrees: prediction.sdkRollDegrees, sdkPitchDegrees: prediction.sdkPitchDegrees)
                }
                if version >= 3 {
                    // The public 106-point layout runs along the jaw (0...32),
                    // then closes above the eyes using the outer brow points.
                    let indices = [2, 6, 10, 13, 16, 19, 22, 26, 30, 71, 68, 67, 64]
                    guard result.faceScore >= 2.5,
                          (indices + [84, 90]).allSatisfy({ valid(points[$0]) }) else { continue }
                    let mouth = FaceAlignmentModel.Point(x: (points[84].x + points[90].x) / 2,
                                                         y: (points[84].y + points[90].y) / 2)
                    let denseIndices = Array(2...30) + [71, 68, 67, 64]
                    let dense = version >= 5 && denseIndices.allSatisfy { valid(points[$0]) }
                        ? denseIndices.map { normalize(points[$0]) } : nil
                    contour = .init(boundary: indices.map { normalize(points[$0]) },
                                    jawLeft: normalize(points[10]), jawRight: normalize(points[22]),
                                    mouth: normalize(mouth), jawBoundary: dense)
                }
                faces.append(.init(left:normalize(left),right:normalize(right),chin:normalize(chin),
                                   leftEye:normalize(le),rightEye:normalize(re),contour:contour,shape:shape))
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
