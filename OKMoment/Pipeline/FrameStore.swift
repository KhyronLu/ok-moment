import CoreVideo
import Foundation

/// Holds only the latest frame. The capture queue never waits for the renderer.
final class FrameStore: @unchecked Sendable {
    struct Snapshot {
        let pixelBuffer: CVPixelBuffer
        let frameID: UInt64
        let recipe: CameraRecipe
        let stack: EditStack
    }

    private let lock = NSLock()
    private var pixelBuffer: CVPixelBuffer?
    private var frameID: UInt64 = 0
    private var recipe: CameraRecipe?
    private var stack: EditStack?

    func updateFrame(_ pixelBuffer: CVPixelBuffer) {
        lock.lock()
        self.pixelBuffer = pixelBuffer
        frameID &+= 1
        lock.unlock()
    }

    func update(recipe: CameraRecipe, stack: EditStack) {
        lock.lock()
        self.recipe = recipe
        self.stack = stack
        lock.unlock()
    }

    func snapshot() -> Snapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard let pixelBuffer, let recipe, let stack else { return nil }
        return Snapshot(pixelBuffer: pixelBuffer, frameID: frameID, recipe: recipe, stack: stack)
    }

    func clear() {
        lock.lock()
        pixelBuffer = nil
        lock.unlock()
    }
}
