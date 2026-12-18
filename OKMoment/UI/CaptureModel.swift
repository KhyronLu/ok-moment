import SwiftUI

@MainActor
final class CaptureModel: ObservableObject {
    let frames = FrameStore()
    let framing = FramingReference()
    let store: CaptureStore?
    let recipes: [CameraRecipe]
    let preferences: PreferenceStore
    let isDemo = ProcessInfo.processInfo.arguments.contains("--demo")
    @Published private(set) var selectedRecipe: CameraRecipe
    @Published private(set) var stack: EditStack
    @Published private(set) var records: [CaptureRecord] = []
    @Published private(set) var busy = false
    @Published private(set) var exportingRecordID: UUID?
    @Published private(set) var adjustmentUndo: AutoAdjustmentTransaction?
    @Published private(set) var aiLookUndo: (recipe: CameraRecipe, stack: EditStack)?
    @Published private(set) var lastImage: UIImage?
    @Published private(set) var demoImage: UIImage?
    @Published var reviewing: CaptureRecord?
    @Published var errorMessage: String?
    @Published var status = ""
    /// Automatically evaluates Live Photo frames on-device (eye openness, expression, sharpness)
    /// to avoid blinks or shutter-shake covers before exporting, while keeping `original.img` 12MP when already best.
    var smartLiveCoverEnabled: Bool = true
    private var demoGeneration = 0
    private var demoTask: Task<Void, Never>?
    private var recordLoadGeneration = 0
    typealias PhotoWriter = @Sendable (Data, PhotoExportFormat, URL?) async throws -> Void
    private let photoWriter: PhotoWriter
    private var pendingExports: [ExportJob] = []
    private var manualRequests: [UUID: CheckedContinuation<Void, Error>] = [:]
    private var preparing = Set<UUID>()
    private var restoredExports = false
    @Published private(set) var exportIssues: [UUID: ExportJob.Phase] = [:]
    private var exportTask: Task<Void, Never>?

    init(preferences suppliedPreferences: PreferenceStore? = nil, captureStore: CaptureStore? = nil,
         photoWriter: @escaping PhotoWriter = { try await PhotosExporter.save($0, format: $1, pairedMovie: $2) }) {
        self.photoWriter = photoWriter
        var loadError: String?
        let loaded: [CameraRecipe]
        do { loaded = try RecipeLibrary.load() }
        catch { loaded = []; loadError = error.localizedDescription }
        recipes = loaded
        let preferences = suppliedPreferences ?? PreferenceStore()
        self.preferences = preferences
        let initial = loaded.first(where: { $0.id == preferences.lastRecipeID })
            ?? loaded.first(where: { $0.id == "colorstyle_20261108_ricoh_neg" }) ?? loaded.first ?? .neutral
        selectedRecipe = initial
        stack = preferences.liveStack(initial, beauty: preferences.beauty ?? .zero)
        do { store = try captureStore ?? CaptureStore() }
        catch { store = nil; loadError = error.localizedDescription }
        errorMessage = loadError ?? preferences.errorMessage
        updateFrames()
    }

    func select(_ recipe: CameraRecipe) {
        guard !busy else { return }
        adjustmentUndo = nil
        let aspect = stack.tweaks["cropAspect"]
        selectedRecipe = recipe
        aiLookUndo = nil
        stack = preferences.liveStack(recipe, beauty: stack.beauty)
        stack.tweaks["cropAspect"] = aspect
        preferences.lastRecipeID = recipe.id
        if let error = preferences.errorMessage { errorMessage = error }
        updateFrames()
    }

