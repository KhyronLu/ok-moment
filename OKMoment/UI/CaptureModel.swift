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
    @Published private(set) var lastImage: UIImage?
    @Published private(set) var demoImage: UIImage?
    @Published var reviewing: CaptureRecord?
    @Published var errorMessage: String?
    @Published var status = "原图与参数 · 留在本机"
    private var demoGeneration = 0

    init() {
        var loadError: String?
        let loaded: [CameraRecipe]
        do { loaded = try RecipeLibrary.load() }
        catch { loaded = []; loadError = error.localizedDescription }
        recipes = loaded
        let preferences = PreferenceStore()
        self.preferences = preferences
        let initial = loaded.first(where: { $0.id == preferences.lastRecipeID }) ?? loaded.first ?? .neutral
        selectedRecipe = initial
        stack = EditStack(recipeId: initial.id, recipeStrength: initial.defaultStrength,
                          beauty: preferences.beauty ?? initial.beauty)
        do { store = try CaptureStore() }
        catch { store = nil; loadError = error.localizedDescription }
        errorMessage = loadError ?? preferences.errorMessage
        updateFrames()
    }

    func select(_ recipe: CameraRecipe) {
        guard !busy else { return }
        let aspect = stack.tweaks["cropAspect"]
        selectedRecipe = recipe
        stack = EditStack(recipeId: recipe.id, recipeStrength: recipe.defaultStrength, beauty: preferences.beauty ?? recipe.beauty)
        stack.tweaks["cropAspect"] = aspect
        preferences.lastRecipeID = recipe.id
        if let error = preferences.errorMessage { errorMessage = error }
        updateFrames()
    }

    func applyPreferences() {
        let recipe = recipes.first(where: { $0.id == preferences.lastRecipeID }) ?? recipes.first ?? .neutral
        let aspect = stack.tweaks["cropAspect"]
        selectedRecipe = recipe
        stack = EditStack(recipeId: recipe.id, recipeStrength: recipe.defaultStrength,
                          beauty: preferences.beauty ?? recipe.beauty)
        stack.tweaks["cropAspect"] = aspect
        updateFrames()
    }

    func setAspect(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        stack.tweaks["cropAspect"] = Float(size.width / size.height)
        updateFrames()
    }

    func loadRecords() async {
        guard let store else { return }
        do {
            records = try await store.records()
            let warnings = await store.loadWarnings()
            if !warnings.isEmpty { errorMessage = warnings.joined(separator: "\n") }
            if let first = records.first {
                let source = try await store.original(for: first)
                lastImage = try await RenderWorker.shared.preview(source, recipe: first.recipeSnapshot,
                    stack: first.stack, maxDimension: 240)
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func capture(using camera: CameraController) {
        guard !busy, let store, !recipes.isEmpty else { return }
        busy = true
        status = "正在保存原图与参数…"
        let capturedRecipe = selectedRecipe
        let capturedStack = stack
        let receive: (Result<Data, Error>) -> Void = { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                defer { self.busy = false }
                do {
                    let source = try result.get()
                    let record = try await store.save(original: source, stack: capturedStack, recipe: capturedRecipe)
                    self.records.insert(record, at: 0)
                    // The local original and stack are durable before rendering or Photos permissions.
                    self.reviewing = record
                    do {
                        let jpeg = try await RenderWorker.shared.jpeg(source, recipe: capturedRecipe, stack: capturedStack)
                        self.lastImage = UIImage(data: jpeg)
                        try await PhotosExporter.save(jpeg)
                        self.status = "已保存原图、参数与相册成片"
                    } catch {
                        self.status = "原图与参数已保存 · 相册导出未完成"
                        self.errorMessage = "本地记录已安全保存，可在回看中再次导出。\n\(error.localizedDescription)"
                    }
                } catch {
                    self.status = "拍摄未保存，请重试"
                    self.errorMessage = error.localizedDescription
                }
            }
        }
        if isDemo { receive(.success(SampleScene.data())) }
        else { camera.capture(completion: receive) }
    }

    func recordChanged(_ record: CaptureRecord) {
        if let index = records.firstIndex(where: { $0.id == record.id }) { records[index] = record }
    }

    private func updateFrames() {
        frames.update(recipe: selectedRecipe, stack: stack)
        guard isDemo else { return }
        demoGeneration += 1
        let generation = demoGeneration
        let recipe = selectedRecipe, parameters = stack, data = SampleScene.data()
        Task {
            let image = try? await RenderWorker.shared.preview(data, recipe: recipe, stack: parameters)
            if generation == demoGeneration { demoImage = image }
        }
    }
}
