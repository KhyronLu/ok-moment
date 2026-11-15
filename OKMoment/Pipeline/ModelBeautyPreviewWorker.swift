import CoreImage
import CoreVideo
import Foundation

/// One in-flight inference. Geometry and image-wide tone keep separate clocks.
final class ModelBeautyPreviewWorker: @unchecked Sendable {
    private struct Key: Equatable {
        let aspect: Float?
        let epoch: UInt64
        let version: Int
    }
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.okmoment.model-beauty", qos: .utility)
    private var key: Key?
    private var generation = 0
    private var busy = false
    private var needsFace = false
    private var needsTone = false
    private var needsShape = false
    private var nextFace = 0.0
    private var nextTone = 0.0
    private var latestFrame: UInt64?
    private var timeline = ModelBeautyPreviewTimeline()

    func invalidate() {
        lock.lock(); defer { lock.unlock() }
        reset(to: nil)
    }

    private func reset(to key: Key?) {
        self.key = key
        generation += 1
        timeline.reset()
        needsFace = false; needsTone = false; needsShape = false
        nextFace = 0; nextTone = 0
        latestFrame = nil
    }

    private var faceInterval: TimeInterval {
        guard timeline.hasFace else { return 0.20 }
        let motion = min(1,max(0,(Double(timeline.geometryMotion)-0.35)/0.65))
        return 0.12+(0.075-0.12)*motion
    }

    func request(source: CIImage, retaining buffer: CVPixelBuffer,
                 frameID: UInt64, epoch: UInt64 = 0, recipe: CameraRecipe, stack: EditStack) -> ModelBeautyAnalysis? {
        let face = stack.beauty.needsFaceGeometry
        let tone = stack.beauty.brighten > 0
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        guard let version = stack.modelBeautyVersion, face || tone else {
            if key != nil { reset(to: nil) }
            lock.unlock(); return nil
        }
        let current = Key(aspect: stack.tweaks["cropAspect"], epoch: epoch, version: version)
        if key != current { reset(to: current) }
        let shape = version >= 11 ? face : version >= 8 && (stack.beauty.thinFace > 0 || stack.beauty.headFrame > 0)
        if face != needsFace || tone != needsTone || shape != needsShape {
            generation += 1
            if shape != needsShape { timeline.reset() }
            timeline.configure(faces: face, tone: tone)
            if face && (!needsFace || shape != needsShape) { nextFace = 0 }
            if tone && !needsTone { nextTone = 0 }
            needsFace = face; needsTone = tone; needsShape = shape
        }
        let result = timeline.analysis(at: now)
        let analyzeTone = tone && now >= nextTone
        let analyzeFace = face && (now >= nextFace || (analyzeTone && nextFace-now < 0.025))
        guard !busy, frameID != latestFrame, analyzeFace || analyzeTone else {
            lock.unlock(); return result
        }
        busy = true
        latestFrame = frameID
        if analyzeFace { nextFace = now+faceInterval }
        if analyzeTone { nextTone = now+0.75 }
        let ticket = generation
        let params = BeautyParams(smooth: analyzeFace ? stack.beauty.smooth : 0,
                                  slimFace: analyzeFace ? stack.beauty.slimFace : 0,
                                  brighten: analyzeTone ? stack.beauty.brighten : 0,
                                  thinFace: analyzeFace ? stack.beauty.thinFace : 0,
                                  headFrame: analyzeFace ? stack.beauty.headFrame : 0)
        lock.unlock()
        queue.async { [self] in
            let input = ImagePipeline.shared.beautySource(source, recipe: recipe, stack: stack,
                                                         quality: stack.usesContourBeauty ? .full : .preview)
            let output: ModelBeautyAnalysis?
            do {
                output = try autoreleasepool {
                    try ModelBeautyAnalyzer.live.analyze(input, beauty: params, preview: true, version: version)
                }
            } catch {
                NSLog("Model beauty preview analysis failed: %@", error.localizedDescription)
                output = nil
            }
            withExtendedLifetime(buffer) {}
            let completed = ProcessInfo.processInfo.systemUptime
            let elapsed = completed-now
            lock.lock()
            if ticket == generation {
                timeline.receive(faces: analyzeFace ? output?.faces ?? [] : nil,
                    tone: analyzeTone ? output : nil, sourceAt: now, completedAt: completed,
                    strength: max(params.slimFace, params.thinFace, params.headFrame),
                    imageAspect: input.extent.width/max(1,input.extent.height))
                if analyzeFace {
                    // Respect actual inference cost, keeping one request in
                    // flight and dropping missed deadlines instead of queuing.
                    nextFace = max(nextFace, now+max(faceInterval,min(0.65,elapsed*2.5)))
                }
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--viewfinder-diagnostics") {
                print("OK_BEAUTY analysis_ms=\(Int(elapsed*1000)) faces=\(output?.faces.count ?? 0) texture=\(output?.texture == nil ? 0 : 1) facePass=\(analyzeFace) motion=\(timeline.geometryMotion)")
                fflush(stdout)
            }
            #endif
            busy = false
            lock.unlock()
        }
        return result
    }
}