    func applyPreferences() {
        adjustmentUndo = nil
        let recipe = recipes.first(where: { $0.id == preferences.lastRecipeID })
            ?? recipes.first(where: { $0.id == "colorstyle_20261108_ricoh_neg" }) ?? recipes.first ?? .neutral
        if recipe.id != selectedRecipe.id {
            let aspect = stack.tweaks["cropAspect"]
            selectedRecipe = recipe
            stack = preferences.liveStack(recipe, beauty: preferences.beauty ?? recipe.beauty)
            stack.tweaks["cropAspect"] = aspect
        } else {
            // Opening settings must not discard the live adjustments just made.
            stack.beauty = preferences.beauty ?? recipe.beauty
        }
        updateFrames()
    }

    func rememberFilm() {
        guard !busy else { return }
        if preferences.remember(stack, for: selectedRecipe) {
            status = "已记住「\(selectedRecipe.name)」的调色"
        } else { errorMessage = preferences.errorMessage }
    }

    func setStrength(_ value: Float) {
        guard !busy, value.isFinite else { return }
        stack.recipeStrength = min(1, max(0, value))
        if let adjustmentUndo, adjustmentUndo.undo(from: stack) == nil { self.adjustmentUndo = nil }
        updateFrames()
    }

    func setSlimFace(_ value: Float) {
        guard value.isFinite else { return }
        var beauty = stack.beauty
        beauty.slimFace = min(1, max(0, value))
        preferences.beauty = beauty
        if let error = preferences.errorMessage { errorMessage = error; return }
        stack.beauty = beauty
        updateFrames()
    }

    func setTweak(_ key: String, _ value: Float) {
        guard !busy, value.isFinite, FilmFinish.styleKeys.contains(key) else { return }
        stack.tweaks[key] = min(1, max(key == "warmth" ? -1 : 0, value))
        updateFrames()
    }

    func setPajiAdjustment(_ field: PajiAdjustment, _ value: Float) {
        guard !busy, value.isFinite else { return }
        adjustmentUndo = nil
        stack.tweaks["paji13." + field.rawValue] = min(1, max(0, value))
        updateFrames()
    }

    func resetPajiAdjustments() {
        guard !busy else { return }
        adjustmentUndo = nil
        var updated = stack
        // Absence is the pipeline's neutral default. Commit all 13 changes once,
        // preserving cropAspect, style tweaks, strength, and personal beauty.
        for field in PajiAdjustment.allCases {
            updated.tweaks.removeValue(forKey: "paji13." + field.rawValue)
        }
        stack = updated
        updateFrames()
    }

    /// A proposal is inert until this explicit UI action. Reject a stale baseline
    /// instead of applying an estimate over manual adjustments made afterward.
    @discardableResult
    func applyAutoAdjustment(_ proposal: AutoAdjustmentProposal, includeRecipe: Bool = false) -> Bool {
        guard !busy, stack == proposal.baseStack else { return false }
        let suggested = includeRecipe ? proposal.recipeSuggestion : nil
        if includeRecipe && suggested == nil { return false }
        if let recipe = suggested?.recipe, !recipes.contains(recipe) { return false }
        guard let transaction = AutoAdjustmentTransaction(delta: suggested?.delta ?? proposal.delta,
                stack: stack, recipe: suggested?.recipe) else { return false }
        if let recipe = suggested?.recipe {
            selectedRecipe = recipe
            preferences.lastRecipeID = recipe.id
            if let error = preferences.errorMessage { errorMessage = error }
        }
        adjustmentUndo = transaction
        stack = transaction.after
        status = "已应用调整"
        updateFrames()
        return true
    }

    @discardableResult
    func undoAutoAdjustment() -> Bool {
        guard !busy, let transaction = adjustmentUndo,
              let restored = transaction.undo(from: stack),
              let recipe = recipes.first(where: { $0.id == restored.recipeId }) else { return false }
        if selectedRecipe.id != recipe.id {
            selectedRecipe = recipe
            preferences.lastRecipeID = recipe.id
            if let error = preferences.errorMessage { errorMessage = error }
        }
        stack = restored
        adjustmentUndo = nil
        status = "已撤销调整"
        updateFrames()
        return true
    }

