import CoreImage
import CoreVideo
import ImageIO
import Metal
import XCTest
@testable import OKMoment

final class StudioTests: XCTestCase {
    private let pipeline = ImagePipeline()
    private let recipe = CameraRecipe.neutral

    func testSharedMetalOutputAndFrameLifetime() throws {
        let device = try XCTUnwrap(pipeline.device)
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let pool = PreviewTexturePool()
        var source = CIImage.empty()
        for (i, color) in [CIColor.red, .green, .blue, CIColor(red: 0.2, green: 0.4, blue: 0.65)].enumerated() {
            let patch = CIImage(color: color).cropped(to: CGRect(x: 8 + i % 2, y: 7 + i / 2, width: 1, height: 1))
            source = patch.composited(over: source)
        }
        func render(_ image: CIImage, command: MTLCommandBuffer) throws -> [UInt8] {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 2, height: 2, mipmapped: false)
            descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
            descriptor.storageMode = .shared
            let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
            try pipeline.renderPreview(image, to: texture, commandBuffer: command)
            command.commit()
            command.waitUntilCompleted()
            XCTAssertNil(command.error)
            var bytes = [UInt8](repeating: 0, count: 16)
            bytes.withUnsafeMutableBytes {
                texture.getBytes($0.baseAddress!, bytesPerRow: 8, from: MTLRegionMake2D(0, 0, 2, 2), mipmapLevel: 0)
            }
            return bytes
        }
        let direct = try render(source, command: XCTUnwrap(queue.makeCommandBuffer()))
        let command = try XCTUnwrap(queue.makeCommandBuffer())
        let lease = try XCTUnwrap(pool.encode(source, pipeline: pipeline, command: command))
        let main = try render(lease.image, command: command)
        let accessory = try render(lease.image, command: XCTUnwrap(queue.makeCommandBuffer()))
        XCTAssertEqual(main, accessory)
        XCTAssertEqual(Array(direct.prefix(4)), [0, 0, 255, 255])
        XCTAssertEqual(main, direct)
        let frames = FrameStore(), id = UUID()
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, 8, 8, kCVPixelFormatType_32BGRA, nil, &buffer), kCVReturnSuccess)
        frames.update(recipe: recipe, stack: EditStack(recipeId: recipe.id))
        frames.updateFrame(try XCTUnwrap(buffer))
        frames.setAccessory(id, active: true)
        let initial = try XCTUnwrap(frames.snapshot())
        frames.beginLensTransition(at: 10)
        XCTAssertNil(frames.transition(for: initial, at: 10.01))
        frames.updateFrame(try XCTUnwrap(buffer))
        let next = try XCTUnwrap(frames.snapshot())
        XCTAssertNotNil(frames.transition(for: next, at: 10.05))
        XCTAssertNil(frames.transition(for: next, at: 10.11))
        frames.publish(lease, for: next)
        frames.publish(lease, for: initial)
        XCTAssertEqual(frames.accessoryFrame()?.frameID, next.frameID)
        frames.setQuality(PreviewQuality(level: 2))
        frames.publish(lease, for: next)
        XCTAssertNil(frames.accessoryFrame())
        frames.setAccessory(id, active: false)
        XCTAssertFalse(try XCTUnwrap(frames.snapshot()).sharing)
        frames.clear()
        XCTAssertNil(frames.snapshot())
    }

    func testThermalFloorAndGradualRecoveryArePreviewOnly() {
        var budget = ViewfinderBudget()
        budget.record(previewFPS: 30, thermal: .critical)
        XCTAssertEqual(budget.level, 3)
        let stack = EditStack(recipeId: recipe.id, tweaks: ["film.v1.silver": 1, "film.v1.gold": 1, "fade": 0.2])
        XCTAssertEqual(PreviewQuality(level: 3).displayStack(stack).tweaks, ["fade": 0.2])
        for _ in 0..<5 { budget.record(previewFPS: 24, thermal: .nominal) }
        XCTAssertEqual(budget.level, 2)
        for _ in 0..<10 { budget.record(previewFPS: 30, thermal: .serious) }
        XCTAssertEqual(budget.level, 2)
        XCTAssertEqual(PreviewQuality(level: 2).displayStack(stack).tweaks["film.v1.gold"], 1)
        XCTAssertEqual(stack.tweaks.count, 3)
    }

    func testFilmFinishIsStableAcrossPreviewAndExportAndPreservesNeutral() {
        let extent = CGRect(x: 0, y: 0, width: 320, height: 240)
        let source = CIImage(color: .white).cropped(to: CGRect(x: 80, y: 60, width: 160, height: 120))
            .composited(over: CIImage(color: CIColor(red: 0.32, green: 0.32, blue: 0.32)).cropped(to: extent))
        func bytes(_ stack: EditStack, full: Bool = false) -> [UInt8] {
            let result = pipeline.process(source, recipe: recipe, stack: stack, quality: full ? .full : .preview)
            XCTAssertEqual(result.extent, extent)
            var pixels = [UInt8](repeating: 0, count: 320 * 240 * 4)
            pipeline.context.render(result, toBitmap: &pixels, rowBytes: 320 * 4, bounds: extent, format: .RGBA8,
                                    colorSpace: pipeline.colorSpace)
            return pixels
        }
        var stack = EditStack(recipeId: recipe.id)
        let baseline = bytes(stack)
        for effect in FilmFinish.allCases {
            stack.tweaks = [effect.key: 0]
            XCTAssertTrue(bytes(stack) == baseline)
            stack.tweaks[effect.key] = 1
            let filtered = bytes(stack)
            XCTAssertFalse(filtered == baseline, effect.title)
            XCTAssertTrue(filtered == bytes(stack, full: true), effect.title)
            if effect == .halo {
                let edge = (120 * 320 + 79) * 4
                XCTAssertGreaterThan(filtered[edge], filtered[edge + 2])
            }
        }
    }

    func testStudioNeedsLandscapeAndStrengthNeverLightsTheRightRemainder() {
        XCTAssertEqual(CameraWorkspace(size: CGSize(width: 669, height: 951), waist: false), .portrait)
        XCTAssertEqual(CameraWorkspace(size: CGSize(width: 951, height: 669), waist: false), .studio)
        XCTAssertEqual(CameraWorkspace(size: CGSize(width: 660, height: 400), waist: false), .landscape)
        XCTAssertEqual(CameraWorkspace(size: CGSize(width: 669, height: 951), waist: true), .waistPortrait)
        XCTAssertEqual(CameraWorkspace(size: CGSize(width: 951, height: 669), waist: true), .waistLandscape)
        let rect = CameraAspectRatio.fourThree.fittedSize(in: CGSize(width: 600, height: 600), landscape: true)
        XCTAssertEqual(rect, CGSize(width: 600, height: 450))
        for value: Float in [0, 0.37, 0.65, 1] {
            XCTAssertEqual(RulerScale.illuminated(value: value, range: 0...1), 0...value)
        }
        XCTAssertEqual(RulerScale.illuminated(value: -45, range: -100...100), -45...0)
        XCTAssertEqual(RulerScale.illuminated(value: 21, range: -100...100), 0...21)
    }

    func test33CubeRequiresFullCardinality() throws {
        let all = "LUT_3D_SIZE 33\n" + String(repeating: "0.1 0.2 0.3\n", count: 33 * 33 * 33)
        XCTAssertEqual(try XCTUnwrap(CubeLUTCache.parse(all)).data.count, 35937 * 16)
        XCTAssertNil(CubeLUTCache.parse(all + "1 1 1\n"))
        XCTAssertNil(CubeLUTCache.parse("LUT_3D_SIZE 33\n0 0 0"))
    }

    @MainActor
    func testFilmPreferencesSeparateRecipeAndLUTAndExcludeCaptureOnlyFields() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PreferenceStore(root: root)
        var second = recipe
        second.id = "second"
        let stack = EditStack(recipeId: recipe.id, recipeStrength: 0.23,
            tweaks: ["paji13.exposure": 0.81, "paji13.bad": 0.8, "film.v1.black": 0.42, "warmth": -0.55,
                     "cropAspect": 1.2, "exposure": 1, "grain": 6])
        XCTAssertTrue(store.remember(stack, for: recipe))
        XCTAssertTrue(store.remember(EditStack(recipeId: second.id, recipeStrength: 0.95), for: second))
        let opened = PreferenceStore(root: root)
        let restored = opened.liveStack(recipe, beauty: .zero)
        XCTAssertEqual(restored.recipeStrength, 0.23)
        XCTAssertEqual(restored.tweaks, ["paji13.exposure": 0.81, "warmth": -0.55, "film.v1.black": 0.42])
        var changed = recipe
        changed.lutName = "next-version"
        XCTAssertTrue(opened.liveStack(changed, beauty: .zero).tweaks.isEmpty)
        XCTAssertTrue(opened.remember(nil, for: recipe))
        XCTAssertTrue(opened.liveStack(recipe, beauty: .zero).tweaks.isEmpty)
        XCTAssertEqual(opened.liveStack(second, beauty: .zero).recipeStrength, 0.95)
        opened.clear()
        XCTAssertEqual(PreferenceStore(root: root).liveStack(second, beauty: .zero).recipeStrength, second.defaultStrength)
    }

    func testUnchangedOriginalLivePairAndJobAcrossReopenAndDelete() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CaptureStore(root: root)
        let movie = root.appendingPathComponent("capture.mov")
        try Data([4,5,6]).write(to: movie)
        let stack = EditStack(recipeId: recipe.id, tweaks: ["film.v1.gold": 0.8])
        var record = try await store.save(original: Data([1,2,3]), stack: stack, recipe: recipe, movie: movie, queueExport: true)
        try FileManager.default.removeItem(at: movie)
        record.stack.tweaks = [:]
        record.pairedMovieName = nil
        record.capturedStack = record.stack
        try await store.update(record)
        let reopened = try CaptureStore(root: root)
        let records = try await reopened.records()
        let saved = try XCTUnwrap(records.first)
        XCTAssertEqual(saved.capturedStack, stack)
        XCTAssertEqual(saved.recipeSnapshot, recipe)
        XCTAssertTrue(saved.isLive)
        let url = try await reopened.movie(for: saved)
        XCTAssertEqual(try Data(contentsOf: url), Data([4,5,6]))
        let bytes = try await reopened.original(for: saved)
        XCTAssertEqual(bytes, Data([1,2,3]))
        let jobs = await reopened.exportJobs(for: records)
        var job = try XCTUnwrap(jobs.first)
        XCTAssertTrue(job.live)
        XCTAssertEqual(job.stack, stack)
        XCTAssertEqual(job.phase, .queued)
        job.phase = .writing
        try await reopened.setExport(job)
        let after = try await store.exportJob(for: saved.id)
        XCTAssertEqual(after, job)
        try await reopened.delete(id: saved.id)
        let gone = try await store.exportJob(for: saved.id)
        XCTAssertNil(gone)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testFilmProofPreservesHistoricalGradeAndFreezesOnlyThePrint() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CaptureStore(root: root)
        let stack = LivePhotoKeyFrame.applying(0.72, to: EditStack(recipeId: recipe.id, recipeStrength: 0.26,
            tweaks: ["cropAspect": 1, DarkroomFrameStyle.key: 0.5, "paji13.contrast": 0.3]))
        let record = try await store.save(original: Data([1,2,3]), stack: stack, recipe: recipe)
        var revised = recipe
        revised.lutName = "revised.cube"
        var alternate = recipe
        alternate.id = "second"
        alternate.defaultStrength = 0.84
        XCTAssertEqual(FilmProof.stocks(for: record, library: [revised, alternate]), [recipe, alternate])
        XCTAssertEqual(FilmProof(recipe: recipe, exposure: .single).stack(from: stack), stack)
        let proof = FilmProof(recipe: alternate, exposure: .single)
        let job = ExportJob(record: record, format: .heif, live: false, proof: proof)
        XCTAssertEqual(job.stack.tweaks, stack.tweaks)
        XCTAssertEqual(job.stack.recipeStrength, 0.84)
        XCTAssertEqual(job.stack.recipeId, alternate.id)
        try await store.setExport(job)
        let reopened = try CaptureStore(root: root)
        let recovered = try await reopened.exportJob(for: record.id)
        XCTAssertEqual(recovered, job)
        let saved = try await reopened.records()
        XCTAssertEqual(saved.first?.stack, stack)
        XCTAssertEqual(saved.first?.capturedStack, stack)
        XCTAssertEqual(saved.first?.recipeSnapshot, recipe)
        let legacy = """
        {"id":"\(record.id.uuidString)","format":"jpeg","live":false,"phase":"queued",
         "stack":{"recipeId":"neutral","recipeStrength":0.26,"beauty":{"smooth":0,"slimFace":0,"brighten":0},"tweaks":{}}}
        """
        XCTAssertNil(try JSONDecoder().decode(ExportJob.self, from: Data(legacy.utf8)).proof)
        do {
            _ = try await FilmProof.source(for: record, stack: stack, store: store, exposure: .silk, maxDimension: 640)
            XCTFail("An unavailable movie must not silently become a still proof")
        } catch CaptureStoreError.missingMovie { }
    }

    #if canImport(UIKit)
    @MainActor
    func testQueuedFilmProofUsesFrozenRecipeAndNeverReplacesOriginal() async throws {
        actor Sink {
            var data: Data?
            func store(_ image: Data) { data = image }
        }
        let sink = Sink()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CaptureStore(root: root)
        let data = SampleScene.data()
        let stack = EditStack(recipeId: recipe.id, tweaks: ["cropAspect": 1])
        let record = try await store.save(original: data, stack: stack, recipe: recipe)
        var alternate = recipe
        alternate.id = "frozen"
        alternate.warmth = 0.9
        let proof = FilmProof(recipe: alternate, exposure: .single)
        let job = ExportJob(record: record, format: .jpeg, live: false, proof: proof)
        try await store.setExport(job)
        let model = CaptureModel(preferences: PreferenceStore(root: root), captureStore: store,
            photoWriter: { data, _, movie in
                XCTAssertNil(movie)
                await sink.store(data)
            })
        await model.loadRecords()
        for _ in 0..<300 where !model.canMutateRecord(record.id) { try await Task.sleep(nanoseconds: 20_000_000) }
        let result = await sink.data
        let expected = try pipeline.jpegData(source: data, recipe: alternate, stack: job.stack)
        XCTAssertEqual(result, expected)
        XCTAssertNotEqual(result, try pipeline.jpegData(source: data, recipe: recipe, stack: stack))
        let original = try await store.original(for: record)
        let remaining = try await store.exportJob(for: record.id)
        XCTAssertEqual(original, data)
        XCTAssertNil(remaining)
        XCTAssertEqual(model.records.first?.recipeSnapshot, recipe)
        XCTAssertEqual(model.records.first?.stack, stack)
        do {
            try await model.requestExport(record, format: .jpeg, live: false,
                                          proof: FilmProof(recipe: recipe, exposure: .trails))
            XCTFail("Slow shutter requires a Live Photo")
        } catch CaptureStoreError.invalidRecord { }
    }

    func testImportedReferenceUsesEXIFOnceAndBoundsMemory() async throws {
        let input = CIImage(color: .green).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: 960))
        let cg = try XCTUnwrap(pipeline.context.createCGImage(input, from: input.extent))
        let jpeg = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(jpeg, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cg, [kCGImagePropertyOrientation: 6] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let aligned = try await FramingReference.downsample(jpeg as Data)
        XCTAssertEqual(aligned.cgImage?.width, 720)
        XCTAssertEqual(aligned.cgImage?.height, 1440)
        do {
            _ = try await FramingReference.downsample(Data("invalid".utf8))
            XCTFail("Invalid references should be rejected")
        } catch PipelineError.invalidImage {}
    }

    @MainActor
    func testPinnedReferenceExcludesPaperAndClearsOnlyWhenItsRecordIsDeleted() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CaptureStore(root: root)
        let data = SampleScene.data()
        let stack = EditStack(recipeId: recipe.id, tweaks: [DarkroomFrameStyle.key: 1, "cropAspect": 1])
        let first = try await store.save(original: data, stack: stack, recipe: recipe)
        let other = try await store.save(original: data, stack: stack, recipe: recipe)
        let model = CaptureModel(preferences: PreferenceStore(root: root), captureStore: store)
        await model.loadRecords()
        let liveStack = model.stack
        try await model.framing.use(first, store: store)
        let unframed = try await RenderWorker.shared.preview(data, recipe: recipe,
            stack: EditStack(recipeId: recipe.id, tweaks: ["cropAspect": 1]), maxDimension: 1440)
        XCTAssertEqual(model.framing.image?.pngData(), unframed.pngData())
        model.framing.visible = false
        model.framing.opacity = 0.75
        XCTAssertEqual(model.stack, liveStack)
        _ = await model.deleteRecords([other.id])
        XCTAssertEqual(model.framing.recordID, first.id)
        _ = await model.deleteRecords([first.id])
        XCTAssertNil(model.framing.image)
        XCTAssertNil(model.framing.recordID)
    }

    @MainActor
    func testHistogramIndependentOfSuggestionsAndClearsOnStackChange() async throws {
        let service = ViewfinderServices(recipes: [recipe])
        service.setThumbnailsEnabled(false)
        service.setAutoAdjustEnabled(false)
        service.setHistogramEnabled(true)
        service.setActive(true)
        let stack = EditStack(recipeId: recipe.id)
        service.updateContext(recipe: recipe, stack: stack)
        let image = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 128, height: 128))
        service.setDemoImage(image, recipe: recipe, stack: stack)
        for _ in 0..<100 where service.histogram == nil { try await Task.sleep(nanoseconds: 20_000_000) }
        let stats = try XCTUnwrap(service.histogram)
        XCTAssertEqual(stats.luminanceHistogram.count, 64)
        XCTAssertEqual(stats.whiteClippedFraction, 1)
        XCTAssertNil(service.adjustment)
        service.updateContext(recipe: recipe, stack: EditStack(recipeId: recipe.id, recipeStrength: 0.27))
        XCTAssertNil(service.histogram)
        service.setActive(false)
    }

    @MainActor
    func testRecoveryOnlyReplaysQueuedAndFailedRetryIsExplicit() async throws {
        actor Writer {
            var calls = 0
            func write() throws {
                calls += 1
                if calls == 2 { throw PhotosExportError.permissionDenied }
            }
        }
        let writer = Writer()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CaptureStore(root: root)
        let stack = EditStack(recipeId: recipe.id)
        let data = SampleScene.data()
        let queued = try await store.save(original: data, stack: stack, recipe: recipe, queueExport: true)
        let uncertain = try await store.save(original: data, stack: stack, recipe: recipe, queueExport: true)
        let manual = try await store.save(original: data, stack: stack, recipe: recipe)
        var job = ExportJob(record: uncertain, format: .jpeg, live: false)
        job.phase = .writing
        try await store.setExport(job)
        func open() -> CaptureModel {
            CaptureModel(preferences: PreferenceStore(root: root), captureStore: store,
                         photoWriter: { _,_,_ in try await writer.write() })
        }
        let model = open()
        await model.loadRecords()
        for _ in 0..<300 where !model.canMutateRecord(queued.id) { try await Task.sleep(nanoseconds: 20_000_000) }
        let finished = try await store.exportJob(for: queued.id)
        XCTAssertNil(finished)
        XCTAssertEqual(model.exportIssues[uncertain.id], .writing)
        let first = await writer.calls
        XCTAssertEqual(first, 1)
        do {
            try await model.requestExport(manual, format: .jpeg, live: false)
            XCTFail("Injected permission refusal should be reported")
        } catch PhotosExportError.permissionDenied { }
        let again = open()
        await again.loadRecords()
        let afterReload = await writer.calls
        XCTAssertEqual(afterReload, 2)
        XCTAssertEqual(again.exportIssues[manual.id], .retry)
        await again.dismissExportIssue(uncertain.id)
        try await again.requestExport(manual, format: .jpeg, live: false)
        let remaining = await store.exportJobs(for: again.records)
        XCTAssertTrue(remaining.isEmpty)
        let final = await writer.calls
        XCTAssertEqual(final, 3)
    }
    #endif

    func testDarkroomPrintBordersPreserveExtentAndZeroOpWhenNone() {
        let extent = CGRect(x: 0, y: 0, width: 240, height: 180)
        let source = CIImage(color: CIColor(red: 0.42, green: 0.50, blue: 0.58, alpha: 1)).cropped(to: extent)
        func render(_ style: DarkroomFrameStyle) -> [UInt8] {
            var stack = EditStack(recipeId: recipe.id)
            if style != .none { stack.tweaks[DarkroomFrameStyle.key] = style.encodedValue }
            let out = pipeline.process(source, recipe: recipe, stack: stack, quality: .full)
            XCTAssertEqual(out.extent, extent)
            var bytes = [UInt8](repeating: 0, count: 240 * 180 * 4)
            pipeline.context.render(out, toBitmap: &bytes, rowBytes: 240 * 4, bounds: extent,
                                    format: .RGBA8, colorSpace: pipeline.colorSpace)
            return bytes
        }
        let plain = render(DarkroomFrameStyle.none)
        let zeroKeyStack = EditStack(recipeId: recipe.id, tweaks: [DarkroomFrameStyle.key: 0])
        let zeroOut = pipeline.process(source, recipe: recipe, stack: zeroKeyStack, quality: .full)
        var zeroBytes = [UInt8](repeating: 0, count: 240 * 180 * 4)
        pipeline.context.render(zeroOut, toBitmap: &zeroBytes, rowBytes: 240 * 4, bounds: extent,
                                format: .RGBA8, colorSpace: pipeline.colorSpace)
        XCTAssertEqual(plain, zeroBytes)

        let whiteBorder = render(.galleryWhite)
        XCTAssertGreaterThan(whiteBorder[2 * 240 * 4], 235, "Top gallery mat should be warm cotton off-white")
        XCTAssertLessThan(whiteBorder[(90 * 240 + 120) * 4], 160, "Center subject should remain intact")

        let blackBorder = render(.obsidianBlack)
        XCTAssertLessThan(blackBorder[2 * 240 * 4], 22, "Obsidian darkroom mat should be deep matte dark")
        XCTAssertGreaterThan(blackBorder[(90 * 240 + 120) * 4], 80, "Center subject should remain intact")
    }

    func testHighlightClippingDiagnosisDistinguishesSceneVsFilmGrade() throws {
        func makeStats(whiteByte: UInt8) throws -> EnvironmentStatistics {
            var rgba = [UInt8](repeating: 120, count: 40 * 40 * 4)
            for i in stride(from: 0, to: rgba.count, by: 4) { rgba[i + 3] = 255 }
            // Set top 5% of pixels (80 pixels) to whiteByte
            for p in 0..<80 {
                rgba[p * 4] = whiteByte
                rgba[p * 4 + 1] = whiteByte
                rgba[p * 4 + 2] = whiteByte
            }
            return try XCTUnwrap(EnvironmentStatistics.measure(rgba: rgba, width: 40, height: 40, rowBytes: 40 * 4))
        }
        let cleanScene = try makeStats(whiteByte: 210)
        let clippedOutput = try makeStats(whiteByte: 255)

        let noClip = HighlightClippingDiagnosis.diagnose(rendered: cleanScene, environment: cleanScene)
        XCTAssertEqual(noClip.cause, .none)

        let filmPush = HighlightClippingDiagnosis.diagnose(rendered: clippedOutput, environment: cleanScene)
        XCTAssertEqual(filmPush.cause, .filmHighlightPush)
        XCTAssertTrue(filmPush.label.contains("胶片致白"))

        let sceneBlown = HighlightClippingDiagnosis.diagnose(rendered: clippedOutput, environment: clippedOutput)
        XCTAssertEqual(sceneBlown.cause, .sceneOverexposed)
        XCTAssertTrue(sceneBlown.label.contains("现场过曝"))
    }

    func testPoseDirectorAlignmentCameraTiltVoiceAndDecisiveAutoShutter() throws {
        // 1. Reference photo Vision -> upright target extraction
        let ref = try XCTUnwrap(PoseTemplateTarget.fromVisionReference(
            faceBoundingBox: CGRect(x: 0.42, y: 0.66, width: 0.16, height: 0.16),
            jointsBottomLeft: [
                "leftShoulder": CGPoint(x: 0.36, y: 0.52),
                "rightShoulder": CGPoint(x: 0.64, y: 0.51),
                "leftAnkle": CGPoint(x: 0.44, y: 0.12),
                "rightAnkle": CGPoint(x: 0.58, y: 0.12)
            ]
        ))
        XCTAssertEqual(ref.kind, .customReference)
        XCTAssertEqual(ref.headCenter.x, 0.50, accuracy: 0.01)
        XCTAssertEqual(ref.headCenter.y, 0.26, accuracy: 0.01)
        XCTAssertTrue(ref.prefersLowCameraPitch)

        // 2. Full-body downward pitch coaching
        var sm = PoseDirectorStateMachine()
        let fullBody = PoseTemplateTarget.builtIn(.fullBodyLongLeg)
        let tiltedObs = PoseSubjectObservation(
            headCenter: fullBody.headCenter, headHeight: fullBody.headHeight, shoulderCenter: nil,
            eyeOpenness: 0.30, handFaceOcclusion: false, motionVelocity: 0.02, cameraDownwardPitchDegrees: 16.0
        )
        let tiltStep = sm.step(observation: tiltedObs, target: fullBody, autoShutterEnabled: true, voiceEnabled: true, now: 1.0)
        XCTAssertEqual(tiltStep.feedback.status, .adjustingCameraAngle)
        XCTAssertFalse(tiltStep.shouldFireShutter)

        // 3. Horizontal nudge + subject-facing voice cue + voice cooldown debounce
        let halfBody = PoseTemplateTarget.builtIn(.halfBodyEditorial)
        let offRight = PoseSubjectObservation(
            headCenter: CGPoint(x: 0.72, y: 0.30), headHeight: 0.21, shoulderCenter: nil,
            eyeOpenness: 0.30, handFaceOcclusion: false, motionVelocity: 0.03, cameraDownwardPitchDegrees: 0
        )
        let step1 = sm.step(observation: offRight, target: halfBody, autoShutterEnabled: true, voiceEnabled: true, now: 5.0)
        XCTAssertEqual(step1.feedback.status, .adjustingPosition)
        XCTAssertEqual(step1.feedback.horizontalNudge, -1)
        XCTAssertEqual(step1.speechToUtter, "往你右手边移半步")
        // Immediate repeat within cooldown stays quiet
        let step2 = sm.step(observation: offRight, target: halfBody, autoShutterEnabled: true, voiceEnabled: true, now: 5.5)
        XCTAssertNil(step2.speechToUtter)

        // 4. Blinking or moving blocks auto-shutter; 2 steady aligned ticks fire Decisive Auto-Shutter once + cooldown
        let blinkingAligned = PoseSubjectObservation(
            headCenter: halfBody.headCenter, headHeight: halfBody.headHeight, shoulderCenter: nil,
            eyeOpenness: 0.14, handFaceOcclusion: false, motionVelocity: 0.02, cameraDownwardPitchDegrees: 0
        )
        let blinkRes = sm.step(observation: blinkingAligned, target: halfBody, autoShutterEnabled: true, voiceEnabled: false, now: 10.0)
        XCTAssertEqual(blinkRes.feedback.status, .waitingForComposure)
        XCTAssertFalse(blinkRes.shouldFireShutter)

        let poisedAligned = PoseSubjectObservation(
            headCenter: halfBody.headCenter, headHeight: halfBody.headHeight, shoulderCenter: nil,
            eyeOpenness: 0.30, handFaceOcclusion: false, motionVelocity: 0.02, cameraDownwardPitchDegrees: 0
        )
        let readyTick1 = sm.step(observation: poisedAligned, target: halfBody, autoShutterEnabled: true, voiceEnabled: false, now: 10.2)
        XCTAssertEqual(readyTick1.feedback.status, .lockedReady)
        XCTAssertFalse(readyTick1.shouldFireShutter, "First ready tick arms stability hold")

        let readyTick2 = sm.step(observation: poisedAligned, target: halfBody, autoShutterEnabled: true, voiceEnabled: false, now: 10.4)
        XCTAssertTrue(readyTick2.shouldFireShutter, "Second consecutive poised tick triggers Decisive Auto-Shutter")

        // Cooldown prevents machine-gunning right after firing
        _ = sm.step(observation: poisedAligned, target: halfBody, autoShutterEnabled: true, voiceEnabled: false, now: 10.6)
        let cooldownTick = sm.step(observation: poisedAligned, target: halfBody, autoShutterEnabled: true, voiceEnabled: false, now: 10.8)
        XCTAssertFalse(cooldownTick.shouldFireShutter)
    }
}
