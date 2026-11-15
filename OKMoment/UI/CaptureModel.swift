import SwiftUI

@MainActor
final class CaptureModel: ObservableObject {
    let frames = FrameStore()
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
    @Published private(set) var lastImage: UIImage?
    @Published private(set) var demoImage: UIImage?
    @Published var reviewing: CaptureRecord?
    @Published var errorMessage: String?
    @Published var status = ""
    private var demoGeneration = 0
    private var demoTask: Task<Void, Never>?
    private var recordLoadGeneration = 0
    private var pendingExports: [CaptureRecord] = []
    private var exportTask: Task<Void, Never>?
    private var adjustmentBaseline: (recipe: CameraRecipe, stack: EditStack, undo: AutoAdjustmentTransaction?)?

    init(preferences suppliedPreferences: PreferenceStore? = nil, captureStore: CaptureStore? = nil) {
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
        var initialStack = EditStack(recipeId: initial.id, recipeStrength: initial.defaultStrength,
                                     beauty: preferences.beauty ?? .zero)
        initialStack.tweaks["beauty.modelVersion"] = EditStack.currentModelBeautyVersion
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--beauty-diagnostics") {
            // Test only; never write these diagnostic values to the user's preferences.
            initialStack.beauty = BeautyParams(smooth:0.6,slimFace:0.4,brighten:0.6)
        }
        #endif
        stack = initialStack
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
        stack = EditStack(recipeId: recipe.id, recipeStrength: recipe.defaultStrength, beauty: stack.beauty)
        stack.tweaks["beauty.modelVersion"] = EditStack.currentModelBeautyVersion
        stack.tweaks["cropAspect"] = aspect
        if adjustmentBaseline == nil {
            preferences.lastRecipeID = recipe.id
            if let error = preferences.errorMessage { errorMessage = error }
        }
        updateFrames()
    }

    @discardableResult
    func beginAdjustments() -> Bool {
        guard !busy else { return false }
        if adjustmentBaseline == nil {
            adjustmentBaseline = (selectedRecipe, stack, adjustmentUndo)
        }
        return true
    }

    func cancelAdjustments() {
        guard let baseline = adjustmentBaseline else { return }
        let aspect = stack.tweaks["cropAspect"]
        selectedRecipe = baseline.recipe
        stack = baseline.stack
        stack.tweaks["cropAspect"] = aspect
        adjustmentUndo = baseline.undo
        adjustmentBaseline = nil
        updateFrames()
    }

    @discardableResult
    func finishAdjustments() -> Bool {
        guard adjustmentBaseline != nil, !busy else { return false }
        let previousID = preferences.lastRecipeID
        preferences.lastRecipeID = selectedRecipe.id
        if let error = preferences.errorMessage { errorMessage = error; return false }
        preferences.beauty = stack.beauty
        if let error = preferences.errorMessage {
            preferences.lastRecipeID = previousID
            errorMessage = error
            return false
        }
        adjustmentBaseline = nil
        return true
    }

    func applyPreferences() {
        adjustmentUndo = nil
        let recipe = recipes.first(where: { $0.id == preferences.lastRecipeID })
            ?? recipes.first(where: { $0.id == "colorstyle_20261108_ricoh_neg" }) ?? recipes.first ?? .neutral
        if recipe.id != selectedRecipe.id {
            let aspect = stack.tweaks["cropAspect"]
            selectedRecipe = recipe
            stack = EditStack(recipeId: recipe.id, recipeStrength: recipe.defaultStrength,
                              beauty: preferences.beauty ?? recipe.beauty)
            stack.tweaks["beauty.modelVersion"] = EditStack.currentModelBeautyVersion
            stack.tweaks["cropAspect"] = aspect
        } else {
            // Opening settings must not discard the live adjustments just made.
            stack.beauty = preferences.beauty ?? recipe.beauty
        }
        updateFrames()
    }

    func setStrength(_ value: Float) {
        guard !busy, value.isFinite else { return }
        stack.recipeStrength = min(1, max(0, value))
        if let adjustmentUndo, adjustmentUndo.undo(from: stack) == nil { self.adjustmentUndo = nil }
        updateFrames()
    }

    func setSlimFace(_ value: Float) {
        setBeauty(\.slimFace,value)
    }

    func setSmooth(_ value: Float) { setBeauty(\.smooth,value) }
    func setBrighten(_ value: Float) { setBeauty(\.brighten,value) }
    func setThinFace(_ value: Float) { setBeauty(\.thinFace,value) }
    func setHeadFrame(_ value: Float) { setBeauty(\.headFrame,value) }

    private func setBeauty(_ key: WritableKeyPath<BeautyParams, Float>, _ value: Float) {
        guard !busy, value.isFinite else { return }
        var beauty = stack.beauty
        beauty[keyPath:key] = min(1, max(0, value))
        if adjustmentBaseline == nil {
            preferences.beauty = beauty
            if let error = preferences.errorMessage { errorMessage = error; return }
        }
        stack.beauty = beauty
        stack.tweaks["beauty.modelVersion"] = EditStack.currentModelBeautyVersion
        updateFrames()
    }

    func setTweak(_ key: String, _ value: Float) {
        guard !busy, value.isFinite, ["warmth", "grain", "fade"].contains(key) else { return }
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

    func canMutateRecord(_ id: UUID) -> Bool {
        exportingRecordID != id && !pendingExports.contains(where: { $0.id == id })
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
            guard generation == recordLoadGeneration else { return }
            records = loaded
            let warnings = await store.loadWarnings()
            if !warnings.isEmpty { errorMessage = warnings.joined(separator: "\n") }
            if let first = records.first {
                let source = try await store.original(for: first)
                let thumbnail = try await RenderWorker.shared.preview(source, recipe: first.recipeSnapshot,
                    stack: first.stack, maxDimension: 240)
                guard generation == recordLoadGeneration else { return }
                lastImage = thumbnail
            } else {
                lastImage = nil
            }
        } catch {
            if generation == recordLoadGeneration { errorMessage = error.localizedDescription }
        }
    }

    func recordDeleted(_ id: UUID) {
        recordLoadGeneration += 1
        pendingExports.removeAll { $0.id == id }
        if records.first?.id == id { lastImage = nil }
        records.removeAll { $0.id == id }
    }

    /// A queued export can be removed; an active Photos transaction must finish
    /// before the roll offers deletion, so a deleted capture cannot export later.
    func prepareDeletion(_ id: UUID) -> Bool {
        guard exportingRecordID != id else { return false }
        pendingExports.removeAll { $0.id == id }
        return true
    }

    func capture(using camera: CameraController, followsFrontPreview: Bool) {
        guard !busy, let store, !recipes.isEmpty else { return }
        busy = true
        status = "正在保存原图与参数…"
        let capturedRecipe = selectedRecipe
        var snapshot = stack
        if snapshot.beauty.brighten > 0, let frame = frames.snapshot(), frame.stack == stack,
           let tone = frame.beautyAnalysis?.averageTexture,
           tone.prefix(3).contains(where: { abs(Int($0)-128) > 1 }) {
            snapshot.capturedTouliangTone = tone
        }
        let capturedStack = snapshot
        let receive: (Result<Data, Error>) -> Void = { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                defer { self.busy = false }
                do {
                    let source = try result.get()
                    let record = try await store.save(original: source, stack: capturedStack, recipe: capturedRecipe)
                    self.recordLoadGeneration += 1
                    self.records.removeAll { $0.id == record.id }
                    self.records.insert(record, at: 0)
                    // The local original and stack are durable before rendering or Photos permissions.
                    self.status = "已存入本卷"
                    // Stay on the camera. Rendering/Photos permission never holds
                    // the shutter busy after the original and stack are durable.
                    self.pendingExports.append(record)
                    self.drainExports()
                } catch {
                    self.status = "拍摄未保存，请重试"
                    self.errorMessage = error.localizedDescription
                }
            }
        }
        if isDemo { receive(.success(SampleScene.data())) }
        else { camera.capture(followsFrontPreview: followsFrontPreview, completion: receive) }
    }

    private func drainExports() {
        guard exportTask == nil, let store else { return }
        exportTask = Task {
            defer { exportTask = nil }
            while !pendingExports.isEmpty {
                let record = pendingExports.removeFirst()
                exportingRecordID = record.id
                do {
                    // Load only the item being exported, not every queued original.
                    let source = try await store.original(for: record)
                    let jpeg = try await RenderWorker.shared.jpeg(source, recipe: record.recipeSnapshot, stack: record.stack)
                    guard records.contains(where: { $0.id == record.id }) else { exportingRecordID = nil; continue }
                    if records.first?.id == record.id { lastImage = UIImage(data: jpeg) }
                    try await PhotosExporter.save(jpeg)
                    status = "已保存到本卷与相册"
                } catch {
                    // Nonmodal: the capture is safe and another shutter remains available.
                    status = "已存本卷 · 可稍后导出到相册"
                }
                exportingRecordID = nil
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
