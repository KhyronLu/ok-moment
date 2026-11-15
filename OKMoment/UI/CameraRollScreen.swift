import SwiftUI
import Photos

/// Temporary local roll: viewing, export and one explicitly accepted automatic
/// adjustment. Original files and capture-time recipe/parameter snapshots stay fixed.
struct CameraRollScreen: View {
    @ObservedObject var capture: CaptureModel
    @State private var selected: CaptureRecord?
    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 180), spacing: 8)]

    init(capture: CaptureModel, initialRecord: CaptureRecord? = nil) {
        self.capture = capture
        _selected = State(initialValue: initialRecord)
    }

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
    @AppStorage("okmoment.autoAdjustEnabled") private var autoAdjustEnabled = true
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDeletion = false
    private let deleted: () -> Void

    init(record: CaptureRecord, store: CaptureStore, capture: CaptureModel, deleted: @escaping () -> Void) {
        _model = StateObject(wrappedValue: CameraRollPhotoModel(record: record, store: store,
            changed: { capture.recordChanged($0) },
            canMutate: { capture.canMutateRecord(record.id) }))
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
                automaticAdjustmentControls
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
                            Text(model.deleting ? "正在删除…" : model.saving ? "正在保存调整…" : "正在导出…").font(.caption)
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
        .task {
            model.setAutomaticAdjustmentEnabled(autoAdjustEnabled)
            await model.load()
        }
        .onChange(of: autoAdjustEnabled) { _, enabled in model.setAutomaticAdjustmentEnabled(enabled) }
        .onDisappear { model.close() }
    }

    @ViewBuilder private var automaticAdjustmentControls: some View {
        if autoAdjustEnabled || model.canUndo {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if autoAdjustEnabled {
                        Button {
                            Task { await model.analyze() }
                        } label: {
                            Label("自动调整", systemImage: "slider.horizontal.3")
                        }
                        .disabled(model.busy || model.loading || model.analyzing || model.image == nil)
                    }
                    Spacer()
                    if model.canUndo {
                        Button("撤销") { Task { await model.undoAdjustment() } }
                            .disabled(model.busy || !capture.canMutateRecord(model.record.id))
                    }
                }
                .font(.subheadline)
                if model.analyzing {
                    HStack(spacing: 8) {
                        ProgressView().tint(.white)
                        Text("正在分析照片…").font(.caption).foregroundStyle(.secondary)
                    }
                } else if autoAdjustEnabled, let proposal = model.proposal {
                    HStack(spacing: 12) {
                        Text(proposal.delta.reason).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                        Button("应用") { Task { await model.applyAdjustment() } }
                            .disabled(model.busy || !capture.canMutateRecord(model.record.id))
                        Button("不用") { model.dismissAdjustment() }.disabled(model.busy)
                    }
                    .font(.caption.weight(.medium))
                    .padding(10)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    if !capture.canMutateRecord(model.record.id) {
                        Text("相册导出完成后即可应用。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 12)
        }
    }
}

/// All user actions enter on MainActor. Saving/deleting/exporting are mutually
/// exclusive; analysis is independently cancellable and never writes storage.
@MainActor
final class CameraRollPhotoModel: ObservableObject {
    typealias Analysis = (rendered: EnvironmentStatistics, environment: EnvironmentStatistics)
    struct Operations {
        var analyze: @Sendable (Data, CameraRecipe, EditStack) async throws -> Analysis
        var write: @Sendable (CaptureRecord) async throws -> Void
        var preview: @Sendable (Data, CameraRecipe, EditStack) async throws -> UIImage
        var encode: @Sendable (Data, CameraRecipe, EditStack, PhotoExportFormat) async throws -> Data
        var savePhoto: @Sendable (Data, PhotoExportFormat) async throws -> Void

        static func live(store: CaptureStore) -> Self {
            Self(analyze: { try EnvironmentAnalysis.analyze(data: $0, recipe: $1, stack: $2) },
                 write: { try await store.update($0) },
                 preview: { try await RenderWorker.shared.preview($0, recipe: $1, stack: $2) },
                 encode: { try await RenderWorker.shared.encoded($0, recipe: $1, stack: $2, format: $3) },
                 savePhoto: { try await PhotosExporter.save($0, format: $1) })
        }
    }

    @Published private(set) var record: CaptureRecord
    @Published private(set) var image: UIImage?
    @Published private(set) var loading = false
    @Published private(set) var exporting = false
    @Published private(set) var deleting = false
    @Published private(set) var saving = false
    @Published private(set) var analyzing = false
    @Published private(set) var proposal: AutoAdjustmentProposal?
    @Published private(set) var canUndo = false
    @Published private(set) var statusMessage: String?
    @Published var errorMessage: String?
    private let store: CaptureStore
    private let changed: (CaptureRecord) -> Void
    private let canMutate: () -> Bool
    private let operations: Operations
    private var original: Data?
    private var generation = 0
    private var analysisRevision = 0
    private var analysisTask: Task<AutoAdjustmentProposal?, Error>?
    private var undoTransaction: AutoAdjustmentTransaction?
    private var automaticAdjustmentEnabled = true
    private var deleted = false
    private var closed = false
    var busy: Bool { exporting || deleting || saving }

    init(record: CaptureRecord, store: CaptureStore,
         changed: @escaping (CaptureRecord) -> Void = { _ in },
         canMutate: @escaping () -> Bool = { true }, operations: Operations? = nil) {
        self.record = record
        self.store = store
        self.changed = changed
        self.canMutate = canMutate
        self.operations = operations ?? .live(store: store)
    }

    func load() async {
        guard !closed, !deleted, !busy, !loading, image == nil else { return }
        loading = true
        generation += 1
        let expected = generation
        defer { loading = false }
        do {
            let data = try await store.original(for: record)
            try Task.checkCancellation()
            guard expected == generation, !closed, !deleted, !deleting else { return }
            original = data
            let preview = try await operations.preview(data, record.recipeSnapshot, record.stack)
            try Task.checkCancellation()
            guard expected == generation, !closed, !deleted, !deleting else { return }
            image = preview
        } catch is CancellationError {
            // The sheet may have closed while the shared render worker finished.
        } catch {
            guard expected == generation, !closed, !deleted, !deleting else { return }
            errorMessage = error.localizedDescription
        }
    }

    func setAutomaticAdjustmentEnabled(_ enabled: Bool) {
        automaticAdjustmentEnabled = enabled
        if !enabled { cancelAnalysis() }
    }

    func analyze() async {
        guard automaticAdjustmentEnabled, !closed, !deleted, !busy, !analyzing,
              let original else { return }
        cancelAnalysis()
        analyzing = true
        statusMessage = nil
        let revision = analysisRevision
        let snapshot = record
        let analyze = operations.analyze
        // Both measurement and estimation stay off MainActor and away from the
        // shared preview/export worker. A late or cancelled result cannot publish.
        let task = Task.detached(priority: .utility) { () async throws -> AutoAdjustmentProposal? in
            try Task.checkCancellation()
            let result = try await analyze(original, snapshot.recipeSnapshot, snapshot.stack)
            try Task.checkCancellation()
            let delta = AutoAdjustmentEstimator.estimate(rendered: result.rendered, environment: result.environment)
            guard delta.hasMeaningfulChange(to: snapshot.stack) else { return nil }
            return AutoAdjustmentProposal(id: UUID(), delta: delta, baseStack: snapshot.stack,
                                          environment: result.environment)
        }
        analysisTask = task
        defer {
            if revision == analysisRevision { analyzing = false; analysisTask = nil }
        }
        do {
            let result = try await withTaskCancellationHandler(operation: { try await task.value },
                                                               onCancel: { task.cancel() })
            guard automaticAdjustmentEnabled, !closed, !deleted, !busy,
                  revision == analysisRevision, record.stack == snapshot.stack else { return }
            proposal = result
            if result == nil { statusMessage = "当前照片无需调整" }
        } catch is CancellationError {
            // Closing, disabling, export and deletion invalidate this request.
        } catch {
            guard !closed, !deleted, automaticAdjustmentEnabled, revision == analysisRevision else { return }
            errorMessage = "暂时无法分析照片，请重试。\n\(error.localizedDescription)"
        }
    }

    func dismissAdjustment() { if !busy { cancelAnalysis() } }

    private func cancelAnalysis() {
        analysisRevision += 1
        analysisTask?.cancel()
        analysisTask = nil
        analyzing = false
        proposal = nil
    }

    func applyAdjustment() async -> Bool {
        guard automaticAdjustmentEnabled, !closed, !deleted, !busy, let proposal else { return false }
        guard canMutate() else {
            errorMessage = "照片正在等待或进行相册导出，请完成后再调整。"
            return false
        }
        guard proposal.baseStack == record.stack,
              let transaction = AutoAdjustmentTransaction(delta: proposal.delta, stack: record.stack) else {
            cancelAnalysis()
            errorMessage = "照片参数已变化，请重新分析。"
            return false
        }
        var updated = record
        updated.stack = transaction.after
        return await commit(updated, undo: transaction, message: "已应用调整")
    }

    func undoAdjustment() async -> Bool {
        guard !closed, !deleted, !busy, let transaction = undoTransaction else { return false }
        guard canMutate() else {
            errorMessage = "照片正在等待或进行相册导出，请完成后再撤销。"
            return false
        }
        guard let stack = transaction.undo(from: record.stack) else {
            undoTransaction = nil
            canUndo = false
            errorMessage = "参数已变化，无法撤销这次调整。"
            return false
        }
        var updated = record
        updated.stack = stack
        return await commit(updated, undo: nil, message: "已撤销调整")
    }

    private func commit(_ updated: CaptureRecord, undo: AutoAdjustmentTransaction?, message: String) async -> Bool {
        saving = true
        generation += 1
        defer { saving = false }
        // Keep the proposal/undo available until the atomic file update succeeds.
        // A failed write must not alter either the displayed record or its history.
        do { try await operations.write(updated) }
        catch {
            if !closed { errorMessage = "参数未保存，请重试。\n\(error.localizedDescription)" }
            return false
        }
        record = updated
        changed(updated)
        undoTransaction = undo
        canUndo = undo != nil
        cancelAnalysis()
        guard !closed, !deleted else { return true }
        errorMessage = nil
        statusMessage = message
        if let original {
            let expected = generation
            do {
                let preview = try await operations.preview(original, updated.recipeSnapshot, updated.stack)
                guard !closed, !deleted, expected == generation else { return true }
                image = preview
            } catch {
                if !closed, !deleted, expected == generation {
                    errorMessage = "参数已保存，但预览暂时无法更新。\n\(error.localizedDescription)"
                }
            }
        }
        return true
    }

    func close() {
        closed = true
        generation += 1
        cancelAnalysis()
        original = nil
        image = nil
    }

    func export(_ format: PhotoExportFormat) async {
        guard !closed, !deleted, !busy, image != nil, let original else { return }
        exporting = true
        cancelAnalysis()
        statusMessage = nil
        defer { exporting = false }
        let snapshot = record
        do {
            let data = try await operations.encode(original, snapshot.recipeSnapshot, snapshot.stack, format)
            try await operations.savePhoto(data, format)
            if !closed { statusMessage = "已导出 \(format.title) 到系统相册" }
        } catch {
            if !closed { errorMessage = error.localizedDescription }
        }
    }

    func delete() async -> Bool {
        if deleted { return true }
        guard !closed, !busy, canMutate() else { return false }
        deleting = true
        generation += 1
        cancelAnalysis()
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
