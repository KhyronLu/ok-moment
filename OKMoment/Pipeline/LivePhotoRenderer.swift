import AVFoundation
import CoreImage
import ImageIO

/// One export = one fresh content identifier, a rendered still, and a rendered movie.
/// Keep the camera's original timed still marker and audio tracks at their native times.
enum LivePhotoRenderer {
    struct Pair {
        let photo: Data
        let movie: URL
        func remove() { try? FileManager.default.removeItem(at: movie) }
    }

    enum Failure: LocalizedError {
        case invalidPair, processing
        var errorDescription: String? {
            switch self {
            case .invalidPair: "无法配对实况照片，请保留原件或改为导出静态照片。"
            case .processing: "实况短片处理失败，原件已保留，可稍后重试。"
            }
        }
    }

    static func identifier(in jpeg: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let maker = info[kCGImagePropertyMakerAppleDictionary] as? [String: Any] else { return nil }
        return maker["17"] as? String
    }

    static func render(original: Data, movie: URL, recipe: CameraRecipe, stack: EditStack) async throws -> Pair {
        try Task.checkCancellation()
        let task = Task.detached(priority: .utility) {
            try await renderPair(original: original, movie: movie, recipe: recipe, stack: stack)
        }
        return try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
    }

    private static func renderPair(original: Data, movie: URL, recipe: CameraRecipe, stack: EditStack) async throws -> Pair {
        try Task.checkCancellation()
        let id = UUID().uuidString
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("OKPair-\(id).mov")
        let customKeySeconds = LivePhotoKeyFrame.time(in: stack)
        let photo: Data
        if let customKeySeconds,
           let extracted = try await extractUprightFrame(from: movie, at: customKeySeconds,
                                                         preserveColorProfile: recipe.isOriginal || ColorStyleLUTCache.handles(recipe.lutName)) {
            photo = try autoreleasepool {
                try ImagePipeline.shared.jpegData(uprightImage: extracted, recipe: recipe, stack: stack, liveIdentifier: id)
            }
        } else {
            photo = try autoreleasepool {
                try ImagePipeline.shared.jpegData(source: original, recipe: recipe, stack: stack, liveIdentifier: id)
            }
        }
        guard identifier(in: photo) == id else { throw Failure.invalidPair }
        do {
            try await gradeMovie(movie, to: url, identifier: id, recipe: recipe, stack: stack, keyFrameTimeSeconds: customKeySeconds)
            try Task.checkCancellation()
            return Pair(photo: photo, movie: url)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// Extracts the single upright video frame closest to `seconds` from `original.mov`,
    /// applying the track's `preferredTransform` once via `upright(_:preferred:)` so
    /// orientation matches the graded movie frames identically.
    static func extractUprightFrame(from movieURL: URL, at seconds: Double,
                                    preserveColorProfile: Bool = true) async throws -> CIImage? {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: movieURL)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { return nil }
        let duration = max(0.05, try await asset.load(.duration).seconds)
        let target = min(max(0, seconds), max(0, duration - 0.005))
        let preferred = try await video.load(.preferredTransform)

        let reader = try AVAssetReader(asset: asset)
        let startWindow = max(0, target - 0.15)
        let span = min(duration - startWindow, 0.35)
        if span > 0.02 {
            reader.timeRange = CMTimeRange(
                start: CMTime(seconds: startWindow, preferredTimescale: 600),
                duration: CMTime(seconds: span, preferredTimescale: 600)
            )
        }
        let output = AVAssetReaderTrackOutput(track: video, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        defer { if reader.status == .reading { reader.cancelReading() } }

        let pipeline = ImagePipeline.shared
        let options: [CIImageOption: Any] = preserveColorProfile ? [:] : [.colorSpace: pipeline.colorSpace]
        var bestCG: CGImage?
        var bestDelta = Double.greatestFiniteMagnitude

        while let sample = output.copyNextSampleBuffer() {
            let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            let delta = abs(pts - target)
            if delta <= bestDelta {
                autoreleasepool {
                    if let buffer = CMSampleBufferGetImageBuffer(sample) {
                        let ci = upright(CIImage(cvPixelBuffer: buffer, options: options), preferred: preferred)
                        if let cg = pipeline.context.createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: pipeline.colorSpace) {
                            bestCG = cg
                            bestDelta = delta
                        }
                    }
                }
            } else if pts > target + 0.05 && bestCG != nil {
                break
            }
        }
        return bestCG.map { CIImage(cgImage: $0) }
    }

    /// Extracts the chosen key frame as upright sRGB JPEG bytes for roll preview, thumbnailing, or still export.
    static func extractFrameJPEG(from movieURL: URL, at seconds: Double) async throws -> Data? {
        guard let image = try await extractUprightFrame(from: movieURL, at: seconds, preserveColorProfile: true) else {
            return nil
        }
        let pipeline = ImagePipeline.shared
        return pipeline.context.jpegRepresentation(
            of: image,
            colorSpace: pipeline.colorSpace,
            options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.96]
        )
    }

