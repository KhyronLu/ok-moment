#if canImport(UIKit)
import UIKit
import Combine
import CoreImage
import CoreVideo
import Vision

/// Auxiliary work never owns camera/session state and never edits the capture stack.
@MainActor
final class ViewfinderServices: ObservableObject {
    @Published private(set) var thumbnails: [String: UIImage] = [:]
    @Published private(set) var recommendation: SceneRecommendation?
    @Published private(set) var metrics = ViewfinderMetrics()
    private var engine = SceneRecommendationEngine()
    nonisolated private let worker: ViewfinderWorker

    init(recipes: [CameraRecipe]) {
        worker = ViewfinderWorker(recipes: recipes)
        worker.onThumbnails = { [weak self] images, generation in
            Task { @MainActor [weak self] in
                guard let self, self.worker.isCurrent(generation) else { return }
                self.thumbnails = images
            }
        }
        worker.onSignals = { [weak self] signals, time, generation in
            Task { @MainActor [weak self] in
                guard let self, self.worker.acceptsSignals(generation) else { return }
                self.engine.update(signals, at: time)
                self.recommendation = self.engine.recommendation
            }
        }
        worker.onMetrics = { [weak self] value in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.metrics = value
                if value.recognitionTargetHz == 0 {
                    self.engine.suspend(); self.recommendation = nil
                }
            }
        }
    }

    func setActive(_ active: Bool) {
        worker.setActive(active)
        if !active { engine.suspend(); recommendation = nil; thumbnails = [:] }
    }
    func setRecommendationsEnabled(_ enabled: Bool) {
        worker.setRecommendationsEnabled(enabled)
        engine.suspend(); recommendation = nil
    }
    func selectRecipe(id: String) {
        engine.selectedRecipeID = id
        recommendation = engine.recommendation
    }
    func dismissRecommendation() {
        engine.dismiss(); recommendation = engine.recommendation
    }
    func setCropAspect(_ aspect: Float?) { worker.setCropAspect(aspect) }

    /// Connection already supplies upright pixels. No extra rotation/mirroring here.
    nonisolated func submit(pixelBuffer: CVPixelBuffer, beauty: BeautyParams) {
        worker.submit(pixelBuffer: pixelBuffer, beauty: beauty)
    }
    /// Call once after each successful main-preview GPU completion, not on draw attempts.
    nonisolated func recordPreviewFrame(id: UInt64) { worker.recordPreviewFrame(id: id) }

    /// A one-off same-scene demo; this deliberately supplies no invented Vision results.
    func setDemoImage(_ image: CIImage, beauty: BeautyParams) {
        worker.submitDemo(image, beauty: beauty)
    }
}

