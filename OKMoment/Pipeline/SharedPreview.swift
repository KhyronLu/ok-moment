import CoreImage
import Metal

/// A completed intermediate is immutable until the last display's GPU completion.
/// Keep the pool local to the primary renderer. Never wait for a slow accessory.
final class PreviewTexturePool: @unchecked Sendable {
    final class Lease: @unchecked Sendable {
        let texture: MTLTexture
        let image: CIImage
        private weak var pool: PreviewTexturePool?

        fileprivate init?(_ texture: MTLTexture, colorSpace: CGColorSpace, pool: PreviewTexturePool) {
            guard let image = CIImage(mtlTexture: texture, options: [.colorSpace: colorSpace]) else { return nil }
            self.texture = texture
            self.image = image
            self.pool = pool
        }

        deinit { pool?.recycle(texture) }
    }

    private let lock = NSLock()
    private var available: [MTLTexture] = []
    private var size = CGSize.zero

    private func recycle(_ texture: MTLTexture) {
        lock.lock(); defer { lock.unlock() }
        if texture.width == Int(size.width), texture.height == Int(size.height), available.count < 4 {
            available.append(texture)
        }
    }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        size = .zero
        available.removeAll()
    }

    func encode(_ filtered: CIImage, pipeline: ImagePipeline, command: MTLCommandBuffer) throws -> Lease? {
        let extent = filtered.extent
        let width = max(1, Int(extent.width.rounded())), height = max(1, Int(extent.height.rounded()))
        let desired = CGSize(width: width, height: height)
        lock.lock()
        if size != desired { available.removeAll(); size = desired }
        let cached = available.popLast()
        lock.unlock()
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
            width: width, height: height, mipmapped: false)
        descriptor.storageMode = .private
        descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
        guard let texture = cached ?? command.device.makeTexture(descriptor: descriptor),
              let lease = Lease(texture, colorSpace: pipeline.colorSpace, pool: self) else { return nil }
        let target = CIRenderDestination(mtlTexture: texture, commandBuffer: command)
        // CI-to-CI intermediate. Only renderPreview flips the final drawable's rows.
        target.isFlipped = false
        target.colorSpace = pipeline.colorSpace
        let local = filtered.transformed(by: .init(translationX: -extent.minX, y: -extent.minY))
        let normalized = local.transformed(by: .init(scaleX: desired.width / extent.width,
                                                     y: desired.height / extent.height))
        _ = try pipeline.context.startTask(toRender: normalized, from: CGRect(origin: .zero, size: desired),
                                           to: target, at: .zero)
        return lease
    }
}