    /// Applies a Gemini-suggested live look atomically (Intent -> EditStack),
    /// preserving cropAspect and beauty, with one-tap undo back to the prior state.
    @discardableResult
    func applyAILook(_ look: GeminiLookSuggestion) -> Bool {
        guard !busy, let applied = look.applyingForLive(to: stack, recipes: recipes) else { return false }
        aiLookUndo = (selectedRecipe, stack)
        adjustmentUndo = nil
        selectedRecipe = applied.recipe
        stack = applied.stack
        preferences.lastRecipeID = applied.recipe.id
        if let error = preferences.errorMessage { errorMessage = error }
        status = "已应用 AI 方案：\(look.title)"
        updateFrames()
        return true
    }

    @discardableResult
    func undoAILook() -> Bool {
        guard !busy, let previous = aiLookUndo else { return false }
        selectedRecipe = previous.recipe
        stack = previous.stack
        preferences.lastRecipeID = previous.recipe.id
        if let error = preferences.errorMessage { errorMessage = error }
        aiLookUndo = nil
        status = "已撤销 AI 方案"
        updateFrames()
        return true
    }

    func canMutateRecord(_ id: UUID) -> Bool {
        exportingRecordID != id && !preparing.contains(id) && !pendingExports.contains(where: { $0.id == id })
    }

    func setAspect(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        stack.tweaks["cropAspect"] = Float(size.width / size.height)
        updateFrames()
    }

    func loadRecords() async {
        guard let store else { return }
        recordLoadGeneration += 1
        let generation = recordLoadGeneration
        do {
            let loaded = try await store.records()
            let jobs = restoredExports ? [] : await store.exportJobs(for: loaded)
            let warnings = await store.loadWarnings()
            guard generation == recordLoadGeneration else {
                if !restoredExports { await loadRecords() }
                return
            }
            records = loaded
            if let id = framing.recordID, !loaded.contains(where: { $0.id == id }) { framing.clear() }
            if !restoredExports {
                restoredExports = true
                for job in jobs.reversed() where canMutateRecord(job.id) {
                    if job.phase == .queued { pendingExports.append(job) }
                    else { exportIssues[job.id] = job.phase }
                }
                drainExports()
            }
            if !warnings.isEmpty { errorMessage = warnings.joined(separator: "\n") }
            if let first = records.first {
                let thumbnail = try await ThumbnailCache.shared.thumbnail(for: first, store: store, maxDimension: 240)
                guard generation == recordLoadGeneration else { return }
                lastImage = thumbnail
            } else {
                lastImage = nil
            }
        } catch {
            if generation == recordLoadGeneration { errorMessage = error.localizedDescription }
        }
    }

    /// One-time clean transition after beauty controls were shelved from camera UI:
    /// resets any previously persisted beauty override for future captures while
    /// leaving saved records, capturedStack, and historical decoding untouched.
    func clearBeautyOverrideForCameraFocus() {
        guard preferences.beauty != nil || stack.beauty != .zero else { return }
        preferences.beauty = nil
        stack.beauty = .zero
        updateFrames()
    }

    var hasManualColorEdits: Bool {
        let strengthChanged = !selectedRecipe.isOriginal && abs(stack.recipeStrength - selectedRecipe.defaultStrength) > 0.005
        let styleChanged = FilmFinish.styleKeys.contains { abs(stack.tweaks[$0] ?? 0) > 0.005 }
        let pajiChanged = PajiAdjustment.allCases.contains { field in
            guard let value = stack.tweaks["paji13." + field.rawValue], value.isFinite else { return false }
            return abs(value - field.neutral) > 0.001
        }
        return strengthChanged || styleChanged || pajiChanged
    }