private final class ViewfinderWorker: @unchecked Sendable {
    // Assigned once during the owning main-actor object's initialization, before any submit.
    var onThumbnails: (([String: UIImage], UInt64) -> Void)?
    var onSignals: ((SceneSignals, TimeInterval, UInt64) -> Void)?
    var onMetrics: ((ViewfinderMetrics) -> Void)?
    private let lock = NSLock()
    private let thumbnailQueue = DispatchQueue(label: "okmoment.thumbnail", qos: .utility)
    private let recognitionQueue = DispatchQueue(label: "okmoment.scene", qos: .utility)
    private let recipes: [CameraRecipe]
    // Created/used only on their respective queues. No shared mutable filter instances.
    private lazy var thumbnailPipeline = ImagePipeline()
    private lazy var thumbnailContext: CIContext = {
        let options: [CIContextOption: Any] = [.cacheIntermediates: false, .priorityRequestLow: true,
            .workingColorSpace: thumbnailPipeline.colorSpace, .outputColorSpace: thumbnailPipeline.colorSpace]
        return thumbnailPipeline.device.map { CIContext(mtlDevice: $0, options: options) }
            ?? CIContext(options: options)
    }()
    private lazy var recognitionContext = CIContext(options: [.cacheIntermediates: false,
        .priorityRequestLow: true, .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
    private var active = false
    private var recommendationsEnabled = true
    private var generation: UInt64 = 0
    private var aspect: Float?
    private var thumbnailInFlight = false
    private var recognitionInFlight = false
    private var pendingDemo: (CIImage, BeautyParams)?
    private var lastThumbnail: TimeInterval = -.infinity
    private var lastRecognition: TimeInterval = -.infinity
    private var windowStart: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var previewFrames = 0
    private var lastPreviewFrame: UInt64?
    private var thumbnailBatches = 0
    private var recognitions = 0
    private var metrics = ViewfinderMetrics()
    private var budget = ViewfinderBudget()

    init(recipes: [CameraRecipe]) {
        let ids = ["portra", "ccd", "gr", "chrome", "mono"]
        self.recipes = ids.compactMap { id in recipes.first { $0.id == id } }
    }
    func isCurrent(_ value: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return active && generation == value
    }
    func acceptsSignals(_ value: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return active && recommendationsEnabled && budget.recognitionHz > 0 && generation == value
    }
    func setActive(_ value: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard active != value else { return }
        active = value; generation &+= 1
        pendingDemo = nil
        lastThumbnail = -.infinity; lastRecognition = -.infinity
        windowStart = ProcessInfo.processInfo.systemUptime
        previewFrames = 0; thumbnailBatches = 0; recognitions = 0
        lastPreviewFrame = nil
        budget = ViewfinderBudget(); metrics = ViewfinderMetrics()
    }
    func setRecommendationsEnabled(_ value: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard recommendationsEnabled != value else { return }
        recommendationsEnabled = value; generation &+= 1; lastRecognition = -.infinity
    }
    func setCropAspect(_ value: Float?) {
        lock.lock(); defer { lock.unlock() }
        let valid = value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        if aspect != valid { aspect = valid; generation &+= 1; lastThumbnail = -.infinity }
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
        metrics.thumbnailTargetFPS = budget.thumbnailFPS
        metrics.thumbnailDimension = budget.thumbnailDimension
        metrics.recognitionTargetHz = recommendationsEnabled ? budget.recognitionHz : 0
        let snapshot = metrics
        previewFrames = 0; thumbnailBatches = 0; recognitions = 0; windowStart = now
        lock.unlock()
        onMetrics?(snapshot)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--viewfinder-diagnostics") {
            NSLog("Viewfinder preview=%.1f fps thumbs=%.1f fps scene=%.2f Hz thumb=%.1f ms scene=%.1f ms targets=%.1f/%.2f slow=%@", snapshot.previewFPS, snapshot.thumbnailFPS, snapshot.recognitionHz, snapshot.thumbnailMilliseconds, snapshot.recognitionMilliseconds, snapshot.thumbnailTargetFPS, snapshot.recognitionTargetHz, snapshot.previewSlow ? "yes" : "no")
        }
        #endif
    }

    func submit(pixelBuffer: CVPixelBuffer, beauty: BeautyParams) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        guard active else { lock.unlock(); return }
        let token = generation, crop = aspect, dimension = budget.thumbnailDimension
        var doThumbnails = false, doRecognition = false
        if now - lastThumbnail >= 1 / budget.thumbnailFPS {
            if thumbnailInFlight { metrics.droppedThumbnailFrames += 1 }
            else { thumbnailInFlight = true; lastThumbnail = now; doThumbnails = true }
        }
        if recommendationsEnabled && budget.recognitionHz > 0 && now - lastRecognition >= 1 / budget.recognitionHz {
            if recognitionInFlight { metrics.droppedRecognitionFrames += 1 }
            else { recognitionInFlight = true; lastRecognition = now; doRecognition = true }
        }
        lock.unlock()
        // Captured CVPixelBuffer remains alive until that queue's synchronous render ends.
        if doThumbnails {
            thumbnailQueue.async { [self] in
                autoreleasepool {
                    renderThumbnails(CIImage(cvPixelBuffer: pixelBuffer),
                        legacySource: CIImage(cvPixelBuffer: pixelBuffer, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!]),
                        beauty: beauty, crop: crop, dimension: dimension, token: token)
                }
            }
        }
        if doRecognition {
            recognitionQueue.async { [self] in
                autoreleasepool { recognize(CIImage(cvPixelBuffer: pixelBuffer), crop: crop, token: token) }
            }
        }
    }

    func submitDemo(_ image: CIImage, beauty: BeautyParams) {
        lock.lock()
        guard active else { lock.unlock(); return }
        if thumbnailInFlight {
            pendingDemo = (image, beauty) // Coalesce demo slider changes; never queue every edit.
            lock.unlock(); return
        }
        thumbnailInFlight = true
        let token = generation, crop = aspect, dimension = budget.thumbnailDimension
        lock.unlock()
        thumbnailQueue.async { [self] in
            autoreleasepool { renderThumbnails(image, legacySource: image, beauty: beauty,
                                               crop: crop, dimension: dimension, token: token) }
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

    private func renderThumbnails(_ source: CIImage, legacySource: CIImage, beauty: BeautyParams,
                                  crop: Float?, dimension: Int, token: UInt64) {
        let started = ProcessInfo.processInfo.systemUptime
        var images: [String: UIImage] = [:]
        if isCurrent(token) {
            let native = scaled(source, crop: crop, dimension: dimension)
            let legacy = scaled(legacySource, crop: crop, dimension: dimension)
            for recipe in recipes {
                guard isCurrent(token) else { break }
                let input = ColorStyleLUTCache.handles(recipe.lutName) ? native : legacy
                let stack = EditStack(recipeId: recipe.id, recipeStrength: recipe.defaultStrength, beauty: beauty)
                let image = thumbnailPipeline.process(input, recipe: recipe, stack: stack)
                if let cg = thumbnailContext.createCGImage(image, from: image.extent.integral,
                        format: .RGBA8, colorSpace: thumbnailPipeline.colorSpace) {
                    images[recipe.id] = UIImage(cgImage: cg)
                }
            }
        }
        lock.lock()
        thumbnailInFlight = false
        let valid = active && generation == token
        if valid {
            metrics.thumbnailMilliseconds = (ProcessInfo.processInfo.systemUptime - started) * 1_000
            if images.count == recipes.count { thumbnailBatches += 1 }
            else { metrics.auxiliaryFailures += 1 }
        }
        let nextDemo = pendingDemo
        pendingDemo = nil
        lock.unlock()
        if valid, images.count == recipes.count { onThumbnails?(images, token) }
        if let nextDemo { submitDemo(nextDemo.0, beauty: nextDemo.1) }
    }

    private func recognize(_ source: CIImage, crop: Float?, token: UInt64) {
        let started = ProcessInfo.processInfo.systemUptime
        var signals = SceneSignals(), succeeded = false
        if acceptsSignals(token) {
            let small = scaled(source, crop: crop, dimension: 256)
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
            if let image = recognitionContext.createCGImage(small, from: small.extent.integral,
                    format: .RGBA8, colorSpace: colorSpace) {
                let faces = VNDetectFaceRectanglesRequest()
                let classes = VNClassifyImageRequest()
                do {
                    // Recheck after bitmap preparation: disabling recommendations or a
                    // performance pause must not start a previously admitted Vision job.
                    guard acceptsSignals(token) else { throw CancellationError() }
                    try VNImageRequestHandler(cgImage: image, orientation: .up).perform([faces, classes])
                    signals = statistics(small, colorSpace: colorSpace)
                    signals.faceConfidence = faces.results?.filter { $0.boundingBox.width * $0.boundingBox.height >= 0.012 }
                        .map(\.confidence).max() ?? 0
                    // Exact revision-2 supported identifiers, normalized from underscores.
                    // Unknown future labels stay silent; no substring/guessed-label matches.
                    for result in classes.results ?? [] {
                        let key = result.identifier.lowercased().replacingOccurrences(of: "_", with: " ")
                        let confidence = result.confidence
                        if ["people"].contains(key) {
                            signals.portrait = max(signals.portrait, confidence)
                        }
                        if ["food", "flower", "plant", "sky", "beach", "mountain", "garden", "forest", "fruit", "decorative plant", "waterfall", "sunset sunrise"].contains(key) {
                            signals.colorfulScene = max(signals.colorfulScene, confidence)
                        }
                        if ["street", "building", "skyscraper", "cityscape"].contains(key) {
                            signals.street = max(signals.street, confidence)
                        }
                        if ["night sky", "stairs", "cloudy", "storm", "tunnel"].contains(key) {
                            signals.monochromeScene = max(signals.monochromeScene, confidence)
                        }
                        if ["living room", "table", "desk", "furniture", "kitchen", "dog", "cat", "interior room", "kitchen room", "bedroom", "dining room"].contains(key) {
                            signals.daily = max(signals.daily, confidence)
                        }
                    }
                    succeeded = true
                } catch { /* Auxiliary failure is silent and must not affect shutter/preview. */ }
            }
        }
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        recognitionInFlight = false
        let valid = active && recommendationsEnabled && budget.recognitionHz > 0 && generation == token
        if valid {
            metrics.recognitionMilliseconds = (now - started) * 1_000
            if succeeded { recognitions += 1 } else { metrics.auxiliaryFailures += 1 }
        }
        lock.unlock()
        if valid { onSignals?(succeeded ? signals : SceneSignals(), now, token) }
    }

    private func statistics(_ image: CIImage, colorSpace: CGColorSpace) -> SceneSignals {
        let sample = scaled(image, crop: nil, dimension: 32)
        let width = max(1, Int(sample.extent.width)), height = max(1, Int(sample.extent.height))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { pointer in
            recognitionContext.render(sample, toBitmap: pointer.baseAddress!, rowBytes: width * 4,
                bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBA8, colorSpace: colorSpace)
        }
        var sum: Float = 0, squared: Float = 0, saturation: Float = 0, skin: Float = 0
        for offset in stride(from: 0, to: bytes.count, by: 4) {
            let r = Float(bytes[offset]) / 255, g = Float(bytes[offset + 1]) / 255, b = Float(bytes[offset + 2]) / 255
            let light = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let maximum = max(r, max(g, b)), minimum = min(r, min(g, b))
            sum += light; squared += light * light
            saturation += maximum > 0 ? (maximum - minimum) / maximum : 0
            if r > 0.37 && g > 0.16 && b > 0.08 && r > g && r > b && r - g > 0.06 && maximum - minimum > 0.06 { skin += 1 }
        }
        let count = Float(width * height), mean = sum / count
        return SceneSignals(luminance: mean, saturation: saturation / count,
            contrast: sqrt(max(0, squared / count - mean * mean)), skinFraction: skin / count)
    }
}
#endif
