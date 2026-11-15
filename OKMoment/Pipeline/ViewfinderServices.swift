#if canImport(UIKit)
import UIKit
import Combine
import CoreImage
import CoreVideo
import Metal

/// Auxiliary work never owns camera/session state and never edits the capture stack.
@MainActor
final class ViewfinderServices: ObservableObject {
    @Published private(set) var thumbnails: [String: UIImage] = [:]
    @Published private(set) var adjustment: AutoAdjustmentProposal?
    @Published private(set) var metrics = ViewfinderMetrics()
    private var engine = AutoAdjustmentEngine()
    private var active = false
    private var enabled = true
    private var currentRecipe: CameraRecipe?
    private var currentStack: EditStack?
    nonisolated private let worker: ViewfinderWorker

    init(recipes: [CameraRecipe], analysis: EnvironmentAnalysis.Operation? = nil) {
        worker = ViewfinderWorker(recipes: recipes, analysis: analysis)
        worker.onThumbnails = { [weak self] images, generation in
            Task { @MainActor [weak self] in
                guard let self, self.worker.acceptsThumbnails(generation) else { return }
                self.thumbnails = images
            }
        }
        worker.onAnalysis = { [weak self] result, suggestion, recipe, stack, time, generation in
            Task { @MainActor [weak self] in
                guard let self, self.worker.acceptsAnalysis(generation),
                      self.currentRecipe == recipe, self.currentStack == stack else { return }
                guard let result else {
                    self.engine.suspend(); self.engine.resume(); self.adjustment = nil; return
                }
                self.engine.update(rendered: result.rendered, environment: result.environment, stack: stack, at: time, recipeSuggestion: suggestion)
                self.adjustment = self.engine.proposal?.baseStack == self.currentStack ? self.engine.proposal : nil
            }
        }
        worker.onMetrics = { [weak self] value, generation in
            Task { @MainActor [weak self] in
                guard let self, self.worker.isCurrent(generation) else { return }
                let wasPaused = self.metrics.recognitionTargetHz == 0
                self.metrics = value
                if value.recognitionTargetHz == 0 {
                    self.engine.suspend(); self.adjustment = nil
                } else if wasPaused && self.active && self.enabled { self.engine.resume() }
            }
        }
    }

    func setActive(_ value: Bool) {
        guard active != value else { return }
        active = value
        worker.setActive(value)
        if value && enabled { engine.resume() }
        else { engine.suspend(); adjustment = nil }
        if !value { thumbnails = [:] }
    }
    func setAutoAdjustEnabled(_ value: Bool) {
        guard enabled != value else { return }
        enabled = value
        worker.setAutoAdjustEnabled(value)
        engine.suspend(); adjustment = nil
        if value && active { engine.resume() }
    }
    func setThumbnailsEnabled(_ value: Bool) {
        worker.setThumbnailsEnabled(value)
        if !value { thumbnails = [:] }
    }
    func updateContext(recipe: CameraRecipe, stack: EditStack) {
        guard currentRecipe != recipe || currentStack != stack else { return }
        currentRecipe = recipe; currentStack = stack
        worker.updateContext(recipe: recipe, stack: stack)
        engine.suspend(); adjustment = nil
        if active && enabled { engine.resume() }
    }
    func dismissAdjustment() { engine.dismiss(); adjustment = nil }
    /// Call before changing the stack, preserving suppression for the measured raw environment.
    func appliedAdjustment() { engine.applied(); adjustment = nil }
    func setCropAspect(_ aspect: Float?) {
        if worker.setCropAspect(aspect) {
            engine.suspend(); adjustment = nil
            if active && enabled { engine.resume() }
        }
    }