    func resetAllLiveAdjustments() {
        guard !busy else { return }
        adjustmentUndo = nil
        var updated = stack
        if !preferences.remember(nil, for: selectedRecipe) { errorMessage = preferences.errorMessage }
        aiLookUndo = nil
        status = "已恢复「\(selectedRecipe.name)」默认调色"
        updated.recipeStrength = selectedRecipe.defaultStrength
        for key in FilmFinish.styleKeys { updated.tweaks.removeValue(forKey: key) }
        for field in PajiAdjustment.allCases { updated.tweaks.removeValue(forKey: "paji13." + field.rawValue) }
        stack = updated
        updateFrames()
    }

    struct BatchDeleteResult: Equatable {
        let deletedIDs: [UUID]
        let skippedExportingIDs: [UUID]
        let failedCount: Int
    }

    func recordDeleted(_ id: UUID) {
        if framing.recordID == id { framing.clear() }
        recordLoadGeneration += 1
        pendingExports.removeAll { $0.id == id }
        exportIssues[id] = nil
        let removedFirst = records.first?.id == id
        records.removeAll { $0.id == id }
        if removedFirst { lastImage = nil }
        Task { await ThumbnailCache.shared.remove(for: id) }
        if removedFirst, let nextFirst = records.first, let store {
            let generation = recordLoadGeneration
            Task {
                if let thumb = try? await ThumbnailCache.shared.thumbnail(for: nextFirst, store: store, maxDimension: 240),
                   generation == recordLoadGeneration {
                    lastImage = thumb
                }
            }
        }
    }

    /// Safely deletes multiple local captures at once. Any capture currently inside
    /// an active Photos export transaction is skipped rather than racing with Photos.
    func deleteRecords(_ ids: Set<UUID>) async -> BatchDeleteResult {
        guard let store, !ids.isEmpty else {
            return BatchDeleteResult(deletedIDs: [], skippedExportingIDs: [], failedCount: 0)
        }
        let targets = records.filter { ids.contains($0.id) }
        var deleted: [UUID] = []
        var skipped: [UUID] = []
        var failed = 0
        for record in targets {
            guard prepareDeletion(record.id) else {
                skipped.append(record.id)
                continue
            }
            do {
                try await store.delete(id: record.id)
                recordLoadGeneration += 1
                exportIssues[record.id] = nil
                records.removeAll { $0.id == record.id }
                await ThumbnailCache.shared.remove(for: record.id)
                if framing.recordID == record.id { framing.clear() }
                deleted.append(record.id)
            } catch {
                failed += 1
                errorMessage = error.localizedDescription
            }
        }
        if let first = records.first {
            let generation = recordLoadGeneration
            if let thumb = try? await ThumbnailCache.shared.thumbnail(for: first, store: store, maxDimension: 240),
               generation == recordLoadGeneration {
                lastImage = thumb
            }
        } else {
            lastImage = nil
        }
        return BatchDeleteResult(deletedIDs: deleted, skippedExportingIDs: skipped, failedCount: failed)
    }

    /// A queued export can be removed; an active Photos transaction must finish
    /// before the roll offers deletion, so a deleted capture cannot export later.
    func prepareDeletion(_ id: UUID) -> Bool {
        guard exportingRecordID != id, !preparing.contains(id), manualRequests[id] == nil else { return false }
        pendingExports.removeAll { $0.id == id }
        return true
    }

