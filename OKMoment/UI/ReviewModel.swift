import SwiftUI

@MainActor
final class ReviewModel: ObservableObject {
    @Published private(set) var record: CaptureRecord
    @Published private(set) var image: UIImage?
    @Published private(set) var rendering = false
    @Published private(set) var exporting = false
    @Published private(set) var saveStatus = "正在读取原图…"
    @Published var errorMessage: String?
    private let store: CaptureStore
    private let changed: (CaptureRecord) -> Void
    private var original: Data?
    private var renderTask: Task<Void, Never>?
    private var generation = 0

    init(record: CaptureRecord, store: CaptureStore, changed: @escaping (CaptureRecord) -> Void) {
        self.record = record
        self.store = store
        self.changed = changed
    }

    func load() async {
        do {
            original = try await store.original(for: record)
            scheduleRender()
        } catch { errorMessage = error.localizedDescription; saveStatus = "原图读取失败" }
    }

    func setStrength(_ value: Float) {
        record.stack.recipeStrength = value
        scheduleRender()
    }

    func setTweak(_ key: String, _ value: Float) {
        record.stack.tweaks[key] = value
        scheduleRender()
    }

    func restore() {
        record.stack = record.capturedStack
        scheduleRender()
    }

    private func scheduleRender() {
        renderTask?.cancel()
        generation += 1
        guard let original else { return }
        let snapshot = record, expectedGeneration = generation
        rendering = true
        saveStatus = "正在保存参数…"
        renderTask = Task {
            do {
                // Coalesce quick slider movements; closing the sheet always flushes immediately.
                try await Task.sleep(for: .milliseconds(65))
                try Task.checkCancellation()
                try await store.update(snapshot)
                try Task.checkCancellation()
                saveStatus = "参数已保存在本机"
                changed(snapshot)
                let rendered = try await RenderWorker.shared.preview(original,
                    recipe: snapshot.recipeSnapshot, stack: snapshot.stack)
                try Task.checkCancellation()
                guard expectedGeneration == generation else { return }
                image = rendered
                rendering = false
            } catch is CancellationError {
                // A newer stack owns the next image and status.
            } catch {
                guard expectedGeneration == generation else { return }
                rendering = false
                saveStatus = "修改未完成，请重试"
                errorMessage = error.localizedDescription
            }
        }
    }

    func flush() async -> Bool {
        renderTask?.cancel()
        generation += 1
        do {
            try await store.update(record)
            changed(record)
            saveStatus = "参数已保存在本机"
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }

    func export() async {
        guard !exporting, let original else { return }
        exporting = true
        defer { exporting = false }
        guard await flush() else { return }
        let snapshot = record
        do {
            let jpeg = try await RenderWorker.shared.jpeg(original, recipe: snapshot.recipeSnapshot, stack: snapshot.stack)
            image = UIImage(data: jpeg)
            rendering = false
            try await PhotosExporter.save(jpeg)
            saveStatus = "当前成片已导出到系统相册"
        } catch { errorMessage = error.localizedDescription }
    }

    func cancelRendering() { renderTask?.cancel() }
}
