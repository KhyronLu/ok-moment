import SwiftUI
import Photos

/// Temporary local roll. The future editor can reuse the stored originals and
/// stacks; this screen never mutates a record's rendering parameters.
struct CameraRollScreen: View {
    @ObservedObject var capture: CaptureModel
    @State private var selected: CaptureRecord?
    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 180), spacing: 8)]

    var body: some View {
        NavigationStack {
            Group {
                if let store = capture.store {
                    if capture.records.isEmpty {
                        ContentUnavailableView("本卷还没有照片", systemImage: "photo.on.rectangle",
                                               description: Text("回到拍照页，拍下第一个 OK Moment。"))
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("本机照片 · \(capture.records.count) 张")
                                    .font(.caption).foregroundStyle(.secondary)
                                LazyVGrid(columns: columns, spacing: 12) {
                                    ForEach(capture.records) { record in
                                        Button { selected = record } label: {
                                            VStack(alignment: .leading, spacing: 6) {
                                                CameraRollThumbnail(record: record, store: store)
                                                Text(record.createdAt, format: .dateTime.month().day().hour().minute())
                                                    .font(.caption2).foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("查看照片，\(record.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    }
                                }
                            }
                            .padding(12)
                        }
                        .refreshable { await capture.loadRecords() }
                    }
                } else {
                    ContentUnavailableView("本卷暂不可用", systemImage: "exclamationmark.triangle",
                                           description: Text(capture.errorMessage ?? "无法读取本机照片，请稍后重试。"))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .navigationTitle("本卷")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
        .tint(.white)
        .task { await capture.loadRecords() }
        .sheet(item: $selected, onDismiss: { Task { await capture.loadRecords() } }) { record in
            if let store = capture.store {
                CameraRollPhotoScreen(record: record, store: store, capture: capture) { capture.recordDeleted(record.id) }
            }
        }
    }
}

private struct CameraRollThumbnail: View {
    let record: CaptureRecord
    let store: CaptureStore
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Color.white.opacity(0.07)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    GeometryReader { geometry in
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                } else if failed {
                    Label("无法预览", systemImage: "photo.badge.exclamationmark")
                        .font(.caption2).foregroundStyle(.secondary)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .task(id: try? JSONEncoder().encode(record.stack)) {
                do {
                    let data = try await store.original(for: record)
                    let preview = try await RenderWorker.shared.preview(data, recipe: record.recipeSnapshot,
                                                                        stack: record.stack, maxDimension: 320)
                    try Task.checkCancellation()
                    image = preview
                    failed = false
                } catch is CancellationError {
                    // Scrolling a cell away should not turn it into an error tile.
                } catch {
                    guard !Task.isCancelled else { return }
                    image = nil
                    failed = true
                }
            }
    }
}

private struct CameraRollPhotoScreen: View {
    @StateObject private var model: CameraRollPhotoModel
    @ObservedObject var capture: CaptureModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDeletion = false
    private let deleted: () -> Void

    init(record: CaptureRecord, store: CaptureStore, capture: CaptureModel, deleted: @escaping () -> Void) {
        _model = StateObject(wrappedValue: CameraRollPhotoModel(record: record, store: store))
        self.capture = capture
        self.deleted = deleted
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    if let image = model.image {
                        Image(uiImage: image).resizable().scaledToFit()
                            .accessibilityLabel("拍摄成片")
                    } else if model.loading {
                        ProgressView("正在读取照片…").tint(.white)
                    } else {
                        ContentUnavailableView {
                            Label("无法显示照片", systemImage: "photo.badge.exclamationmark")
                        } actions: {
                            Button("重试") { Task { await model.load() } }
                                .disabled(model.busy)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 8)

                Text(model.record.createdAt, format: .dateTime.year().month().day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary).padding(.bottom, 12)
                Divider()
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        ForEach(PhotoExportFormat.allCases) { format in
                            Button {
                                Task { await model.export(format) }
                            } label: {
                                Text("导出 \(format.title)")
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity, minHeight: 34)
                            }
                            .buttonStyle(.bordered)
                            .disabled(model.busy || model.image == nil)
                            .accessibilityHint("将成片另存到系统相册")
                        }
                    }
                    if model.busy {
                        HStack(spacing: 8) {
                            ProgressView().tint(.white)
                            Text(model.deleting ? "正在删除…" : "正在导出…").font(.caption)
                        }
                    } else if let status = model.statusMessage {
                        Text(status).font(.caption).foregroundStyle(.secondary)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
                .padding(16)
            }
            .background(Color.black)
            .navigationTitle("照片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("返回") { dismiss() }.disabled(model.busy)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { confirmsDeletion = true } label: { Image(systemName: "trash") }
                        .disabled(model.busy || capture.exportingRecordID == model.record.id).accessibilityLabel("删除本机照片")
                }
            }
            .confirmationDialog("删除本机照片？", isPresented: $confirmsDeletion, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    Task {
                        guard capture.prepareDeletion(model.record.id) else { return }
                        if await model.delete() { deleted(); dismiss() }
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("此 App 内的原图和参数将被删除，无法恢复。已导出到系统相册的照片不会删除。")
            }
            .alert("操作未完成", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                if PHPhotoLibrary.authorizationStatus(for: .addOnly) == .denied {
                    Button("前往设置") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
                Button("知道了", role: .cancel) { model.errorMessage = nil }
            } message: { Text(model.errorMessage ?? "") }
        }
        .preferredColorScheme(.dark)
        .tint(.white)
        .interactiveDismissDisabled(model.busy)
        .task { await model.load() }
        .onDisappear { model.invalidatePreview() }
    }
}

/// A read-only view of one existing capture. Unlike the old ReviewModel there is
/// no parameter write task, so neither a late preview nor export can revive a deletion.
@MainActor
private final class CameraRollPhotoModel: ObservableObject {
    let record: CaptureRecord
    @Published private(set) var image: UIImage?
    @Published private(set) var loading = false
    @Published private(set) var exporting = false
    @Published private(set) var deleting = false
    @Published private(set) var statusMessage: String?
    @Published var errorMessage: String?
    private let store: CaptureStore
    private var original: Data?
    private var generation = 0
    private var deleted = false
    var busy: Bool { exporting || deleting }

    init(record: CaptureRecord, store: CaptureStore) {
        self.record = record
        self.store = store
    }

    func load() async {
        guard !deleted, !busy, !loading, image == nil else { return }
        loading = true
        generation += 1
        let expected = generation
        defer { loading = false }
        do {
            let data = try await store.original(for: record)
            try Task.checkCancellation()
            guard expected == generation, !deleted, !deleting else { return }
            original = data
            let preview = try await RenderWorker.shared.preview(data, recipe: record.recipeSnapshot, stack: record.stack)
            try Task.checkCancellation()
            guard expected == generation, !deleted, !deleting else { return }
            image = preview
        } catch is CancellationError {
            // The sheet may have closed while the shared render worker finished.
        } catch {
            guard expected == generation, !deleted, !deleting else { return }
            errorMessage = error.localizedDescription
        }
    }

    func invalidatePreview() { generation += 1 }

    func export(_ format: PhotoExportFormat) async {
        guard !deleted, !busy, image != nil, let original else { return }
        exporting = true
        statusMessage = nil
        defer { exporting = false }
        do {
            let data = try await RenderWorker.shared.encoded(original, recipe: record.recipeSnapshot,
                                                            stack: record.stack, format: format)
            try await PhotosExporter.save(data, format: format)
            statusMessage = "已导出 \(format.title) 到系统相册"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete() async -> Bool {
        if deleted { return true }
        guard !busy else { return false }
        deleting = true
        generation += 1
        defer { deleting = false }
        do {
            try await store.delete(id: record.id)
            deleted = true
            original = nil
            image = nil
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
