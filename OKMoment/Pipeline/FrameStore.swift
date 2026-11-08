import CoreVideo
import Foundation

/// Holds only the latest frame. The capture queue never waits for the renderer.
final class FrameStore: @unchecked Sendable {
    struct Snapshot {
        let pixelBuffer: CVPixelBuffer
        let recipe: CameraRecipe
        let stack: EditStack
        let previewRotationAngle: CGFloat
    }

    private let lock = NSLock()
    private var pixelBuffer: CVPixelBuffer?
    private var recipe: CameraRecipe?
    private var stack: EditStack?
    private var previewRotationAngle: CGFloat?

    func updatePreviewRotation(_ angle: CGFloat) {
        lock.lock()
        previewRotationAngle = angle
        lock.unlock()
    }

    func updateFrame(_ pixelBuffer: CVPixelBuffer) {
        lock.lock()
        self.pixelBuffer = pixelBuffer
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
        guard let pixelBuffer, let recipe, let stack, let previewRotationAngle else { return nil }
        return Snapshot(pixelBuffer: pixelBuffer, recipe: recipe, stack: stack,
                        previewRotationAngle: previewRotationAngle)
    }

    func clear() {
        lock.lock()
        pixelBuffer = nil
        lock.unlock()
    }
}
