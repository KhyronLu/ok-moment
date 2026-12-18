// Once the transform and duration are loaded, the immutable track is handed to the reader
// queue exactly once. No caller or actor retains the track for concurrent use.
@preconcurrency import AVFoundation
import CoreImage
import os

/// Synthetic exposure from the local Live Photo motion track. Keep two frames' worth of
/// working space regardless of duration. Correct the track orientation before registration.
enum SlowShutter {
    // AVAssetReader blocks during decoding. Isolate it from Swift's cooperative pool and
    // never overlap two full-size accumulators on rapid mode changes or a restored export.
    private static let queue = DispatchQueue(label: "okmoment.slow-shutter", qos: .utility)
    private static let linear = CGColorSpace(name: CGColorSpace.linearSRGB)!
    private static let context = CIContext(options: [
        .workingColorSpace: linear, .workingFormat: CIFormat.RGBAh,
        .cacheIntermediates: false
    ])

    static func composite(movie: URL, exposure: FilmProof.Exposure, maxDimension: Int) async throws -> Data {
        try Task.checkCancellation()
        guard exposure != .single else { throw CaptureStoreError.invalidRecord }
        let asset = AVURLAsset(url: movie)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else {
            throw CaptureStoreError.missingMovie
        }
        let transform = try await video.load(.preferredTransform)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw LivePhotoRenderer.Failure.processing }
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async(qos: .utility, flags: .enforceQoS) {
                    continuation.resume(with: Result {
                        try accumulate(asset: asset, video: video, transform: transform, duration: duration,
                                       exposure: exposure, maxDimension: maxDimension) {
                            if cancelled.withLock({ $0 }) { throw CancellationError() }
                        }
                    })
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
    }