    func capture(using camera: CameraController) {
        guard !busy, let store, !recipes.isEmpty else { return }
        busy = true
        status = "正在保存原图与参数…"
        let capturedRecipe = selectedRecipe
        let capturedStack = stack
        let receive: (Result<CameraCapture, Error>) -> Void = { result in
            Task { @MainActor [self] in
                defer { self.busy = false }
                do {
                    let capture = try result.get()
                    defer { if let url = capture.movie { try? FileManager.default.removeItem(at: url) } }
                    let record: CaptureRecord
                    do {
                        record = try await store.save(original: capture.still, stack: capturedStack, recipe: capturedRecipe,
                                                      movie: capture.movie, queueExport: true)
                    } catch where capture.movie != nil {
                        // Preserve a valid still even if the companion file cannot be copied.
                        record = try await store.save(original: capture.still, stack: capturedStack, recipe: capturedRecipe,
                                                      queueExport: true)
                    }
                    if capture.requestedLive && !record.isLive {
                        self.errorMessage = "实况短片未能录制，已保留静态照片。"
                    }
                    self.recordLoadGeneration += 1
                    self.records.removeAll { $0.id == record.id }
                    self.records.insert(record, at: 0)
                    // The local original and stack are durable before rendering or Photos permissions.
                    self.status = "已存入本卷"
                    // Stay on the camera. Rendering/Photos permission never holds
                    // the shutter busy after the original and stack are durable.
                    self.pendingExports.append(ExportJob(record: record, format: .jpeg, live: record.isLive))
                    self.drainExports()
                } catch {
                    self.status = "拍摄未保存，请重试"
                    self.errorMessage = error.localizedDescription
                }
            }
        }
        if isDemo { receive(.success(CameraCapture(still: SampleScene.data(), movie: nil, requestedLive: false))) }
        else { camera.capture(completion: receive) }
    }

    /// Route explicit and automatic exports through the same serial writer.
    func requestExport(_ record: CaptureRecord, format: PhotoExportFormat, live: Bool,
                       proof: FilmProof? = nil) async throws {
        guard let store, canMutateRecord(record.id), records.contains(where: { $0.id == record.id }),
              !live || (record.isLive && format == .jpeg) else { throw CaptureStoreError.invalidRecord }
        if let proof {
            guard !live, proof.exposure == .single || record.isLive else { throw CaptureStoreError.invalidRecord }
        }
        let job = ExportJob(record: record, format: format, live: live, proof: proof)
        preparing.insert(record.id)
        do { try await store.setExport(job) }
        catch { preparing.remove(record.id); throw error }
        preparing.remove(record.id)
        exportIssues[record.id] = nil
        try await withCheckedThrowingContinuation { continuation in
            manualRequests[job.id] = continuation
            pendingExports.append(job)
            drainExports()
        }
    }

    func dismissExportIssue(_ id: UUID) async {
        guard let store, canMutateRecord(id), exportIssues[id] != nil else { return }
        preparing.insert(id)
        defer { preparing.remove(id) }
        do {
            try await store.finishExport(id)
            exportIssues[id] = nil
        } catch { errorMessage = error.localizedDescription }
    }

