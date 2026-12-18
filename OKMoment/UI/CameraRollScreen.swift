import Photos
import SwiftUI

/// Darkroom Contact Sheet & unified non-destructive roll editor.
/// Preserves immutable original files, capture-time snapshots, and atomic persistence.
struct CameraRollScreen: View {
    @ObservedObject var capture: CaptureModel
    var onClose: (() -> Void)? = nil
    @State private var selected: CaptureRecord?
    @State private var returnToCamera = false
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var confirmsBatchDelete = false
    @State private var batchDeleting = false
    @State private var batchMessage: String?

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    private var selectableRecords: [CaptureRecord] {
        capture.records.filter { capture.exportingRecordID != $0.id }
    }

    private var allSelectableChecked: Bool {
        let pool = Set(selectableRecords.map(\.id))
        return !pool.isEmpty && pool.isSubset(of: selectedIDs)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    if let store = capture.store {
                        if capture.records.isEmpty {
                            VStack(spacing: 14) {
                                Image(systemName: "film.stack")
                                    .font(.system(size: 36, weight: .light))
                                    .foregroundStyle(CameraPalette.accent.opacity(0.85))
                                Text("本卷还没有照片")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(CameraPalette.textPrimary)
                                Text("回到取景器，拍下你的第一个 OK Moment。")
                                    .font(.subheadline)
                                    .foregroundStyle(CameraPalette.textSecondary)
                                if let onClose {
                                    Button("返回拍照") { onClose() }
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(CameraPalette.background)
                                        .padding(.horizontal, 20)
                                        .frame(height: 38)
                                        .background(CameraPalette.accent, in: Capsule())
                                        .padding(.top, 6)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 14) {
                                    HStack {
                                        Text("CONTACT SHEET")
                                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                            .tracking(1.6)
                                            .foregroundStyle(CameraPalette.textSecondary)
                                        Spacer()
                                        Text("本机保留原图 · \(capture.records.count) 张")
                                            .font(.system(size: 11).monospacedDigit())
                                            .foregroundStyle(CameraPalette.textSecondary)
                                    }
                                    .padding(.horizontal, 2)

                                    if let batchMessage {
                                        HStack(spacing: 8) {
                                            Text(batchMessage)
                                                .font(.caption)
                                                .foregroundStyle(CameraPalette.accent)
                                            Spacer()
                                            Button { self.batchMessage = nil } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .foregroundStyle(CameraPalette.textSecondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(CameraPalette.surface, in: RoundedRectangle(cornerRadius: 10))
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(CameraPalette.accent.opacity(0.3), lineWidth: 0.5))
                                    }

                                    LazyVGrid(columns: columns, spacing: 12) {
                                        ForEach(capture.records) { record in
                                            let isExporting = capture.exportingRecordID == record.id
                                            let isChecked = selectedIDs.contains(record.id)
                                            Button {
                                                if isSelecting {
                                                    guard !isExporting else {
                                                        batchMessage = "该照片正在导出相册，完成后可删除。"
                                                        return
                                                    }
                                                    toggleSelection(record.id)
                                                } else {
                                                    selected = record
                                                    CameraHaptics.selection()
                                                }
                                            } label: {
                                                VStack(alignment: .leading, spacing: 6) {
                                                    CameraRollThumbnail(
                                                        record: record,
                                                        store: store,
                                                        isSelecting: isSelecting,
                                                        isSelected: isChecked,
                                                        isExporting: isExporting
                                                    )
                                                    .overlay(alignment: .bottomLeading) {
                                                        if capture.exportIssues[record.id] != nil {
                                                            Text("待确认").font(.caption2).foregroundStyle(.orange)
                                                                .padding(5).background(.black.opacity(0.75), in: Capsule()).padding(5)
                                                        }
                                                    }
                                                    HStack(spacing: 4) {
                                                        Circle()
                                                            .fill(record.recipeSnapshot.filmSwatchColor)
                                                            .frame(width: 5, height: 5)
                                                        Text(record.recipeSnapshot.shortCode)
                                                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                                            .foregroundStyle(CameraPalette.textPrimary.opacity(0.85))
                                                        Spacer(minLength: 2)
                                                        Text(record.createdAt, format: .dateTime.month(.defaultDigits).day(.defaultDigits))
                                                            .font(.system(size: 9).monospacedDigit())
                                                            .foregroundStyle(CameraPalette.textSecondary)
                                                    }
                                                    .lineLimit(1)
                                                }
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel(isSelecting
                                                ? "\(isChecked ? "已选" : "未选")，\(record.recipeSnapshot.name)"
                                                : "查看照片，\(record.recipeSnapshot.name)，\(record.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                            .accessibilityAddTraits(isChecked ? .isSelected : [])
                                        }
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.top, 10)
                                .padding(.bottom, 24)
                            }
                            .refreshable { await capture.loadRecords() }
                        }
                    } else {
                        ContentUnavailableView("本卷暂不可用", systemImage: "exclamationmark.triangle",
                                               description: Text(capture.errorMessage ?? "无法读取本机照片，请稍后重试。"))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if isSelecting {
                    batchActionBar
                }
            }
            .background(CameraPalette.background.ignoresSafeArea())
            .navigationTitle(isSelecting ? (selectedIDs.isEmpty ? "选择照片" : "已选 \(selectedIDs.count) 张") : "本卷")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(CameraPalette.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if isSelecting {
                        Button(allSelectableChecked ? "取消全选" : "全选") {
                            if allSelectableChecked {
                                selectedIDs.removeAll()
                            } else {
                                selectedIDs = Set(selectableRecords.map(\.id))
                            }
                            CameraHaptics.selection()
                        }
                        .foregroundStyle(CameraPalette.accent)
                        .disabled(batchDeleting || selectableRecords.isEmpty)
                    } else if let onClose {
                        Button {
                            onClose()
                            CameraHaptics.selection()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                                Text("拍照")
                            }
                            .foregroundStyle(CameraPalette.accent)
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    if !capture.records.isEmpty {
                        Button(isSelecting ? "完成" : "选择") {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                isSelecting.toggle()
                                if !isSelecting { selectedIDs.removeAll() }
                            }
                            CameraHaptics.selection()
                        }
                        .foregroundStyle(isSelecting ? CameraPalette.accent : CameraPalette.textPrimary)
                        .disabled(batchDeleting)
                    }
                }
            }
            .confirmationDialog("删除所选 \(selectedIDs.count) 张本机照片？",
                                isPresented: $confirmsBatchDelete, titleVisibility: .visible) {
                Button("删除 \(selectedIDs.count) 张", role: .destructive) {
                    Task { await performBatchDelete() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("这 \(selectedIDs.count) 张 App 内的原图和参数将被删除，无法恢复。已导出到系统相册的照片不会删除。")
            }
        }
        .preferredColorScheme(.dark)
        .tint(CameraPalette.accent)
        .task { await capture.loadRecords() }
        .onChange(of: capture.records) { _, updated in
            let existing = Set(updated.map(\.id))
            selectedIDs = selectedIDs.intersection(existing)
            if updated.isEmpty { isSelecting = false }
        }
        .fullScreenCover(item: $selected, onDismiss: {
            if returnToCamera {
                returnToCamera = false
                onClose?()
            } else {
                Task { await capture.loadRecords() }
            }
        }) { record in
            if let store = capture.store {
                CameraRollPhotoScreen(record: record, store: store, capture: capture,
                                      onReference: { returnToCamera = true }) {
                    capture.recordDeleted(record.id)
                }
            }
        }
    }

    private var batchActionBar: some View {
        HStack(spacing: 12) {
            if batchDeleting {
                ProgressView().tint(CameraPalette.accent)
                Text("正在删除…")
                    .font(.subheadline)
                    .foregroundStyle(CameraPalette.textSecondary)
            } else {
                Text(selectedIDs.isEmpty ? "轻点照片进行多选" : "已选 \(selectedIDs.count) / \(capture.records.count) 张")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(CameraPalette.textSecondary)
            }
            Spacer()
            Button {
                confirmsBatchDelete = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash").font(.system(size: 13, weight: .semibold))
                    Text(selectedIDs.isEmpty ? "删除" : "删除 (\(selectedIDs.count))")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                }
                .foregroundStyle(selectedIDs.isEmpty ? CameraPalette.textSecondary : .white)
                .padding(.horizontal, 16)
                .frame(height: 38)
                .background(selectedIDs.isEmpty ? CameraPalette.panel : Color.red.opacity(0.85), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(selectedIDs.isEmpty || batchDeleting)
            .accessibilityLabel("批量删除所选照片")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(CameraPalette.surface)
        .overlay(alignment: .top) { Rectangle().fill(CameraPalette.hairline).frame(height: 0.5) }
    }

    private func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
        CameraHaptics.selection()
    }

    private func performBatchDelete() async {
        guard !batchDeleting, !selectedIDs.isEmpty else { return }
        batchDeleting = true
        let requested = selectedIDs
        let result = await capture.deleteRecords(requested)
        batchDeleting = false
        selectedIDs.subtract(result.deletedIDs)
        CameraHaptics.detent()
        if result.skippedExportingIDs.isEmpty && result.failedCount == 0 {
            batchMessage = "已删除 \(result.deletedIDs.count) 张本机照片"
            isSelecting = false
            selectedIDs.removeAll()
        } else {
            var notes: [String] = []
            if !result.deletedIDs.isEmpty { notes.append("已删 \(result.deletedIDs.count) 张") }
            if !result.skippedExportingIDs.isEmpty { notes.append("\(result.skippedExportingIDs.count) 张正在导出已跳过") }
            if result.failedCount > 0 { notes.append("\(result.failedCount) 张删除失败") }
            batchMessage = notes.joined(separator: " · ")
        }
    }
}

private struct CameraRollThumbnail: View {
    let record: CaptureRecord
    let store: CaptureStore
    var isSelecting: Bool = false
    var isSelected: Bool = false
    var isExporting: Bool = false
    @State private var image: UIImage?
    @State private var failed = false

    private var editedPostCapture: Bool { record.stack != record.capturedStack }

    var body: some View {
        CameraPalette.surface
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                if let image {
                    GeometryReader { geometry in
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                } else if failed {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(CameraPalette.textSecondary)
                } else {
                    ProgressView().tint(CameraPalette.accent)
                }
            }
            .overlay {
                if isSelected {
                    Color.black.opacity(0.24)
                }
            }
            .overlay(alignment: .topLeading) {
                if record.isLive {
                    let hasSmartKey = LivePhotoKeyFrame.time(in: record.stack) != nil
                    HStack(spacing: 3) {
                        Image(systemName: "livephoto")
                            .font(.system(size: 9.5, weight: .semibold))
                        if hasSmartKey {
                            Image(systemName: "sparkles")
                                .font(.system(size: 8, weight: .bold))
                        }
                    }
                    .foregroundStyle(hasSmartKey ? CameraPalette.accent : .white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.62), in: Capsule())
                    .overlay(Capsule().stroke(hasSmartKey ? CameraPalette.accent.opacity(0.45) : Color.white.opacity(0.16), lineWidth: 0.5))
                    .padding(5)
                    .accessibilityLabel(hasSmartKey ? "实况照片，已优选封面" : "实况照片")
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelecting {
                    if isExporting {
                        Text("导出中")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.7), in: Capsule())
                            .padding(5)
                    } else {
                        ZStack {
                            Circle()
                                .fill(isSelected ? CameraPalette.accent : Color.black.opacity(0.45))
                                .frame(width: 22, height: 22)
                            Circle()
                                .stroke(isSelected ? CameraPalette.accent : Color.white.opacity(0.8), lineWidth: 1.5)
                                .frame(width: 22, height: 22)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(CameraPalette.background)
                            }
                        }
                        .padding(6)
                    }
                } else if editedPostCapture {
                    Circle()
                        .fill(CameraPalette.accent)
                        .frame(width: 6, height: 6)
                        .padding(6)
                        .shadow(color: .black.opacity(0.6), radius: 2)
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(isSelected ? CameraPalette.accent : Color.white.opacity(0.1),
                            lineWidth: isSelected ? 2 : 0.5)
            )
            .task(id: ThumbnailCacheKey.digest(recordID: record.id, recipe: record.recipeSnapshot, stack: record.stack, maxDimension: 360)) {
                do {
                    let preview = try await ThumbnailCache.shared.thumbnail(for: record, store: store, maxDimension: 360)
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

// MARK: - Unified Photo Detail & Non-Destructive Editor

private struct CameraRollPhotoScreen: View {
    @StateObject private var model: CameraRollPhotoModel
    @ObservedObject var capture: CaptureModel
    @AppStorage("okmoment.autoAdjustEnabled") private var autoAdjustEnabled = true
    @Environment(\.dismiss) private var dismiss

    @State private var confirmsDeletion = false
    @State private var closing = false
    @State private var immersive = false
    @State private var comparingOriginal = false
    @State private var showingAIColorist = false
    @State private var showingProof = false
    @State private var playingLive = false
    @State private var pickingKeyFrame = false
    @State private var activePanel: PanelMode = .overview
    @State private var editSection = 0

    private let onReference: () -> Void
    private let deleted: () -> Void

    private enum PanelMode { case overview, edit }

    init(record: CaptureRecord, store: CaptureStore, capture: CaptureModel,
         onReference: @escaping () -> Void, deleted: @escaping () -> Void) {
        self.onReference = onReference
        _model = StateObject(wrappedValue: CameraRollPhotoModel(record: record, store: store,
            changed: { capture.recordChanged($0) },
            canMutate: { capture.canMutateRecord(record.id) },
            durableExport: { try await capture.requestExport($0, format: $1, live: $2) }))
        self.capture = capture
        self.deleted = deleted
    }

    private var locked: Bool { model.busy || closing }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Main Photo Canvas
                ZStack {
                    CameraPalette.background
                    if let displayed = (comparingOriginal ? model.originalPreview : model.image) ?? model.image {
                        Image(uiImage: displayed)
                            .resizable()
                            .scaledToFit()
                            .accessibilityLabel(comparingOriginal ? "未套滤镜原图" : "拍摄成片")
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if activePanel == .overview {
                                    withAnimation(.easeInOut(duration: 0.18)) { immersive.toggle() }
                                }
                            }
                            .onLongPressGesture(minimumDuration: 0.18, maximumDistance: 40, pressing: { pressing in
                                if pressing && model.originalPreview == nil {
                                    Task { await model.loadOriginalPreview() }
                                }
                                comparingOriginal = pressing
                            }, perform: {})
                    } else if model.loading {
                        ProgressView("正在读取原图…").tint(CameraPalette.accent)
                    } else {
                        ContentUnavailableView {
                            Label("无法显示照片", systemImage: "photo.badge.exclamationmark")
                        } actions: {
                            Button("重试") { Task { await model.load() } }
                                .disabled(locked)
                        }
                    }

                    if model.record.isLive && !comparingOriginal && !immersive && activePanel == .overview {
                        VStack {
                            HStack(spacing: 8) {
                                Button {
                                    playingLive = true
                                    CameraHaptics.selection()
                                } label: {
                                    Label("播放实况", systemImage: "livephoto")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(CameraPalette.accent)
                                        .padding(.horizontal, 11)
                                        .frame(height: 30)
                                        .background(CameraPalette.surface.opacity(0.84), in: Capsule())
                                        .overlay(Capsule().stroke(CameraPalette.accent.opacity(0.42), lineWidth: 0.6))
                                }
                                .buttonStyle(.plain)
                                .disabled(locked || model.image == nil)

                                Button {
                                    pickingKeyFrame = true
                                    CameraHaptics.selection()
                                } label: {
                                    let isCustom = LivePhotoKeyFrame.time(in: model.record.stack) != nil
                                    Label(isCustom ? "已优选封面" : "智能选封面", systemImage: "sparkles.rectangle.stack")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(isCustom ? CameraPalette.background : CameraPalette.textPrimary)
                                        .padding(.horizontal, 11)
                                        .frame(height: 30)
                                        .background(isCustom ? CameraPalette.accent : CameraPalette.surface.opacity(0.84), in: Capsule())
                                        .overlay(Capsule().stroke(isCustom ? Color.clear : Color.white.opacity(0.18), lineWidth: 0.6))
                                }
                                .buttonStyle(.plain)
                                .disabled(locked || model.image == nil || !capture.canMutateRecord(model.record.id))

                                Spacer()
                            }
                            Spacer()
                        }
                        .padding(12)
                    }
                    // Before/After badge
                    if comparingOriginal {
                        VStack {
                            Text("原图对照")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CameraPalette.background)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(CameraPalette.accent, in: Capsule())
                                .padding(.top, 12)
                            Spacer()
                        }
                        .allowsHitTesting(false)
                    } else if model.renderingManualEdit {
                        VStack {
                            HStack {
                                Spacer()
                                ProgressView()
                                    .tint(CameraPalette.accent)
                                    .padding(8)
                                    .background(CameraPalette.surface.opacity(0.85), in: Circle())
                                    .padding(12)
                            }
                            Spacer()
                        }
                        .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, immersive ? 0 : 8)
                .padding(.vertical, immersive ? 0 : 6)

                if !immersive {
                    metadataStrip
                    Divider().overlay(CameraPalette.hairline)

                    if activePanel == .overview {
                        overviewDock
                    } else {
                        manualEditorDock
                    }
                }
            }
            .background(CameraPalette.background.ignoresSafeArea())
            .navigationTitle(immersive ? "" : model.record.recipeSnapshot.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(CameraPalette.background, for: .navigationBar)
            .toolbarBackground(immersive ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                if !immersive {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("返回") {
                            closing = true
                            Task {
                                _ = await model.flushManualEdits()
                                closing = false
                                dismiss()
                            }
                        }
                        .foregroundStyle(CameraPalette.textPrimary)
                        .disabled(locked)
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            guard let store = capture.store else { return }
                            closing = true
                            Task {
                                defer { closing = false }
                                do {
                                    try await capture.framing.use(model.record, store: store)
                                    onReference()
                                    dismiss()
                                } catch { model.errorMessage = error.localizedDescription }
                            }
                        } label: {
                            Label("复拍", systemImage: "square.on.square.dashed")
                        }
                        .accessibilityLabel("用这张照片同位复拍")
                        .disabled(locked || model.image == nil || model.renderingManualEdit)
                        Button { confirmsDeletion = true } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(CameraPalette.textSecondary)
                        }
                        .disabled(locked || capture.exportingRecordID == model.record.id)
                        .accessibilityLabel("删除本机照片")
                    }
                }
            }
            .confirmationDialog("删除本机照片？", isPresented: $confirmsDeletion, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    Task {
                        guard capture.prepareDeletion(model.record.id) else { return }
                        if await model.delete() {
                            deleted()
                            dismiss()
                        }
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
        .tint(CameraPalette.accent)
        .interactiveDismissDisabled(locked)
        .task {
            model.setAutomaticAdjustmentEnabled(autoAdjustEnabled)
            await model.load()
            await model.loadOriginalPreview()
        }
        .onChange(of: autoAdjustEnabled) { _, enabled in model.setAutomaticAdjustmentEnabled(enabled) }
        .onDisappear { if !showingProof { model.close() } }
        .fullScreenCover(isPresented: $showingProof) {
            if let store = capture.store, let image = model.image {
                FilmProofSheet(record: model.record, current: image, store: store, capture: capture)
            }
        }
        .sheet(isPresented: $playingLive) {
            if let store = capture.store {
                LivePhotoPlayback(record: model.record, store: store)
            }
        }
        .sheet(isPresented: $pickingKeyFrame) {
            if let store = capture.store {
                LiveKeyFramePickerSheet(record: model.record, store: store) { chosenTime in
                    model.setLiveKeyFrame(chosenTime)
                }
            }
        }
        .sheet(isPresented: $showingAIColorist) {
            GeminiRollColoristSheet(
                photoModel: model,
                canMutate: capture.canMutateRecord(model.record.id),
                onDismiss: { showingAIColorist = false }
            )
        }
    }

    // MARK: - Film Metadata Strip

    private var metadataStrip: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.record.recipeSnapshot.filmSwatchColor)
                .frame(width: 6, height: 6)
            Text(model.record.recipeSnapshot.shortCode)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(CameraPalette.textPrimary)
            if !model.record.recipeSnapshot.isOriginal {
                Text("\(Int((model.record.stack.recipeStrength * 100).rounded()))%")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(CameraPalette.textSecondary)
            }
            if model.hasEditsFromCapture {
                Text("已调色")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CameraPalette.background)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(CameraPalette.accent, in: Capsule())
            }
            Spacer(minLength: 4)
            Text(model.record.createdAt, format: .dateTime.month(.defaultDigits).day(.defaultDigits).hour().minute())
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(CameraPalette.textSecondary)
            Text("· 长按看原图")
                .font(.system(size: 10))
                .foregroundStyle(CameraPalette.textSecondary.opacity(0.75))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Overview & Export Dock

    private var overviewDock: some View {
        VStack(spacing: 12) {
            automaticAdjustmentControls
            if let phase = capture.exportIssues[model.record.id] {
                HStack {
                    Text(phase == .writing ? "写入结果未知，请先检查系统相册，避免重复导出。" : "上次导出未完成，可从下方重新导出。")
                    Spacer()
                    Button("知道了") { Task { await capture.dismissExportIssue(model.record.id) } }
                }
                .font(.caption).foregroundStyle(.orange)
            } else if !capture.canMutateRecord(model.record.id) && !model.busy {
                Text("正在导出到系统相册…").font(.caption)
            }

            Button {
                showingProof = true
                CameraHaptics.selection()
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "rectangle.split.2x1")
                    Text(model.record.isLive ? "胶片试印与慢门" : "胶片试印")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer(minLength: 4)
                    Text(model.record.isLive ? "丝绢 · 光轨" : "滑动对比")
                        .font(.system(size: 12))
                        .foregroundStyle(CameraPalette.textSecondary)
                    Image(systemName: "chevron.right").font(.caption)
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .foregroundStyle(CameraPalette.accent)
                .background(CameraPalette.panel, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(locked || model.image == nil || model.renderingManualEdit ||
                      !capture.canMutateRecord(model.record.id) || capture.exportIssues[model.record.id] == .writing)

            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { activePanel = .edit }
                    CameraHaptics.selection()
                } label: {
                    Label("调色", systemImage: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(CameraPalette.background)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(CameraPalette.accent, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(locked || model.image == nil)

                Button {
                    showingAIColorist = true
                    CameraHaptics.selection()
                } label: {
                    Label("AI 调色", systemImage: "sparkles")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(CameraPalette.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(CameraPalette.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CameraPalette.accent.opacity(0.45), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .disabled(locked || model.image == nil)

                Menu {
                    if model.record.isLive {
                        Button("导出实况照片", systemImage: "livephoto") {
                            Task { await model.export(.jpeg, live: true) }
                        }
                    }
                    ForEach(PhotoExportFormat.allCases) { format in
                        Button("导出 \(format.title)") {
                            Task { await model.export(format) }
                        }
                    }
                } label: {
                    Label("导出", systemImage: "square.and.arrow.up")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CameraPalette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(CameraPalette.panel, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CameraPalette.hairline, lineWidth: 0.5))
                }
                .disabled(locked || model.image == nil || !capture.canMutateRecord(model.record.id))
            }

            if model.busy {
                HStack(spacing: 8) {
                    ProgressView().tint(CameraPalette.accent)
                    Text(model.deleting ? "正在删除…" : model.saving ? "正在保存调整…" : "正在导出…")
                        .font(.caption)
                        .foregroundStyle(CameraPalette.textSecondary)
                }
            } else if let status = model.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(CameraPalette.accent)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(CameraPalette.surface)
    }

    @ViewBuilder
    private var automaticAdjustmentControls: some View {
        if autoAdjustEnabled || model.canUndo {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if autoAdjustEnabled {
                        Button {
                            Task { await model.analyze() }
                        } label: {
                            Label("自动调整", systemImage: "wand.and.stars")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(CameraPalette.accent)
                        }
                        .disabled(locked || model.loading || model.analyzing || model.image == nil)
                    }
                    Spacer()
                    if model.canUndo {
                        Button("撤销自动调整") { Task { await model.undoAdjustment() } }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CameraPalette.textSecondary)
                            .disabled(locked || !capture.canMutateRecord(model.record.id))
                    }
                }

                if model.analyzing {
                    HStack(spacing: 8) {
                        ProgressView().tint(CameraPalette.accent)
                        Text("正在分析画面…").font(.caption).foregroundStyle(CameraPalette.textSecondary)
                    }
                } else if autoAdjustEnabled, let proposal = model.proposal {
                    HStack(spacing: 10) {
                        Text(proposal.delta.reason)
                            .font(.caption)
                            .foregroundStyle(CameraPalette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("应用") { Task { await model.applyAdjustment() } }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CameraPalette.background)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(CameraPalette.accent, in: Capsule())
                            .disabled(locked || !capture.canMutateRecord(model.record.id))
                        Button("不用") { model.dismissAdjustment() }
                            .font(.caption)
                            .foregroundStyle(CameraPalette.textSecondary)
                            .disabled(locked)
                    }
                    .padding(10)
                    .background(CameraPalette.panel, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(CameraPalette.accent.opacity(0.3), lineWidth: 0.5))

                    if !capture.canMutateRecord(model.record.id) {
                        Text("相册导出完成后即可应用。")
                            .font(.caption2)
                            .foregroundStyle(CameraPalette.textSecondary)
                    }
                }
            }
        }
    }

    // MARK: - Inline Non-Destructive Manual Editor Dock

    private var manualEditorDock: some View {
        VStack(spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    editorTab("胶片质感", index: 0)
                    editorTab("13 项精调", index: 1)
                }
                .padding(3)
                .background(CameraPalette.background, in: Capsule())
                .overlay(Capsule().stroke(CameraPalette.hairline, lineWidth: 0.5))

                Spacer()

                if model.hasEditsFromCapture {
                    Button("还原拍摄") {
                        model.restoreCapturedStack()
                        CameraHaptics.detent()
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(CameraPalette.textSecondary)
                    .padding(.trailing, 8)
                    .disabled(locked)
                }

                Button("完成") {
                    Task {
                        _ = await model.flushManualEdits()
                        withAnimation(.easeInOut(duration: 0.2)) { activePanel = .overview }
                    }
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(CameraPalette.accent)
                .disabled(locked)
            }

            if !capture.canMutateRecord(model.record.id) {
                Text("正在等待自动导出到相册，完成后即可保存修改。")
                    .font(.caption)
                    .foregroundStyle(CameraPalette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        if editSection == 0 {
                            if !model.record.recipeSnapshot.isOriginal {
                                ParameterSlider(
                                    title: "配方强度",
                                    value: Binding(get: { model.record.stack.recipeStrength }, set: model.setStrength),
                                    range: 0...1,
                                    neutral: model.record.capturedStack.recipeStrength
                                )
                            }
                            ParameterSlider(title: "色温倾向", value: editTweak("warmth"), range: -1...1, neutral: 0)
                            ParameterSlider(title: "胶片颗粒", value: editTweak("grain"), range: 0...1, neutral: 0)
                            ParameterSlider(title: "暗房褪色", value: editTweak("fade"), range: 0...1, neutral: 0)
                            FilmFinishControls(binding: editTweak)
                        } else {
                            ColorAdjustmentControls(
                                stack: model.record.stack,
                                onChange: model.setPajiAdjustment,
                                onReset: model.resetPajiAdjustments
                            )
                        }
                    }
                }
                .frame(maxHeight: 220)
                .disabled(locked)
            }

            if let status = model.statusMessage {
                Text(status)
                    .font(.caption2)
                    .foregroundStyle(CameraPalette.textSecondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(CameraPalette.surface)
    }

    private func editorTab(_ title: String, index: Int) -> some View {
        let selected = editSection == index
        return Button {
            editSection = index
            CameraHaptics.selection()
        } label: {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? CameraPalette.background : CameraPalette.textSecondary)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(selected ? CameraPalette.accent : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func editTweak(_ key: String) -> Binding<Float> {
        Binding(get: { model.record.stack.tweaks[key, default: 0] }, set: { model.setTweak(key, $0) })
    }
}

// MARK: - CameraRollPhotoModel

/// All user actions enter on MainActor. Saving/deleting/exporting are mutually
/// exclusive; analysis is independently cancellable and never writes storage.
/// Manual non-destructive editing uses a single-flight continuous render/write loop
/// while keeping `original.img`, `capturedStack`, and `recipeSnapshot` immutable.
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
    @Published private(set) var originalPreview: UIImage?
    @Published private(set) var loading = false
    @Published private(set) var exporting = false
    @Published private(set) var deleting = false
    @Published private(set) var saving = false
    @Published private(set) var analyzing = false
    @Published private(set) var renderingManualEdit = false
    @Published private(set) var proposal: AutoAdjustmentProposal?
    @Published private(set) var canUndo = false
    @Published private(set) var statusMessage: String?
    @Published var errorMessage: String?

    private let store: CaptureStore
    private let changed: (CaptureRecord) -> Void
    private let canMutate: () -> Bool
    private let operations: Operations
    private let durableExport: ((CaptureRecord, PhotoExportFormat, Bool) async throws -> Void)?
    private var original: Data?
    private var cachedKeyFrameData: Data?
    private var cachedKeyFrameTime: Double?
    private var generation = 0
    private var manualEditGeneration = 0
    private var manualEditTask: Task<Void, Never>?
    private var analysisRevision = 0
    private var analysisTask: Task<AutoAdjustmentProposal?, Error>?
    private var undoTransaction: AutoAdjustmentTransaction?
    private var automaticAdjustmentEnabled = true
    private var deleted = false
    private var closed = false
    var busy: Bool { exporting || deleting || saving }
    var hasEditsFromCapture: Bool { record.stack != record.capturedStack }

    init(record: CaptureRecord, store: CaptureStore,
         changed: @escaping (CaptureRecord) -> Void = { _ in },
         canMutate: @escaping () -> Bool = { true }, operations: Operations? = nil,
         durableExport: ((CaptureRecord, PhotoExportFormat, Bool) async throws -> Void)? = nil) {
        self.durableExport = durableExport
        self.record = record
        self.store = store
        self.changed = changed
        self.canMutate = canMutate
        self.operations = operations ?? .live(store: store)
    }

    private func resolvedSource(for snapshot: CaptureRecord) async -> Data? {
        guard let original else { return nil }
        guard snapshot.isLive, let keyTime = LivePhotoKeyFrame.time(in: snapshot.stack) else { return original }
        if let cached = cachedKeyFrameData, let cachedTime = cachedKeyFrameTime, abs(cachedTime - keyTime) < 0.002 {
            return cached
        }
        if let movie = try? await store.movie(for: snapshot),
           let extracted = try? await LivePhotoRenderer.extractFrameJPEG(from: movie, at: keyTime) {
            cachedKeyFrameData = extracted
            cachedKeyFrameTime = keyTime
            return extracted
        }
        return original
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
            let source = await resolvedSource(for: record) ?? data
            try Task.checkCancellation()
            let preview = try await operations.preview(source, record.recipeSnapshot, record.stack)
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

    func loadOriginalPreview() async {
        guard !closed, !deleted, originalPreview == nil, original != nil else { return }
        let expected = generation
        guard let source = await resolvedSource(for: record) else { return }
        var unstyledStack = EditStack(recipeId: "original_srgb_v1", recipeStrength: 1, beauty: .zero, tweaks: [:])
        if let aspect = record.stack.tweaks["cropAspect"] {
            unstyledStack.tweaks["cropAspect"] = aspect
        }
        let unstyledRecipe = CameraRecipe(id: "original_srgb_v1", name: "原图", lutName: nil,
            grain: 0, fade: 0, contrast: 0, warmth: 0, vignette: 0, beauty: .zero, defaultStrength: 1)
        if let preview = try? await operations.preview(source, unstyledRecipe, unstyledStack),
           !closed, !deleted, expected == generation {
            originalPreview = preview
        }
    }

    func setLiveKeyFrame(_ seconds: Double?) {
        guard canManualEdit, record.isLive else { return }
        record.stack = LivePhotoKeyFrame.applying(seconds, to: record.stack)
        originalPreview = nil
        scheduleManualEdit()
    }

    // MARK: - Non-Destructive Manual Editing

    func setStrength(_ value: Float) {
        guard canManualEdit, value.isFinite else { return }
        record.stack.recipeStrength = min(1, max(0, value))
        scheduleManualEdit()
    }

    func setTweak(_ key: String, _ value: Float) {
        guard canManualEdit, value.isFinite, FilmFinish.styleKeys.contains(key) else { return }
        record.stack.tweaks[key] = min(1, max(key == "warmth" ? -1 : 0, value))
        scheduleManualEdit()
    }

    func setPajiAdjustment(_ field: PajiAdjustment, _ value: Float) {
        guard canManualEdit, value.isFinite else { return }
        record.stack.tweaks["paji13." + field.rawValue] = min(1, max(0, value))
        scheduleManualEdit()
    }

    func resetPajiAdjustments() {
        guard canManualEdit else { return }
        var updated = record
        for field in PajiAdjustment.allCases {
            updated.stack.tweaks.removeValue(forKey: "paji13." + field.rawValue)
        }
        record = updated
        scheduleManualEdit()
    }

    func restoreCapturedStack() {
        guard canManualEdit else { return }
        record.stack = record.capturedStack
        scheduleManualEdit()
    }

    /// Applies a Gemini-suggested look non-destructively onto this photo's current `stack`,
    /// strictly keeping `recipeSnapshot`, `capturedStack`, and `original.img` unchanged.
    func applyAILook(_ look: GeminiLookSuggestion) {
        guard canManualEdit else { return }
        record.stack = look.applyingForRoll(to: record.stack)
        scheduleManualEdit()
    }

    private var canManualEdit: Bool {
        !closed && !deleted && !busy && original != nil && canMutate()
    }

    private func scheduleManualEdit() {
        cancelAnalysis()
        undoTransaction = nil
        canUndo = false
        manualEditGeneration += 1
        guard let original else { return }
        renderingManualEdit = true
        statusMessage = "正在保存参数…"
        guard manualEditTask == nil else { return }
        let ops = operations
        manualEditTask = Task {
            defer { manualEditTask = nil; renderingManualEdit = false }
            while !closed && !deleted && !busy && !Task.isCancelled {
                let snapshot = record
                let expectedGen = manualEditGeneration
                do {
                    try Task.checkCancellation()
                    try await ops.write(snapshot)
                    try Task.checkCancellation()
                    guard !closed, !deleted else { return }
                    changed(snapshot)
                    if expectedGen == manualEditGeneration { statusMessage = "参数已保存在本机" }
                    let source = await resolvedSource(for: snapshot) ?? original
                    let rendered = try await ops.preview(source, snapshot.recipeSnapshot, snapshot.stack)
                    try Task.checkCancellation()
                    guard !closed, !deleted else { return }
                    image = rendered
                    if expectedGen == manualEditGeneration { return }
                } catch is CancellationError {
                    return
                } catch {
                    guard !closed, !deleted else { return }
                    statusMessage = "修改未完成，请重试"
                    errorMessage = error.localizedDescription
                    return
                }
            }
        }
    }

    @discardableResult
    func flushManualEdits() async -> Bool {
        guard let existing = manualEditTask else { return true }
        existing.cancel()
        await existing.value
        manualEditTask = nil
        renderingManualEdit = false
        guard !closed, !deleted, canMutate() else { return false }
        let snapshot = record
        do {
            try await operations.write(snapshot)
            changed(snapshot)
            statusMessage = "参数已保存在本机"
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - Local Auto-Adjustment

    func setAutomaticAdjustmentEnabled(_ enabled: Bool) {
        automaticAdjustmentEnabled = enabled
        if !enabled { cancelAnalysis() }
    }

    func analyze() async {
        guard automaticAdjustmentEnabled, !closed, !deleted, !busy, !analyzing,
              let original else { return }
        _ = await flushManualEdits()
        cancelAnalysis()
        analyzing = true
        statusMessage = nil
        let revision = analysisRevision
        let snapshot = record
        let analyze = operations.analyze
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
            let source = await resolvedSource(for: updated) ?? original
            do {
                let preview = try await operations.preview(source, updated.recipeSnapshot, updated.stack)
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
        manualEditGeneration += 1
        manualEditTask?.cancel()
        manualEditTask = nil
        renderingManualEdit = false
        cancelAnalysis()
        original = nil
        cachedKeyFrameData = nil
        cachedKeyFrameTime = nil
        image = nil
        originalPreview = nil
    }

    func export(_ format: PhotoExportFormat, live: Bool = false) async {
        guard !closed, !deleted, !busy, image != nil, let original, canMutate() else { return }
        exporting = true
        cancelAnalysis()
        statusMessage = nil
        defer { exporting = false }
        guard await flushManualEdits(), !closed, !deleted, canMutate() else { return }
        let snapshot = record
        do {
            if let durableExport {
                try await durableExport(snapshot, format, live)
            } else {
                guard !live else { throw CaptureStoreError.missingMovie }
                let source = await resolvedSource(for: snapshot) ?? original
                let data = try await operations.encode(source, snapshot.recipeSnapshot, snapshot.stack, format)
                try await operations.savePhoto(data, format)
            }
            if !closed { statusMessage = "已导出 \(live ? "实况照片" : format.title) 到系统相册" }
        } catch {
            if !closed { errorMessage = error.localizedDescription }
        }
    }

    func delete() async -> Bool {
        if deleted { return true }
        guard !closed, !busy, canMutate() else { return false }
        deleting = true
        generation += 1
        manualEditGeneration += 1
        manualEditTask?.cancel()
        await manualEditTask?.value
        manualEditTask = nil
        renderingManualEdit = false
        cancelAnalysis()
        defer { deleting = false }
        do {
            try await store.delete(id: record.id)
            deleted = true
            original = nil
            image = nil
            originalPreview = nil
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