    private static func accumulate(asset: AVAsset, video: AVAssetTrack, transform: CGAffineTransform,
                                   duration: Double, exposure: FilmProof.Exposure, maxDimension: Int,
                                   checkCancellation: () throws -> Void) throws -> Data {
        try checkCancellation()
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: video, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw LivePhotoRenderer.Failure.processing }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? LivePhotoRenderer.Failure.processing }
        defer { if reader.status == .reading { reader.cancelReading() } }

        var composite: CGImage?
        var reference: Registration?
        var count = 0
        var lastBin = -1
        var commonBounds = CGRect.null
        // Include the full clip, including the tail of high-frame-rate clips.
        while let sample = output.copyNextSampleBuffer() {
            try checkCancellation()
            let time = sample.presentationTimeStamp.seconds
            guard time.isFinite else { continue }
            let bin = Int(min(95, max(0, time / duration * 96)))
            guard bin > lastBin, let buffer = sample.imageBuffer else { continue }
            lastBin = bin
            try autoreleasepool {
                let upright = LivePhotoRenderer.upright(CIImage(cvPixelBuffer: buffer), preferred: transform)
                let extent = upright.extent
                let scale = min(1, CGFloat(max(1, min(1920, maxDimension))) / max(extent.width, extent.height))
                let bounds = CGRect(x: 0, y: 0, width: floor(extent.width * scale), height: floor(extent.height * scale))
                guard bounds.width >= 2, bounds.height >= 2 else { throw LivePhotoRenderer.Failure.processing }
                let frame = upright.transformed(by: .init(scaleX: scale, y: scale)).cropped(to: bounds)
                let grid = Registration(upright)
                let shift = reference?.correction(for: grid, size: bounds.size) ?? .zero
                if reference == nil { reference = grid }
                let aligned = frame.transformed(by: .init(translationX: shift.x, y: shift.y))
                commonBounds = count == 0 ? bounds : commonBounds.intersection(aligned.extent)
                let merged: CIImage
                if let composite {
                    let previous = CIImage(cgImage: composite)
                    if exposure == .silk {
                        // Running mean in linear light. Half floats avoid 8-bit rounding drift.
                        merged = previous.applyingFilter("CIDissolveTransition", parameters: [
                            kCIInputTargetImageKey: aligned, kCIInputTimeKey: 1.0 / Double(count + 1)
                        ])
                    } else {
                        merged = aligned.applyingFilter("CIMaximumCompositing",
                                                         parameters: [kCIInputBackgroundImageKey: previous])
                    }
                } else {
                    merged = frame
                }
                // A new, materialized backing breaks the lazy CI graph and releases decoded buffers.
                guard let pixels = context.createCGImage(merged, from: bounds, format: .RGBAh,
                                                         colorSpace: linear, deferred: false) else {
                    throw PipelineError.renderFailed
                }
                composite = pixels
                count += 1
            }
        }
        try checkCancellation()
        guard reader.status == .completed, count >= 2, let composite else {
            throw reader.error ?? LivePhotoRenderer.Failure.processing
        }
        let safe = CGRect(x: ceil(commonBounds.minX), y: ceil(commonBounds.minY),
                          width: floor(commonBounds.maxX) - ceil(commonBounds.minX),
                          height: floor(commonBounds.maxY) - ceil(commonBounds.minY))
        // Only real overlapping pixels enter the grade, never transparent registration edges.
        guard !safe.isEmpty,
              let png = context.pngRepresentation(of: CIImage(cgImage: composite).cropped(to: safe),
                                                   format: .RGBA8, colorSpace: ImagePipeline.shared.colorSpace)
        else { throw PipelineError.renderFailed }
        return png
    }

    /// Small translation only. A moving subject in one corner must not drag the whole frame.
    /// Use clipped luminance error and require agreement from at least three quadrants.
    struct Registration {
        private let pixels: [UInt8]
        private let width: Int
        private let height: Int

        init(_ image: CIImage) {
            let scale = min(1, 256 / max(image.extent.width, image.extent.height))
            let w = max(1, Int(image.extent.width * scale))
            let h = max(1, Int(image.extent.height * scale))
            var bytes = [UInt8](repeating: 0, count: w * h)
            ImagePipeline.shared.context.render(image.transformed(by: .init(scaleX: scale, y: scale)),
                toBitmap: &bytes, rowBytes: w, bounds: CGRect(x: 0, y: 0, width: w, height: h),
                format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
            pixels = bytes
            width = w
            height = h
        }

        func correction(for other: Registration, size: CGSize) -> CGPoint {
            guard width == other.width, height == other.height, min(width, height) >= 64 else { return .zero }
            let radius = min(width, height) / 24
            var sites: [(index: Int, region: Int)] = []
            for row in 0..<16 {
                for col in 0..<16 {
                    let x = radius + (width - 2 * radius) * (2 * col + 1) / 32
                    let y = radius + (height - 2 * radius) * (2 * row + 1) / 32
                    sites.append((y * width + x, (row / 8) * 2 + col / 8))
                }
            }
            func costs(_ offset: Int) -> SIMD4<Int32> {
                var cost = SIMD4<Int32>.zero
                for (i, region) in sites {
                    cost[region] += min(28, abs(Int32(pixels[i]) - Int32(other.pixels[i + offset])))
                }
                return cost
            }
            let base = costs(0)
            var best = base.wrappedSum()
            guard best > 256 else { return .zero }
            var shift = CGPoint.zero
            for dy in -radius...radius {
                for dx in -radius...radius {
                    let score = costs(dy * width + dx)
                    guard score.wrappedSum() < best,
                          (0..<4).filter({ score[$0] * 5 < base[$0] * 4 }).count >= 3 else { continue }
                    best = score.wrappedSum()
                    // Bitmap rows run downwards, Core Image coordinates upwards.
                    shift = CGPoint(x: -CGFloat(dx) * size.width / CGFloat(width),
                                    y: CGFloat(dy) * size.height / CGFloat(height))
                }
            }
            return shift
        }
    }
}