    private func drainExports() {
        guard exportTask == nil, !pendingExports.isEmpty, let store else { return }
        exportTask = Task {
            defer { exportTask = nil }
            while !pendingExports.isEmpty {
                var job = pendingExports.removeFirst()
                let id = job.id
                exportingRecordID = id
                defer { exportingRecordID = nil }
                var committed = false
                do {
                    guard var record = records.first(where: { $0.id == id }) else { throw CaptureStoreError.invalidRecord }
                    let pair: LivePhotoRenderer.Pair?
                    let data: Data
                    var rescuedReason: String?
                    if let proof = job.proof {
                        guard !job.live, proof.recipe.id == job.stack.recipeId else { throw CaptureStoreError.invalidRecord }
                        let source = try await FilmProof.source(for: record, stack: job.stack, store: store,
                                                                exposure: proof.exposure, maxDimension: 1920)
                        data = try await RenderWorker.shared.encoded(source, recipe: proof.recipe,
                                                                    stack: job.stack, format: job.format)
                        pair = nil
                    } else if job.live {
                        let source = try await store.original(for: record)
                        let movieURL = try await store.movie(for: record)
                        // On fresh captures without an explicit manual key-frame, run on-device V2 Vision+Pose
                        // best-frame selection so blinks / awkward actions are replaced before exporting to Photos.
                        if smartLiveCoverEnabled, manualRequests[id] == nil,
                           LivePhotoKeyFrame.time(in: job.stack) == nil,
                           record.stack == job.stack,
                           let recommendation = try? await LiveKeyFrameSelector.selectBestFrame(stillData: source, movieURL: movieURL),
                           let bestSeconds = recommendation.recommendedTimeSeconds,
                           recommendation.improvedOverShutter {
                            var updatedRecord = record
                            updatedRecord.stack = LivePhotoKeyFrame.applying(bestSeconds, to: record.stack)
                            if (try? await store.update(updatedRecord)) != nil {
                                record = updatedRecord
                                job = ExportJob(record: updatedRecord, format: job.format, live: true)
                                recordChanged(updatedRecord)
                                rescuedReason = recommendation.reason
                                status = "\(recommendation.reason) · 正在导出…"
                            } else {
                                status = "实况照片处理中…"
                            }
                        } else {
                            status = "实况照片处理中…"
                        }
                        let rendered = try await LivePhotoRenderer.render(original: source, movie: movieURL,
                                                                         recipe: record.recipeSnapshot, stack: job.stack)
                        data = rendered.photo
                        pair = rendered
                    } else {
                        let stillSource: Data
                        if record.isLive, let keySeconds = LivePhotoKeyFrame.time(in: job.stack),
                           let movieURL = try? await store.movie(for: record),
                           let extracted = try? await LivePhotoRenderer.extractFrameJPEG(from: movieURL, at: keySeconds) {
                            stillSource = extracted
                        } else {
                            stillSource = try await store.original(for: record)
                        }
                        data = try await RenderWorker.shared.encoded(stillSource, recipe: record.recipeSnapshot,
                                                                    stack: job.stack, format: job.format)
                        pair = nil
                    }
                    defer { pair?.remove() }
                    if job.proof == nil, records.first?.id == id && record.stack == job.stack,
                       let thumbnail = try? await ThumbnailCache.shared.thumbnail(for: record, store: store, maxDimension: 240),
                       records.first?.id == id {
                        lastImage = thumbnail
                    }
                    // A crash anywhere beyond this point may have committed to Photos.
                    // With add-only permission we cannot query it. Never auto-replay "writing".
                    job.phase = .writing
                    try await store.setExport(job)
                    try await photoWriter(data, job.format, pair?.movie)
                    committed = true
                    try await store.finishExport(id)
                    exportIssues[id] = nil
                    if let proof = job.proof {
                        status = "\(proof.recipe.name) · 试印已保存到相册"
                    } else if let rescuedReason {
                        status = "实况已保存 · \(rescuedReason)"
                    } else {
                        status = job.live ? "实况照片已保存到本卷与相册" : "已保存到本卷与相册"
                    }
                    manualRequests.removeValue(forKey: id)?.resume()
                } catch {
                    if !committed {
                        job.phase = .retry
                        try? await store.setExport(job)
                    }
                    exportIssues[id] = job.phase
                    status = committed ? "请先核对相册" : "已存本卷 · 可稍后导出到相册"
                    manualRequests.removeValue(forKey: id)?.resume(throwing: error)
                }
            }
        }
    }

    func recordChanged(_ record: CaptureRecord) {
        if let index = records.firstIndex(where: { $0.id == record.id }) { records[index] = record }
    }

    private func updateFrames() {
        frames.update(recipe: selectedRecipe, stack: stack)
        guard isDemo else { return }
        demoGeneration += 1
        guard demoTask == nil else { return }
        demoTask = Task {
            let data = SampleScene.data()
            repeat {
                let generation = demoGeneration
                let recipe = selectedRecipe, parameters = stack
                if let image = try? await RenderWorker.shared.preview(data, recipe: recipe, stack: parameters) {
                    demoImage = image
                }
                if generation == demoGeneration { break }
                // One render at a time; intermediate slider values are replaced by the latest stack.
            } while !Task.isCancelled
            demoTask = nil
        }
    }
}
