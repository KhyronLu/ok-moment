import CoreVideo
import Foundation

/// Raw snapshots stay independent of the display-only transition and the accessory cache.
final class FrameStore: @unchecked Sendable {
    struct Snapshot {
        let pixelBuffer: CVPixelBuffer
        let frameID: UInt64
        let recipe: CameraRecipe
        let stack: EditStack
        let revision: UInt64
        let sharing: Bool
        let quality: PreviewQuality
    }

    // An AVFoundation frame is read-only here. Retaining it through command completion
    // prevents the producer's pixel buffer pool from reusing its IOSurface too early.
    struct Transition: @unchecked Sendable {
        let buffer: CVPixelBuffer
        let progress: Float
    }

    struct Completed {
        let frameID: UInt64
        let revision: UInt64
        let quality: PreviewQuality
        let output: PreviewTexturePool.Lease
    }

    private let lock = NSLock()
    private var pixelBuffer: CVPixelBuffer?
    private var frameID: UInt64 = 0
    private var recipe: CameraRecipe?
    private var stack: EditStack?
    private var revision: UInt64 = 0
    private var consumers = Set<UUID>()
    private var completed: Completed?
    private var quality = PreviewQuality(level: 0)
    private var previous: (buffer: CVPixelBuffer, time: TimeInterval, id: UInt64)?

    func updateFrame(_ pixelBuffer: CVPixelBuffer) {
        lock.lock(); defer { lock.unlock() }
        self.pixelBuffer = pixelBuffer
        frameID &+= 1
        if let previous, frameID &- previous.id > 3 { self.previous = nil }
    }

    private func invalidate() {
        revision &+= 1
        completed = nil
        previous = nil
    }

    func update(recipe: CameraRecipe, stack: EditStack) {
        lock.lock(); defer { lock.unlock() }
        if self.recipe != recipe || self.stack != stack { invalidate() }
        self.recipe = recipe
        self.stack = stack
    }

    func setQuality(_ next: PreviewQuality) {
        lock.lock(); defer { lock.unlock() }
        guard quality != next else { return }
        quality = next
        invalidate()
    }

    func setAccessory(_ id: UUID, active: Bool) {
        lock.lock(); defer { lock.unlock() }
        let wasEmpty = consumers.isEmpty
        if active { consumers.insert(id) } else { consumers.remove(id) }
        if consumers.isEmpty != wasEmpty { invalidate() }
    }

    func publish(_ output: PreviewTexturePool.Lease, for snapshot: Snapshot) {
        lock.lock(); defer { lock.unlock() }
        guard snapshot.revision == revision, !consumers.isEmpty,
              completed.map({ $0.frameID < snapshot.frameID }) ?? true else { return }
        completed = Completed(frameID: snapshot.frameID, revision: revision, quality: quality, output: output)
    }

    func accessoryFrame() -> Completed? {
        lock.lock(); defer { lock.unlock() }
        return completed
    }

    func beginLensTransition(at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        lock.lock(); defer { lock.unlock() }
        guard let pixelBuffer else { return }
        previous = (pixelBuffer, time, frameID)
    }

    func transition(for frame: Snapshot, at time: TimeInterval = ProcessInfo.processInfo.systemUptime)
        -> Transition? {
        lock.lock(); defer { lock.unlock() }
        guard let previous, revision == frame.revision, frame.frameID > previous.id else { return nil }
        let elapsed = time - previous.time
        guard elapsed >= 0, elapsed < 0.10, frame.frameID - previous.id <= 2 else {
            self.previous = nil
            return nil
        }
        return Transition(buffer: previous.buffer, progress: Float(max(0.45, elapsed / 0.10)))
    }

    func snapshot() -> Snapshot? {
        lock.lock(); defer { lock.unlock() }
        guard let pixelBuffer, let recipe, let stack else { return nil }
        return Snapshot(pixelBuffer: pixelBuffer, frameID: frameID, recipe: recipe, stack: stack,
                        revision: revision, sharing: !consumers.isEmpty, quality: quality)
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        pixelBuffer = nil
        invalidate()
    }
}
