import CoreImage
import CoreVideo
import Foundation

/// One in-flight inference. Geometry updates more often than image-wide tone.
final class ModelBeautyPreviewWorker: @unchecked Sendable {
    private struct Key: Equatable {
        let aspect: Float?
        let epoch: UInt64
        let version: Int
    }
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.okmoment.model-beauty", qos: .utility)
    private let empty = ModelBeautyAnalysis(faces: [], texture: nil)
    private var key: Key?
    private var generation = 0
    private var busy = false
    private var needsFace = false
    private var needsTone = false
    private var needsShape = false
    private var nextFace = 0.0
    private var nextTone = 0.0
    private var previous = ModelBeautyAnalysis(faces: [], texture: nil)
    private var target = ModelBeautyAnalysis(faces: [], texture: nil)
    private var changedAt = 0.0
    private var lastFaceAt = 0.0
    private var misses = 0
    private var latestFrame: UInt64?

    func invalidate() {
        lock.lock(); defer { lock.unlock() }
        reset(to: nil)
    }

    private func reset(to key: Key?) {
        self.key = key
        generation += 1
        previous = empty; target = empty
        needsFace = false; needsTone = false; needsShape = false
        nextFace = 0; nextTone = 0
        misses = 0; lastFaceAt = 0
        latestFrame = nil
    }

    private func display(at now: TimeInterval) -> ModelBeautyAnalysis {
        let t = min(1, max(0, (now-changedAt)/0.18))
        let result = target.transitioning(from: previous, fraction: t*t*(3-2*t))
        let age = now - lastFaceAt
        if age > 0.62, !result.faces.isEmpty {
            return result.withoutFaces().transitioning(from: result, fraction: min(1, (age-0.62)/0.16))
        }
        return result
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
        let shape = version >= 8 && (stack.beauty.thinFace > 0 || stack.beauty.headFrame > 0)
        if face != needsFace || tone != needsTone || shape != needsShape {
            generation += 1
            target = target.configured(faces: face, texture: tone)
            previous = previous.configured(faces: face, texture: tone)
            if face && (!needsFace || shape != needsShape) { nextFace = 0; misses = 0 }
            if tone && !needsTone { nextTone = 0 }
            needsFace = face; needsTone = tone; needsShape = shape
        }
        let result = display(at: now)
        let analyzeFace = face && now >= nextFace
        let analyzeTone = tone && now >= nextTone
        guard !busy, frameID != latestFrame, analyzeFace || analyzeTone else {
            lock.unlock(); return result
        }
        busy = true
        latestFrame = frameID
        if analyzeFace { nextFace = now+0.20 }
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
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--viewfinder-diagnostics") {
                print("OK_BEAUTY analysis_ms=\(Int(elapsed*1000)) faces=\(output?.faces.count ?? 0) texture=\(output?.texture == nil ? 0 : 1) facePass=\(analyzeFace)")
                fflush(stdout)
            }
            #endif
            lock.lock()
            if ticket == generation {
                var observed: [ModelBeautyAnalysis.Face]?
                if analyzeFace {
                    let faces = output?.faces ?? []
                    misses = faces.isEmpty ? min(2, misses+1) : 0
                    if misses != 1 {
                        if version >= 6, let output, !faces.isEmpty {
                            observed = output.stabilizingLiveGeometry(previous: target,
                                interval: lastFaceAt > 0 ? now-lastFaceAt : 0.2,
                                slimStrength: max(params.slimFace, params.thinFace, params.headFrame)).faces
                        } else { observed = faces }
                    }
                    if !faces.isEmpty { lastFaceAt = now }
                    nextFace = max(nextFace, now+min(0.65, elapsed*1.8))
                }
                let tone = analyzeTone ? output : nil
                if observed != nil || tone?.averageTexture != nil {
                    previous = display(at: completed)
                    target = target.updating(faces: observed, tone: tone)
                    changedAt = completed
                }
            }
            busy = false
            lock.unlock()
        }
        return result
    }
}