    private struct Stream {
        let output: AVAssetReaderTrackOutput
        let input: AVAssetWriterInput
        var finished = false
    }

    // Video track transforms use a top-left coordinate system. Apply the file's transform
    // once at decode, then send upright, zero-origin frames to the same full quality CI graph.
    static func upright(_ image: CIImage, preferred: CGAffineTransform) -> CIImage {
        let flip = CGAffineTransform(scaleX: 1, y: -1)
        let upright = image.transformed(by: flip.concatenating(preferred).concatenating(flip))
        return upright.transformed(by: .init(translationX: -upright.extent.minX, y: -upright.extent.minY))
    }

    private static func gradeMovie(_ url: URL, to destination: URL, identifier: String,
                                   recipe: CameraRecipe, stack: EditStack,
                                   keyFrameTimeSeconds: Double? = nil) async throws {
        let asset = AVURLAsset(url: url)
        let durationSeconds = max(0.05, try await asset.load(.duration).seconds)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.invalidPair }
        let metadata = try await asset.loadTracks(withMediaType: .metadata)
        guard !metadata.isEmpty else { throw Failure.invalidPair }
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let (natural, preferred) = try await video.load(.naturalSize, .preferredTransform)
        var size = CGRect(origin: .zero, size: natural).applying(preferred).standardized.size
        if let crop = stack.tweaks["cropAspect"], crop.isFinite, crop > 0 {
            let aspect = CGFloat(crop)
            if size.width / size.height > aspect { size.width = size.height * aspect }
            else { size.height = size.width / aspect }
        }
        let width = Int(size.width.rounded()) / 2 * 2, height = Int(size.height.rounded()) / 2 * 2
        guard width >= 2 && height >= 2 else { throw Failure.invalidPair }
        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: destination, fileType: .mov)
        let content = AVMutableMetadataItem()
        content.identifier = .quickTimeMetadataContentIdentifier
        content.value = identifier as NSString
        content.dataType = kCMMetadataBaseDataType_UTF8 as String
        writer.metadata = [content]
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]
        let videoOutput = AVAssetReaderTrackOutput(track: video, outputSettings: attributes)
        videoOutput.alwaysCopiesSampleData = false
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ]
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput,
            sourcePixelBufferAttributes: attributes.merging([
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
            ]) { _, new in new })
        var streams = [Stream(output: videoOutput, input: videoInput)]
        var hasMarker = false
        var retimedStillAdaptor: (input: AVAssetWriterInput, adaptor: AVAssetWriterInputMetadataAdaptor, time: CMTime)?
        for track in audio + metadata {
            guard let format = try await track.load(.formatDescriptions).first else { throw Failure.invalidPair }
            let type = track.mediaType
            let ids = type == .metadata ? (CMMetadataFormatDescriptionGetIdentifiers(format) as? [String] ?? []) : []
            let containsStillMarker = ids.contains { $0.contains("com.apple.quicktime.still-image-time") }
            if containsStillMarker { hasMarker = true }
            if containsStillMarker, let targetSec = keyFrameTimeSeconds,
               ids.allSatisfy({ $0.contains("com.apple.quicktime.still-image-time") }) {
                // Dedicated still-image-time track: rewrite marker to the chosen key-frame timestamp cleanly.
                let input = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: format)
                let metaAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: input)
                guard writer.canAdd(input) else { throw Failure.invalidPair }
                writer.add(input)
                let clamped = min(max(0, targetSec), max(0, durationSeconds - 1.0 / 30.0))
                retimedStillAdaptor = (input, metaAdaptor, CMTime(seconds: clamped, preferredTimescale: 600))
                continue
            }
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            let input = AVAssetWriterInput(mediaType: type, outputSettings: nil, sourceFormatHint: format)
            streams.append(Stream(output: output, input: input))
        }
        guard hasMarker else { throw Failure.invalidPair }
        for stream in streams {
            guard reader.canAdd(stream.output), writer.canAdd(stream.input) else { throw Failure.invalidPair }
            reader.add(stream.output)
            writer.add(stream.input)
        }
        defer {
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
        }
        guard writer.startWriting(), reader.startReading() else { throw writer.error ?? reader.error ?? Failure.processing }
        writer.startSession(atSourceTime: .zero)
        if let retimed = retimedStillAdaptor {
            let marker = AVMutableMetadataItem()
            marker.keySpace = .quickTimeMetadata
            marker.key = "com.apple.quicktime.still-image-time" as NSString
            marker.value = 0 as NSNumber
            marker.dataType = kCMMetadataBaseDataType_SInt8 as String
            let group = AVTimedMetadataGroup(items: [marker],
                timeRange: CMTimeRange(start: retimed.time, duration: CMTime(value: 1, timescale: 30)))
            guard retimed.adaptor.append(group) else { throw writer.error ?? Failure.processing }
            retimed.input.markAsFinished()
        }
        let pipeline = ImagePipeline.shared
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        var lastProgress = ProcessInfo.processInfo.systemUptime
        var frameCount = 0
        // Interleave the tracks with backpressure. Never retain an array of movie frames.
        while streams.contains(where: { !$0.finished }) {
            try Task.checkCancellation()
            guard writer.status == .writing, reader.status != .failed else {
                throw writer.error ?? reader.error ?? Failure.processing
            }
            var madeProgress = false
            for i in streams.indices where !streams[i].finished && streams[i].input.isReadyForMoreMediaData {
                madeProgress = true
                try autoreleasepool {
                    let stream = streams[i]
                    guard let sample = stream.output.copyNextSampleBuffer() else {
                        stream.input.markAsFinished()
                        streams[i].finished = true
                        return
                    }
                    guard i == 0 else {
                        guard stream.input.append(sample) else { throw writer.error ?? Failure.processing }
                        return
                    }
                    var dest: CVPixelBuffer?
                    guard let buffer = CMSampleBufferGetImageBuffer(sample), let pool = adaptor.pixelBufferPool,
                          CVPixelBufferPoolCreatePixelBuffer(nil, pool, &dest) == kCVReturnSuccess,
                          let dest else { throw Failure.processing }
                    let options: [CIImageOption: Any] = (recipe.isOriginal || ColorStyleLUTCache.handles(recipe.lutName))
                        ? [:] : [.colorSpace: pipeline.colorSpace]
                    let source = upright(CIImage(cvPixelBuffer: buffer, options: options), preferred: preferred)
                    let image = pipeline.process(source, recipe: recipe, stack: stack, quality: .full)
                    let fitted = pipeline.imageFittedForPreview(image, size: bounds.size)
                    pipeline.context.render(fitted, to: dest, bounds: bounds, colorSpace: pipeline.colorSpace)
                    guard adaptor.append(dest, withPresentationTime: CMSampleBufferGetPresentationTimeStamp(sample)) else {
                        throw writer.error ?? Failure.processing
                    }
                    frameCount += 1
                }
            }
            if madeProgress { lastProgress = ProcessInfo.processInfo.systemUptime }
            else {
                guard ProcessInfo.processInfo.systemUptime - lastProgress < 15 else { throw Failure.processing }
                try await Task.sleep(nanoseconds: 3_000_000)
            }
        }
        guard reader.status == .completed, frameCount > 0 else { throw reader.error ?? Failure.processing }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.processing }
    }
}