    /// Connection supplies upright pixels. No extra rotation/mirroring here.
    nonisolated func submit(pixelBuffer: CVPixelBuffer, recipe: CameraRecipe, stack: EditStack,
                            beautyAnalysis: ModelBeautyAnalysis? = nil) {
        worker.submit(pixelBuffer: pixelBuffer, recipe: recipe, stack: stack,beautyAnalysis:beautyAnalysis)
    }
    nonisolated func recordPreviewFrame(id: UInt64) { worker.recordPreviewFrame(id: id) }
    func setDemoImage(_ image: CIImage, recipe: CameraRecipe, stack: EditStack) {
        worker.submitDemo(image, recipe: recipe, stack: stack)
    }
}

private final class ViewfinderWorker: @unchecked Sendable {
    // Assigned once during the owning main-actor object's initialization, before any submit.
    var onThumbnails: (([String: UIImage], UInt64) -> Void)?
    var onAnalysis: ((EnvironmentAnalysis.Measurements?, AutoRecipeSuggestion?, CameraRecipe, EditStack, TimeInterval, UInt64) -> Void)?
    var onMetrics: ((ViewfinderMetrics, UInt64) -> Void)?
    private let lock = NSLock()
    private let thumbnailQueue = DispatchQueue(label: "okmoment.thumbnail", qos: .utility)
    private let recognitionQueue = DispatchQueue(label: "okmoment.analysis", qos: .utility)
    private let recipes: [CameraRecipe]
    // Created/used only on their respective queues. No shared mutable filter instances.
    private lazy var thumbnailPipeline = ImagePipeline()
    private lazy var thumbnailCommandQueue = thumbnailPipeline.device?.makeCommandQueue()
    private var thumbnailTextures: [MTLTexture] = []
    private lazy var thumbnailContext: CIContext = {
        let options: [CIContextOption: Any] = [.cacheIntermediates: false, .priorityRequestLow: true,
            .workingColorSpace: thumbnailPipeline.colorSpace, .outputColorSpace: thumbnailPipeline.colorSpace]
        return thumbnailPipeline.device.map { CIContext(mtlDevice: $0, options: options) }
            ?? CIContext(options: options)
    }()
    private lazy var analyzer = EnvironmentAnalysis()
    private lazy var candidateAnalyzer = EnvironmentAnalysis(maximumDimension: 96)
    private let analysis: EnvironmentAnalysis.Operation?
    private var currentRecipe: CameraRecipe?
    private var currentStack: EditStack?
    private var active = false
    private var autoAdjustEnabled = true
    private var thumbnailsEnabled = true
    private var generation: UInt64 = 0
    private var thumbnailGeneration: UInt64 = 0
    private var aspect: Float?
    private var thumbnailInFlight = false
    private var recognitionInFlight = false
    private var pendingDemo: (CIImage, CameraRecipe, EditStack)?
    private var thumbnailCadence = ViewfinderCadence()
    private var analysisCadence = ViewfinderCadence()
    private var lastRecipeAnalysis: TimeInterval = -.infinity
    // Accessed only on recognitionQueue. Never reused across context generations or environments.
    private var cachedRecipe: (suggestion: AutoRecipeSuggestion, environment: EnvironmentStatistics,
                               time: TimeInterval, generation: UInt64)?
    private var windowStart: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var previewFrames = 0
    private var lastPreviewFrame: UInt64?
    private var thumbnailBatches = 0
    private var recognitions = 0
    private var metrics = ViewfinderMetrics()
    private var budget = ViewfinderBudget()
    private var hasLiveBeauty: Bool {
        currentStack?.usesContourBeauty == true && currentStack?.beauty != .zero
    }
    private var thumbnailRate: Double {
        thumbnailsEnabled ? min(budget.thumbnailFPS, hasLiveBeauty ? 10 : 12) : 0
    }
    private var recognitionRate: Double {
        hasLiveBeauty ? min(budget.recognitionHz, 0.75) : budget.recognitionHz
    }

