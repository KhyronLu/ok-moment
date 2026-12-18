import AVFoundation
#if canImport(UIKit)
import Photos
#endif
import CoreImage
import ImageIO
import XCTest
@testable import OKMoment

final class LivePhotoTests: XCTestCase {
    let recipe = CameraRecipe.neutral
    private func original() throws -> Data {
        let image = CIImage(color: CIColor(red: 0.3, green: 0.4, blue: 0.55))
            .cropped(to: CGRect(x: 0, y: 0, width: 640, height: 480))
        return try XCTUnwrap(ImagePipeline.shared.context.jpegRepresentation(of: image,
            colorSpace: ImagePipeline.shared.colorSpace))
    }
    func testPairedStillCarriesIdentifier() throws {
        let uuid = UUID().uuidString
        let stack = EditStack(recipeId: recipe.id)
        let data = try ImagePipeline.shared.jpegData(source: original(), recipe: recipe, stack: stack, liveIdentifier: uuid)
        XCTAssertEqual(LivePhotoRenderer.identifier(in: data), uuid)
        XCTAssertNil(LivePhotoRenderer.identifier(in: try ImagePipeline.shared.jpegData(source: original(), recipe: recipe, stack: stack)))
    }

    private func makeTone(at url: URL) throws {
        let audio = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 44100.0, AVEncoderBitRateKey: 64000
        ])
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 44100))
        pcm.frameLength = 44100
        let samples = try XCTUnwrap(pcm.floatChannelData?[0])
        for i in 0..<44100 { samples[i] = Float(sin(Double(i) * 2 * .pi * 440 / 44100)) * 0.05 }
        try audio.write(from: pcm)
    }

    private func makeMovie(at url: URL, sound: Bool = false) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240
        ])
        input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 240, ty: 0)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 240,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ])
        var description: CMFormatDescription?
        let specs: [[String: Any]] = [[
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/com.apple.quicktime.still-image-time",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_SInt8 as String
        ]]
        XCTAssertEqual(CMMetadataFormatDescriptionCreateWithMetadataSpecifications(allocator: kCFAllocatorDefault,
            metadataType: kCMMetadataFormatType_Boxed, metadataSpecifications: specs as CFArray,
            formatDescriptionOut: &description), noErr)
        let metadata = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: description)
        let timed = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metadata)
        writer.add(input)
        writer.add(metadata)
        let toneURL = url.deletingPathExtension().appendingPathExtension("m4a")
        defer { if sound { try? FileManager.default.removeItem(at: toneURL) } }
        var tone: (AVAssetReader, AVAssetReaderTrackOutput, AVAssetWriterInput)?
        if sound {
            try makeTone(at: toneURL)
            let asset = AVURLAsset(url: toneURL)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            let track = try XCTUnwrap(tracks.first)
            let descriptions = try await track.load(.formatDescriptions)
            let reader = try AVAssetReader(asset: asset)
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            let dest = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: descriptions.first)
            reader.add(out)
            writer.add(dest)
            tone = (reader, out, dest)
        }
        guard writer.startWriting() else { throw writer.error ?? LivePhotoRenderer.Failure.processing }
        writer.startSession(atSourceTime: .zero)
        let marker = AVMutableMetadataItem()
        marker.keySpace = .quickTimeMetadata
        marker.key = "com.apple.quicktime.still-image-time" as NSString
        marker.value = 0 as NSNumber
        marker.dataType = kCMMetadataBaseDataType_SInt8 as String
        XCTAssertTrue(timed.append(AVTimedMetadataGroup(items: [marker], timeRange:
            CMTimeRange(start: CMTime(value: 8, timescale: 15), duration: CMTime(value: 1, timescale: 15)))))
        metadata.markAsFinished()
        if let (reader, out, dest) = tone {
            XCTAssertTrue(reader.startReading())
            while let sample = out.copyNextSampleBuffer() {
                guard dest.append(sample) else { throw writer.error ?? LivePhotoRenderer.Failure.processing }
            }
            dest.markAsFinished()
        }
        let pool = try XCTUnwrap(adaptor.pixelBufferPool)
        for i in 0..<18 {
            for _ in 0..<2000 where !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            guard input.isReadyForMoreMediaData else { throw LivePhotoRenderer.Failure.processing }
            var buffer: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer), kCVReturnSuccess)
            let image = CIImage(color: CIColor(red: 0.3, green: 0.3, blue: 0.3))
            let frame = CIImage(color: .white).cropped(to: CGRect(x: i * 3, y: 0, width: 100, height: 240))
                .composited(over: image)
            ImagePipeline.shared.context.render(frame, to: try XCTUnwrap(buffer), bounds: CGRect(x: 0, y: 0, width: 320, height: 240),
                                                colorSpace: ImagePipeline.shared.colorSpace)
            XCTAssertTrue(adaptor.append(try XCTUnwrap(buffer), withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 15)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }

    func testSlowShutterAveragesOrRetainsHighlightsWithoutChangingMovie() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: url) }
        try await makeMovie(at: url)
        let bytes = try Data(contentsOf: url)
        func sample(_ effect: FilmProof.Exposure) async throws -> [UInt8] {
            let data = try await SlowShutter.composite(movie: url, exposure: effect, maxDimension: 640)
            let image = try XCTUnwrap(CIImage(data: data))
            XCTAssertEqual(image.extent.size, CGSize(width: 240, height: 320))
            var pixels = [UInt8](repeating: 0, count: 320 * 4)
            ImagePipeline.shared.context.render(image, toBitmap: &pixels, rowBytes: 4,
                bounds: CGRect(x: 120, y: 0, width: 1, height: 320), format: .RGBA8,
                colorSpace: ImagePipeline.shared.colorSpace)
            return stride(from: 0, to: pixels.count, by: 4).map { pixels[$0] }
        }
        let silk = try await sample(.silk)
        let lights = try await sample(.trails)
        // The fixture contains a moving white stripe. Its edge should be translucent only in silk.
        XCTAssertGreaterThan(lights.filter { $0 > 230 }.count, 140)
        XCTAssertGreaterThan(silk.filter { (105...225).contains($0) }.count, 40)
        XCTAssertGreaterThan(zip(silk, lights).filter { Int($1) - Int($0) > 35 }.count, 45)
        XCTAssertEqual(try Data(contentsOf: url), bytes)
    }

    func testCancelledSlowPrintReleasesQueueForNextMode() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: url) }
        try await makeMovie(at: url)
        let superseded = Task { try await SlowShutter.composite(movie: url, exposure: .silk, maxDimension: 720) }
        superseded.cancel()
        do {
            _ = try await superseded.value
            XCTFail("Cancelled work cannot publish a stale print")
        } catch is CancellationError {}
        let current = try await SlowShutter.composite(movie: url, exposure: .trails, maxDimension: 160)
        XCTAssertEqual(CIImage(data: current)?.extent.size, CGSize(width: 120, height: 160))
    }

    func testSlowPrintHonorsCropAndCustomCoverRemainsSeparate() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CaptureStore(root: root)
        let url = root.appendingPathComponent("test.mov")
        try await makeMovie(at: url)
        let still = try original()
        let movie = try Data(contentsOf: url)
        let stack = LivePhotoKeyFrame.applying(0.35, to: EditStack(recipeId: recipe.id,
                    tweaks: ["cropAspect": 1, DarkroomFrameStyle.key: 0.5]))
        let record = try await store.save(original: still, stack: stack, recipe: recipe, movie: url)
        let source = try await FilmProof.source(for: record, stack: stack, store: store,
                                                 exposure: .trails, maxDimension: 160)
        let captured = try await FilmProof.source(for: record, stack: stack, store: store,
                                                   exposure: .single, maxDimension: 160)
        XCTAssertNotEqual(captured, still)
        XCTAssertNotEqual(source, captured)
        let printed = try ImagePipeline.shared.jpegData(source: source, recipe: recipe, stack: stack)
        XCTAssertEqual(CIImage(data: printed)?.extent.size, CGSize(width: 120, height: 120))
        XCTAssertNil(LivePhotoRenderer.identifier(in: printed))
        let current = try await store.records()
        XCTAssertEqual(current.first?.stack, stack)
        XCTAssertEqual(current.first?.capturedStack, stack)
        let savedOriginal = try await store.original(for: record)
        let savedMovie = try await store.movie(for: record)
        XCTAssertEqual(savedOriginal, still)
        XCTAssertEqual(try Data(contentsOf: savedMovie), movie)
    }

    func testTranslationRegistrationMatchesTexturedBackground() throws {
        var bytes = [UInt8]()
        var seed: UInt32 = 13
        for _ in 0..<(240 * 180) {
            seed = 1664525 &* seed &+ 1013904223
            bytes.append(UInt8(truncatingIfNeeded: seed >> 20))
        }
        let image = CIImage(bitmapData: Data(bytes), bytesPerRow: 240, size: CGSize(width: 240, height: 180),
                            format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
        let reference = SlowShutter.Registration(image)
        let shifted = image.clampedToExtent().transformed(by: .init(translationX: 4, y: -2)).cropped(to: image.extent)
        XCTAssertEqual(reference.correction(for: .init(shifted), size: image.extent.size), CGPoint(x: -4, y: 2))
        XCTAssertEqual(reference.correction(for: reference, size: image.extent.size), .zero)
    }

    func testLivePreservesCapturedAudioWhenAvailable() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: url) }
        try await makeMovie(at: url, sound: true)
        let pair = try await LivePhotoRenderer.render(original: original(), movie: url,
                                                       recipe: recipe, stack: EditStack(recipeId: recipe.id))
        defer { pair.remove() }
        let asset = AVURLAsset(url: pair.movie)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 1)
        let track = try XCTUnwrap(tracks.first)
        let time = try await track.load(.timeRange)
        XCTAssertEqual(time.duration.seconds, 1.0, accuracy: 0.05)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var total = 0
        while let sample = output.copyNextSampleBuffer() { total += sample.numSamples }
        XCTAssertGreaterThan(total, 43000)
    }

    func testMovieHasMatchingIdentifierTimedMarkerGradingAndUprightCrop() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: url) }
        try await makeMovie(at: url)
        let before = try Data(contentsOf: url)
        let stack = EditStack(recipeId: recipe.id, tweaks: ["cropAspect": 1, "warmth": 1, "film.v1.gold": 0.4])
        let pair = try await LivePhotoRenderer.render(original: original(), movie: url, recipe: recipe, stack: stack)
        defer { pair.remove() }
        XCTAssertEqual(try Data(contentsOf: url), before)
        let id = try XCTUnwrap(LivePhotoRenderer.identifier(in: pair.photo))
        let movie = AVURLAsset(url: pair.movie)
        let ids = try await movie.load(.metadata).filter { $0.identifier == .quickTimeMetadataContentIdentifier }
        let tag = try await ids.first?.load(.stringValue)
        XCTAssertEqual(id, tag)
        let videos = try await movie.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(videos.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 240, height: 240))
        let metadata = try await movie.loadTracks(withMediaType: .metadata)
        let reader = try AVAssetReader(asset: movie)
        let timed = AVAssetReaderTrackOutput(track: try XCTUnwrap(metadata.first), outputSettings: nil)
        let samples = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        reader.add(timed)
        reader.add(samples)
        XCTAssertTrue(reader.startReading())
        var markerTimes: [Double] = []
        while let sample = timed.copyNextSampleBuffer() {
            let group = AVTimedMetadataGroup(sampleBuffer: sample)
            if let group, group.items.contains(where: { $0.identifier?.rawValue == "mdta/com.apple.quicktime.still-image-time" }) == true {
                markerTimes.append(group.timeRange.start.seconds)
            }
        }
        XCTAssertEqual(markerTimes.count, 1)
        XCTAssertEqual(try XCTUnwrap(markerTimes.first), 8.0/15, accuracy: 0.003)
        var count = 0
        while let sample = samples.copyNextSampleBuffer() {
            if count == 0 {
                let buffer = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
                CVPixelBufferLockBaseAddress(buffer, .readOnly)
                defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
                let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
                let stride = CVPixelBufferGetBytesPerRow(buffer)
                XCTAssertGreaterThan(bytes[10 * stride + 80], 200, "Rotated left stripe belongs at the top")
                XCTAssertGreaterThan(bytes[180 * stride + 82], bytes[180 * stride + 80], "Warmth should raise red above blue")
            }
            count += 1
        }
        XCTAssertEqual(count, 18)
        #if canImport(UIKit)
        let still = pair.movie.deletingPathExtension().appendingPathExtension("jpg")
        try pair.photo.write(to: still)
        defer { try? FileManager.default.removeItem(at: still) }
        let loaded = expectation(description: "Native PHLivePhoto recognized the two resources")
        let request = PHLivePhoto.request(withResourceFileURLs: [still, pair.movie], placeholderImage: nil,
            targetSize: CGSize(width: 1280, height: 1280), contentMode: .aspectFit) { live, info in
            guard info[PHLivePhotoInfoIsDegradedKey] as? Bool != true else { return }
            XCTAssertNotNil(live, String(describing: info[PHLivePhotoInfoErrorKey]))
            loaded.fulfill()
        }
        await fulfillment(of: [loaded], timeout: 15)
        PHLivePhoto.cancelRequest(withRequestID: request)
        #endif
    }

    func testSmartKeyFrameAvoidsBlinksAndAwkwardExpressionsAndPreservesSharp12MP() {
        // 1. Rotation-invariant Eye Aspect Ratio: wide open vs. blinking (even tilted ~25°)
        let openEye: [CGPoint] = [
            CGPoint(x: 0.0, y: 0.0), CGPoint(x: 0.3, y: 0.16), CGPoint(x: 0.7, y: 0.16),
            CGPoint(x: 1.0, y: 0.0), CGPoint(x: 0.7, y: -0.16), CGPoint(x: 0.3, y: -0.16)
        ]
        let closedEye: [CGPoint] = [
            CGPoint(x: 0.0, y: 0.0), CGPoint(x: 0.3, y: 0.04), CGPoint(x: 0.7, y: 0.04),
            CGPoint(x: 1.0, y: 0.0), CGPoint(x: 0.7, y: -0.04), CGPoint(x: 0.3, y: -0.04)
        ]
        let rot = CGAffineTransform(rotationAngle: 0.44)
        let tiltedOpen = openEye.map { $0.applying(rot) }
        XCTAssertGreaterThan(LiveKeyFrameScoring.eyeAspectRatio(points: openEye), 0.28)
        XCTAssertEqual(LiveKeyFrameScoring.eyeAspectRatio(points: openEye),
                       LiveKeyFrameScoring.eyeAspectRatio(points: tiltedOpen), accuracy: 0.005)
        XCTAssertLessThan(LiveKeyFrameScoring.eyeAspectRatio(points: closedEye), 0.12)

        // 2. Mouth naturalness: natural warm smile beats awkward wide mid-speech mouth
        let smileOuter: [CGPoint] = [
            CGPoint(x: 0.0, y: 0.06), CGPoint(x: 0.3, y: 0.08), CGPoint(x: 0.5, y: 0.07),
            CGPoint(x: 0.7, y: 0.08), CGPoint(x: 1.0, y: 0.06), CGPoint(x: 0.5, y: -0.09)
        ]
        let smileInner: [CGPoint] = [
            CGPoint(x: 0.15, y: 0.04), CGPoint(x: 0.5, y: 0.04),
            CGPoint(x: 0.85, y: 0.04), CGPoint(x: 0.5, y: -0.06)
        ]
        let awkwardOuter: [CGPoint] = [
            CGPoint(x: 0.0, y: -0.08), CGPoint(x: 0.5, y: 0.24),
            CGPoint(x: 1.0, y: -0.08), CGPoint(x: 0.5, y: -0.26)
        ]
        let awkwardInner: [CGPoint] = [
            CGPoint(x: 0.2, y: 0.0), CGPoint(x: 0.5, y: 0.20),
            CGPoint(x: 0.8, y: 0.0), CGPoint(x: 0.5, y: -0.22)
        ]
        XCTAssertGreaterThan(
            LiveKeyFrameScoring.mouthNaturalness(outerLips: smileOuter, innerLips: smileInner),
            LiveKeyFrameScoring.mouthNaturalness(outerLips: awkwardOuter, innerLips: awkwardInner) + 0.35
        )

        // 3. Scenario A: Shutter caught a blink -> must switch to wide-open frame
        let blinkFace = LiveKeyFrameFaceMetrics(faceCount: 1, minEyeOpenness: 0.11, meanEyeOpenness: 0.12,
                                                eyeSymmetry: 0.9, mouthNaturalness: 0.85, captureQuality: 0.65,
                                                frontality: 0.95, primaryFaceRect: nil)
        let goodFace = LiveKeyFrameFaceMetrics(faceCount: 1, minEyeOpenness: 0.30, meanEyeOpenness: 0.31,
                                               eyeSymmetry: 0.96, mouthNaturalness: 0.94, captureQuality: 0.84,
                                               frontality: 0.95, primaryFaceRect: nil)
        let recBlink = LiveKeyFrameScoring.evaluate(candidates: [
            LiveKeyFrameCandidate(id: "orig", timeSeconds: nil, displayTimeSeconds: 1.5, face: blinkFace, pose: nil, sharpness: 95, exposureBalance: 0.9),
            LiveKeyFrameCandidate(id: "good", timeSeconds: 1.15, displayTimeSeconds: 1.15, face: goodFace, pose: nil, sharpness: 88, exposureBalance: 0.9)
        ], shutterTime: 1.5, duration: 3.0)
        XCTAssertTrue(recBlink.improvedOverShutter)
        XCTAssertEqual(try XCTUnwrap(recBlink.recommendedTimeSeconds), 1.15, accuracy: 0.001)
        XCTAssertTrue(recBlink.reason.contains("闭眼"))

        // 4. Scenario B: Shutter already has open eyes, smile & sharpness -> preserves 12MP original!
        let recKeep = LiveKeyFrameScoring.evaluate(candidates: [
            LiveKeyFrameCandidate(id: "orig", timeSeconds: nil, displayTimeSeconds: 1.5, face: goodFace, pose: nil, sharpness: 92, exposureBalance: 0.9),
            LiveKeyFrameCandidate(id: "other", timeSeconds: 1.2, displayTimeSeconds: 1.2, face: goodFace, pose: nil, sharpness: 95, exposureBalance: 0.9)
        ], shutterTime: 1.5, duration: 3.0)
        XCTAssertFalse(recKeep.improvedOverShutter)
        XCTAssertNil(recKeep.recommendedTimeSeconds)

        // 5. Scenario C: Non-portrait shutter suffered motion blur -> picks crisp movie frame
        let recBlur = LiveKeyFrameScoring.evaluate(candidates: [
            LiveKeyFrameCandidate(id: "orig", timeSeconds: nil, displayTimeSeconds: 1.5, face: nil, pose: nil, sharpness: 24, exposureBalance: 0.85),
            LiveKeyFrameCandidate(id: "sharp", timeSeconds: 1.25, displayTimeSeconds: 1.25, face: nil, pose: nil, sharpness: 90, exposureBalance: 0.85)
        ], shutterTime: 1.5, duration: 3.0)
        XCTAssertTrue(recBlur.improvedOverShutter)
        XCTAssertEqual(try XCTUnwrap(recBlur.recommendedTimeSeconds), 1.25, accuracy: 0.001)
        XCTAssertTrue(recBlur.reason.contains("清晰"))
    }

    func testV2AdaptiveRelativeBlinkPoseOcclusionAndActionApex() throws {
        let faceBox = CGRect(x: 0.40, y: 0.62, width: 0.20, height: 0.22)
        // 1. Within-clip adaptive relative blink:
        // Subject has large Revision-3 eye contour even when closed (EAR = 0.20 > old 0.165 fixed threshold!),
        // while their normal open eyes in the same clip score EAR = 0.33 (0.20 / 0.33 = 60.6% < 75%).
        let subtleClosedFace = LiveKeyFrameFaceMetrics(faceCount: 1, minEyeOpenness: 0.20, meanEyeOpenness: 0.205,
                                                       eyeSymmetry: 0.92, mouthNaturalness: 0.88, captureQuality: 0.72,
                                                       frontality: 0.95, primaryFaceRect: faceBox)
        let normalOpenFace = LiveKeyFrameFaceMetrics(faceCount: 1, minEyeOpenness: 0.33, meanEyeOpenness: 0.335,
                                                     eyeSymmetry: 0.97, mouthNaturalness: 0.90, captureQuality: 0.80,
                                                     frontality: 0.95, primaryFaceRect: faceBox)
        let adaptiveRec = LiveKeyFrameScoring.evaluate(candidates: [
            LiveKeyFrameCandidate(id: "orig", timeSeconds: nil, displayTimeSeconds: 1.5, face: subtleClosedFace, pose: nil, sharpness: 96, exposureBalance: 0.9),
            LiveKeyFrameCandidate(id: "f1", timeSeconds: 1.0, displayTimeSeconds: 1.0, face: normalOpenFace, pose: nil, sharpness: 90, exposureBalance: 0.9),
            LiveKeyFrameCandidate(id: "f2", timeSeconds: 1.15, displayTimeSeconds: 1.15, face: normalOpenFace, pose: nil, sharpness: 92, exposureBalance: 0.9),
            LiveKeyFrameCandidate(id: "f3", timeSeconds: 1.3, displayTimeSeconds: 1.3, face: normalOpenFace, pose: nil, sharpness: 91, exposureBalance: 0.9)
        ], shutterTime: 1.5, duration: 3.0)
        XCTAssertTrue(adaptiveRec.improvedOverShutter)
        XCTAssertEqual(try XCTUnwrap(adaptiveRec.recommendedTimeSeconds), 1.15, accuracy: 0.001, "Should pick center of open-eye window")
        XCTAssertTrue(adaptiveRec.reason.contains("闭眼"))

        // 2. Hand-over-face pose occlusion (scratching nose / wiping hair at shutter despite open eyes)
        let occludedPose = LiveKeyFrameScoring.evaluatePose(
            joints: ["nose": CGPoint(x: 0.50, y: 0.72), "leftShoulder": CGPoint(x: 0.35, y: 0.50),
                     "rightShoulder": CGPoint(x: 0.65, y: 0.50), "leftWrist": CGPoint(x: 0.48, y: 0.68)],
            primaryFaceRect: faceBox
        )
        XCTAssertTrue(occludedPose.handFaceOcclusion)
        let cleanPose = LiveKeyFrameScoring.evaluatePose(
            joints: ["nose": CGPoint(x: 0.50, y: 0.72), "leftShoulder": CGPoint(x: 0.35, y: 0.50),
                     "rightShoulder": CGPoint(x: 0.65, y: 0.50), "leftWrist": CGPoint(x: 0.32, y: 0.25)],
            primaryFaceRect: faceBox
        )
        XCTAssertFalse(cleanPose.handFaceOcclusion)

        let poseRec = LiveKeyFrameScoring.evaluate(candidates: [
            LiveKeyFrameCandidate(id: "orig", timeSeconds: nil, displayTimeSeconds: 1.5, face: normalOpenFace, pose: occludedPose, sharpness: 95, exposureBalance: 0.9),
            LiveKeyFrameCandidate(id: "clean", timeSeconds: 1.2, displayTimeSeconds: 1.2, face: normalOpenFace, pose: cleanPose, sharpness: 91, exposureBalance: 0.9)
        ], shutterTime: 1.5, duration: 3.0)
        XCTAssertTrue(poseRec.improvedOverShutter)
        XCTAssertEqual(try XCTUnwrap(poseRec.recommendedTimeSeconds), 1.2, accuracy: 0.001)
        XCTAssertTrue(poseRec.reason.contains("手部遮挡"))

        // 3. Temporal velocity & Action-Apex settling: shutter fired mid-flail (high velocity = 0.45),
        // while t = 1.10s sits at a calm local motion valley (velocity = 0.025) flanked by calm frames.
        let apexRec = LiveKeyFrameScoring.evaluate(candidates: [
            LiveKeyFrameCandidate(id: "orig", timeSeconds: nil, displayTimeSeconds: 1.5, face: normalOpenFace, pose: cleanPose, sharpness: 92, exposureBalance: 0.9, motionVelocity: 0.45),
            LiveKeyFrameCandidate(id: "m0", timeSeconds: 0.95, displayTimeSeconds: 0.95, face: normalOpenFace, pose: cleanPose, sharpness: 91, exposureBalance: 0.9, motionVelocity: 0.05),
            LiveKeyFrameCandidate(id: "apex", timeSeconds: 1.10, displayTimeSeconds: 1.10, face: normalOpenFace, pose: cleanPose, sharpness: 93, exposureBalance: 0.9, motionVelocity: 0.025),
            LiveKeyFrameCandidate(id: "m2", timeSeconds: 1.25, displayTimeSeconds: 1.25, face: normalOpenFace, pose: cleanPose, sharpness: 91, exposureBalance: 0.9, motionVelocity: 0.06),
            LiveKeyFrameCandidate(id: "flail", timeSeconds: 1.50, displayTimeSeconds: 1.50, face: normalOpenFace, pose: cleanPose, sharpness: 90, exposureBalance: 0.9, motionVelocity: 0.45)
        ], shutterTime: 1.5, duration: 3.0)
        XCTAssertTrue(apexRec.improvedOverShutter)
        XCTAssertEqual(try XCTUnwrap(apexRec.recommendedTimeSeconds), 1.10, accuracy: 0.001)
        let chosen = try XCTUnwrap(apexRec.candidates.first { $0.id == "apex" })
        XCTAssertTrue(chosen.isActionApex)
        XCTAssertTrue(apexRec.reason.contains("动作"))
    }

    func testCustomKeyFrameReplacesCoverAndRetimesStillImageMarker() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: url) }
        try await makeMovie(at: url, sound: true)
        let originalMovieBytes = try Data(contentsOf: url)

        // Choose a custom key frame at 0.20s instead of the original 8/15s (0.533s) marker.
        let targetKeySeconds = 0.20
        let stack = LivePhotoKeyFrame.applying(targetKeySeconds, to: EditStack(recipeId: recipe.id, tweaks: ["cropAspect": 1]))
        let pair = try await LivePhotoRenderer.render(original: original(), movie: url, recipe: recipe, stack: stack)
        defer { pair.remove() }

        // Original movie file remains byte-identical on disk.
        XCTAssertEqual(try Data(contentsOf: url), originalMovieBytes)

        // Cover JPEG carries the matching Live Photo identifier and reflects the bright movie stripe (not solid blue original).
        let id = try XCTUnwrap(LivePhotoRenderer.identifier(in: pair.photo))
        let coverImage = try XCTUnwrap(CIImage(data: pair.photo))
        var topPixel = [UInt8](repeating: 0, count: 4)
        ImagePipeline.shared.context.render(coverImage, toBitmap: &topPixel, rowBytes: 4,
            bounds: CGRect(x: 80, y: coverImage.extent.height - 20, width: 1, height: 1),
            format: .RGBA8, colorSpace: ImagePipeline.shared.colorSpace)
        XCTAssertGreaterThan(topPixel[0], 190, "Custom cover should come from the upright bright movie stripe, not the dark blue original still")

        // Exported movie carries matching content identifier, preserved audio, and re-timed still-image-time at 0.20s.
        let movie = AVURLAsset(url: pair.movie)
        let ids = try await movie.load(.metadata).filter { $0.identifier == .quickTimeMetadataContentIdentifier }
        let tag = try await ids.first?.load(.stringValue)
        XCTAssertEqual(id, tag)

        let audioTracks = try await movie.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audioTracks.count, 1)

        let retimedStill = await LiveKeyFrameSelector.stillImageTime(in: pair.movie)
        XCTAssertEqual(retimedStill, targetKeySeconds, accuracy: 0.015)

        #if canImport(UIKit)
        let still = pair.movie.deletingPathExtension().appendingPathExtension("jpg")
        try pair.photo.write(to: still)
        defer { try? FileManager.default.removeItem(at: still) }
        let loaded = expectation(description: "Native PHLivePhoto recognized re-timed cover + movie pair")
        let request = PHLivePhoto.request(withResourceFileURLs: [still, pair.movie], placeholderImage: nil,
            targetSize: CGSize(width: 1280, height: 1280), contentMode: .aspectFit) { live, info in
            guard info[PHLivePhotoInfoIsDegradedKey] as? Bool != true else { return }
            XCTAssertNotNil(live, String(describing: info[PHLivePhotoInfoErrorKey]))
            loaded.fulfill()
        }
        await fulfillment(of: [loaded], timeout: 15)
        PHLivePhoto.cancelRequest(withRequestID: request)
        #endif
    }
}
