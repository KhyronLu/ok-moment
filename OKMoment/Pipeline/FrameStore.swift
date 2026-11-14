import CoreVideo
import Foundation

/// Holds only the latest frame. The capture queue never waits for the renderer.
final class FrameStore: @unchecked Sendable {
    struct Snapshot {
        let pixelBuffer: CVPixelBuffer
        let frameID: UInt64
        let epoch: UInt64
        let recipe: CameraRecipe
        let stack: EditStack
        let beautyAnalysis: ModelBeautyAnalysis?
    }

    private let lock = NSLock()
    private var pixelBuffer: CVPixelBuffer?
    private var frameID: UInt64 = 0
    private var epoch: UInt64 = 0
    private var recipe: CameraRecipe?
    private var stack: EditStack?
    private var beautyAnalysis: ModelBeautyAnalysis?
    private var beautyStack: EditStack?
    private var beautyTime: TimeInterval = 0

    func updateFrame(_ pixelBuffer: CVPixelBuffer) {
        lock.lock()
        self.pixelBuffer = pixelBuffer
        frameID &+= 1
        lock.unlock()
    }

    func update(recipe: CameraRecipe, stack: EditStack) {
        lock.lock()
        if self.stack != stack { beautyAnalysis = nil; beautyStack = nil }
        self.recipe = recipe
        self.stack = stack
        lock.unlock()
    }

    func snapshot() -> Snapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard let pixelBuffer, let recipe, let stack else { return nil }
        let current = beautyStack == stack && ProcessInfo.processInfo.systemUptime - beautyTime < 2 ? beautyAnalysis : nil
        return Snapshot(pixelBuffer: pixelBuffer, frameID: frameID,epoch:epoch,recipe: recipe, stack: stack,beautyAnalysis:current)
    }

    func updateBeauty(_ analysis: ModelBeautyAnalysis?, for stack: EditStack,epoch:UInt64) {
        lock.lock(); defer { lock.unlock() }
        guard self.stack == stack, self.epoch == epoch else { return }
        beautyAnalysis = analysis; beautyStack = analysis == nil ? nil : stack
        beautyTime = ProcessInfo.processInfo.systemUptime
    }

    func clear() {
        lock.lock()
        pixelBuffer = nil
        epoch &+= 1
        beautyAnalysis = nil; beautyStack = nil
        lock.unlock()
    }
}