    init(recipes: [CameraRecipe], analysis: EnvironmentAnalysis.Operation?) {
        self.recipes = recipes
        self.analysis = analysis
    }
    func isCurrent(_ value: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return active && generation == value
    }
    func acceptsThumbnails(_ value: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return active && thumbnailsEnabled && thumbnailGeneration == value
    }
    func acceptsAnalysis(_ value: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return active && autoAdjustEnabled && recognitionRate > 0 && generation == value
    }
    func setActive(_ value: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard active != value else { return }
        active = value; generation &+= 1
        thumbnailGeneration &+= 1
        pendingDemo = nil
        thumbnailCadence.reset(); analysisCadence.reset()
        windowStart = ProcessInfo.processInfo.systemUptime
        previewFrames = 0; thumbnailBatches = 0; recognitions = 0
        lastPreviewFrame = nil
        budget = ViewfinderBudget(); metrics = ViewfinderMetrics()
    }
    func setAutoAdjustEnabled(_ value: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard autoAdjustEnabled != value else { return }
        autoAdjustEnabled = value; generation &+= 1; analysisCadence.reset()
    }
    func setThumbnailsEnabled(_ value: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard thumbnailsEnabled != value else { return }
        thumbnailsEnabled = value
        thumbnailGeneration &+= 1
        thumbnailCadence.reset()
        pendingDemo = nil
    }
    func updateContext(recipe: CameraRecipe, stack: EditStack) {
        lock.lock(); defer { lock.unlock() }
        guard currentRecipe != recipe || currentStack != stack else { return }
        if currentStack?.modelBeautyVersion != stack.modelBeautyVersion ||
            currentStack.map(thumbnailBeauty) != thumbnailBeauty(stack) {
            thumbnailGeneration &+= 1
            thumbnailCadence.reset()
        }
        currentRecipe = recipe; currentStack = stack
        generation &+= 1; pendingDemo = nil
    }
    @discardableResult func setCropAspect(_ value: Float?) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let valid = value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        guard aspect != valid else { return false }
        aspect = valid; generation &+= 1; thumbnailGeneration &+= 1
        thumbnailCadence.reset(); analysisCadence.reset()
        return true
    }
    func recordPreviewFrame(id: UInt64) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        guard active else { lock.unlock(); return }
        // Repainting the same camera buffer does not count as another live frame.
        if lastPreviewFrame != id { previewFrames += 1; lastPreviewFrame = id }
        let elapsed = now - windowStart
        guard elapsed >= 1 else { lock.unlock(); return }
        metrics.previewFPS = Double(previewFrames) / elapsed
        metrics.thumbnailFPS = Double(thumbnailBatches) / elapsed
        metrics.recognitionHz = Double(recognitions) / elapsed
        metrics.previewSlow = metrics.previewFPS < 24
        budget.record(previewFPS: metrics.previewFPS)
        metrics.thumbnailTargetFPS = thumbnailRate
        metrics.thumbnailDimension = budget.thumbnailDimension
        metrics.recognitionTargetHz = autoAdjustEnabled ? recognitionRate : 0
        let snapshot = metrics, token = generation
        previewFrames = 0; thumbnailBatches = 0; recognitions = 0; windowStart = now
        lock.unlock()
        onMetrics?(snapshot, token)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--viewfinder-diagnostics") {
            NSLog("Viewfinder preview=%.1f fps thumbs=%.1f fps scene=%.2f Hz thumb=%.1f ms scene=%.1f ms targets=%.1f/%.2f slow=%@ scene=analysis", snapshot.previewFPS, snapshot.thumbnailFPS, snapshot.recognitionHz, snapshot.thumbnailMilliseconds, snapshot.recognitionMilliseconds, snapshot.thumbnailTargetFPS, snapshot.recognitionTargetHz, snapshot.previewSlow ? "yes" : "no")
        }
        #endif
    }

    func submit(pixelBuffer: CVPixelBuffer, recipe: CameraRecipe, stack: EditStack,
                beautyAnalysis: ModelBeautyAnalysis? = nil) {
        submitImage(CIImage(cvPixelBuffer: pixelBuffer),
            legacySource: CIImage(cvPixelBuffer: pixelBuffer, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!]),
            recipe: recipe, stack: stack, demo: false,beautyAnalysis:beautyAnalysis)
    }

    func submitDemo(_ image: CIImage, recipe: CameraRecipe, stack: EditStack) {
        submitImage(image, legacySource: image, recipe: recipe, stack: stack, demo: true,beautyAnalysis:nil)
    }

    private func submitImage(_ source: CIImage, legacySource: CIImage,
                             recipe: CameraRecipe, stack: EditStack, demo: Bool,
                             beautyAnalysis: ModelBeautyAnalysis?) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        guard active, currentRecipe == recipe, currentStack == stack else { lock.unlock(); return }
        let token = generation, thumbnailToken = thumbnailGeneration, crop = aspect
        let dimension = hasLiveBeauty ? min(96, budget.thumbnailDimension) : budget.thumbnailDimension
        var doThumbnails = false, doAnalysis = false
        if thumbnailsEnabled && (demo || thumbnailCadence.consumeIfDue(at: now, rate: thumbnailRate)) {
            if thumbnailInFlight {
                metrics.droppedThumbnailFrames += 1
                if demo { pendingDemo = (source, recipe, stack) }
            } else { thumbnailInFlight = true; doThumbnails = true }
        }
        if autoAdjustEnabled && analysisCadence.consumeIfDue(at: now, rate: recognitionRate) {
            if recognitionInFlight { metrics.droppedRecognitionFrames += 1 }
            else { recognitionInFlight = true; doAnalysis = true }
        }
        lock.unlock()
        // CIImage retains the CVPixelBuffer through these synchronous queue jobs.
        if doThumbnails {
            thumbnailQueue.async { [self] in
                autoreleasepool { renderThumbnails(source, legacySource: legacySource, stack:stack,
                    beautyAnalysis:beautyAnalysis,crop: crop, dimension: dimension, token: thumbnailToken) }
            }
        }
        if doAnalysis {
            recognitionQueue.async { [self] in
                autoreleasepool { analyze(source, legacySource: legacySource, recipe: recipe, stack: stack,beautyAnalysis:beautyAnalysis, token: token) }
            }
        }
    }

    private func scaled(_ image: CIImage, crop: Float?, dimension: Int) -> CIImage {
        var source = image
        if let crop {
            let e = source.extent, ratio = CGFloat(crop)
            let size = e.width / e.height > ratio
                ? CGSize(width: e.height * ratio, height: e.height)
                : CGSize(width: e.width, height: e.width / ratio)
            source = source.cropped(to: CGRect(x: e.midX - size.width / 2,
                y: e.midY - size.height / 2, width: size.width, height: size.height))
        }
        let e = source.extent
        let factor = min(1, CGFloat(dimension) / max(e.width, e.height))
        let target = CGRect(x: 0, y: 0, width: max(1, min(CGFloat(dimension), floor(e.width * factor))),
                            height: max(1, min(CGFloat(dimension), floor(e.height * factor))))
        return source.transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
            .transformed(by: CGAffineTransform(scaleX: factor, y: factor)).cropped(to: target)
    }

    private func renderThumbnails(_ source: CIImage, legacySource: CIImage, stack: EditStack,
                                  beautyAnalysis: ModelBeautyAnalysis?, crop: Float?, dimension: Int, token: UInt64) {
        let started = ProcessInfo.processInfo.systemUptime
        let images = thumbnailBatch(source, legacySource: legacySource, stack: stack,
                                    beautyAnalysis: beautyAnalysis, crop: crop, dimension: dimension, token: token)
        lock.lock()
        thumbnailInFlight = false
        let valid = active && thumbnailsEnabled && thumbnailGeneration == token
        if valid {
            metrics.thumbnailMilliseconds = (ProcessInfo.processInfo.systemUptime - started) * 1_000
            if images != nil { thumbnailBatches += 1 }
            else { metrics.auxiliaryFailures += 1 }
        }
        let nextDemo = pendingDemo
        pendingDemo = nil
        lock.unlock()
        if valid, let images { onThumbnails?(images, token) }
        if let nextDemo { submitDemo(nextDemo.0, recipe: nextDemo.1, stack: nextDemo.2) }
    }

    private func thumbnailBeauty(_ stack: EditStack) -> BeautyParams {
        stack.usesContourBeauty ? BeautyParams(brighten: stack.beauty.brighten) : stack.beauty
    }

    private func thumbnailBatch(_ source: CIImage, legacySource: CIImage, stack: EditStack,
                                beautyAnalysis: ModelBeautyAnalysis?, crop: Float?, dimension: Int,
                                token: UInt64) -> [String: UIImage]? {
        guard acceptsThumbnails(token), !recipes.isEmpty else { return nil }
        let native = scaled(source, crop: crop, dimension: dimension)
        let legacy = scaled(legacySource, crop: crop, dimension: dimension)
        let width = native.extent.width, height = native.extent.height
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        guard let device = thumbnailPipeline.device, let command = thumbnailCommandQueue?.makeCommandBuffer() else { return nil }
        if thumbnailTextures.count != recipes.count || thumbnailTextures.first?.width != Int(width) ||
            thumbnailTextures.first?.height != Int(height) {
            let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                width: Int(width), height: Int(height), mipmapped: false)
            description.storageMode = .shared
            description.usage = [.shaderRead, .shaderWrite, .renderTarget]
            thumbnailTextures = recipes.compactMap { _ in device.makeTexture(descriptor: description) }
        }
        guard thumbnailTextures.count == recipes.count else { return nil }
        let beauty = thumbnailBeauty(stack)
        for (index, recipe) in recipes.enumerated() {
            let input = (recipe.isOriginal || ColorStyleLUTCache.handles(recipe.lutName)) ? native : legacy
            var edit = EditStack(recipeId: recipe.id, recipeStrength: recipe.defaultStrength, beauty: beauty)
            edit.tweaks["beauty.modelVersion"] = stack.tweaks["beauty.modelVersion"]
            let image = thumbnailPipeline.process(input, recipe: recipe, stack: edit, beautyAnalysis: beautyAnalysis)
            let destination = CIRenderDestination(mtlTexture: thumbnailTextures[index], commandBuffer: command)
            destination.colorSpace = thumbnailPipeline.colorSpace
            destination.isFlipped = true
            destination.alphaMode = .premultiplied
            guard (try? thumbnailContext.startTask(toRender: image, from: bounds, to: destination, at: .zero)) != nil else { return nil }
        }
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else { return nil }
        let rowBytes = Int(width)*4
        let region = MTLRegionMake2D(0, 0, Int(width), Int(height))
        let format = CGBitmapInfo.byteOrder32Little.union(.init(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
        var result: [String: UIImage] = [:]
        for (index, recipe) in recipes.enumerated() {
            var data = Data(count: rowBytes*Int(height))
            data.withUnsafeMutableBytes { bytes in
                thumbnailTextures[index].getBytes(bytes.baseAddress!, bytesPerRow: rowBytes, from: region, mipmapLevel: 0)
            }
            guard let provider = CGDataProvider(data: data as CFData),
                  let tile = CGImage(width: Int(width), height: Int(height), bitsPerComponent: 8, bitsPerPixel: 32,
                    bytesPerRow: rowBytes, space: thumbnailPipeline.colorSpace, bitmapInfo: format,
                    provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
            result[recipe.id] = UIImage(cgImage: tile)
        }
        return result
    }

    private func analyze(_ source: CIImage, legacySource: CIImage,
                         recipe: CameraRecipe, stack: EditStack,beautyAnalysis:ModelBeautyAnalysis?,token: UInt64) {
        let started = ProcessInfo.processInfo.systemUptime
        var result: EnvironmentAnalysis.Measurements?
        var suggestion: AutoRecipeSuggestion?
        if acceptsAnalysis(token) {
            do {
                if let analysis { result = try analysis(source, legacySource, recipe, stack) }
                else { result = try analyzer.analyze(source: source, legacySource: legacySource, recipe: recipe, stack: stack,beautyAnalysis:beautyAnalysis) }
            } catch { /* Auxiliary failure must never block the shutter or change the stack. */ }
        }
        if let result {
            if let cachedRecipe, cachedRecipe.generation == token,
               started - cachedRecipe.time <= 3,
               result.environment.distance(to: cachedRecipe.environment) <= 0.045 {
                suggestion = cachedRecipe.suggestion
            } else { cachedRecipe = nil }
            if analysis == nil, ProcessInfo.processInfo.systemUptime - started < 0.6,
               result.rendered.sampleCount >= 4_096,
               result.rendered.p95 - result.rendered.p05 >= 0.08,
               reserveRecipeAnalysis(at: started, token: token) {
                suggestion = evaluateRecipes(source, legacySource: legacySource,
                    current: result, recipe: recipe, stack: stack,beautyAnalysis:beautyAnalysis,token: token)
                cachedRecipe = suggestion.map { ($0, result.environment, started, token) }
            }
        } else { cachedRecipe = nil }
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        recognitionInFlight = false
        let valid = active && autoAdjustEnabled && recognitionRate > 0 && generation == token
        if valid {
            metrics.recognitionMilliseconds = (now - started) * 1_000
            if result != nil { recognitions += 1 } else { metrics.auxiliaryFailures += 1 }
        }
        lock.unlock()
        if valid { onAnalysis?(result, suggestion, recipe, stack, now, token) }
    }

    private func reserveRecipeAnalysis(at time: TimeInterval, token: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard active, autoAdjustEnabled, generation == token,
              recognitionRate >= 1.5, metrics.previewFPS >= 26,
              time - lastRecipeAnalysis >= 2.5 else { return false }
        lastRecipeAnalysis = time
        return true
    }

    /// Compare measured correction cost, not scene labels or an assumed aesthetic ranking.
    /// A result may survive briefly only while the same raw environment/context stays stable.
    private func evaluateRecipes(_ source: CIImage, legacySource: CIImage,
                                 current: EnvironmentAnalysis.Measurements,
                                 recipe: CameraRecipe, stack: EditStack,beautyAnalysis:ModelBeautyAnalysis?,token: UInt64) -> AutoRecipeSuggestion? {
        guard let baseline = try? candidateAnalyzer.analyze(source: source, legacySource: legacySource,
                recipe: recipe, stack: stack,beautyAnalysis:beautyAnalysis) else { return nil }
        let currentCost = AutoAdjustmentEstimator.correctionCost(baseline.rendered)
        // A chosen look may intentionally be warm/dark/contrasty. Do not suggest
        // neutralizing it when the unstyled environment itself has no clear defect.
        guard currentCost >= 0.04,
              AutoAdjustmentEstimator.correctionCost(current.environment) >= 0.04 else { return nil }
        var candidates: [(CameraRecipe, EnvironmentStatistics, Float)] = []
        let started = ProcessInfo.processInfo.systemUptime
        for candidate in recipes where !candidate.isOriginal && ColorStyleLUTCache.handles(candidate.lutName) {
            guard acceptsAnalysis(token), ProcessInfo.processInfo.systemUptime - started < 0.6 else { return nil }
            var candidateStack = stack
            candidateStack.recipeId = candidate.id
            candidateStack.recipeStrength = candidate.defaultStrength
            guard let measured = try? candidateAnalyzer.analyze(source: source, legacySource: legacySource,
                    recipe: candidate, stack: candidateStack,beautyAnalysis:beautyAnalysis) else { return nil }
            candidates.append((candidate, measured.rendered, AutoAdjustmentEstimator.correctionCost(measured.rendered)))
        }
        candidates.sort { $0.2 < $1.2 }
        guard acceptsAnalysis(token), candidates.count >= 2,
              let best = candidates.first, best.0.id != recipe.id,
              best.2 < currentCost - max(0.04, currentCost * 0.25),
              candidates[1].2 - best.2 >= 0.015 else { return nil }
        return AutoRecipeSuggestion(recipe: best.0,
            delta: AutoAdjustmentEstimator.estimate(rendered: best.1, environment: current.environment))
    }

}
#endif
