import CoreImage
import CoreVideo
import Foundation

/// One in-flight inference, no frame backlog. A result is discarded after a
/// crop/enable change or when it is too old to safely apply to moving faces.
final class ModelBeautyPreviewWorker: @unchecked Sendable {
    private struct Key: Equatable {
        let aspect: Float?
        let epoch: UInt64
        let version: Int?
        let needsFace: Bool
        let needsTexture: Bool
    }
    private let lock = NSLock()
    private let queue = DispatchQueue(label:"com.okmoment.model-beauty",qos:.utility)
    private var key: Key?
    private var generation = 0
    private var busy = false
    private var nextDeadline = 0.0
    private var cached: ModelBeautyAnalysis?
    private var capturedAt = 0.0
    private var latestFrame: UInt64 = 0

    func invalidate() {
        lock.lock(); generation += 1; key = nil; cached = nil; lock.unlock()
    }
    func request(source: CIImage, retaining buffer: CVPixelBuffer,
                 frameID: UInt64, epoch:UInt64 = 0,recipe: CameraRecipe, stack: EditStack) -> ModelBeautyAnalysis? {
        let active = stack.modelBeautyVersion != nil
        let current = Key(aspect:stack.tweaks["cropAspect"],epoch:epoch,version:stack.modelBeautyVersion,
                          needsFace:stack.beauty.smooth > 0 || stack.beauty.slimFace > 0,
                          needsTexture:stack.beauty.brighten > 0)
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        if !active || (!current.needsFace && !current.needsTexture) {
            if key != nil { generation += 1; key = nil; cached = nil }
            lock.unlock(); return nil
        }
        if key != current { generation += 1; key = current; cached = nil; nextDeadline = 0 }
        let result = now - capturedAt < 2.0 ? cached : nil
        guard !busy, frameID != latestFrame, now >= nextDeadline else { lock.unlock(); return result }
        busy = true; latestFrame = frameID; nextDeadline = now + 0.5
        let ticket = generation
        lock.unlock()
        queue.async { [self] in
            let input = ImagePipeline.shared.beautySource(source,recipe:recipe,stack:stack,quality:.preview)
            let output: ModelBeautyAnalysis?
            do { output = try ModelBeautyAnalyzer.shared.analyze(input,beauty:stack.beauty,preview:true) }
            catch { NSLog("Model beauty preview analysis failed: %@",error.localizedDescription); output = nil }
            withExtendedLifetime(buffer) {}
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--viewfinder-diagnostics") {
                let elapsed = ProcessInfo.processInfo.systemUptime - now
                print("OK_BEAUTY analysis_ms=\(Int(elapsed*1000)) faces=\(output?.faces.count ?? 0) texture=\(output?.texture == nil ? 0 : 1)")
                fflush(stdout)
            }
            #endif
            lock.lock()
            if ticket == generation {
                let previous = now - capturedAt < 2 ? cached : nil
                cached = output?.stabilized(previous:previous)
                capturedAt = now
            }
            busy = false
            lock.unlock()
        }
        return result
    }
}
