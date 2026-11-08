import SwiftUI

@MainActor
final class ReviewModel: ObservableObject {
    @Published private(set) var record: CaptureRecord
    @Published private(set) var image: UIImage?
    @Published private(set) var rendering = false
    @Published private(set) var exporting = false
    @Published private(set) var deleting = false
    @Published private(set) var saveStatus = "正在读取原图…"
    @Published var errorMessage: String?
    private let store: CaptureStore
    private let changed: (CaptureRecord) -> Void
    private var original: Data?
    private var renderTask: Task<Void, Never>?
    private var generation = 0
    private var deleted = false
    private var flushing = false

    private var canEdit: Bool { !deleted && !deleting && !exporting && !flushing }

    init(record: CaptureRecord, store: CaptureStore, changed: @escaping (CaptureRecord) -> Void) {
        self.record = record
        self.store = store
        self.changed = changed
    }

    func load() async {
        guard !deleted, !deleting else { return }
        do {
            let loaded = try await store.original(for: record)
            guard !deleted, !deleting else { return }
            original = loaded
            scheduleRender()
        } catch {
            guard !deleted, !deleting else { return }
            errorMessage = error.localizedDescription
            saveStatus = "原图读取失败"
        }
    }

    func setStrength(_ value: Float) {
        guard canEdit else { return }
        record.stack.recipeStrength = value
        scheduleRender()
    }

    func setTweak(_ key: String, _ value: Float) {
        guard canEdit else { return }
        record.stack.tweaks[key] = value
        scheduleRender()
    }

    func setPajiAdjustment(_ field: PajiAdjustment, _ value: Float) {
        guard canEdit, value.isFinite else { return }
        record.stack.tweaks["paji13." + field.rawValue] = min(1, max(0, value))
        scheduleRender()
    }

    func resetPajiAdjustments() {
        guard canEdit else { return }
        var updated = record
        for field in PajiAdjustment.allCases {
            updated.stack.tweaks.removeValue(forKey: "paji13." + field.rawValue)
        }
        record = updated
        scheduleRender()
    }

    func restore() {
        guard canEdit else { return }
        record.stack = record.capturedStack
        scheduleRender()
    }

    private func scheduleRender() {
        guard canEdit else { return }
        generation += 1
        guard let original else { return }
        rendering = true
        saveStatus = "正在保存参数…"
        // Never debounce until dragging stops. Keep one render/write in flight and
        // replace pending values with the current record instead of queuing tasks.
        guard renderTask == nil else { return }
        renderTask = Task {
            defer { renderTask = nil; rendering = false }
            while canEdit && !Task.isCancelled {
                let snapshot = record, expectedGeneration = generation
                do {
                    try Task.checkCancellation()
                    try await store.update(snapshot)
                    try Task.checkCancellation()
                    guard canEdit else { return }
                    changed(snapshot)
                    if expectedGeneration == generation { saveStatus = "参数已保存在本机" }
                    let rendered = try await RenderWorker.shared.preview(original,
                        recipe: snapshot.recipeSnapshot, stack: snapshot.stack)
                    try Task.checkCancellation()
                    guard canEdit else { return }
                    // Show completed frames during a continuous drag. A newer value
                    // is rendered next, so results cannot finish out of order.
                    image = rendered
                    if expectedGeneration == generation { return }
                } catch is CancellationError {
                    return
                } catch {
                    guard canEdit else { return }
                    saveStatus = "修改未完成，请重试"
                    errorMessage = error.localizedDescription
                    return
                }
            }
        }
    }

    func flush() async -> Bool {
        guard !deleted, !deleting, !flushing else { return false }
        flushing = true
        defer { flushing = false }
        let previous = renderTask
        previous?.cancel()
        generation += 1
        let expectedGeneration = generation
        await previous?.value
        guard !deleted, !deleting, expectedGeneration == generation else { return false }
        renderTask = nil
        rendering = false
        let snapshot = record
        do {
            try await store.update(snapshot)
            guard !deleted, !deleting, expectedGeneration == generation else { return false }
            changed(snapshot)
            saveStatus = "参数已保存在本机"
            return true
        } catch {
            guard !deleted, !deleting, expectedGeneration == generation else { return false }
            errorMessage = error.localizedDescription
            saveStatus = "参数未保存，请重试"
            return false
        }
    }

    func export() async {
        guard !deleted, !deleting, !flushing, !exporting, let original else { return }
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

    func delete() async -> Bool {
        if deleted { return true }
        guard !deleting else { return false }
        guard !exporting else {
            errorMessage = "正在导出成片，请完成后再删除。"
            return false
        }
        deleting = true
        defer { deleting = false }
        let previous = renderTask
        previous?.cancel()
        generation += 1
        saveStatus = "正在删除本机记录…"
        await previous?.value
        renderTask = nil
        rendering = false
        do {
            try await store.delete(id: record.id)
            deleted = true
            original = nil
            image = nil
            errorMessage = nil
            saveStatus = "本机原图与参数已删除"
            return true
        } catch {
            // Keep the screen and current stack available for retrying or further edits.
            saveStatus = "删除失败，请重试"
            errorMessage = error.localizedDescription
            return false
        }
    }

    func cancelRendering() {
        renderTask?.cancel()
        generation += 1
        rendering = false
    }
}
